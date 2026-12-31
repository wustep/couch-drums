"""Compare prefix-only guide warnings with later, independently scored pad assignments."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import holdout
from r13_summary import INDOOR
from round13 import binary, input_digest, read, scenes, validate_inputs, write

PASSES = ("first", "repeat")
LEDGER = Path("eval/r23/guides.csv")


def baseline():
    rows = [r for path in [Path("eval/r22/scores.csv"), *(c.ledger for c in holdout.EXERCISES.values())]
            for r in read(path) if r["version"] == "default" and r["mode"] == "vision" and r["dataset"] != "couch"]
    checks = {(r["dataset"], r["scene"], int(r["lag_ms"])): r for r in rows}
    if len(checks) != len(rows):
        raise ValueError("Duplicate baseline")
    return checks


def parse(text):
    reports = {}
    for line in text.splitlines():
        kind, *fields = line.split(",")
        if kind not in (*PASSES, "play"):
            continue
        ms, zone, *counts = map(int, fields)
        key = (kind, ms, zone)
        if key in reports:
            raise ValueError("Duplicate diagnostic")
        reports[key] = counts
    return reports


def replay(job, checks):
    part, name, folder = job
    env = dict(os.environ, COUCH_GUIDE_REVIEW="1")
    if part in INDOOR:
        command = ["scenes", "continuous"]
        env.update(COUCH_SCENE=name, COUCH_CONFIRM=str(int(part == "confirm")))
        digest = ""
    else:
        command = ["multi-limb", folder]
        digest = input_digest(folder)
    # Private traces remain inside their own ignored folders, including on error.
    with TemporaryDirectory(dir=folder) as scratch:
        proc = subprocess.run([binary("default"), *command], text=True, check=True, capture_output=True,
                              env=dict(env, COUCH_TRACE=scratch))
        reports = parse(proc.stderr)
        if part in INDOOR:
            trials = [r for r in csv.DictReader(proc.stdout.splitlines()) if r["span"] == "full" and r["mode"] == "vision"]
        else:
            trials = [json.loads(line) for line in proc.stdout.splitlines()]
        rows = []
        for trial in trials:
            ms = int(trial.get("lag_ms", 0))
            scene = trial["scene"]
            ref = checks[part, scene, ms]
            path = f"{scene}-vision.json" if part in INDOOR else f"notes-{ms}.json"
            trace = json.loads((Path(scratch)/path).read_bytes())
            fingerprint = hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest()
            if (fingerprint != ref["trace_sha256"] or digest != ref["input_sha256"]
                    or any(str(trial[k]) != ref[k] for k in ("accepted", "expected", "detected", "matched", "correct"))):
                raise ValueError("Replay deviates from the frozen scores")
            n = len(ref["accepted"].split("|"))
            for i in range(n):
                targets, *matrix = reports.pop(("play", ms, i))
                if len(matrix) != n:
                    raise ValueError("Missing assignment column")
                for stage in PASSES:
                    accepted, tested, right, uncertain, rival, votes = reports.pop((stage, ms, i))
                    rows.append(dict(dataset=part, scene=scene, lag_ms=ms, pad=i, stage=stage, accepted=accepted,
                                     reviewed=tested, right=right, uncertain=uncertain, rival=rival, votes=votes,
                                     expected=targets, matched=sum(matrix), correct=matrix[i],
                                     sent_to_rival=matrix[rival] if rival >= 0 else 0))
        if reports:
            raise ValueError("Unexpected diagnostic")
        return rows


def audit(rows, checks):
    expected = {(*key, i, stage) for key, r in checks.items()
                for i in range(len(r["accepted"].split("|"))) for stage in PASSES}
    sums = {}
    for row in rows:
        key = (row["dataset"], row["scene"], int(row["lag_ms"]))
        stage = row["stage"]
        i, accepted, tested, right, unsure, rival, votes, total, matched, correct, sent = (
            int(row[k]) for k in ("pad", "accepted", "reviewed", "right", "uncertain", "rival",
                                  "votes", "expected", "matched", "correct", "sent_to_rival"))
        condition = (*key, i, stage)
        if condition not in expected:
            raise ValueError("Duplicate or unexpected pad")
        expected.remove(condition)
        counts = checks[key]["accepted"].split("|")
        if (accepted != int(counts[i]) or not 0 <= accepted <= 6 or
                (tested and (accepted != 6 or not 4 <= tested <= 6 or (stage == "first" and not i)))
                or min(right, unsure, votes, sent) < 0 or right + unsure + votes > tested
                or not 0 <= correct <= correct + sent <= matched <= total):
            raise ValueError("Invalid guide or playback counts")
        if rival == -1:
            if votes or sent:
                raise ValueError("Counts without a rival")
        elif not (0 <= rival < (i if stage == "first" else len(counts)) and rival != i and votes * 2 > tested):
            raise ValueError("Invalid majority")
        sums.setdefault((key, stage), []).append((total, matched, correct))
    if expected or not sums:
        raise ValueError("Missing conditions")
    for (key, _), group in sums.items():
        if [sum(col) for col in zip(*group)] != [int(checks[key][k]) for k in ("expected", "matched", "correct")]:
            raise ValueError("Playback totals differ")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    validate_inputs(INDOOR)
    checks = baseline()
    jobs = [(part, name, None) for part in INDOOR for name in INDOOR[part]]
    jobs += [(part, None, folder) for part in ("private", "synthetic") for folder in scenes(part)]
    jobs += [(c.dataset, c.scene, c.folder) for c in holdout.EXERCISES.values()]
    with ThreadPoolExecutor(2) as pool:
        rows = [row for block in pool.map(lambda job: replay(job, checks), jobs) for row in block]
    audit(rows, checks)
    write(args.out, rows)
    print(f"{len(checks)} paired conditions, {len(rows)} pad reviews")
