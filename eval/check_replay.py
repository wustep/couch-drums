"""Compare Release replays to frozen per-take scores without overwriting the baselines."""
import argparse
from pathlib import Path

import holdout
from r13_summary import tables
from round13 import PARTS, build, read, run, validate_inputs, write


def compare(reference, current):
    """Compare every field, including guide counts, input hashes and trace digests."""
    def index(rows):
        keyed = {(r["dataset"], r["scene"], r["mode"], str(r["lag_ms"]), r["version"]): r for r in rows}
        if len(keyed) != len(rows):
            raise ValueError("Duplicate condition")
        return keyed
    before, after = index(reference), index(current)
    if not before or before.keys() != after.keys():
        raise ValueError(f"Different conditions {before.keys() ^ after.keys()}")
    differences = {}
    for key, row in before.items():
        candidate = after[key]
        if row.keys() != candidate.keys():
            raise ValueError("Different score columns")
        changed = [column for column in row if str(row[column]) != str(candidate[column])]
        if changed:
            differences[key] = changed
    return differences


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True, help="Local run name, e.g. r14")
    parser.add_argument("--parts", nargs="+", choices=(*PARTS, *holdout.EXERCISES), default=PARTS)
    parser.add_argument("--modes", nargs="+", choices=("default", "ensemble"), default=("default", "ensemble"))
    parser.add_argument("--baseline", type=Path, default=Path("eval/r22/scores.csv"))
    parser.add_argument("--holdout-baseline", type=Path, default=holdout.PEN.ledger)
    parser.add_argument("--tile-baseline", type=Path, default=holdout.TILE.ledger)
    parser.add_argument("--skip-build", action="store_true")
    args = parser.parse_args()
    if not args.tag.isalnum() or len(set(args.modes)) != len(args.modes):
        parser.error("Use one alphanumeric run tag and distinct modes")
    parts = [part for part in args.parts if part in PARTS]
    exercises = [case for name, case in holdout.EXERCISES.items() if name in args.parts]
    if len(args.parts) != len(set(args.parts)):
        parser.error("Use each dataset once")
    for case in exercises:
        holdout.check_input(case.folder, case.digest)
    validate_inputs(parts)
    if not args.skip_build:
        build("default")
    out = Path("build")/args.tag/"replay"
    out.mkdir(parents=True, exist_ok=True)
    modes = {args.tag+"-"+mode: mode for mode in args.modes}
    # Each replay already fans out by recording and each decoder can itself
    # use multiple threads. Do not multiply that concurrency by the mode count.
    for name, mode in modes.items():
        run(name, parts, out=out, mode=mode)
    rows = tables(modes, parts, out)
    for row in rows:
        row["version"] = modes[row["version"]]
    baseline = []
    if parts:
        write(out/"scores.csv", rows)
        baseline.extend(r for r in read(args.baseline) if r["version"] in args.modes and r["dataset"] in parts)
    for case in exercises:
        rapid = holdout.collect(args.modes, case)
        # This dataset has its own schema. Preserve the original fingerprints.
        write(out/(case.dataset+".csv"), rapid)
        rows.extend(rapid)
        ledger = args.tile_baseline if case == holdout.TILE else args.holdout_baseline
        baseline.extend(r for r in read(ledger) if r["version"] in args.modes)
    changed = compare(baseline, rows)
    for condition, fields in changed.items():
        print(condition, ", ".join(fields))
    print(f"{len(rows)-len(changed)}/{len(rows)} conditions identical to the selected baselines")
    if changed:
        raise SystemExit(1)
