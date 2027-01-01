"""Compare two offline builds on the same fingerprinted two-pad exercises."""
import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
from dataclasses import replace
from itertools import groupby
import json
from math import ceil
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

import r13_synthetic as sim
from round13 import LAGS, input_digest, read, write
from surface_comparison import digest


def exercise(index):
    """Use one near pad per hand. Feet remain at rest in the renderer."""
    source = sim.ROOMS[index]
    room = replace(source, seed=2901+index, fps=(25, 30, 30, 25, 30)[index])
    rng = np.random.default_rng(room.seed)
    strokes = []
    t = .52

    def strike(side, velocity):
        zone = 1 + side
        x, y, z = sim.CENTERS[zone]
        strokes.append(sim.Stroke(round(t, 6), side, zone, int(velocity),
                                  x+rng.uniform(-.035, .035), y+rng.uniform(-.022, .022), z))

    for side in (0, 1):
        for level in (73, 92, 65, 102, 79, 88):
            strike(side, level)
            t += rng.uniform(.377, .437)
        t += .15
    cut = round(t, 6)
    t += .46
    for gap in (.204, .142, .096):
        previous = None
        for j in range(16):
            if j % 8 == 0:
                strike(0, rng.integers(64, 115))
                strike(1, rng.integers(64, 115))
                t += .06
                previous = None
            else:
                side = 1-previous if previous is not None and gap < .11 else int(rng.integers(2))
                strike(side, rng.integers(54, 115))
                previous = side
                if j % 8 == 7:
                    t += .055
            t += gap*rng.uniform(.95, 1.05)
        t += .27
    return room, strokes, cut, ceil((t+.5)*room.fps)


def render(index, root):
    room, strokes, cut, count = exercise(index)
    # The renderer needs a resting position for the two idle feet. The
    # placeholders never enter the pressure signal, guide or references.
    feet = [sim.Stroke(-100, j, 2+j, 0, *sim.CENTERS[2+j]) for j in (2, 3)]
    camera = sim.Renderer(room, strokes+feet)
    data = dict(name="pair-"+room.name, width=sim.W, height=sim.H, fps=room.fps, rate=sim.RATE,
                zones=camera.camera.zones()[1:3], cut=cut,
                guide=[s.mark() for s in strokes if s.time < cut],
                labels=[s.mark() for s in strokes if s.time >= cut])
    folder = root/data["name"]
    folder.mkdir(exist_ok=True, parents=True)
    sim.pressure(room, strokes, count).tofile(folder/"mic.f32")
    with (folder/"frames.gray").open("wb") as stream:
        for frame in range(count):
            stream.write(camera.frame(frame/room.fps).tobytes())
    (folder/"scene.json").write_text(json.dumps(data, indent=2)+"\n")
    return folder


def run(executable, folder, quantum, directory):
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    env.update(COUCH_TRACE=directory, COUCH_COMPARE_SURFACE="1")
    text = subprocess.check_output([executable, "multi-limb", folder, "--quantum", str(quantum)],
                                   env=env, text=True)
    trials = [json.loads(x) for x in text.splitlines()]
    if [t["lag_ms"] for t in trials] != list(LAGS):
        raise ValueError("Incomplete delay grid")
    return trials


def outcomes(notes, labels):
    """Mirror Swift Score on singles and simultaneous targets, including duplicate emissions."""
    remaining = defaultdict(set)
    for mark in labels:
        remaining[mark["time"]].add(mark["zone"])
    correct = set()
    matched = 0
    for time, events in groupby(notes, key=lambda event: event["time"]):
        def closest():
            return min((t for t, zones in remaining.items() if zones and abs(t-time) <= .035),
                       key=lambda t: (abs(time-t), t), default=None)
        nearest = remaining.get(closest(), set())
        for zone in sorted((e["zone"] for e in events), key=lambda z: (z not in nearest, z)):
            target = closest()
            if target is None:
                continue
            matched += 1
            if zone in remaining[target]:
                remaining[target].remove(zone)
                correct.add((target, zone))
            else:
                remaining[target].remove(min(remaining[target]))
    return matched, correct


