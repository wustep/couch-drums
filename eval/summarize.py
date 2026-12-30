#!/usr/bin/env python3
"""Recompute model selection and paired block sensitivity from sweep.sh CSVs."""
import csv
from pathlib import Path
from statistics import mean
import sys
import numpy as np

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "results"
lags = (30, 50, 80)
models = ("regional", "flow", "temporal")


def read(name):
    with (root / (name + ".csv")).open(newline="") as f:
        return list(csv.DictReader(f))


test = [r for r in read("fixture") if r["split"] == "heldout"]
synthetic = read("synthetic") + read("irregular")


def average(rows, model, prediction, lag, field):
    return mean(float(r[field]) for r in rows if r["model"] == model
                and int(r["lag_ms"]) == lag and int(r["predict"]) == prediction)


def performance(rows, model):
    return mean(average(rows, model, 1, lag, "zoned_f1") for lag in lags)


for name, rows in [("heldout", test), ("synthetic", synthetic)]:
    assert len(rows) == (24 if name == "heldout" else 144)
    print(name, "prediction off/on, zone accuracy and zoned F1")
    for model in models:
        for lag in (0,) + lags:
            print(model, lag, *[" / ".join(f"{average(rows, model, p, lag, metric):.4f}"
                                            for p in (0, 1)) for metric in ("zone", "zoned_f1")])
        print("Mean delayed zoned F1", model, f"{performance(rows, model):.6f}")

gain = [performance(r, "temporal") - performance(r, "flow") for r in (test, synthetic)]
print("Temporal minus flow", *[f"{v:+.6f}" for v in gain])
print("Selected", "temporal" if gain[0] >= 0.02 and gain[1] >= -0.01 else "flow")

# Descriptive sensitivity, post hoc. Resample the SAME contiguous time
# blocks for both methods and all delays. No threshold fitting here.
blocks = read("blocks")
n = max(int(b["block"]) for b in blocks) + 1
draws = np.random.default_rng(3).integers(0, n, (10000, n))


def bootstrap(model):
    trials = []
    for lag in lags:
        rows = [b for b in blocks if b["model"] == model and int(b["lag_ms"]) == lag]
        assert [int(b["block"]) for b in rows] == list(range(n))
        counts = np.array([[2 * int(b["correct"]), int(b["expected"]) + int(b["detected"])] for b in rows])
        total = counts.sum(axis=0)
        assert abs(total[0] / total[1] - average(test, model, 1, lag, "zoned_f1")) < 1e-6
        sample = counts[draws].sum(axis=1)
        trials.append(sample[:, 0] / np.maximum(1, sample[:, 1]))
    return np.mean(trials, axis=0)


delta = bootstrap("temporal") - bootstrap("flow")
print(n, "paired blocks, 95% percentile interval", np.quantile(delta, [0.025, 0.975]))
