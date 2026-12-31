"""Replay frozen rapid exercises with prebuilt evaluators, one at a time."""
import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from r13_summary import metrics, normalize
from round13 import COUNTS, LAGS, MEDIA, PRIVATE, VERSIONS, binary, input_digest, write


@dataclass(frozen=True)
class Exercise:
    dataset: str
    scene: str
    folder: Path
    digest: str
    contacts: int
    ledger: Path
    fps: float = 30


PEN = Exercise("holdout", "pen-patterns", PRIVATE/"holdout/pen-patterns",
               "e575503238fa09be9810fa2c1dbba3185d2cb83664d611f6cbfbf268fef799a7",
               23, Path("eval/r20/holdout.csv"))
TILE = Exercise("tile", "tile-pairs", PRIVATE/"external/tile-pairs",
                "9e6689f95c8a26aaf3ba3d6220ffe04ffbaec381c5eb773455ceb0778b248ee3",
                10, Path("eval/r22/tile.csv"))
EXERCISES = {case.dataset: case for case in (PEN, TILE)}


def check_input(folder, digest):
    if not all((folder / name).is_file() for name in MEDIA):
        raise ValueError("Missing private holdout material")
    if input_digest(folder) != digest:
        raise ValueError("Changed holdout inputs")


def replay(case, version, executable, *, quantum=64, flags=()):
    folder = case.folder
    flags = [*flags, "--ensemble"] if version == "ensemble" else list(flags)
    if quantum not in (32, 64):
        raise ValueError("Expected 32 or 64 frames")
    if quantum != 64:
        flags.extend(["--quantum", str(quantum)])
    # Fresh traces prevent a previous run from masking a missing emission file.
    with TemporaryDirectory(dir=folder) as scratch:
        output = subprocess.check_output(
            [executable, "multi-limb", folder, *flags], text=True,
            env=dict(os.environ, COUCH_TRACE=scratch))
        for line in output.splitlines():
            result = json.loads(line)
            if result["scene"] != case.scene or result["lag_ms"] not in LAGS:
                raise ValueError("Unexpected holdout condition")
            row = normalize(case.dataset, version, result)
            path = Path(scratch) / f"notes-{row['lag_ms']}.json"
            trace = json.loads(path.read_bytes())
            if not isinstance(trace, list) or len(trace) != row["detected"]:
                raise ValueError("Emission trace count differs")
            # Keep only anonymous counts, metrics and fingerprints, never event data.
            row.pop("zones")
            row.pop("playback_correct")
            row["input_sha256"] = case.digest
            row["trace_sha256"] = hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest()
            row["zoned_false_hits"] = row["detected"] - row["correct"]
            yield row


def audit(rows, case=PEN, versions=VERSIONS):
    """Validate all requested versions and lags from replay or the published CSV."""
    seen, guides = set(), {}
    for row in rows:
        ms = int(row["lag_ms"])
        key = (row["version"], ms)
        if key in seen:
            raise ValueError("Duplicate holdout condition")
        seen.add(key)
        if (row["dataset"], row["scene"], row["mode"], row["input_sha256"]) != (
                case.dataset, case.scene, "vision", case.digest):
            raise ValueError("Changed holdout inputs or mode")
        accepted = tuple(map(int, row["accepted"].split("|")))
        guide = (accepted, int(row["profiles"]))
        if (len(accepted) != 2 or not all(0 <= count <= 6 for count in accepted)
                or not 0 <= guide[1] <= accepted.count(6)):
            raise ValueError("Invalid holdout guide")
        if guides.setdefault(ms, guide) != guide:
            raise ValueError("Unpaired guides")
        n = {k: int(row[k]) for k in (*COUNTS, "wrong", "unmatched", "zoned_false_hits")}
        if not (float(row["fps"]) == case.fps and n["expected"] == n["groups"] == n["singles"] == case.contacts
                and n["chords"] == n["complete"] == 0
                and 0 <= n["onsets_matched"] <= min(n["groups"], n["triggers"])
                and 0 <= n["correct"] == n["single_correct"] <= n["matched"] <= min(n["expected"], n["detected"])
                and n["matched"] == n["correct"] + n["wrong"]
                and n["detected"] == n["matched"] + n["unmatched"]
                and 0 <= n["single_extras"] <= n["unmatched"]
                and n["zoned_false_hits"] == n["unmatched"] + n["wrong"]
                and all(float(row[k]) == value for k, value in metrics(n).items())):
            raise ValueError("Inconsistent holdout counts or metrics")
    if seen != {(v, ms) for v in versions for ms in LAGS}:
        raise ValueError("Missing or unexpected holdout conditions")


def collect(versions, case=PEN, previous=None, *, quantum=64):
    rows = []
    check_input(case.folder, case.digest)
    for version in versions:
        exe = previous if version == "r21" else binary(version)
        rows.extend(replay(case, version, exe, quantum=quantum))
        check_input(case.folder, case.digest)
    return rows


def run(case=PEN, previous=None):
    versions = (*VERSIONS, "r21") if previous else VERSIONS
    rows = collect(versions, case, previous)
    audit(rows, case, versions)
    output = Path("build/holdout")/(case.dataset+".csv")
    output.parent.mkdir(parents=True, exist_ok=True)
    write(output, rows)
    print(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=EXERCISES, default=PEN.dataset)
    parser.add_argument("--r21", type=Path, help="Also compare an archived R21 evaluator")
    args = parser.parse_args()
    run(EXERCISES[args.case], args.r21)
