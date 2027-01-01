"""Replay fixed calibration followed by paired mic callbacks, without hardware or note routing.

Run after check_replay.py at both buffer sizes. Private inputs stay local. Only
counts, anonymous take IDs and the public IDs of generated cases leave this process.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from attack_controls import controls, left_pcm
from camera_timing import PAPER, RETURN, indoor_prompts, polygon
from check_scrapes import audit
from greatest_hits import ROOT
from holdout import PEN, TILE
from indoor_errors import events
import mic_comparison
import onset_stability
from round11 import HOME, ROSTER, verify_sources
from round13 import input_digest, read, scenes, write
from wood_replay import WOOD

USUAL, TRIAL = .018, .036


def approach_times(scene, folder):
    """Mirror the motion hints that allow a soft attack through a learned floor."""
    if folder:
        h, w, fps = scene["height"], scene["width"], scene["fps"]
        frames = np.memmap(folder/"frames.gray", "u1", "r").reshape(-1, h, w)
    else:
        h, w, fps = 180, 320, 30000/1001
        raw = subprocess.check_output([
            "ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1", "-filter_threads", "1",
            "-i", ROOT/(scene["stem"]+"_mic.mp4"), "-an", "-vf", "scale=320:180:flags=area",
            "-pix_fmt", "gray", "-f", "rawvideo", "-"])
        frames = np.frombuffer(raw, "u1").reshape(-1, h, w)
    masks = [polygon(zone, w, h) for zone in scene["zones"]]
    xy = np.ix_((np.arange(1, 10, 2)*h)//10, (np.arange(1, 10, 2)*w)//10)
    previous = np.zeros(len(masks))
    stamps = []
    for i in range(1, len(frames)):
        change = frames[i].astype("i2") - frames[i-1]
        shift = np.median(change[xy])
        if abs(shift) >= 5:
            change -= int(shift)
        motion = np.maximum(0, np.abs(change)-9)
        power = np.array([motion[mask].mean() for mask in masks])
        if np.any(power > np.maximum(10, 1.5*previous)):
            stamps.append(i/fps)
        previous = power
    return np.array(stamps, dtype="f8")


def acquire(scene, times, cut):
    """Debounce six isolated guide hits per pad before the paired trial starts."""
    ids = [zone["id"] for zone in scene["zones"]]
    accepted = [[] for _ in ids]
    groups, used = defaultdict(list), set()
    for item in scene["guide"]:
        groups[item["time"]].append(item["zone"])
    for t in times:
        if t + .005 >= cut:
            break
        mark = min(groups, key=lambda u: (abs(u-t), u))
        if abs(mark-t) > .035 or mark in used or len(groups[mark]) != 1:
            continue
        used.add(mark)
        taps = accepted[ids.index(groups[mark][0])]
        if len(taps) < 6 and (not taps or t-taps[-1] > .2):
            taps.append(t)
    return accepted


def strike_floor(levels, pcm, rate, threshold):
    def rms(t):
        start = round(t*rate)
        block = pcm[start:start+round(.005*rate)]
        return min(1, np.sqrt(np.cumsum(block*block, dtype="f4")[-1]/np.float32(len(block))))
    medians = [np.median([rms(t) for t in side]) for side in levels if len(side) == 6]
    floor = np.float32(2/3)*min(medians) if medians else np.float32(0)
    return min(np.float32(2*threshold), floor) if len(medians) < len(levels) else floor


def references(root):
    rows = {}
    for q in (64, 32):
        replay = root/("replay" if q == 64 else "replay32")
        paths = [replay/(part+".csv") for part in ("scores", "holdout", "tile")]
        paths += [Path("eval")/(part+str(q)+".csv") for part in ("r26/paper", "r27/return", "r28/wood")]
        for path in paths:
            for row in read(path):
                if int(row["lag_ms"]) == 0 and row["mode"] == "vision" and row["version"] == "default":
                    rows[q, row["scene"]] = row
        for part in ("all", "confirm"):
            for row in read(next(replay.glob("*default-"+part+".csv"))):
                if row["mode"] == "vision" and row["span"] == "full":
                    rows[q, row["scene"]].update(start=row["start"], end=row["end"])
    return rows


def jobs(ref):
    sessions, take = {}, Counter()
    for part, name, rate, pcm, marks, cut, end in onset_stability.exercise_inputs():
        if part not in ("field", "rolls"):
            break
        take[part] += 1
        session = sessions.setdefault(name[:19], len(sessions)+1) if part == "field" else 0
        yield part, f"{part}{take[part]:02}", session, None, None, rate, pcm, marks, cut, end
    if len(sessions) != 15:
        raise ValueError("Field session count changed")

    cases = [(part, scenes(part)) for part in ("private", "synthetic")]
    cases += [(c.dataset, [c.folder]) for c in (PEN, TILE, PAPER, RETURN, WOOD)]
    for part, folders in cases:
        for folder in folders:
            scene = json.loads((folder/"scene.json").read_bytes())
            pcm = np.memmap(folder/"mic.f32", dtype="<f4", mode="r")
            if input_digest(folder) != ref[64, scene["name"]]["input_sha256"]:
                raise ValueError("Input fingerprint changed")
            marks = [(t, "hit") for t in sorted({m["time"] for m in scene["labels"]})]
            take[part] += 1
            rate = scene["rate"]
            yield part, f"{part}{take[part]:02}", 0, scene, folder, rate, pcm, marks, scene["cut"], len(pcm)/rate

    for part, roster in (("all", ROSTER), ("confirm", HOME)):
        verify_sources(part == "confirm")
        for scene in roster:
            row = ref[64, scene["name"]]
            pcm = left_pcm((ROOT/(scene["stem"]+"_mic.wav")).read_bytes(), 2, 96000)
            cut, end = float(row["start"]), float(row["end"])
            if abs(len(pcm)/96000-end) >= .0001:
                raise ValueError("Unexpected indoor duration")
            targets, others = events(scene, part)
            kinds = {"scrape": "scratch", "other": "None", "bounce": "bounce", "noise": "noise"}
            marks = sorted([(t, "hit") for t, _ in targets] + [(t, kinds[k]) for t, k in others if cut <= t < end])
            yield "indoor-"+part, scene["name"], 0, scene, None, 96000, pcm, marks, cut, end

    for name, pcm, stamps in controls():
        yield "generated-control", name, 0, None, None, 48000, pcm, [(t, "hit") for t in stamps], 0, len(pcm)/48000


def labels_at(marks, times, indoor=False):
    """Chronological one-to-one assignment. Only indoor scoring prioritizes targets."""
    targets = np.array([t for t, _ in marks])
    assigned = np.full(len(marks), np.nan, dtype="f8")
    for t in times:
        lo, hi = np.searchsorted(targets, (t-.035000001, t+.035000001))
        i = min((j for j in range(lo, hi) if np.isnan(assigned[j])),
                key=lambda j: (indoor and marks[j][1] != "hit", abs(targets[j]-t), j), default=None)
        if i is not None and abs(t-targets[i]) <= .035+1e-12:
            assigned[i] = t
    return assigned


def scored(marks, both, indoor):
    a, b = [labels_at(marks, times, indoor) for times in both]
    old, new = ~np.isnan(a), ~np.isnan(b)
    kinds = np.array([k for _, k in marks], dtype=str)
    counts = dict(takes=1, usual_emitted=len(both[0]), trial_emitted=len(both[1]),
                  usual_outside_or_repeat=len(both[0])-int(old.sum()),
                  trial_outside_or_repeat=len(both[1])-int(new.sum()))
    for kind, name in (("hit", "hit"), ("scratch", "scrape"), ("None", "other"), ("bounce", "bounce"), ("noise", "noise")):
        mask = kinds == kind
        counts[name] = int(mask.sum())
        for postfix, assigned in (("usual", old), ("trial", new), ("new", new & ~old),
                                  ("lost", old & ~new), ("retimed", old & new & (a != b))):
            counts[name+"_"+postfix] = int((assigned & mask).sum())
    fewer = counts["scrape_usual"] > counts["scrape_trial"]
    counts["fewer_scrape"] = int(fewer)
    counts["fewer_scrape_loses_hit"] = int(fewer and counts["hit_lost"] > 0)
    counts["fewer_scrape_preserves_hits"] = int(fewer and counts["hit_lost"] == 0)
    stable = all(counts[k+"_"+s] == 0 for k in ("hit", "other", "bounce", "noise") for s in ("new", "lost"))
    counts["only_scrape_counts_change"] = int(fewer and not counts["scrape_new"] and stable and
                                             counts["usual_outside_or_repeat"] == counts["trial_outside_or_repeat"])
    return counts


def compare(job, ref, run, guide):
    part, name, session, scene, folder, rate, pcm, marks, cut, end = job
    indoor = part.startswith("indoor-")
    approaches = None
    if end-len(pcm)/rate >= .5/rate:
        raise ValueError("Requested audio exceeds recording")
    end = min(end, len(pcm)/rate)
    for q in (64, 32):
        def row(mode, both):
            return dict(dataset=part, take=name, field_session=session, quantum=q, mode=mode,
                        **scored(marks, both, indoor))
        raw = mic_comparison.compare(run, pcm, rate, q, cut, end, TRIAL)
        yield row("raw", raw)
        if scene is None:
            continue
        times = onset_stability.scan(guide, np.pad(pcm, (64, 0)), rate, q, USUAL, 0)
        if not np.array_equal(times[(times >= cut) & (times < end)], raw[0]):
            raise ValueError("The guide detector disagrees with the ordinary callback")
        sides = indoor_prompts(scene, times, end) if indoor else acquire(scene, times, cut)
        official = ref[q, scene["name"]]
        if (any(t >= cut for side in sides for t in side)
                or "|".join(str(len(side)) for side in sides) != official["accepted"]):
            raise ValueError("Guide observations changed")
        floors = [strike_floor(sides, pcm, rate, threshold) for threshold in (USUAL, TRIAL)]
        if max(floors) > TRIAL and approaches is None:
            approaches = approach_times(scene, folder)
        hints = () if approaches is None else approaches
        guided = row("guided", mic_comparison.compare(run, pcm, rate, q, cut, end, TRIAL, *floors, hints))
        if (guided["usual_emitted"] != int(official["triggers"])
                or guided["hit_usual"] != int(official["onsets_matched"])):
            raise ValueError("Ordinary arm differs from native Swift replay")
        yield guided


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--replays", type=Path, required=True)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    ref = references(args.replays)
    src = Path("Sources/DrumDSP")
    with TemporaryDirectory() as tmp:
        run = mic_comparison.detector(src, Path(tmp))
        guide = onset_stability.detector(src, Path(tmp))
        rows = [r for job in jobs(ref) for r in compare(job, ref, run, guide)]
    audit(rows)
    write(args.out, rows)
    print(f"{len(rows)} verified pairs")


if __name__ == "__main__":
    main()
