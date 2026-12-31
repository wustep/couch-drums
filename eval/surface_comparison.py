"""Pair optional surface audio with the same visual decisions, including its attack window."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

import holdout
from paper_replay import PAPER
from r13_summary import INDOOR
from round13 import LAGS, binary, input_digest, read, scenes, validate_inputs, write

MODES = ("default", "ensemble")
OUT = Path("build/r26")


def baseline(q, modes=MODES):
    paths = ([Path("eval/r24")/(part+"32.csv") for part in ("scores", "holdout", "tile")] if q == 32 else
             [Path("eval/r22/scores.csv"), holdout.PEN.ledger, holdout.TILE.ledger])
    paths.append(PAPER.ledger.with_name(f"paper{q}.csv"))
    return {(r["dataset"], r["scene"], r["mode"], r["version"], int(r["lag_ms"])): r
            for path in paths for r in read(path) if r["version"] in modes}


def digest(data):
    return hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()


def compare(root, q, version, part, scene, ms, refs):
    ref = refs[part, scene, "vision", version, ms]
    indoor = part in INDOOR
    stem = (scene+"-" if indoor else "") + f"surface-{ms}"
    row = json.loads((root/(stem+".json")).read_bytes())
    assisted = json.loads((root/(stem+".notes.json")).read_bytes())
    path = f"{scene}-vision.json" if indoor else f"validation-{ms}.json" if part == "couch" else f"notes-{ms}.json"
    visual = json.loads((root/path).read_bytes())
    if digest(visual) != ref["trace_sha256"]:
        raise ValueError(f"Changed vision trace for {part} {scene} {ms}")
    if len(assisted) != row["emitted"] or row["lag_ms"] != ms or any(h["velocity"] != 0 for h in assisted):
        raise ValueError("Invalid assisted trace")
    if indoor:
        old = refs[part, scene, "assisted", version, ms]
        if (digest(assisted) != old["trace_sha256"] or row["delayed_correct"] != int(old["playback_correct"])
                or row["correct"] != int(old["correct"])):
            raise ValueError(f"Assisted indoor result changed in {scene}")
    return dict(dataset=part, scene=scene, quantum=q, version=version,
                **dict(sorted(row.items())), visual_emitted=int(ref["detected"]), visual_matched=int(ref["matched"]),
                visual_complete=int(ref["complete"]), vision_trace=ref["trace_sha256"], assisted_trace=digest(assisted))


def replay(job, exe, q, version, refs):
    part, name, folder = job
    flags = ["--quantum", str(q)]
    if version == "ensemble":
        flags.append("--ensemble")
    env = dict(os.environ, COUCH_COMPARE_SURFACE="1")
    if part in INDOOR:
        command = ["scenes", "continuous"]
        env.update(COUCH_SCENE=name, COUCH_CONFIRM=str(int(part == "confirm")))
    elif part == "couch":
        command = ["fixture", "fixtures/couch-drums.mp4", "--sweep", "--r7", "--r9", "--split", "validation",
                   "--lookahead", "0", "--visual-guide"]
    else:
        command = ["multi-limb", folder]
        if input_digest(folder) != refs[part, name, "vision", version, 0]["input_sha256"]:
            raise ValueError("Changed inputs")
    # Includes the optional assignment trace. Keep private data in its ignored folder.
    with TemporaryDirectory(dir=folder) as scratch:
        text = subprocess.check_output([exe, *command, *flags], text=True, env=dict(env, COUCH_TRACE=scratch))
        if folder is not None:
            trials = [json.loads(line) for line in text.splitlines()]
        else:
            trials = [r for r in csv.DictReader(text.splitlines())
                      if r.get("span", "full") == "full" and r.get("mode", "vision") == "vision"]
        if [int(r.get("lag_ms", 0)) for r in trials] != ([0] if part in INDOOR else list(LAGS)):
            raise ValueError("Unexpected delay grid")
        rows = []
        for t in trials:
            ms = int(t.get("lag_ms", 0))
            ref = refs[part, name, "vision", version, ms]
            if t["scene"] != name or any(str(t[k]) != ref[k] for k in ("accepted", "expected", "correct", "detected")):
                raise ValueError("Changed guide or visual baseline")
            rows.append(compare(Path(scratch), q, version, part, name, ms, refs))
        return rows


def audit(rows, refs, q):
    missing = {k for k in refs if k[2] == "vision"}
    for r in rows:
        key = r["dataset"], r["scene"], "vision", r["version"], int(r["lag_ms"])
        if key not in missing or int(r["quantum"]) != q:
            raise ValueError("Duplicate or unexpected condition")
        missing.remove(key)
        ref = refs[key]
        n = {k: int(v) for k, v in r.items() if k not in ("dataset", "scene", "version", "vision_trace", "assisted_trace")}
        if not re.fullmatch("[0-9a-f]{64}", r["assisted_trace"]):
            raise ValueError("Invalid assisted fingerprint")
        if r["vision_trace"] != ref["trace_sha256"] or any(n[k] != int(ref[f]) for k, f in (
                ("expected", "expected"), ("chords", "chords"), ("vision", "correct"), ("triggers", "triggers"),
                ("visual_emitted", "detected"), ("visual_matched", "matched"), ("visual_complete", "complete"))):
            raise ValueError("Unpaired visual reference")
        if (min(n.values()) < 0 or n["correct"] != n["vision"] + n["fixed"] - n["spoiled"]
                or n["spoiled"] > n["vision"] or n["fixed"] > n["expected"] - n["vision"]
                or n["profiles"] > n["pads"] or n["active"] != int(n["profiles"] >= 2)
                or n["complete"] > n["chords"] or n["singles"] > n["triggers"]
                or n["rerouted"] + n["truncated"] > n["triggers"]
                or any(not n[p+"correct"] <= n[p+"matched"] <= min(n["emitted"], n["expected"])
                       for p in ("", "delayed_"))):
            raise ValueError("Inconsistent counts")
        if not n["active"] and (n["fixed"] or n["spoiled"] or n["rerouted"] or n["truncated"]
                                or n["correct"] != n["delayed_correct"] or n["matched"] != n["delayed_matched"]
                                or n["emitted"] != n["visual_emitted"] or n["matched"] != n["visual_matched"]
                                or n["complete"] != n["visual_complete"]):
            raise ValueError("Changed an inactive comparison")
        if r["dataset"] in INDOOR:
            old = refs[key[:2] + ("assisted",) + key[3:]]
            if (r["assisted_trace"] != old["trace_sha256"] or n["correct"] != int(old["correct"])
                    or n["delayed_correct"] != int(old["playback_correct"]) or n["emitted"] != int(old["detected"])):
                raise ValueError("Changed assisted room")
    if missing:
        raise ValueError("Missing paired conditions")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--variant", type=Path, help="Replay an isolated default-mode candidate separately")
    parser.add_argument("--quantum", type=int, choices=(32, 64), required=True)
    args = parser.parse_args()
    validate_inputs(["couch", *INDOOR, "synthetic", "private"])
    jobs = [(part, json.loads((folder/"scene.json").read_bytes())["name"], folder)
            for part in ("private", "synthetic") for folder in scenes(part)]
    jobs.extend((case.dataset, case.scene, case.folder) for case in (*holdout.EXERCISES.values(), PAPER))
    jobs.extend((part, name, None) for part, names in INDOOR.items() for name in names)
    jobs.append(("couch", "fixture", None))
    modes = ("default",) if args.variant else MODES
    exe = args.variant or binary("default")
    refs = baseline(args.quantum, modes)
    rows = []
    OUT.mkdir(exist_ok=True, parents=True)
    for mode in modes:
        print("Scoring", mode, args.quantum, flush=True)
        with ThreadPoolExecutor(2) as pool:
            for block in pool.map(lambda job: replay(job, exe, args.quantum, mode, refs), jobs):
                rows.extend(block)
        print(len(rows), "verified", flush=True)
    audit(rows, refs, args.quantum)
    stem = "variant" if args.variant else "surface"
    write(OUT/f"{stem}{args.quantum}.csv", rows)
