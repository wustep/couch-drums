"""Relearn one already visible pad with the same sound and just two camera examples.

Each ordinary take counts once. Each interruption starts from that same take,
so two eligible sides give two comparisons on identical playing. Fixed and
spoiled compare protected with interrupted pad assignments. Recovered and lost
compare response coverage, regardless of pad. Neither column compares players.

Reproduce the two aggregate ledgers from the repository root with
    python3 -B eval/guide_retake.py --work build/r42/retake
Use --family generated to run without private material. --reuse-inputs can point
to an existing R41 inputs folder. With --prepare, run the printed Swift command
and then use --collect on the same directory. No mic, camera or device playback.
"""
import argparse
from collections import Counter
from itertools import product
import json
import os
from pathlib import Path
import shlex
import subprocess

import pair_cadence as cadence
from pair_replay import cases
from round13 import input_digest, read, write

REFERENCE = Path(__file__).resolve().parent / "r42"
QUANTA = (64, 32)
COUNTS = ("expected", "emitted", "matched", "correct", "extras", "rest")


def jobs(root, family):
    """Only local paths go into the ignored job roster. Never copy a private input."""
    roster = []
    if family != "generated":
        for wood in (False, True):
            for folder, refs in cases(64, wood, REFERENCE.parent / "r28"):
                ref = refs[0]
                if input_digest(folder) != ref["input_sha256"]:
                    raise ValueError("Private exercise fingerprint changed")
                roster.append(dict(scene=ref["scene"], folder=str(folder.resolve()), first=None))
        if len(roster) != 9:
            raise ValueError("Expected all nine private exercises")
    if family != "private":
        expected = {r["scene"]: r["sha256"] for r in read(cadence.REFERENCE / "inputs.csv") if r["take"] == "check"}
        for i, fps in product(cadence.ROOMS, cadence.RATES):
            name = cadence.scene_name(i, fps, 0)
            folder = root / "inputs" / name
            if input_digest(folder) != expected.pop(name):
                raise ValueError("R41 exercise fingerprint changed")
            roster.append(dict(scene=name, folder=str(folder.resolve()), first=i % 2))
        if expected:
            raise ValueError("Incomplete R41 check roster")
    return roster


def prepare(root, family, reuse):
    if family != "private":
        if reuse:
            (root / "inputs").symlink_to(reuse.resolve(), target_is_directory=True)
        else:
            for i, fps in product(cadence.ROOMS, cadence.RATES):
                cadence.render(root / "inputs", i, fps, 0)
    roster = jobs(root, family)
    command = cadence.prepare(root, "WORKTREE")
    # Compiling together keeps R41's private loader and simulator in one place.
    package = root / "probe"
    with (package / "Tests/CouchDrumsCoreTests/Cadence.swift").open("a") as target:
        target.write("\n" + (REFERENCE / "GuideRetake.swift").read_text())
    command[command.index("--filter") + 1] = "GuideRetakeProbe"
    (root / "retakes.json").write_text(json.dumps(roster))
    snapshot = dict(family=family, files=cadence.fingerprint(package))
    (root / "snapshot.json").write_text(json.dumps(snapshot, indent=2) + "\n")
    return command


def check_score(score):
    if (set(score) != set(COUNTS) or any(type(n) is not int or n < 0 for n in score.values())
            or not score["correct"] <= score["matched"] <= score["expected"]
            or score["matched"] + score["extras"] != score["emitted"]
            or score["rest"] > score["extras"]):
        raise ValueError("Invalid note coverage")


def check_change(old, new, changes):
    check_score(old)
    check_score(new)
    if old["expected"] != new["expected"] or set(changes) != {"fixed", "spoiled", "recovered", "lost"}:
        raise ValueError("Different references or missing paired counts")
    for metric, plus, minus in (("correct", "fixed", "spoiled"), ("matched", "recovered", "lost")):
        if (not 0 <= changes[plus] <= old["expected"] - old[metric]
                or not 0 <= changes[minus] <= old[metric]
                or new[metric] != old[metric] + changes[plus] - changes[minus]):
            raise ValueError("Inconsistent paired changes")


