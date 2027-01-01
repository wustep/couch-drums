"""Check every camera and acoustic trace against the paired Round 31 delivery ledger."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from holdout import check_input
from pair_delivery import PATTERNS
from pair_replay import verify_selection
from round13 import PRIVATE, binary, read
from stroke_replay import FOLDERS, capture
from surface_comparison import digest
from surface_rebound import audit, grid


def check(task, exe, refs):
    q, scene, sha, schedule = task
    folder = FOLDERS.get(scene, PRIVATE/scene)
    check_input(folder, sha)
    trials = capture(exe, folder, q, schedule, surface=True)
    check_input(folder, sha)
    pattern, phase = schedule or PATTERNS[0]
    checked = 0
    for row in trials:
        ms = row["lag_ms"]
        if row["scene"] != scene:
            raise ValueError("Different input")
        if schedule:
            if (row["pattern"], row["phase"], row["quantum"]) != (pattern, phase, q):
                raise ValueError("Unpaired delivery schedule")
            verify_selection(row, row["accepted"])
        surface = row["surface"]
        if row["original" if schedule else "correct"] != surface["vision"]:
            raise ValueError("Different camera baseline during acoustic replay")
        for mode, field in (("vision", "notes"), ("assisted", "assisted"), ("earlier", "earlier")):
            if mode == "earlier" and not schedule:
                continue
            key = q, scene, pattern, phase, ms, mode
            ref = refs[key]
            if mode == "assisted":
                actual = surface["matched"], surface["correct"], surface["delayed_matched"], surface["delayed_correct"]
            else:
                correct = row["corrected"] if mode == "earlier" else surface["vision"]
                actual = row["matched"], correct, row["matched"], correct
            expected = tuple(int(ref[k]) for k in ("matched", "after", "played_matched", "played_after"))
            if (expected != actual or row["accepted"] != ref["accepted"] or row["expected"] != int(ref["expected"])
                    or len(row[field]) != int(ref["emitted"]) or digest(row[field]) != ref["new_trace"]):
                raise ValueError(f"Changed outcome at {key}. Run a paired comparison before adopting this result.")
            checked += 1
    return checked


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, default=binary("default"))
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    rows = read(Path("eval/r31/surface.csv"))
    audit(rows)
    refs = {(int(r["quantum"]), r["scene"], r["pattern"], int(r["phase"]), int(r["lag_ms"]), r["mode"]): r
            for r in rows}
    with ThreadPoolExecutor(args.jobs) as pool:
        total = 0
        for i, n in enumerate(pool.map(lambda task: check(task, args.exe, refs), grid()), 1):
            total += n
            if i % 10 == 0:
                print(i, "take and schedule pairs checked", flush=True)
    if total != len(refs):
        raise ValueError("Incomplete grid")
    print(total, "paired delivery and fixed-delay traces match")
