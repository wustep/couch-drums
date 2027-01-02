"""What if a player accepts softer taps when the guide gets stuck?

Each recording runs twice. The usual arm is today's default. The softer arm uses
half the mic threshold for the guide and the playing, as the guide card offers.
The app offers it only when a guide is stuck, so read the two groups apart.

Replay is silent and offline. The ledger holds totals only.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess

from guide_offers import GENERATED, TABLETOPS
from round13 import LAGS, PRIVATE, binary, read, write

LEDGER = Path("eval/opus7/guide.csv")
COUNTS = ("heard", "correct", "extra")


def replay(exe, folder, q, *flags):
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    run = subprocess.run([exe, "multi-limb", folder, "--quantum", str(q), *flags], env=env, text=True,
                         capture_output=True, check=True)
    trials = [json.loads(line) for line in run.stdout.splitlines() if line.startswith("{")]
    if [t["lag_ms"] for t in trials] != list(LAGS):
        raise ValueError("Changed delay grid")
    return trials


def stuck(accepted):
    return accepted != "6|6"


def scene(task):
    kind, name, folder, q, exe = task
    rows = []
    for a, b in zip(replay(exe, folder, q), replay(exe, folder, q, "--softer-guide"), strict=True):
        if a["expected"] != b["expected"]:
            raise ValueError("Different targets")
        row = dict(kind=kind, scene=name, quantum=q, lag_ms=a["lag_ms"], targets=a["expected"],
                   accepted=a["accepted"], softer_accepted=b["accepted"])
        for prefix, t in (("", a), ("softer_", b)):
            row.update({prefix+"heard": t["matched"], prefix+"correct": t["correct"],
                        prefix+"extra": t["detected"]-t["matched"]})
        rows.append(row)
    return rows


def totals(rows):
    return {k: sum(int(r[k]) for r in rows) for k in ("targets", *COUNTS, *("softer_"+k for k in COUNTS))}


def summarize(rows):
    for q in (64, 32):
        for ms in LAGS:
            for label, want in (("stuck", True), ("finished", False)):
                group = [r for r in rows if r["kind"] == "real" and (int(r["quantum"]), int(r["lag_ms"])) == (q, ms)
                         and stuck(r["accepted"]) == want]
                n = totals(group)
                print(f"{q} frames {ms:2} ms · {label:8} {len(group)} recordings · right {n['correct']}→"
                      f"{n['softer_correct']} of {n['targets']} · heard {n['heard']}→{n['softer_heard']} · "
                      f"extra {n['extra']}→{n['softer_extra']}")
    generated = [r for r in rows if r["kind"] != "real"]
    print(f"generated · {sum(stuck(r['accepted']) for r in generated)} of {len(generated)} conditions stuck")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", type=Path, help="Folder holding the four rendered families")
    parser.add_argument("--out", type=Path, default=Path("build/opus7/guide.csv"))
    args = parser.parse_args()
    if not args.generated:
        summarize(read(LEDGER))
        raise SystemExit
    from holdout import check_input
    from stroke_replay import FOLDERS, controls
    _, inputs = controls(64)
    folders = {**{name: PRIVATE/name for name in TABLETOPS}, **FOLDERS}
    for name, folder in folders.items():
        check_input(folder, inputs[name])
    tasks = [("real", name, folder) for name, folder in folders.items()]
    for family, count in GENERATED.items():
        found = sorted(p.parent for p in (args.generated/family).glob("*/scene.json"))
        if len(found) != count:
            raise ValueError(f"Expected {count} scenes in {family}")
        tasks += [(family, folder.name, folder) for folder in found]
    exe = binary("default")
    with ThreadPoolExecutor(8) as pool:
        rows = [r for group in pool.map(scene, [(*t, q, exe) for t in tasks for q in (64, 32)]) for r in group]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    write(args.out, rows)
    summarize(rows)
