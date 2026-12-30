#!/usr/bin/env python3
"""Validate every shipped path, report macro scores and paired uncertainty."""
import csv
from pathlib import Path
import sys
import numpy as np
from gate import decide

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("eval/r4")
lags = (0, 30, 50, 80)


def read(name):
    with (root / (name + ".csv")).open() as f:
        return list(csv.DictReader(f))


def collect(name):
    data = {}
    for row in read(name):
        key = row["scene"], row["split"], int(row["lag_ms"]), int(row["predict"])
        cohort = data.setdefault(key, {})
        assert row["model"] not in cohort
        cohort[row["model"]] = row
    assert len(data) == 24
    return data


data = {name: collect(name) for name in ("fixture", "fixture-32", "synthetic", "irregular", "camera")}
policy = {lag: decide([data[n]["fixture", "heldout", lag, 1] for n in ("fixture", "fixture-32")])
          for lag in lags}
print("Release policy", policy)
for name, groups in data.items():
    for (scene, split, lag, predict), models in groups.items():
        expected = models[policy[lag if predict else 0]]
        selected = models["automatic"]
        assert len(models) == 6
        for field in list(expected)[7:-3]:
            assert expected[field] == selected[field], (name, scene, split, lag, predict, field)
print("Every automatic row matches its intended model on every non-cost metric.")


def summary(groups):
    metrics = ("precision", "recall", "f1", "zone", "zoned_f1", "velocity_mae")
    mean = [np.mean([float(row[k]) for row in groups]) for k in metrics]
    totals = [sum(int(r[k]) for r in groups) for k in ("complete", "chords")]
    return " | ".join([f"{x:.3f}" for x in mean] + [f"{totals[0]}/{totals[1]}"])


for name, groups in data.items():
    for part in ("full", "heldout"):
        for lag in lags:
            selected = [r["automatic"] for (_, split, ms, prediction), r in groups.items()
                        if (split, ms, prediction) == (part, lag, 1)]
            if selected:
                print(f"| {name} {part} | {lag} | {summary(selected)} |")

# Quantify test variation without refitting. Resample the same contiguous
# two-second blocks for both methods and all lags, including the partial tail.
blocks = read("blocks")
count = 1 + max(int(r["block"]) for r in blocks)
sample = np.random.default_rng(4).integers(0, count, size=(10000, count))


def bootstrap(name):
    draws = []
    for lag in lags[1:]:
        group = [r for r in blocks if r["model"] == name and int(r["lag_ms"]) == lag]
        assert [int(r["block"]) for r in group] == list(range(count))
        values = np.array([[int(r[k]) for k in ["correct", "detected", "expected"]] for r in group])
        correct, detected, expected = values[sample].sum(axis=1).T
        draws.append(2 * correct / (detected + expected))
    return np.mean(draws, axis=0)


for baseline in ("temporal", "regional"):
    difference = bootstrap("automatic") - bootstrap(baseline)
    print("Lagged zoned F1 vs", baseline, "paired central 95%", np.quantile(difference, [.025, .975]))
