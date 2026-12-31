"""Replay two temporary mic settings after identical guides. No automatic selection."""
import argparse
from pathlib import Path

import holdout
from indoor_errors import attribute
from r13_summary import tables
from round11 import replay
from round13 import BUILD, PARTS, binary, new_replay, read, validate_inputs, write

DIRECTIONS = ("higher", "lower")
OUT = Path("build/r25")
FIELDS = ("dataset", "scene", "mode", "lag_ms")
COUNTS = ("expected", "detected", "matched", "correct", "triggers", "onsets_matched", "chords", "complete")


def baseline(q):
    if q == 32:
        paths = [Path("eval/r24")/(part+"32.csv") for part in ("scores", "holdout", "tile")]
    else:
        paths = [Path("eval/r22/scores.csv"), holdout.PEN.ledger, holdout.TILE.ledger]
    return [r for path in paths for r in read(path) if r["version"] == "default"]


def key(row):
    return tuple(str(row[k]) for k in FIELDS)


def paired(before, after, q, direction):
    left = {key(r): r for r in before}
    right = {key(r): r for r in after}
    if len(left) != len(before) or len(right) != len(after) or not left or left.keys() != right.keys():
        raise ValueError("Missing or duplicate conditions")
    for condition, a in sorted(left.items()):
        b = right[condition]
        if any(str(a[k]) != str(b[k]) for k in
               ("accepted", "profiles", "input_sha256", "fps", "expected", "groups", "chords", "singles")):
            raise ValueError("Changed input or guide")
        row = {k: a[k] for k in FIELDS}
        row.update(quantum=q, sensitivity=direction)
        for name, result in (("saved", a), ("trial", b)):
            for k in COUNTS:
                row[f"{name}_{k}"] = int(result[k])
            row[name+"_trace"] = result["trace_sha256"]
        yield row


def experiment(exe, q, direction):
    flag = ("--"+direction+"-sensitivity",)
    tag = f"level-{q}-{direction}"
    out = OUT/tag
    out.mkdir(parents=True, exist_ok=True)
    for part in ("private", "synthetic", "all", "confirm", "couch"):
        print(tag, part, flush=True)
        if part in ("private", "synthetic"):
            new_replay(tag, part, (*flag, "--quantum", str(q)), out, executable=exe)
        else:
            replay(exe, tag, part, out, BUILD/"trace", flags=flag, quantum=q)
    after = tables([tag], PARTS, out)
    for case in holdout.EXERCISES.values():
        holdout.check_input(case.folder, case.digest)
        rows = list(holdout.replay(case, tag, exe, quantum=q, flags=flag))
        holdout.check_input(case.folder, case.digest)
        holdout.audit(rows, case, [tag])
        after.extend(rows)
    scores = list(paired(baseline(q), after, q, direction))
    rooms = [dict(row, quantum=q, sensitivity=direction) for row in
             attribute(BUILD/"trace"/tag, after, version=tag)]
    write(out/"pairs.csv", scores)
    write(out/"rooms.csv", rooms)
    return scores, rooms


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--executable", type=Path, default=binary("default"))
    parser.add_argument("--quantum", type=int, choices=(32, 64), required=True)
    args = parser.parse_args()
    validate_inputs(PARTS)
    scores, rooms = [], []
    for direction in DIRECTIONS:
        pairs, indoor = experiment(args.executable, args.quantum, direction)
        scores.extend(pairs)
        rooms.extend(indoor)
    write(OUT/f"paired{args.quantum}.csv", scores)
    write(OUT/f"rooms{args.quantum}.csv", rooms)
