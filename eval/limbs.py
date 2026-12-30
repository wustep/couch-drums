#!/usr/bin/env python3
"""Fit shared hand/foot contact detectors using the two dev-only Swift exports.
No absolute coordinates, drum identity, playback clock, audio or note history.
"""
from pathlib import Path
import base64
import csv
import json
import textwrap
import numpy as np
from validate import folds, load_dev, LAGS

root = Path("build/r5")
zones = "leftKick rightKick snare rackTom floorTom hiHat ride crash1 crash2".split()
offsets = [0, 1, 2, 4, 7]
phases = np.array([-.48, -.18, .18, .48])
_, labels = load_dev(root / "dev.json")
motion = np.fromfile(root / "dev.f32", "<f4").reshape(2325, 9, 320)
times = np.flatnonzero(labels.any(axis=1))
target = np.repeat(labels[times, None], len(phases), axis=1)
ix = np.array([times[:, None]+np.floor(phases-.06*lag).astype(int) for lag in LAGS])
raw = np.concatenate([motion[np.maximum(ix-d, 0)] for d in offsets], axis=-1)


def unit(x):
    return x / np.maximum(1e-6, np.linalg.norm(x, axis=-1, keepdims=True))


def fit(x, y, logistic):
    x = x.reshape(-1, x.shape[-1])
    y = y.ravel().astype("f")
    if not logistic:
        z = np.column_stack([np.ones(len(x)), x])
        return np.linalg.solve(z.T@z + 100*np.eye(z.shape[1]), z.T@y)
    # Accelerated gradient descent, power iteration for the step size.
    mean = x.mean(axis=0)
    z = np.column_stack([np.full(len(x), 5, dtype="f"), x-mean])
    w = np.zeros(z.shape[1], "f")
    v = w.copy()
    q = np.ones_like(w)
    for _ in range(12):
        q = z.T@(z@q)
        top = np.linalg.norm(q)
        q /= top
    step = .97/(10+.25*top)
    for i in range(130):
        p = 1/(1+np.exp(-np.clip(z@v, -30, 30)))
        r = v-step*(z.T@(p-y)+10*v)
        v = r+i/(i+3.)*(r-w)
        w = r
    w[0] = 5*w[0]-mean@w[1:]
    return w


def train(tr, va):
    weights = []
    pred = np.zeros((2, len(LAGS), len(va), len(phases), len(zones)))
    similarity = np.zeros_like(pred[0])
    templates = []
    for lag, x in enumerate(raw):
        profiles = {}
        for i, name in enumerate(zones):
            samples = tr[target[tr, 0, i] > 0][:6]
            if not len(samples):
                continue
            # Exactly one observation per guided strike, at the nominal contact time.
            m = unit(unit(x[samples, 2, i]).mean(axis=0))
            profiles[name] = m.tolist()
            similarity[lag, :, :, i] = unit(x[va, :, i])@m
        templates.append(profiles)
        for part in [slice(0, 2), slice(2, 9)]:
            a = x[:, :, part]
            for logistic in [0, 1]:
                z = a if not logistic else a/(.7+np.sqrt(np.mean(a*a, axis=-1, keepdims=True)))
                w = fit(z[tr], target[tr, :, part], logistic)
                weights.append(w)
                scores = z[va]@w[1:]+w[0]
                pred[logistic, lag, :, :, part] = scores if not logistic else 1/(1+np.exp(-scores))
    return pred, similarity, weights, templates


def route(p, threshold):
    out = np.zeros_like(p, dtype=bool)
    ranks = np.argsort(-p, axis=-1, kind="stable")[..., :3]
    sel = np.take_along_axis(p, ranks, axis=-1) >= threshold
    sel[..., 0] = True
    sel[..., 2] &= (ranks < 2).any(axis=-1)
    np.put_along_axis(out, ranks, sel, axis=-1)
    return out


def score(p):
    support = target.sum(axis=(0, 1))
    correct = (p * target).sum(axis=(0, 1))
    voices = target.sum(axis=-1)
    chord = voices > 1
    complete = ((p * target).sum(axis=-1)[chord] == voices[chord]).mean()
    matched = np.minimum(p.sum(axis=-1), voices).sum()
    recall = correct / np.maximum(1, support)
    return np.r_[correct.sum()/matched, 2*matched/(p.sum()+target.sum()), 2*correct.sum()/(p.sum()+target.sum()),
                 recall[support > 0].mean(), recall[support > 0].min(), complete,
                 np.where(support > 0, recall, np.nan)]


def utility(rows):
    return np.mean(rows[:, :6], axis=0) @ [.05, .30, .35, .13, .05, .12]


pred = np.zeros((2, len(LAGS), *target.shape))
cos = np.zeros_like(pred[0])
for tr, va in folds(times):
    pred[:, :, va], cos[:, va], _, _ = train(tr, va)
ridge, logistic = pred
best = None
for mix in [0, .5, 1]:
    for threshold in np.arange(.22, .521, .02):
        routed = route((1-mix)*ridge+mix*logistic, threshold)
        # Chord recall alone rewards flooding the output. Reject candidates
        # that inflate the dev note count by over 5% at ANY camera delay.
        if any(group.sum() > 1.05*target.sum() for group in routed):
            continue
        rows = np.array([score(r) for r in routed])
        u = utility(rows)
        if best is None or u > best[0]:
            best = (u, mix, round(float(threshold), 2), rows)
u, mix, threshold, rows = best
print("Dev CV utility, logistic share, extra voice threshold", u, mix, threshold)
base = (1-mix)*ridge+mix*logistic
with open("eval/r5/cv.csv", "w") as f:
    writer = csv.writer(f, lineterminator="\n")
    writer.writerow(["detector", "lag", "accuracy", "f1", "zoned_f1", "macro", "min", "chords"]+zones)
    for name, probs in [("ridge", ridge), ("logistic", logistic), ("selected", base),
                        ("templates", cos), ("guided", base + .4*(cos-.5)*(cos > 0))]:
        results = np.array([score(r) for r in route(probs, .6 if name == "templates" else threshold)])
        for lag, row in zip(LAGS, results):
            writer.writerow([name, lag]+["" if np.isnan(x) else "%.5f"%x for x in row])
        print(name, utility(results), np.round(results[:, :6].mean(axis=0), 3))
_, _, weights, templates = train(np.arange(len(times)), [])
(root/"profiles.json").write_text(json.dumps(templates))
encoded = base64.b64encode(np.asarray(weights, dtype="<f4").tobytes()).decode()
Path("Sources/CouchDrumsCore/LimbWeights.swift").write_text(f'''// Generated by eval/limbs.py from blocked dev training. Little endian Float32.
import Foundation

enum LimbWeights {{
    static let mix: Float = {mix}
    static let threshold: Float = {threshold}
    static let coefficients: [Float] = {{
        let data = Data(base64Encoded: """
{textwrap.fill(encoded, 112)}
""", options: .ignoreUnknownCharacters)!
        var result = [Float](repeating: 0, count: 4 * 2 * 2 * (VisualProfile.width + 1))
        precondition(data.count == result.count * 4)
        _ = result.withUnsafeMutableBytes {{ data.copyBytes(to: $0) }}
        return result
    }}()
}}
''')
