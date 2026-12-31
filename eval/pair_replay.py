"""Validate paired camera timing with Swift's live masks on frozen, local inputs."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from camera_timing import PAPER, RETURN, references
from holdout import PEN, TILE
from round11 import verify_sources
from round13 import LAGS, PRIVATE, input_digest, read, write
from surface_comparison import digest
from wood_replay import WOOD

OUTPUT = Path("build/r28")


def verify_shared_prefix():
    a, b = [json.loads((case.folder/"scene.json").read_bytes()) for case in (PAPER, RETURN)]
    if a["cut"] >= b["cut"] or any(a[k] != b[k] for k in ("width", "height", "fps", "rate", "zones", "guide")):
        raise ValueError("Notebook prefix or geometry changed")
    for name, length in (("mic.f32", int(a["cut"]*a["rate"])*4),
                         ("frames.gray", int(a["cut"]*a["fps"])*a["width"]*a["height"])):
        fingerprints = []
        for case in (PAPER, RETURN):
            with (case.folder/name).open("rb") as f:
                fingerprints.append(hashlib.sha256(f.read(length)).digest())
        if fingerprints[0] != fingerprints[1]:
            raise ValueError("Notebook calibration media differ")


def cases(q, wood, wood_ledgers):
    if wood:
        rows = [r for r in read(wood_ledgers/f"wood{q}.csv") if r["version"] == "default"]
        if len(rows) != 4 or any(r["input_sha256"] != WOOD.digest for r in rows):
            raise ValueError("Unexpected independent reference")
        return [(WOOD.folder, rows)]
    refs = references(q)
    items = [(case.dataset, case.scene, case.folder) for case in (PAPER, RETURN, PEN, TILE)]
    originals = sorted({name for part, name, *_ in refs if part == "private"})
    if len(originals) != 4:
        raise ValueError("Original roster changed")
    items.extend(("private", name, PRIVATE/name) for name in originals)
    return [(folder, [refs[part, name, "vision", "default", ms] for ms in LAGS])
            for part, name, folder in items]


def verify_selection(detail, accepted):
    def vector(key):
        values = tuple(map(int, detail[key].split("|")))
        if len(values) != 2 or any(n < 0 or n > 4 for n in values):
            raise ValueError("Invalid guide counts")
        return values
    used = vector("used")
    votes = [vector(f"frame_{i}") for i in range(4)]
    reversed_ = vector("reversed")
    if used != tuple(min(4, int(n)) for n in accepted.split("|")):
        raise ValueError("Inconsistent prompt prefix")
    if any(v > n for pair in votes for v, n in zip(pair, used)):
        raise ValueError("Excess votes")
    if any(x+y > n for x, y, n in zip(reversed_, votes[0], used)):
        raise ValueError("Both sides voted on one frame")
    eligible = used == (4, 4)
    offset = 0
    if eligible and min(reversed_) >= 3:
        best = max(range(1, 4), key=lambda i: min(votes[i]))
        if min(votes[best]) >= 3:
            offset = best
    if int(detail["eligible"]) != int(eligible) or int(detail["shift"]) != offset:
        raise ValueError("Invalid timing choice")


def replay(exe, folder, refs, q, previous):
    frozen = input_digest(folder)
    if any(frozen != r["input_sha256"] for r in refs):
        raise ValueError("Input differs from frozen ledger")
    env = {k:v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    env["COUCH_PAIR_REPLAY"] = "1"
    cmd = [exe, "multi-limb", folder, "--quantum", str(q)]
    rows = []
    with TemporaryDirectory(dir=folder) as private:
        result = subprocess.run(cmd, capture_output=True, env=dict(env, COUCH_TRACE=private))
        if result.returncode:
            raise RuntimeError("Replay failed. No private output shown.")
        trials = [json.loads(x) for x in result.stdout.splitlines()]
        if [t["lag_ms"] for t in trials] != list(LAGS):
            raise ValueError("Changed delay grid")
        for trial, ref in zip(trials, sorted(refs, key=lambda r: int(r["lag_ms"])), strict=True):
            ms = trial["lag_ms"]
            if trial["scene"] != ref["scene"] or any(str(trial[k]) != ref[k] for k in
                    ("expected", "detected", "matched", "correct", "accepted", "lag_ms", "chords", "complete")):
                raise ValueError("Original scores or guide changed")
            vision = json.loads((Path(private)/f"notes-{ms}.json").read_bytes())
            if digest(vision) != ref["trace_sha256"]:
                raise ValueError("Original timestamp, velocity or assignment changed")
            pair = trial["pair"]
            verify_selection(pair, trial["accepted"])
            n = pair["corrected"]
            if not (0 <= n == trial["correct"] + pair["fixed"] - pair["spoiled"] <= trial["matched"]
                    and 0 <= pair["fixed"] <= trial["matched"] - trial["correct"]
                    and 0 <= pair["spoiled"] <= trial["correct"]
                    and pair["fixed"] + pair["spoiled"] <= pair["rerouted"] <= trial["detected"]
                    and (pair["shift"] or not pair["rerouted"])):
                raise ValueError("Inconsistent assignment changes")
            prior = None
            if previous:
                prior = previous.pop((ref["dataset"], ref["scene"], ms))
                if ref["trace_sha256"] != prior["vision_trace"] or str(q) != prior["quantum"]:
                    raise ValueError("Wrong R27 timing reference")
            rows.append(dict(dataset=ref["dataset"], scene=ref["scene"], quantum=q, lag_ms=ms,
                             accepted=trial["accepted"], expected=trial["expected"], emitted=trial["detected"],
                             matched=trial["matched"], original=trial["correct"], **pair,
                             prior_shift=prior["shift"] if prior else "", prior_corrected=prior["corrected"] if prior else "",
                             vision_trace=ref["trace_sha256"]))
    if frozen != input_digest(folder):
        raise ValueError("Source changed during replay")
    return rows


def run(args, wood):
    if not wood:
        verify_shared_prefix()
    for q in (64, 32):
        past = {} if wood else {(r["dataset"], r["scene"], int(r["lag_ms"])): r
                                 for r in read(Path(f"eval/r27/timing{q}.csv"))
                                 if r["dataset"] not in ("all", "confirm")}
        if wood:
            historical = args.wood_ledgers/f"timingWood{q}.csv"
            past = {(r["dataset"], r["scene"], int(r["lag_ms"])): r for r in read(historical)}
            if len(past) != 4:
                raise ValueError("Expected four independent timing conditions")
        elif len(past) != 32:
            raise ValueError("Expected 32 private timing conditions")
        rows = []
        for folder, refs in cases(q, wood, args.wood_ledgers):
            data = replay(args.executable, folder, refs, q, past)
            rows.extend(data)
            print(q, data[0]["dataset"], "eligible", data[0]["eligible"],
                  "shift", [r["shift"] for r in data], "before", [r["original"] for r in data],
                  "after", [r["corrected"] for r in data], flush=True)
        if not wood:
            for a, b in zip(rows[:4], rows[4:8]):
                if any(a[k] != b[k] for k in ("accepted", "eligible", "used", "reversed", "frame_0", "frame_1",
                                                "frame_2", "frame_3", "shift")):
                    raise ValueError("Different choices from the same notebook prefix")
        if past:
            raise ValueError("Not all frozen timing conditions were checked")
        write(args.out/(("wood-pair" if wood else "pair")+str(q)+".csv"), rows)



def indoor(args):
    def room(key):
        part, name = key
        ref = refs[part, name, "vision", "default", 0]
        with TemporaryDirectory() as scratch:
            env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
            env.update(COUCH_TRACE=scratch, COUCH_SCENE=name, COUCH_CONFIRM=str(int(part == "confirm")),
                       COUCH_PAIR_REPLAY="1")
            cmd = [args.executable, "scenes", "continuous", "--quantum", str(q)]
            output = subprocess.check_output(cmd, env=env, text=True)
            visual, = (r for r in csv.DictReader(output.splitlines()) if r["mode"] == "vision" and r["span"] == "full")
            notes = json.loads((Path(scratch)/f"{name}-vision.json").read_bytes())
            if (digest(notes) != ref["trace_sha256"] or any(visual[k] != ref[k] for k in
                    ("accepted", "expected", "detected", "matched", "correct"))):
                raise ValueError("Changed indoor guides or notes")
            pair = json.loads((Path(scratch)/f"{name}-pair.json").read_bytes())
            verify_selection(pair, ref["accepted"])
            p = past[part, name]
            return dict(dataset=part, scene=name, quantum=q, lag_ms=0, accepted=ref["accepted"],
                        expected=ref["expected"], emitted=ref["detected"], matched=ref["matched"],
                        original=ref["correct"], **pair, prior_shift=p["shift"], prior_corrected=p["corrected"],
                        vision_trace=ref["trace_sha256"])

    for q in (64, 32):
        refs = references(q)
        past = {(r["dataset"], r["scene"]): r for r in read(Path(f"eval/r27/timing{q}.csv"))
                if r["dataset"] in ("all", "confirm")}
        if len(past) != 15:
            raise ValueError("Incomplete indoor roster")
        for confirm in (True, False):
            verify_sources(confirm)
        with ThreadPoolExecutor(2) as pool:
            rows = list(pool.map(room, past))
        write(args.out/f"rooms{q}.csv", rows)
        print(q, "indoor", sum(int(r["shift"]) != 0 for r in rows), "selected", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--executable", type=Path, default=Path(".build/release/couch-drums-eval"))
    parser.add_argument("--out", type=Path, default=OUTPUT)
    parser.add_argument("--wood-ledgers", type=Path, default=Path("eval/r28"))
    parser.add_argument("--part", choices=["original", "wood", "indoor", "all"], default="all")
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    if args.part in ("original", "all"):
        run(args, False)
    if args.part in ("wood", "all"):
        run(args, True)
    if args.part in ("indoor", "all"):
        indoor(args)
