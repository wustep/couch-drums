"""Attribute already-scored continuous indoor emissions to the R11 review ledger."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

from greatest_hits import ROOT
from round11 import ROSTER, HOME, verify_sources
from round13 import read, write


def take_nearest(remaining, time):
    best = min(((abs(t - time), t, kind) for t, kind in remaining if abs(t - time) <= .035), default=None)
    if best is None:
        return None
    _, t, kind = best
    remaining.remove((t, kind))
    return kind


def classify(notes, targets, kinds):
    remaining = list(targets)
    extras = list(kinds)
    counts = Counter()
    for note in notes:
        t = note["time"]
        target = take_nearest(remaining, t)
        if target is not None:
            counts["hit"] += 1
            counts["correct"] += int(target == note["zone"])
        else:
            category = take_nearest(extras, t)
            counts["unknown" if category in (None, "noise") else category] += 1
    return counts


def events(record, part):
    name, stem = record["name"], record["stem"]
    marks = [line.split() for line in (ROOT/(stem+"_times.txt")).read_text().splitlines()]
    review = "review" if part == "all" else "confirmation"
    ledger = [r for r in read(Path(f"eval/r11/{review}.csv")) if r["scene"] == name]
    targets = [(float(marks[i-1][0]), z["id"]) for z in record["zones"]
               for start, end in z["play"] for i in range(start, end+1)]
    targets.extend((float(r["time"]), r["target"]) for r in ledger if r["kind"] == "hit")
    kinds = [(float(r["time"]), r["kind"]) for r in ledger if r["kind"] != "hit"]
    # Reviewed events supersede the old sparse scratch marks.
    kinds.extend((float(m[0]), "scrape") for m in marks if m[2] == "scratch"
                 and not any(abs(float(m[0])-float(r["time"])) <= .035 for r in ledger))
    return targets, kinds


def attribute(trace, scores, version="default"):
    selected = {(r["dataset"], r["scene"]): r for r in scores if r["mode"] == "vision" and r["version"] == version}
    for part, records in (("all", ROSTER), ("confirm", HOME)):
        verify_sources(part == "confirm")
        for record in records:
            name = record["name"]
            ref = selected[part, name]
            notes = json.loads((trace/f"{name}-vision.json").read_bytes())
            fingerprint = hashlib.sha256(json.dumps(notes, sort_keys=True).encode()).hexdigest()
            if fingerprint != ref["trace_sha256"]:
                raise ValueError("Unexpected vision trace")
            targets, kinds = events(record, part)
            counts = classify(notes, targets, kinds)
            if (len(targets), len(notes), counts["hit"], counts["correct"]) != tuple(
                    int(ref[k]) for k in ("expected", "detected", "matched", "correct")):
                raise ValueError("Assignment differs from Swift scoring")
            yield dict(dataset=part, scene=name, expected=len(targets), emitted=len(notes),
                       **{k: counts[k] for k in ("hit", "correct", "other", "scrape", "bounce", "unknown")})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path)
    parser.add_argument("scores", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    write(args.out, list(attribute(args.trace, read(args.scores))))
