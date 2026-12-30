#!/usr/bin/env python3
"""Blocked CV of camera-only pad scorers. Only the Swift dev export is accepted."""
import argparse
import json
from pathlib import Path
import numpy as np

LAGS = [0, 30, 50, 80]
OFFSETS = [0, 1, 2, 4, 7, 10]
REGULARIZERS = [3, 30, 300]
THRESHOLDS = [0.4, 0.55, 0.7, 0.85]


def folds(times):
    # Consecutive groups stay together, including all trial lags and phases.
    # Purge a full second on both sides (longer than the feature window).
    for valid in np.array_split(np.arange(len(times)), 5):
        train = np.where((times < times[valid[0]] - 60) | (times > times[valid[-1]] + 60))[0]
        yield train, valid


def transform(frame, spatial):
    foot, energy, strength, flow, lift, approach, recent, floor = np.moveaxis(frame[..., :8], -1, 0)
    base = [energy, strength, flow, lift, approach, recent, floor, strength * flow,
            np.abs(flow), strength - strength.max(axis=-1, keepdims=True)]
    cells = np.moveaxis(frame[..., 8:], -1, 0)
    extra = list(cells) if spatial else []
    return np.stack(base + [foot * v for v in base[:6]] + extra, axis=-1)


def design(frames, index, offsets, spatial):
    # The input has no pad identifiers, absolute position, time or audio.
    transformed = transform(frames, spatial)
    return np.concatenate([frames[index, :, :1]] +
                          [transformed[np.clip(index - o, 0, len(frames)-1)] for o in offsets], axis=-1)


def fit(x, y, penalty):
    """L2 logistic regression by damped Newton updates, bias unregularized."""
    x = x.reshape(-1, x.shape[-1])
    y = y.ravel()
    mean = x.mean(axis=0)
    scale = 1 / np.maximum(0.25, x.std(axis=0))
    a = np.column_stack([np.ones(len(x)), (x - mean) * scale])
    reg = np.eye(a.shape[1]) * penalty
    reg[0, 0] = 0
    w = np.zeros(a.shape[1])
    for _ in range(12):
        prob = 1 / (1 + np.exp(-np.clip(a @ w, -30, 30)))
        grad = a.T @ (prob - y) + reg @ w
        hess = (a.T * (prob * (1 - prob))) @ a + reg
        step = np.linalg.solve(hess, grad)
        w -= step
        if np.linalg.norm(step) < 1e-6:
            break
    slopes = w[1:] * scale
    return np.r_[w[0] - slopes @ mean, slopes]


def predict(x, w):
    return 1 / (1 + np.exp(-np.clip(x @ w[1:] + w[0], -30, 30)))


def choose(prob, threshold):
    ranked = np.argsort(-prob, axis=-1, kind="stable")
    sel = np.take_along_axis(prob, ranked[..., :3], axis=-1) >= threshold
    sel[..., 0] = True
    hits = np.zeros_like(prob, dtype=bool)
    np.put_along_axis(hits, ranked[..., :3], sel, axis=-1)
    return hits


def score(p, y):
    matched = np.minimum(p.sum(axis=-1), y.sum(axis=-1)).sum()
    correct = (p * y).sum()
    return np.array([correct / matched, 2 * matched / (p.sum()+y.sum()), 2 * correct / (p.sum()+y.sum())])


def load_dev(path):
    raw = json.loads(path.read_text())
    x, y = np.asarray(raw["frames"]), np.asarray(raw["targets"])
    if not (raw["strikes"] == y.sum() == 314 and 38.76 < raw["boundary"] < 38.77
            and x.shape == (2325, 9, 16) and y.shape == x.shape[:2]):
        raise ValueError("Use couch-drums-eval training with the fixed dev boundary")
    return x, y


def validate(path):
    x, y = load_dev(path)
    times = np.flatnonzero(y.any(axis=1))
    # Uniform ±1/2 video frame timing jitter, paired across all methods.
    index = np.stack([times[:, None] + np.floor(np.array([-.45, .05, .45]) - lag * .06).astype(int)
                      for lag in LAGS], axis=1)
    truth = np.broadcast_to(y[times, None, None, :], index.shape + (y.shape[1],))
    candidates = []
    for spatial in [False, True]:
        features = design(x, index, OFFSETS, spatial)
        for reg in REGULARIZERS:
            prob = np.zeros_like(truth, dtype=float)
            for train, valid in folds(times):
                for j in range(len(LAGS)):
                    w = fit(features[train, j], truth[train, j], reg)
                    prob[valid, j] = predict(features[valid, j], w)
            for threshold in THRESHOLDS:
                hits = choose(prob, threshold)
                values = np.array([[score(hits[valid, j], truth[valid, j]) for j in range(len(LAGS))]
                                   for _, valid in folds(times)])
                # Equal weight to each fold and latency. Reward correct notes,
                # timing completeness and conditional precision. Penalize instability.
                utility = values @ np.array([.3, .2, .5])
                objective = utility.mean() - .25 * utility.mean(axis=1).std()
                candidates.append((objective, spatial, reg, threshold, values))
                print(f"{spatial!s:5} L2 {reg:3d} chord {threshold:.2f} utility {objective:.5f}",
                      np.round(values.mean(axis=(0, 1)), 4))
    obj, spatial, reg, threshold, scores = max(candidates, key=lambda t: t[0])
    print("Selected", spatial, reg, threshold, "folds", np.round(scores.mean(axis=1), 4))
    print("Lags", np.round(scores.mean(axis=0), 4))
    return candidates, times, truth, x, index


