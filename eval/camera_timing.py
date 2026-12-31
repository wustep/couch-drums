"""Measure whether earlier movement predicts the pad during calibration and later play."""
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from itertools import groupby
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from greatest_hits import ROOT
import holdout
from indoor_errors import events, take_nearest
from onset_stability import detector, scan
from paper_replay import PAPER
from round11 import HOME, ROSTER, verify_sources
from round13 import LAGS, PRIVATE, VERSIONS, binary, input_digest, read, scenes, write
from surface_comparison import baseline, digest

OUT = Path("build/r27")
STEPS = range(4)
RETURN = holdout.Exercise("return", "paper-return", PRIVATE/"external/paper-return",
                          "a9975d42ad2ddcfe5b5dfeb5867ed9079f2c8a936de7283692efd7262a1beb84",
                          22, Path("eval/r27/return64.csv"), fps=25)


def choose(counts, votes):
    """Require a reversal on both sides. Ties prefer the more recent picture."""
    if len(counts) != 2 or min(counts) < 4 or any(4*x > n for x, n in zip(votes[0], counts)):
        return 0
    fractions = [min(x/n for x, n in zip(pair, counts)) for pair in votes]
    best = max(range(len(fractions)), key=fractions.__getitem__)
    return best if fractions[best] >= .75 else 0


def polygon(pad, w, h):
    if "rect" in pad:
        a, b, x, y = pad["rect"]
        points = [(a,b), (a+x,b), (a+x,b+y), (a,b+y)]
    else:
        points = pad["polygon"]
    yy, xx = np.mgrid[0:h, 0:w]
    X, Y = (xx+.5)/w, (yy+.5)/h
    mask = np.zeros((h, w), dtype=bool)
    for i, (x, y) in enumerate(points):
        a, b = points[i-1]
        if b != y:
            mask ^= ((y > Y) != (b > Y)) & (X < (a-x)*(Y-y)/(b-y)+x)
    if not mask.any():
        raise ValueError("Empty polygon")
    return mask


def movement(frames, zones):
    """Vote from a single preceding frame pair, without smoothing or adjacent labels."""
    h, w = frames.shape[1:]
    masks = [polygon(z, w, h) for z in zones]

    @lru_cache(maxsize=256)
    def side(i):
        if not 0 < i < len(frames):
            return None
        distance = np.maximum(0, np.abs(frames[i].astype(np.int16)-frames[i-1])-9)
        a, b = (distance[m].mean() for m in masks)
        return None if a == b else int(b > a)
    return side


def prompts(scene, onsets):
    """Match the six isolated opportunities and debounce used in learnFromSingles."""
    accepted = [[], []]
    seen = set()
    ids = [z["id"] for z in scene["zones"]]
    for t in onsets:
        if t + .005 >= scene["cut"]:
            break
        mark = min(scene["guide"], key=lambda m: (abs(m["time"]-t), m["time"]))
        if abs(mark["time"]-t) > .035 or mark["time"] in seen:
            continue
        seen.add(mark["time"])
        taps = accepted[ids.index(mark["zone"])]
        if len(taps) < 6 and (not taps or t-taps[-1] > .2):
            taps.append(t)
    return accepted


def indoor_prompts(scene, onsets, end):
    times = [float(r.split()[0]) for r in (ROOT/(scene["stem"]+"_times.txt")).read_text().splitlines()]
    edges = [0] + [(a+b)/2 for a, b in zip(times, times[1:])] + [end]
    accepted = [[], []]
    blocks = [(i, edges[lo-1], edges[hi]) for i, z in enumerate(scene["zones"]) for lo, hi in z["guide"]]
    for t in onsets:
        for i, start, stop in blocks:
            if start <= t and t+.005 <= stop and len(accepted[i]) < 6:
                if not accepted[i] or t-accepted[i][-1] > .2:
                    accepted[i].append(t)
                break
    return accepted


def timing(side, clocks, accepted):
    def vote(t, shift):
        i = np.searchsorted(clocks, t, side="right") - 1
        j = i - shift
        if (j < 1 or clocks[i]-clocks[j] > .15 or t-clocks[i] >= .15
                or not 0 < clocks[j]-clocks[j-1] <= .15):
            return None
        return side(j)
    counts = list(map(len, accepted))
    votes = [[sum(vote(t, shift) == i for t in taps) for i, taps in enumerate(accepted)] for shift in STEPS]
    return choose(counts, votes), votes, vote


