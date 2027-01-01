"""Check when a newly learned two-pad setup can invite an alternating test."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from guide_review import parse
from holdout import check_input
from round13 import LAGS, PRIVATE, binary, read, write
from stroke_replay import FOLDERS, controls
from surface_comparison import digest


def jobs(generated):
    baseline = read(Path("eval/r31/surface.csv"))
    standard = read(Path("eval/r31/standard.csv"))
    for q in (64, 32):
        _, inputs = controls(q)
        for scene, sha in sorted(inputs.items()):
            refs = {int(r["lag_ms"]): r["new_trace"] for r in baseline if r["scene"] == scene
                    and r["pattern"] == "constant" and r["mode"] == "vision" and int(r["quantum"]) == q}
            yield "private", scene, q, FOLDERS.get(scene, PRIVATE/scene), sha, refs
        for item in read(Path("eval/r30/two-frozen.csv")):
            scene = item["scene"]
            refs = {int(r["ms"]): r["vision_new_digest"] for r in standard
                    if r["scene"] == scene and int(r["q"]) == q}
            yield "generated", scene, q, generated/scene, item["sha256"], refs


def invitation(profiles, accepted, reviewed, correct, rival):
    if accepted != "6|6" or profiles != 2:
        return "unfinished"
    if rival >= 0:
        return "conflict"
    if reviewed >= 4 and 2*correct <= reviewed:
        return "weak"
    return "neutral"


def run(job, exe):
    kind, scene, q, folder, sha, refs = job
    check_input(folder, sha)
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    rows = []
    with TemporaryDirectory(dir=folder) as scratch:
        proc = subprocess.run([exe, "multi-limb", folder, "--quantum", str(q)], text=True, capture_output=True,
                              env=dict(env, COUCH_TRACE=scratch, COUCH_GUIDE_REVIEW="1"))
        if proc.returncode:
            raise ValueError("Guide replay failed. Local output withheld.")
        reports = parse(proc.stderr)
        trials = [json.loads(line) for line in proc.stdout.splitlines()]
        if [t["lag_ms"] for t in trials] != list(LAGS):
            raise ValueError("Incomplete delay grid")
        for t in trials:
            ms = t["lag_ms"]
            trace = json.loads((Path(scratch)/f"notes-{ms}.json").read_bytes())
            if t["scene"] != scene or digest(trace) != refs[ms]:
                raise ValueError("Changed input or post-guide camera decisions")
            accepted, reviewed, right, uncertain, rival, votes = reports["first", ms, 1]
            if reports["first", ms, 0][1] or t["accepted"] != f'{reports["first", ms, 0][0]}|{accepted}':
                raise ValueError("Unexpected first-pass guide")
            # The camera had only one profile while reviewing the first pad.
            # Observe when the second completes, then check both in later play.
            first, second = [reports["play", ms, i] for i in (0, 1)]
            if (first[0]+second[0], first[1]+second[2], sum(first[1:]+second[1:])) != (
                    t["expected"], t["correct"], t["matched"]):
                raise ValueError("Assignment totals disagree")
            offer = invitation(t["visual_profiles"], t["accepted"], reviewed, right, rival)
            rows.append(dict(kind=kind, scene=scene, q=q, ms=ms, accepted=t["accepted"],
                             profiles=t["visual_profiles"], reviewed=reviewed, right=right,
                             uncertain=uncertain, rival_votes=votes, invitation=offer, matched=t["matched"],
                             first_targets=first[0], first_correct=first[1], second_targets=second[0],
                             second_correct=second[2], trace=refs[ms]))
    check_input(folder, sha)
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inputs", required=True, type=Path, help="Original 15 fingerprinted two-pad exercises")
    parser.add_argument("--exe", type=Path, default=binary("default"))
    parser.add_argument("--out", type=Path, default=Path("build/r32/pair-offer.csv"))
    parser.add_argument("--jobs", type=int, default=3)
    args = parser.parse_args()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(args.jobs) as pool:
        groups = pool.map(lambda task: run(task, args.exe), jobs(args.inputs))
        write(args.out, [row for group in groups for row in group])