def summarize(roster, rows):
    """Count ordinary takes once. Count eligible, one-sided interruptions separately."""
    pending = {(j["scene"], q): "private" if j["first"] is None else "generated"
               for j in roster for q in QUANTA}
    if len(pending) != 2 * len(roster):
        raise ValueError("Duplicate exercise")
    controls = {(r["scene"], int(r["q"])): r for r in read(cadence.REFERENCE / "baseline.csv") if r["ms"] == "0"}
    totals = {}
    for row in rows:
        key = row["scene"], row["q"]
        family = pending.pop(key, None)
        if family is None:
            raise ValueError("Unknown or duplicate result")
        ordinary = row["ordinary"]
        check_score(ordinary)
        eligible, accepted = row["eligible"], row["accepted"]
        if (len(eligible) != 2 or len(accepted) != 2 or any(type(v) is not bool for v in eligible)
                or any(not 0 <= n <= 6 or ready and n != 6 for n, ready in zip(accepted, eligible))):
            raise ValueError("Invalid original guide")
        if family == "generated":
            ref = controls[key]
            if (ordinary["expected"] != 8 or "|".join(map(str, accepted)) != ref["accepted"]
                    or any(ordinary[k] != int(ref[v]) for k, v in
                           (("correct", "check"), ("matched", "check_hits"),
                            ("extras", "check_extras"), ("rest", "check_rest")))):
                raise ValueError("Ordinary check differs from R41")
        c = totals.setdefault((family, row["q"]), Counter())
        c.update(takes=1, eligible_takes=int(any(eligible)), ineligible_sides=2 - sum(eligible))
        c.update({"ordinary_" + k: ordinary[k] for k in COUNTS})
        remaining = {i for i, ok in enumerate(eligible) if ok}
        for test in row["comparisons"]:
            if test["side"] not in remaining or test["protected"] != ordinary:
                raise ValueError("Unexpected side or changed protected result")
            remaining.remove(test["side"])
            old, changes = test["interrupted"], test["changes"]
            check_change(old, ordinary, changes)
            c.update(retakes=1, better=int(ordinary["correct"] > old["correct"]),
                     worse=int(ordinary["correct"] < old["correct"]),
                     any_fixed=int(changes["fixed"] > 0), any_spoiled=int(changes["spoiled"] > 0))
            c.update(changes)
            c.update({"interrupted_" + k: old[k] for k in COUNTS})
            c.update({"protected_" + k: ordinary[k] for k in COUNTS})
        if remaining:
            raise ValueError("Missing eligible side")
    if pending:
        raise ValueError("Incomplete replay")
    if ("private", 64) in totals:
        baseline = {int(r["q"]): r for r in read(REFERENCE.parent / "r36/scores.csv")
                    if r["family"] == "private" and r["ms"] == "0"}
        for q in QUANTA:
            c, ref = totals["private", q], baseline[q]
            if any(c["ordinary_" + k] != int(ref["vision" if k == "correct" else k]) for k in COUNTS[:4]):
                raise ValueError("Ordinary private replay differs from R36")
    return totals


def collect(root):
    snapshot = json.loads((root / "snapshot.json").read_bytes())
    roster = jobs(root, snapshot["family"])
    if (json.loads((root / "retakes.json").read_bytes()) != roster
            or cadence.fingerprint(root / "probe") != snapshot["files"]):
        raise ValueError("Exercise roster or source snapshot changed")
    totals = summarize(roster, json.loads((root / "retakes-results.json").read_bytes()))
    for family in sorted({k for k, _ in totals}):
        output = []
        for q in QUANTA:
            c = totals[family, q]
            output.append(dict(family=family, q=q, **c))
            print(f"{family} {q}f · {c['retakes']} retakes · "
                  f"{c['interrupted_correct']} → {c['protected_correct']} of {c['protected_expected']} · "
                  f"{c['fixed']} fixed, {c['spoiled']} spoiled")
        write(root / f"{family}.csv", output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, default=Path("build/r42/retake"))
    parser.add_argument("--family", choices=("both", "private", "generated"), default="both")
    parser.add_argument("--reuse-inputs", type=Path, help="folder with the ten original R41 check exercises")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--prepare", action="store_true", help="print the isolated Swift test command")
    action.add_argument("--collect", action="store_true", help="verify and summarize completed probe output")
    args = parser.parse_args()
    root = args.work.resolve()
    if Path("build").resolve() not in root.parents:
        parser.error("use a fresh directory under build/")
    if not args.collect:
        root.mkdir(parents=True, exist_ok=False)
        command = prepare(root, args.family, args.reuse_inputs)
        if args.prepare:
            print(shlex.join(command))
            return
        subprocess.run(command, env={k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}, check=True)
    collect(root)


if __name__ == "__main__":
    main()