def measure(ref, q, accepted, clocks, side, zones, notes, labels):
    ms = int(ref["lag_ms"])
    if digest(notes) != ref["trace_sha256"] or "|".join(str(len(x)) for x in accepted) != ref["accepted"]:
        raise ValueError("Unpaired camera or guide")
    if any(a["time"] > b["time"] for a, b in zip(notes, notes[1:])):
        raise ValueError("Expected ordered events")
    shift, votes, vote = timing(side, clocks + ms/1000, accepted)
    remaining = list(labels)
    correct = fixed = spoiled = changes = matched = 0
    for t, group in groupby(notes, key=lambda e: e["time"]):
        voices = [event["zone"] for event in group]
        # Preserve chords. Match the member nearest to a reference first,
        # like Swift Score. All tapes in this study have single-note labels.
        nearest = min(remaining, key=lambda r: (abs(r[0]-t), r[0]), default=None)
        voices.sort(key=lambda z: (nearest is None or z != nearest[1], z))
        index = vote(t, shift) if shift and len(voices) == 1 else None
        for old in voices:
            new = zones[index]["id"] if index is not None else old
            changes += new != old
            target = take_nearest(remaining, t)
            matched += target is not None
            correct += target == old
            fixed += target == new and target != old
            spoiled += target == old and target != new
    if (len(labels), len(notes), matched, correct) != tuple(int(ref[k]) for k in
            ("expected", "detected", "matched", "correct")):
        raise ValueError("Assignment differs from the Swift scorer")
    return dict(dataset=ref["dataset"], scene=ref["scene"], quantum=q, lag_ms=ms, accepted=ref["accepted"],
                **{f"frame_{j}": "|".join(map(str, row)) for j, row in enumerate(votes)},
                shift=shift, expected=len(labels), emitted=len(notes), matched=matched, original=correct,
                corrected=correct+fixed-spoiled, fixed=fixed, spoiled=spoiled, rerouted=changes,
                vision_trace=ref["trace_sha256"])


def private(part, folder, q, refs, run):
    scene = json.loads((folder/"scene.json").read_bytes())
    name = scene["name"]
    if input_digest(folder) != refs[part, name, "vision", "default", 0]["input_sha256"]:
        raise ValueError("Changed private input")
    pads = scene["zones"]
    frames = np.memmap(folder/"frames.gray", "u1", "r").reshape(-1, scene["height"], scene["width"])
    clocks = np.arange(len(frames))/scene["fps"]
    side = movement(frames, pads)
    samples = np.pad(np.fromfile(folder/"mic.f32", "<f4"), (64, 0))
    accepted = prompts(scene, scan(run, samples, scene["rate"], q, .018, 0))
    labels = [(m["time"], m["zone"]) for m in scene["labels"]]
    rows = []
    with TemporaryDirectory(dir=folder) as scratch:
        subprocess.run([binary("default"), "multi-limb", folder, "--quantum", str(q)], check=True,
                       stdout=subprocess.DEVNULL, env=dict(os.environ, COUCH_TRACE=scratch))
        for ms in LAGS:
            notes = json.loads((Path(scratch)/f"notes-{ms}.json").read_bytes())
            ref = refs[part, name, "vision", "default", ms]
            rows.append(measure(ref, q, accepted, clocks, side, pads, notes, labels))
    return rows


