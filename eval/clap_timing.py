"""Does the three-clap setup step beat the automatic camera delay?

Runs the app's clap rule on each scene's first three guide taps, then scores the
playing three ways: automatic delay, the clap estimate, and no delay at all (a
camera without capture times). Scenes with fewer than three usable taps are left
out of every arm. Replay is silent and offline. The ledger holds totals only.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess

from guide_offers import GENERATED, TABLETOPS
from round13 import LAGS, PRIVATE, binary, read, write

LEDGER = Path("eval/opus9/claps.csv")
ARMS = ("auto", "claps", "untimed")
COUNTS = ("heard", "right", "extra")


def scene(task):
    kind, name, folder, q, exe = task
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    run = subprocess.run([exe, "clap-timing", folder, "--quantum", str(q)], env=env, text=True,
                         capture_output=True, check=True)
    trials = [json.loads(line) for line in run.stdout.splitlines()]
    if [t["lag_ms"] for t in trials] != list(LAGS):
        raise ValueError("Changed delay grid")
    rows = []
    for t in trials:
        row = dict(kind=kind, scene=name, quantum=q, lag_ms=t["lag_ms"], targets=t["targets"],
                   estimate_ms=int(t["estimate_ms"]) if "estimate_ms" in t else "")
        for arm in ARMS:
            for k, v in zip(COUNTS, t.get(arm, ("", "", "")), strict=True):
                row[f"{arm}_{k}"] = v
        rows.append(row)
    return rows


def usable(rows):
    return [r for r in rows if r["estimate_ms"] != ""]


def total(rows, field):
    return sum(int(r[field]) for r in rows)


def summarize(rows):
    for kind in ("real", *GENERATED):
        for q in (64, 32):
            for ms in LAGS:
                group = usable(r for r in rows if r["kind"] == kind
                               and (int(r["quantum"]), int(r["lag_ms"])) == (q, ms))
                errors = sorted(int(r["estimate_ms"])-ms for r in group)
                print(f"{kind:9} {q} {ms:2} ms · {len(group):2} scenes · right of {total(group, 'targets')}: " +
                      " ".join(f"{arm} {total(group, arm+'_right')}" for arm in ARMS) +
                      f" · estimate off by {errors[0]:+} to {errors[-1]:+}, median {errors[len(errors)//2]:+}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", type=Path, help="Folder holding the four rendered families")
    parser.add_argument("--out", type=Path, default=Path("build/opus9/claps.csv"))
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
