"""Compare a new Release evaluator to saved per-take R13 scores without overwriting them."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from r13_summary import DATA, tables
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
    parser.add_argument("--parts", nargs="+", choices=PARTS, default=PARTS)
    parser.add_argument("--modes", nargs="+", choices=("default", "ensemble"), default=("default", "ensemble"))
    parser.add_argument("--baseline", type=Path, default=DATA/"scores.csv")
    parser.add_argument("--skip-build", action="store_true")
    args = parser.parse_args()
    if not args.tag.isalnum() or len(set(args.modes)) != len(args.modes):
        parser.error("Use one alphanumeric run tag and distinct modes")
    validate_inputs(args.parts)
    if not args.skip_build:
        build("default")
    out = Path("build")/args.tag/"replay"
    out.mkdir(parents=True, exist_ok=True)
    modes = {args.tag+"-"+mode: mode for mode in args.modes}
    with ThreadPoolExecutor(len(modes)) as pool:
        jobs = [pool.submit(run, name, args.parts, out=out, mode=mode) for name, mode in modes.items()]
        for job in jobs:
            job.result()
    rows = tables(modes, args.parts, out)
    for row in rows:
        row["version"] = modes[row["version"]]
    write(out/"scores.csv", rows)
    baseline = [r for r in read(args.baseline) if r["version"] in args.modes and r["dataset"] in args.parts]
    changed = compare(baseline, rows)
    for condition, fields in changed.items():
        print(condition, ", ".join(fields))
    print(f"{len(rows)-len(changed)}/{len(rows)} conditions identical to {args.baseline}")
    if changed:
        raise SystemExit(1)