def compare(before, after, folder, q, fingerprint, *, cues=None):
    def load(root, path):
        return json.loads((Path(root)/path).read_bytes())

    if input_digest(folder) != fingerprint:
        raise ValueError("Changed synthetic input")
    labels = load(folder, "scene.json")["labels"]
    with TemporaryDirectory(dir=folder) as a, TemporaryDirectory(dir=folder) as b:
        first, second = run(before, folder, q, a), run(after, folder, q, b)
        for old, new in zip(first, second, strict=True):
            ms = old["lag_ms"]
            checks = ("scene", "accepted", "visual_profiles", "expected", "lag_ms", "detected",
                      "matched", "triggers", "onsets_matched", "chords")
            if any(old[k] != new[k] for k in checks):
                raise ValueError("Unpaired calibration or onset timing")
            left, right = [load(root, f"surface-{ms}.json") for root in (a, b)]
            if any(left[k] != right[k] for k in ("profiles", "expected", "emitted", "matched", "triggers",
                                                "chords", "delayed_matched")):
                raise ValueError("Unpaired surface audio")
            row = dict(scene=old["scene"], q=q, ms=ms, accepted=old["accepted"], expected=old["expected"],
                       emitted=old["detected"], matched=old["matched"], chords=old["chords"], complete=old["complete"])
            for prefix, path, x, y in (("vision", f"notes-{ms}.json", old, new),
                                       ("assisted", f"surface-{ms}.notes.json", left, right)):
                before_notes, after_notes = [load(root, path) for root in (a, b)]
                if [(e["time"], e["velocity"]) for e in before_notes] != [
                        (e["time"], e["velocity"]) for e in after_notes]:
                    raise ValueError("Unpaired timing or velocity")
                ma, ca = outcomes(before_notes, labels)
                mb, cb = outcomes(after_notes, labels)
                if (ma, mb, len(ca), len(cb)) != (x["matched"], y["matched"], x["correct"], y["correct"]):
                    raise ValueError("Generated target assignment disagrees with Swift")
                if cues is not None:
                    for number, mark in enumerate(labels, 1):
                        target = mark["time"], mark["zone"]
                        if (target in ca) != (target in cb):
                            cues.append(dict(scene=old["scene"], q=q, ms=ms, mode=prefix, cue=number,
                                             outcome="fixed" if target in cb else "spoiled"))
                row.update({prefix+"_old": x["correct"], prefix+"_candidate": y["correct"],
                            prefix+"_fixed": len(cb-ca), prefix+"_spoiled": len(ca-cb),
                            prefix+"_changes": sum(h != k for h, k in zip(before_notes, after_notes, strict=True)),
                            prefix+"_old_digest": digest(before_notes), prefix+"_new_digest": digest(after_notes)})
                if x["complete"] != y["complete"]:
                    raise ValueError("Chord completion changed")
            row.update(played_old=left["delayed_correct"], played_candidate=right["delayed_correct"])
            yield row
    if input_digest(folder) != fingerprint:
        raise ValueError("Input changed during replay")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", required=True, type=Path)
    parser.add_argument("--after", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--cues", action="store_true", help="List changed target numbers for generated inputs")
    parser.add_argument("--inputs", type=Path, help="Reuse a previously rendered, fingerprinted folder")
    parser.add_argument("--family", choices=("standard", "rebound", "window", "sticking"), default="standard")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    manifests = {"standard": "r30/two", "rebound": "r31/rebound", "window": "r31/window",
                 "sticking": "r33/sticking"}
    frozen = read(Path(f"eval/{manifests[args.family]}-frozen.csv"))
    if args.inputs:
        camera_inputs = [args.inputs / r["scene"] for r in frozen]
    elif args.family == "sticking":
        import sticking_pairs
        camera_inputs = [sticking_pairs.render(i, args.out/"two") for i in range(sticking_pairs.COUNT)]
    elif args.family == "rebound":
        import rebound_pairs
        camera_inputs = [rebound_pairs.render(i, args.out/"two") for i in range(rebound_pairs.COUNT)]
    elif args.family == "window":
        import window_pairs
        camera_inputs = [window_pairs.render(i, args.out/"two") for i in range(window_pairs.COUNT)]
    else:
        from challenging_pairs import render as challenge
        camera_inputs = [render(i, args.out/"two") for i in range(5)]
        camera_inputs += [challenge(i, args.out/"two") for i in range(10)]
    manifest = []
    for folder in camera_inputs:
        scene = json.loads((folder/"scene.json").read_bytes())
        manifest.append(dict(scene=scene["name"], sha256=input_digest(folder), fps=scene["fps"],
                             expected=len(scene["labels"]),
                             frames=(folder/"frames.gray").stat().st_size//(sim.W*sim.H)))
    if [{key:str(value) for key, value in r.items()} for r in manifest] != frozen:
        raise ValueError("Generated input fingerprints changed")
    write(args.out/"two-frozen.csv", manifest)
    jobs = [(folder, q, r["sha256"]) for folder, r in zip(camera_inputs, manifest, strict=True) for q in (64, 32)]

    def score(job):
        cues = []
        rows = list(compare(args.before, args.after, *job, cues=cues if args.cues else None))
        return rows, cues

    with ThreadPoolExecutor(args.jobs) as pool:
        results = list(pool.map(score, jobs))
    write(args.out/"two-paired.csv", [row for group, _ in results for row in group])
    if args.cues:
        with (args.out/"two-cues.csv").open("w") as stream:
            writer = csv.DictWriter(stream, fieldnames=("scene", "q", "ms", "mode", "cue", "outcome"), lineterminator="\n")
            writer.writeheader()
            for _, cues in results:
                writer.writerows(cues)
