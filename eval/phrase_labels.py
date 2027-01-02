"""Can eight fast taps be found afterwards in the saved sound?

Cuts stretches of seven, eight and nine labelled taps out of the nine real
recordings. Only a stretch of eight may get labels, and only if all eight are
within 30 ms. Compares the finder with what the live mic counted. Settings came
from the four round 13 tabletops. The other five were tested once. Needs the
private clips and a release build. Totals only are written.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile

import numpy as np

from guide_offers import TABLETOPS
from round13 import PRIVATE, write
from stroke_replay import FOLDERS

OUT = Path("eval/opus20/labels.csv")
BEFORE, APART, CLEAR, EVEN = 12, 35, 2, 2   # ms, ms, eighth over ninth, longest over shortest gap


def rises(x, rate):
    """Per millisecond, how far the next 5 ms rise above the 12 ms before."""
    n = rate // 1000
    x = np.diff(x, prepend=0)   # a tap starts sharply, its ring does not
    level = np.abs(x[:len(x)//n*n]).reshape(-1, n).max(1)
    return np.array([max(0, level[i:i+5].max() - level[max(0, i-BEFORE):max(1, i-2)].max()) for i in range(len(level))])


def eight(rise):
    """Milliseconds of the eight attacks, or None if they are not clear."""
    found = []
    for i in np.argsort(-rise):
        if rise[i] <= 0 or len(found) == 9:
            break
        if all(abs(i-j) >= APART for j in found):
            found.append(i)
    if len(found) < 8 or len(found) == 9 and rise[found[7]] < CLEAR*rise[found[8]]:
        return None
    times = np.array(sorted(found[:8])) + 1
    gaps = np.diff(times)
    return times if gaps.max() <= EVEN*gaps.min() else None


def stretches(taps):
    """Evenly played stretches, each cut halfway to its neighbours."""
    gaps = np.diff(taps)
    for count in (7, 8, 9):
        for i in range(len(taps)-count+1):
            inside = gaps[i:i+count-1]
            if inside.min() < .045 or inside.max() > 2.5*inside.min():
                continue
            start = taps[i] - (min(.45, gaps[i-1]/2) if i else .45)
            end = taps[i+count-1] + (min(.45, gaps[i+count-1]/2) if i+count < len(taps) else .45)
            yield taps[i:i+count], start, end


def heard(folder):
    """Notes the live mic would have played, at 64 frames."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    with tempfile.TemporaryDirectory() as trace:
        env.update(COUCH_COMPARE_SURFACE="1", COUCH_PAIR_REPLAY="1", COUCH_TRACE=trace)
        subprocess.run([Path(".build/release/couch-drums-eval").resolve(), "multi-limb", folder, "--quantum", "64"],
                       env=env, check=True, capture_output=True)
        return sorted(n["time"] for n in json.loads((Path(trace)/"notes-0.json").read_bytes()))


def study(part, name, folder):
    scene = json.loads((folder/"scene.json").read_bytes())
    rise = rises(np.fromfile(folder/"mic.f32", np.float32), scene["rate"])
    live = heard(folder)
    row = dict(part=part, scene=name, eights=0, others=0, found_right=0, found_wrong=0, live_right=0, live_wrong=0)
    for taps, start, end in stretches([m["time"] for m in scene["labels"]]):
        row["eights" if len(taps) == 8 else "others"] += 1
        found = eight(rise[int(start*1000):int(end*1000)])
        notes = [t for t in live if start <= t <= end]
        for kind, times in (("found", None if found is None else start + found/1000),
                            ("live", notes if len(notes) == 8 else None)):
            if times is not None:
                right = len(taps) == 8 and max(abs(a-b) for a, b in zip(times, taps)) <= .03
                row[f"{kind}_{'right' if right else 'wrong'}"] += 1
    return row


if __name__ == "__main__":
    rows = [study("development", n, PRIVATE/n) for n in TABLETOPS]
    rows += [study("held out", n, f) for n, f in FOLDERS.items()]
    OUT.parent.mkdir(exist_ok=True)
    write(OUT, rows)
    for part in ("development", "held out"):
        print(part, {k: sum(r[k] for r in rows if r["part"] == part) for k in list(rows[0])[2:]})
