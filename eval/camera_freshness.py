"""Relate frozen R31 camera scores to the R29 delivery schedules. No app or playback."""
import argparse
from bisect import bisect_right
from collections import defaultdict
from itertools import product
import json
from math import sqrt
from pathlib import Path
from statistics import fmean

from holdout import check_input
from pair_delivery import PATTERNS
from round13 import LAGS, PRIVATE, read, write
from stroke_replay import FOLDERS, STRESS, controls
from surface_rebound import audit


def schedule(frames, fps, guide_end, lag, pattern, phase):
    """Keep exactly the DeliveryStudy.swift clock, including its post-guide latency change."""
    jitter = (1, -3, 5, 8, -7, 6, -1, 0, 4, -8, -2, 7, -6, 2, -4, 3, -5)
    captures, deliveries = [], []
    for i in range(frames):
        n, t = i + phase, i / fps
        if pattern == "skip" and n % 15 == 7:
            continue
        delay = lag
        if pattern != "constant":
            delay += jitter[n % len(jitter)]
        if pattern == "stall" and n % 40 == 13:
            delay += 55
        if pattern == "step" and t > guide_end + 0.05:
            delay += 40
        captures.append(t)
        deliveries.append(max(t + max(0, delay)/1000, (deliveries[-1] if deliveries else -1) + 0.001))
    return captures, deliveries


def measure(captures, deliveries, start, end):
    """One average per frame and one per elapsed second. Include partial gaps at both ends."""
    first = bisect_right(deliveries, start) - 1
    seen = [i for i, t in enumerate(deliveries) if start < t <= end]
    if first < 0 or len(seen) < 2 or len(deliveries) != len(captures):
        raise ValueError("Incomplete camera interval")
    integral, gap = 0, 0
    for i in range(first, seen[-1] + 1):
        left = max(start, deliveries[i])
        right = min(end, deliveries[i + 1]) if i + 1 < len(deliveries) else end
        width = right - left
        gap = max(gap, width)
        integral += width * ((right + left) / 2 - captures[i])
    return dict(
        receipt_ms=1000*fmean(deliveries[i] - captures[i] for i in seen),
        available_ms=1000*integral/(end - start),
        longest_gap_ms=1000*gap,
        fps=len(seen)/(end - start))


def conditions():
    ledger = read(Path("eval/r31/surface.csv"))
    audit(ledger)
    data = {(r["scene"], int(r["quantum"]), int(r["lag_ms"]), r["pattern"], int(r["phase"])): r
            for r in ledger if r["mode"] == "vision" and r["scene"] in STRESS}
    inputs = controls(64)[1]
    if inputs != controls(32)[1]:
        raise ValueError("The two quanta use different inputs")
    for name in STRESS:
        folder = FOLDERS.get(name, PRIVATE/name)
        check_input(folder, inputs[name])
        scene = json.loads((folder/"scene.json").read_bytes())
        frames = (folder/"frames.gray").stat().st_size // (scene["width"] * scene["height"])
        end = (folder/"mic.f32").stat().st_size / (4 * scene["rate"])
        guide_end = max(x["time"] for x in scene["guide"])
        for lag, (kind, phase) in product(LAGS, PATTERNS):
            times = schedule(frames, scene["fps"], guide_end, lag, kind, phase)
            measures = measure(*times, scene["cut"], end)
            for q in (64, 32):
                saved = data.pop((name, q, lag, kind, phase))
                yield dict(scene=name, quantum=q, pattern=kind, lag_ms=lag,
                           expected=int(saved["expected"]), correct=int(saved["after"]), **measures)
    if data:
        raise ValueError("Unexpected camera conditions")


def association(rows, metric, same_lag=False):
    """Equal weight per condition. Remove each exercise mean, optionally within each base delay."""
    groups = defaultdict(list)
    for row in rows:
        key = (row["scene"], row["lag_ms"] if same_lag else None)
        groups[key].append((row[metric], row["correct"]/row["expected"]))
    xx = yy = xy = 0
    for pairs in groups.values():
        mx, my = map(fmean, zip(*pairs))
        for x, y in pairs:
            xx += (x-mx)**2
            yy += (y-my)**2
            xy += (x-mx)*(y-my)
    return round(xy/sqrt(xx*yy), 4) if xx and yy else ""


def describe(rows):
    for q in (64, 32):
        cases = [r for r in rows if r["quantum"] == q]
        for name in ("all", *STRESS):
            selected = [r for r in cases if name == "all" or r["scene"] == name]
            for scope in ("all", "same-lag", "same-lag-no-step"):
                subset = [r for r in selected if scope != "same-lag-no-step" or r["pattern"] != "step"]
                yield dict(quantum=q, scene=name, comparison=scope, conditions=len(subset),
                           **{metric:association(subset, metric, scope != "all")
                              for metric in ("lag_ms", "receipt_ms", "available_ms", "longest_gap_ms", "fps")})


def summary(rows):
    groups = defaultdict(list)
    for row in rows:
        groups[row["quantum"], row["pattern"], row["lag_ms"]].append(row)
    for (q, pattern, lag), group in sorted(groups.items()):
        yield dict(quantum=q, pattern=pattern, lag_ms=lag, conditions=len(group),
                   expected=sum(r["expected"] for r in group), correct=sum(r["correct"] for r in group),
                   **{k:round(fmean(r[k] for r in group), 3)
                      for k in ("receipt_ms", "available_ms", "longest_gap_ms", "fps")})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=Path("build/r38"))
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    rows = list(conditions())
    write(args.out/"freshness.csv", list(summary(rows)))
    write(args.out/"associations.csv", list(describe(rows)))
    print(len(rows), "R31 camera conditions verified against the frozen inputs")
