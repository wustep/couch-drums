"""Stress two-pad timing with reproducible camera jitter, gaps and latency changes."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from itertools import product
import json
import os
from pathlib import Path
import subprocess

from camera_timing import PAPER, RETURN
from holdout import check_input
from pair_replay import verify_selection, verify_shared_prefix
from round13 import LAGS, binary, read, write
from wood_replay import WOOD

CASES = (PAPER, RETURN, WOOD)
PATTERNS = [("constant", 0), *product(("jitter", "skip", "stall", "step"), (0, 5, 10))]
PREFIX = ("accepted", "used", "eligible", "frame_0", "frame_1", "frame_2", "frame_3", "reversed", "shift")


def audit(rows, q):
    """Check anonymous aggregate counts without opening any private recordings."""
    refs = {(r["scene"], int(r["lag_ms"])): r
            for ledger in ("pair", "wood-pair") for r in read(Path(f"eval/r28/{ledger}{q}.csv"))}
    names = {case.scene: case.contacts for case in CASES}
    index = {}
    for r in rows:
        scene, ms = r["scene"], int(r["lag_ms"])
        key = scene, ms, r["pattern"], int(r["phase"])
        if key in index or int(r["quantum"]) != q or int(r["expected"]) != names[scene]:
            raise ValueError("Duplicate or inconsistent recording")
        index[key] = r
        verify_selection(r, r["accepted"])
        if r["pattern"] == "constant":
            ref = refs[scene, ms]
            if any(str(r[k]) != ref[k] for k in ref.keys() & r.keys()):
                raise ValueError("Steady delivery must reproduce the original paired replay")
            if int(r["changed_offset"]):
                raise ValueError("Frame age changed the shift on a steady camera")
        if (int(r["dropped"]) > 0) != (r["pattern"] == "skip"):
            raise ValueError("Unexpected frame losses")
        matched = int(r["matched"])
        if not (0 <= matched <= min(int(r["emitted"]), int(r["expected"]))
                and all(0 <= int(r[f"always_{k}"]) <= matched for k in (1, 2, 3))):
            raise ValueError("Invalid timing or diagnostic totals")
        for start, prefix, count in (("original", "", "rerouted"), ("corrected", "age_", "age_changed")):
            base = int(r[start])
            after, fixed, spoiled = (int(r[prefix+k]) for k in ("corrected", "fixed", "spoiled"))
            if not (0 <= spoiled <= base <= matched and 0 <= fixed <= matched - base
                    and after == base + fixed - spoiled and 0 <= fixed + spoiled <= int(r[count]) <= int(r["emitted"])
                    and (int(r["shift"]) or not int(r[count]))):
                raise ValueError("Inconsistent corrections or spoiled assignments")
        if not (0 <= int(r["fallback"]) <= int(r["changed_offset"])
                and int(r["age_changed"]) <= int(r["changed_offset"])):
            raise ValueError("Inconsistent offset changes")
    if set(index) != {(name, ms, *schedule) for name, ms, schedule in product(names, LAGS, PATTERNS)}:
        raise ValueError("Missing or unexpected schedule")
    for ms, schedule in product(LAGS, PATTERNS):
        a, b = (index[c.scene, ms, *schedule] for c in (PAPER, RETURN))
        if any(a[k] != b[k] for k in PREFIX):
            raise ValueError("Identical notebook guides must select identical timing")


def run(task):
    case, q, (pattern, phase) = task
    cmd = [binary("default"), "pair-delivery", case.folder, pattern, str(phase), "--quantum", str(q)]
    env = {k:v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    result = subprocess.run(cmd, env=env, capture_output=True)
    if result.returncode:
        raise RuntimeError("Delivery replay failed. Private output withheld.")
    rows = [json.loads(line) for line in result.stdout.splitlines()]
    if [(r["scene"], r["quantum"], r["lag_ms"], r["pattern"], r["phase"]) for r in rows] != [
            (case.scene, q, ms, pattern, phase) for ms in LAGS]:
        raise ValueError("Unexpected replay grid")
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=Path("build/r29"))
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    for case in CASES:
        check_input(case.folder, case.digest)
    verify_shared_prefix()
    with ThreadPoolExecutor(args.jobs) as pool:
        for q in (64, 32):
            tasks = product(CASES, (q,), PATTERNS)
            rows = [row for group in pool.map(run, tasks) for row in group]
            for case in CASES:
                check_input(case.folder, case.digest)
            audit(rows, q)
            write(args.out / f"delivery{q}.csv", rows)
            print(q, len(rows), "paired delivery conditions verified", flush=True)


if __name__ == "__main__":
    main()