def indoor(part, scene, q, refs, run):
    name, stem = scene["name"], scene["stem"]
    def decode(suffix, flags):
        return subprocess.check_output(["ffmpeg", "-nostdin", "-loglevel", "error", "-i",
                                        ROOT/(stem+suffix), *flags, "-"])
    pcm = np.frombuffer(decode("_mic.wav", ["-vn", "-af", "pan=mono|c0=c0", "-f", "f32le"]), "<f4")
    frames = np.frombuffer(decode("_mic.mp4", ["-an", "-vf", "scale=320:180:flags=area", "-pix_fmt", "gray",
                                                "-f", "rawvideo"]), "u1").reshape(-1, 180, 320)
    onsets = scan(run, np.pad(pcm, (64, 0)), 96000, q, .018, 0)
    accepted = indoor_prompts(scene, onsets, len(pcm)/96000)
    pads = scene["zones"]
    clocks = np.arange(len(frames))*1001/30000
    with TemporaryDirectory() as scratch:
        env = dict(os.environ, COUCH_TRACE=scratch, COUCH_SCENE=name, COUCH_CONFIRM=str(int(part == "confirm")))
        subprocess.run([binary("default"), "scenes", "continuous", "--quantum", str(q)], check=True,
                       stdout=subprocess.DEVNULL, env=env)
        notes = json.loads((Path(scratch)/f"{name}-vision.json").read_bytes())
    labels, _ = events(scene, part)
    return measure(refs[part, name, "vision", "default", 0], q, accepted, clocks,
                   movement(frames, pads), pads, notes, labels)


def references(q):
    refs = {key: row for key, row in baseline(q, ("default",)).items()
            if key[2] == "vision" and key[0] not in ("couch", "synthetic")}
    rows = read(RETURN.ledger.with_name(f"return{q}.csv"))
    holdout.audit(rows, RETURN, VERSIONS if q == 64 else ("default", "ensemble"))
    for row in rows:
        if row["version"] == "default":
            refs[RETURN.dataset, RETURN.scene, "vision", "default", int(row["lag_ms"])] = row
    return refs


def audit(rows, q):
    refs = references(q)
    for row in rows:
        key = row["dataset"], row["scene"], "vision", "default", int(row["lag_ms"])
        ref = refs.pop(key, None)
        if ref is None or int(row["quantum"]) != q:
            raise ValueError("Duplicate or unpaired condition")
        if (row["vision_trace"] != ref["trace_sha256"] or row["accepted"] != ref["accepted"]
                or any(int(row[a]) != int(ref[b]) for a, b in
                       (("original", "correct"), ("emitted", "detected"), ("expected", "expected"),
                        ("matched", "matched")))):
            raise ValueError("Changed visual baseline")
        counts = list(map(int, row["accepted"].split("|")))
        votes = [list(map(int, row[f"frame_{j}"].split("|"))) for j in STEPS]
        if (len(counts) != 2 or any(len(pair) != 2 or any(not 0 <= n <= m for n, m in zip(pair, counts))
                                    for pair in votes) or int(row["shift"]) != choose(counts, votes)):
            raise ValueError("Invalid selection from guide")
        before, after, fixed, spoiled, swaps, matched, emitted = (
            int(row[k]) for k in ("original", "corrected", "fixed", "spoiled", "rerouted", "matched", "emitted"))
        if not (0 <= after == before+fixed-spoiled <= matched and 0 <= fixed <= matched-before
                and 0 <= spoiled <= before and fixed+spoiled <= swaps <= emitted
                and (int(row["shift"]) or swaps == 0)):
            raise ValueError("Invalid camera result")
    if refs:
        raise ValueError("Missing camera conditions")


def collect(q, run):
    modes = VERSIONS if q == 64 else ("default", "ensemble")
    later = holdout.collect(modes, RETURN, quantum=q)
    holdout.audit(later, RETURN, modes)
    write(OUT/f"return{q}.csv", later)
    if read(OUT/f"return{q}.csv") != read(RETURN.ledger.with_name(f"return{q}.csv")):
        raise ValueError("Changed return passage")
    refs = references(q)
    rows = []
    cases = [(c.dataset, c.folder) for c in (PAPER, holdout.PEN, holdout.TILE)]
    cases += [("private", folder) for folder in scenes("private")]
    cases.append((RETURN.dataset, RETURN.folder))
    for part, folder in cases:
        rows.extend(private(part, folder, q, refs, run))
    for part, records in (("all", ROSTER), ("confirm", HOME)):
        verify_sources(part == "confirm")
        rows.extend(indoor(part, scene, q, refs, run) for scene in records)
    audit(rows, q)
    write(OUT/f"timing{q}.csv", rows)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as scratch:
        run = detector(Path("Sources/DrumDSP"), Path(scratch))
        with ThreadPoolExecutor(2) as pool:
            list(pool.map(lambda q: collect(q, run), (64, 32)))
