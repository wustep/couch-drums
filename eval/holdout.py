"""Replay the frozen rapid-play excerpt with prebuilt evaluators, one at a time."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from r13_summary import metrics, normalize
from round13 import COUNTS, LAGS, MEDIA, PRIVATE, VERSIONS, binary, input_digest, write

SCENE = "pen-patterns"
FOLDER = PRIVATE / "holdout" / SCENE
FROZEN = "e575503238fa09be9810fa2c1dbba3185d2cb83664d611f6cbfbf268fef799a7"
LEDGER = Path("eval/r20/holdout.csv")
OUTPUT = Path("build/holdout/scores.csv")


def check_input(folder, digest):
    if not all((folder / name).is_file() for name in MEDIA):
        raise ValueError("Missing private holdout material")
    if input_digest(folder) != digest:
        raise ValueError("Changed holdout inputs")


def replay(folder, version):
    flags = ["--ensemble"] if version == "ensemble" else []
    # Fresh traces prevent a previous run from masking a missing emission file.
    with TemporaryDirectory(dir=folder) as scratch:
        output = subprocess.check_output(
            [binary(version), "multi-limb", folder, *flags], text=True,
            env=dict(os.environ, COUCH_TRACE=scratch))
        for line in output.splitlines():
            result = json.loads(line)
            if result["scene"] != SCENE or result["lag_ms"] not in LAGS:
                raise ValueError("Unexpected holdout condition")
            row = normalize("holdout", version, result)
            path = Path(scratch) / f"notes-{row['lag_ms']}.json"
            trace = json.loads(path.read_bytes())
            if not isinstance(trace, list) or len(trace) != row["detected"]:
                raise ValueError("Emission trace count differs")
            # Keep only anonymous counts, metrics and fingerprints, never event data.
            row.pop("zones")
            row.pop("playback_correct")
            row["input_sha256"] = FROZEN
            row["trace_sha256"] = hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest()
            row["zoned_false_hits"] = row["detected"] - row["correct"]
            yield row


def audit(rows):
    """Validate the full four-by-four grid from replay or the published CSV."""
    seen, guides = set(), {}
    for row in rows:
        ms = int(row["lag_ms"])
        key = (row["version"], ms)
        if key in seen:
            raise ValueError("Duplicate holdout condition")
        seen.add(key)
        if (row["dataset"], row["scene"], row["mode"], row["input_sha256"]) != (
                "holdout", SCENE, "vision", FROZEN):
            raise ValueError("Changed holdout inputs or mode")
        accepted = tuple(map(int, row["accepted"].split("|")))
        guide = (accepted, int(row["profiles"]))
        if (len(accepted) != 2 or not all(0 <= count <= 6 for count in accepted)
                or not 0 <= guide[1] <= accepted.count(6)):
            raise ValueError("Invalid holdout guide")
        if guides.setdefault(ms, guide) != guide:
            raise ValueError("Unpaired guides")
        n = {k: int(row[k]) for k in (*COUNTS, "wrong", "unmatched", "zoned_false_hits")}
        if not (float(row["fps"]) == 30 and n["expected"] == n["groups"] == n["singles"] == 23
                and n["chords"] == n["complete"] == 0
                and 0 <= n["onsets_matched"] <= min(n["groups"], n["triggers"])
                and 0 <= n["correct"] == n["single_correct"] <= n["matched"] <= min(n["expected"], n["detected"])
                and n["matched"] == n["correct"] + n["wrong"]
                and n["detected"] == n["matched"] + n["unmatched"]
                and 0 <= n["single_extras"] <= n["unmatched"]
                and n["zoned_false_hits"] == n["unmatched"] + n["wrong"]
                and all(float(row[k]) == value for k, value in metrics(n).items())):
            raise ValueError("Inconsistent holdout counts or metrics")
    if seen != {(v, ms) for v in VERSIONS for ms in LAGS}:
        raise ValueError("Missing or unexpected holdout conditions")


def collect(versions):
    rows = []
    check_input(FOLDER, FROZEN)
    for version in versions:
        rows.extend(replay(FOLDER, version))
        check_input(FOLDER, FROZEN)
    return rows


def run():
    rows = collect(VERSIONS)
    audit(rows)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    write(OUTPUT, rows)
    print(OUTPUT)


if __name__ == "__main__":
    run()