def train(x, y, count, depth, penalty):
    """Newton boosting with quantile-binned splits and L2-shrunk leaves."""
    x = x.reshape(-1, x.shape[-1])
    y = y.ravel()
    borders = np.quantile(x, np.linspace(0, 1, 18)[1:-1], axis=0).T.copy()
    bins = np.empty(x.shape, np.int32)
    for i, row in enumerate(borders):
        bins[:, i] = np.searchsorted(row, x[:, i], side="left") + i * 17
    ensemble = []
    logits = np.full(len(y), -1.6)
    for _ in range(count):
        prob = 1 / (1 + np.exp(-logits))
        grad, curvature = y - prob, prob * (1 - prob)

        def node(indices, level):
            if level >= depth or len(indices) < 40:
                step = .18 * grad[indices].sum() / (curvature[indices].sum() + penalty)
                logits[indices] += step
                return float(step)
            bucket = bins[indices].ravel()
            n = bins.shape[1]

            def cumulative(weights):
                hist = np.bincount(bucket, weights=weights[indices].repeat(n), minlength=n*17)
                return hist.reshape(-1, 17).cumsum(axis=1)

            g, w = cumulative(grad), cumulative(curvature)
            gain = g*g/(w+penalty) + (g[:, -1:]-g)**2/(w[:, -1:]-w+penalty)
            i, j = np.unravel_index(np.argmax(gain[:, :-1]), (n, 16))
            left = x[indices, i] <= borders[i, j]
            if left.all() or not left.any():
                return node(indices, depth)
            return [int(i), float(borders[i, j]), node(indices[left], level + 1),
                    node(indices[~left], level + 1)]

        ensemble.append(node(np.arange(len(y)), 0))
    return ensemble


def tree_predictions(x, trees):
    def run(tree):
        if isinstance(tree, float):
            return tree
        return np.where(x[..., tree[0]] <= tree[1], run(tree[2]), run(tree[3]))

    return 1 / (1 + np.exp(1.6 - sum(run(t) for t in trees)))


def heap(tree):
    # Complete binary trees, seven feature/threshold tests then eight leaves.
    # Duplicate a pruned terminal into every descendant for constant-time inference.
    q, fields = [tree], []
    for _ in range(7):
        node = q.pop(0)
        if isinstance(node, float):
            fields.extend([0, 0])
            q.extend([node, node])
        else:
            fields.extend(node[:2])
            q.extend(node[2:])
    return fields + q


def forest(dev, output):
    prior, times, truth, x, index = validate(dev)
    X = design(x, index, OFFSETS, True)
    sizes = (32, 64, 96)
    oof = np.zeros((len(sizes), *truth.shape))
    for j in range(len(LAGS)):
        for trainix, valid in folds(times):
            trees = train(X[trainix, j], truth[trainix, j], max(sizes), 3, 3)
            for i, count in enumerate(sizes):
                oof[i, valid, j] = tree_predictions(X[valid, j], trees[:count])
    candidates = []
    for count, probs in zip(sizes, oof):
        for threshold in THRESHOLDS:
            hits = choose(probs, threshold)
            scores = np.array([[score(hits[q, j], truth[q, j]) for j in range(4)] for _, q in folds(times)])
            util = scores @ np.array([.3, .2, .5])
            obj = util.mean() - .25 * util.mean(axis=1).std()
            print(f"Trees {count} chord {threshold:.2f} utility {obj:.5f}", np.round(scores.mean(axis=(0,1)),4))
            candidates.append((obj, count, threshold, scores))
    quality, count, threshold, scores = max(candidates, key=lambda t: t[0])
    if quality <= max(t[0] for t in prior):
        raise ValueError("Re-evaluate the challenger. Logistic model wins.")
    print("Selected trees",count,threshold,"folds",scores.mean(axis=1).round(4),"lags",scores.mean(axis=0).round(4))
    with output.open("w") as out:
        print("// Generated by eval/validate.py. Each line contains seven feature/split pairs and eight leaf scores.", file=out)
        print("enum MotionWeights {", file=out)
        print(f"    static let offsets = {OFFSETS}", file=out)
        print(f"    static let horizons: [Double] = {LAGS}", file=out)
        print(f"    static let threshold = {threshold}", file=out)
        print(f"    static let count = {count}", file=out)
        print('    static let raw = """', file=out)
        for j in range(len(LAGS)):
            trees = train(X[:,j], truth[:,j], count, 3, 3)
            for tree in trees:
                print("    "+" ".join(f"{v:.15g}" for v in heap(tree)), file=out)
        print('    """', file=out)
        print("}", file=out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dev", type=Path)
    parser.add_argument("--output", type=Path, default=Path("Sources/CouchDrumsCore/MotionWeights.swift"))
    args = parser.parse_args()
    forest(args.dev, args.output)
