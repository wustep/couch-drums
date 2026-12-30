"""Reproduce the optional 5 ms acoustic ranker from the 112 training WAVs.

Make two six-shot guides per eligible recording and rank later crossings
by material. No visual estimates, playback samples, or benchmark labels.
"""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from diagnose_impacts import DRIVER
from r9_data import ROOT, membership


def terms(x, ref):
    variance = np.var(x[ref], axis=0, ddof=1)
    residual = (x-x[ref].mean(axis=0))**2
    total = np.maximum(1e-6, variance.sum())
    scale = .5*variance.mean() + .5*variance + 1e-5
    return np.log1p(np.column_stack((residual.sum(1)/total, residual.sum(1), (residual/scale).mean(1),
                                    np.full(len(x), total))))


def example(stem, detector):
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", ROOT/(stem+"_mic.wav"),
                                   "-af", "pan=mono|c0=c0", "-f", "f32le", "-"])
    samples = np.frombuffer(raw, "<f4")
    t = np.fromstring(subprocess.check_output([detector], input=raw).decode(), sep=" ")
    idx = np.rint(t*96000).astype(int)
    segments = [samples[i:i+480] for i in idx if i+480 <= len(samples)]
    if len(segments) < 14:
        return None
    t = t[:len(segments)]
    x = np.array(segments, dtype=float)
    power = (x*x).sum(1)
    lags = [2, 4, 6, 10, 16, 24, 36, 48, 64, 96, 128, 160]
    values = np.stack([np.sum(x[:, j:]*x[:, :-j], 1)/power for j in lags]
                      + [(x[:, 240:]**2).sum(1)/power], axis=1)
    spectrum = np.abs(np.fft.rfft(x))**2
    edges = [0, 1, 2, 3, 4, 6, 8, 11, 15, 20, 26, 34, 46, 64, 84]
    bands = np.stack([.5*np.log(np.maximum(spectrum[:, lo:hi].sum(1), power*1e-8))
                      for lo, hi in zip(edges, edges[1:])], axis=1)
    bands -= bands.mean(axis=1, keepdims=True)
    rows = [r.split() for r in (ROOT/(stem+"_times.txt")).read_text().splitlines()]
    distance = abs(t[:, None]-np.array([float(r[0]) for r in rows]))
    tags = np.array([r[1] if r[2] == "hit" else "None" for r in rows])[distance.argmin(1)]
    pair = [k for k, n in Counter(tags).most_common() if k != "None" and n >= 7][:2]
    if len(pair) < 2:
        return None
    scores, queries = [], []
    for key in pair:
        opportunities = np.flatnonzero(tags == key)
        guide = opportunities[:6]
        if min(np.diff(t[guide])) <= .2:
            return None
        scores.append(np.column_stack([terms(field, guide) for field in (values, bands)]))
        queries.append(opportunities[6:])
    # Each query comes after its own six examples. Balance class order.
    valid = distance.min(1) < .035
    diff = scores[0]-scores[1]
    return np.vstack([diff[q[valid[q]]]*sign for q, sign in zip(queries, (1, -1))])


def train(stems=None):
    if stems is None:
        stems, _ = membership()
    with TemporaryDirectory() as temp:
        path = Path(temp)/"detect"
        subprocess.run(["clang", "-O3", "-ISources/DrumDSP/include", "-x", "c", "-",
                        "Sources/DrumDSP/Detector.c", "-o", path], input=DRIVER.encode(), check=True)
        with ThreadPoolExecutor(5) as pool:
            pairs = list(pool.map(lambda s: example(s, path), stems))
    usable = [x for x in pairs if x is not None and len(x)]
    data = np.vstack(usable)
    x = np.vstack([data, -data])
    y = np.repeat([1., 0.], len(data))
    w = np.zeros(x.shape[1])
    for _ in range(20):
        p = 1 / (1 + np.exp(-x @ w))
        h = x.T @ ((p*(1-p))[:, None]*x) + 4*np.eye(len(w))
        w -= np.linalg.solve(h, x.T @ (p-y) + 4*w)
    if not np.isfinite(w).all():
        raise ValueError("Nonfinite fit")
    print(len(stems), "takes screened,", len(usable), "with usable pairs,", len(data), "queries")
    print(", ".join(f"{v:.8f}" for v in w))


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["--r10"]:
        from r10_data import training
        train(training())
    else:
        train()
