"""Pair two local Release evaluators on reviewed windows from 29 additional recordings."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from attack_controls import ROOT, hashes, roster
from r9_data import records
from round13 import write


def select():
    included = set(roster())
    cases = [(part, scene["name"], scene["stem"]) for part in ("fixed", "blind")
             for scene in records(part) if scene["stem"] in included]
    if len(cases) != len(included) or {stem for _, _, stem in cases} != included:
        raise ValueError("Missing or repeated recording")
    return cases


def verify(cases):
    known = hashes()
    for _, _, stem in cases:
        for suffix in ("_mic.mp4", "_mic.wav", "_times.txt"):
            path = ROOT / (stem + suffix)
            with path.open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != known[path]:
                    raise ValueError(f"Changed input {path}")


def run(binary, part, name):
    with TemporaryDirectory() as folder:
        env = dict(os.environ, COUCH_SCENE=name, COUCH_TRACE=folder, COUCH_PRIMARY="1")
        csv_text = subprocess.check_output([binary, "scenes", part], env=env, text=True)
        scores = list(csv.DictReader(csv_text.splitlines()))
        if [row["mode"] for row in scores] != ["vision", "assisted"] or any(
                (r["scene"], r["quantum"], r["lookahead_ms"], r["lag_ms"]) != (name, "64", "0", "0")
                for r in scores):
            raise ValueError(f"Unexpected replay for {name}")
        errors = (Path(folder)/(name+".csv")).read_bytes()
        return scores, errors


def paired(part, before, after):
    def mistakes(raw):
        return {(e["time"], e["reference"]) for e in csv.DictReader(raw.decode().splitlines())
                if e["kind"] == "zone"}
    for old, new in zip(before[0], after[0], strict=True):
        keys = ("scene", "mode", "expected", "accepted", "quantum", "lookahead_ms", "lag_ms")
        if any(old[k] != new[k] for k in keys):
            raise ValueError("Unpaired camera recordings or guides")
        row = dict(split=part, scene=old["scene"], mode=old["mode"], targets=old["expected"],
                   accepted=old["accepted"], same_scores=int(old == new))
        for field in ("detected", "matched", "correct", "playback_correct"):
            row["before_"+field], row["after_"+field] = old[field], new[field]
        # The historical CLI exposes errors only for vision. A vanished
        # error is not necessarily a gain if the crossing itself was lost.
        row.update(same_errors="", removed_errors="", new_errors="")
        if old["mode"] == "vision":
            a, b = mistakes(before[1]), mistakes(after[1])
            row.update(same_errors=int(before[1] == after[1]), removed_errors=len(a-b), new_errors=len(b-a))
        yield row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, required=True)
    parser.add_argument("--after", type=Path, default=Path(".build/release/couch-drums-eval"))
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cases = select()
    verify(cases)

    def one(case):
        part, name, _ = case
        a = run(args.before, part, name)
        b = run(args.after, part, name)
        return list(paired(part, a, b))

    with ThreadPoolExecutor(2) as pool:
        rows = [r for pair in pool.map(one, cases) for r in pair]
    write(args.out, rows)
    print(f"{len(rows)} paired recordings and modes")


if __name__ == "__main__":
    main()
