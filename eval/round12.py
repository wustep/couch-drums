"""Replay the continuous indoor sets and dense fixture against the R11 squash."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import shutil
import subprocess

from round9_summary import write
from round11 import replay, verify_sources

BASE = "8b5d78b5c7271b2e5e754ea76daf6441a8de9a79"
BUILD = Path("build/r12")
PARTS = ("all", "confirm", "couch", "varying")
VERSIONS = ("r11", "r12")


def run(version, parts, skip_build):
    control = version == "r11"
    root = BUILD/version if control else Path(".")
    out = BUILD/"results"
    out.mkdir(parents=True, exist_ok=True)
    if not skip_build:
        if control:
            root.mkdir(exist_ok=True)
            files = ["Package.swift", "Sources", "Tests", "eval/Info.plist"]
            archive = subprocess.check_output(["git", "archive", BASE, *files])
            subprocess.run(["tar", "-xf", "-"], input=archive, cwd=root, check=True)
            # Share only the diagnostic output and variable arrival schedule.
            sweep = Path("Sources/DrumsEval/Sweep.swift")
            shutil.copyfile(sweep, root/sweep)
        subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"], cwd=root, check=True)
    for part in parts:
        if part in ("all", "confirm"):
            verify_sources(part == "confirm")
        replay(root/".build/release/couch-drums-eval", version, part, out, BUILD/"trace")


def pair():
    """Compare the native ±35 ms assignments, without rematching any voice."""
    trace = BUILD/"trace"
    ledger = {}
    changes = []
    for lag in (0, 30, 50, 80, 55):
        groups = defaultdict(list)
        for version in VERSIONS:
            pairs = json.loads((trace/version/f"validation-{lag}.json").read_text())
            if len(pairs) != 210 or len({(r["time"], r["zone"]) for r, _ in pairs}) != 210:
                raise ValueError("Missing or duplicate dense reference")
            if version == "r11":
                before = [r for r, _ in pairs]
                hits = [bool(p and p["zone"] == r["zone"]) for r, p in pairs]
                for i, (r, _) in enumerate(pairs):
                    groups[r["time"]].append(i)
            elif before != [r for r, _ in pairs]:
                raise ValueError("Unpaired dense references")
            else:
                after = [bool(p and p["zone"] == r["zone"]) for r, p in pairs]
                changes.append(dict(lag_ms=lag, both=sum(a and b for a, b in zip(hits, after)),
                                    gained=sum(b and not a for a, b in zip(hits, after)),
                                    lost=sum(a and not b for a, b in zip(hits, after))))
            for t, indices in groups.items():
                if len(indices) == 1:
                    continue
                required = "|".join(before[i]["zone"] for i in indices)
                row = ledger.setdefault(t, dict(time=t, required=required))
                if row["required"] != required:
                    raise ValueError("Different chord across delays")
                row[f"{version}_{lag}"] = "|".join(pairs[i][1]["zone"] if pairs[i][1] else "-" for i in indices)
    write(BUILD/"results"/"chords.csv", list(ledger.values()))
    write(BUILD/"results"/"changes.csv", changes)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--versions", nargs="+", choices=VERSIONS, default=VERSIONS)
    parser.add_argument("--parts", nargs="+", choices=PARTS, default=PARTS)
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--pair-only", action="store_true", help="Summarize both existing dense trace directories")
    args = parser.parse_args()
    if not args.pair_only:
        for version in args.versions:
            run(version, args.parts, args.skip_build)
    if args.pair_only or (set(args.versions) == set(VERSIONS) and {"couch", "varying"} <= set(args.parts)):
        pair()
