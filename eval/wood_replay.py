"""Recheck the independent wood-on-board exercise with the archived and current evaluators."""
from collections import Counter
from itertools import combinations, product
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

import holdout
from camera_timing import movement, private, prompts, timing
from indoor_errors import take_nearest
from onset_stability import detector, scan
from round13 import PRIVATE, VERSIONS, binary, write
from surface_comparison import digest

WOOD = holdout.Exercise("wood", "wood-walk", PRIVATE/"external/wood-walk",
                        "b1dca6d8ef70420dc7cc9b19f353d0ef715c5246609ceed9ac60a063f0b5a6e0",
                        40, Path("eval/r28/wood64.csv"), fps=round(30000/1001, 6))


def measure(run, q):
    modes = VERSIONS if q == 64 else ("default", "ensemble")
    rows = holdout.collect(modes, WOOD, quantum=q)
    holdout.audit(rows, WOOD, modes)
    refs = {(r["dataset"], r["scene"], r["mode"], r["version"], int(r["lag_ms"])): r for r in rows}
    timing = private(WOOD.dataset, WOOD.folder, q, refs, run)
    return rows, timing


def subsets(run, q, ref):
    """Test all four-of-six guide choices on the same native recording."""
    folder = WOOD.folder
    scene = json.loads((folder/"scene.json").read_bytes())
    frames = np.memmap(folder/"frames.gray", "u1", "r").reshape(-1, scene["height"], scene["width"])
    side = movement(frames, scene["zones"])
    times = np.arange(len(frames))/scene["fps"]
    samples = np.pad(np.fromfile(folder/"mic.f32", "<f4"), (64, 0))
    accepted = prompts(scene, scan(run, samples, scene["rate"], q, .018, 0))
    if list(map(len, accepted)) != [6, 6]:
        raise ValueError("Incomplete guide")
    choices = product(*(combinations(taps, 4) for taps in accepted))
    counts = Counter(timing(side, times, selected)[0] for selected in choices)
    _, _, vote = timing(side, times, accepted)
    with TemporaryDirectory(dir=folder) as scratch:
        subprocess.run([binary("default"), "multi-limb", folder, "--quantum", str(q)],
                       stdout=subprocess.DEVNULL, env=dict(os.environ, COUCH_TRACE=scratch), check=True)
        notes = json.loads((Path(scratch)/"notes-0.json").read_bytes())
    if digest(notes) != ref["trace_sha256"] or len({note["time"] for note in notes}) != len(notes):
        raise ValueError("Expected the original native single-note trace")
    targets = [(m["time"], m["zone"]) for m in scene["labels"]]
    assigned = [take_nearest(targets, n["time"]) for n in notes]
    if None in assigned or sum(n["zone"] == z for n, z in zip(notes, assigned)) != int(ref["correct"]):
        raise ValueError("Native matching differs")
    for shift, frequency in sorted(counts.items()):
        correct = 0
        for n, target in zip(notes, assigned):
            index = vote(n["time"], shift) if shift else None
            zone = scene["zones"][index]["id"] if index is not None else n["zone"]
            correct += zone == target
        yield dict(quantum=q, shift=shift, selections=frequency, correct=correct, emitted=len(notes))


if __name__ == "__main__":
    out = Path("build/r28")
    out.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory() as tmp:
        engine = detector(Path("Sources/DrumDSP"), Path(tmp))
        for q in (64, 32):
            scores, details = measure(engine, q)
            native = next(r for r in scores if r["version"] == "default" and not r["lag_ms"])
            write(out/f"subsets{q}.csv", list(subsets(engine, q, native)))
            write(out/f"wood{q}.csv", scores)
            write(out/f"timingWood{q}.csv", details)
