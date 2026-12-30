#!/usr/bin/env python3
"""Full-sequence camera experiment. The test clip provides no contact labels."""
import argparse
import json
from pathlib import Path
import numpy as np
from validate import OFFSETS, choose, design, load_dev, train, tree_predictions


def features(x, idx):
    # Empirical ranks use every frame of this recording, including the future.
    # This is deliberately impossible to use in the live path.
    energy = x[..., 1]
    rank = np.empty_like(energy)
    for i in range(energy.shape[1]):
        rank[:, i] = np.searchsorted(np.sort(energy[:, i]), energy[:, i]) / len(energy)
    offsets = OFFSETS + [-o for o in OFFSETS[1:]]
    return np.concatenate([design(x, idx, offsets, True)] +
                          [rank[np.clip(idx - o, 0, len(x)-1), :, None] for o in offsets], axis=-1)


def run(dev, trace, out):
    x, labels = load_dev(dev)
    centers = np.flatnonzero(labels.any(axis=1))
    idx = centers[:, None] + np.array([-1, 0, 1])
    fit_x = features(x, idx)
    targets = np.repeat(labels[centers, None, :], 3, axis=1)
    trees = train(fit_x, targets, 96, 3, 3)
    # No soundtrack, annotated timestamps or held-out zone labels in this file.
    test = np.array(json.loads(trace.read_text()))
    prob = tree_predictions(features(test, np.arange(len(test))), trees)
    hits = choose(prob, .4)
    rows = [np.flatnonzero(row).tolist() for row in hits]
    out.write_text(json.dumps([rows[0]] + rows) + "\n")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("dev", type=Path)
    p.add_argument("trace", type=Path)
    p.add_argument("out", type=Path)
    run(**vars(p.parse_args()))
