"""Count paired mic time shifts and first responses, never routed notes.

Run from the repository root with the R40 input files and native replay ledgers
    python3 -B eval/r45/attack_guard.py --replays build/astra44 build/astra45-mic/guard.csv
    cmp eval/r45/guard.csv build/astra45-mic/guard.csv

All assigned taps use R40's one-to-one ±35 ms rule. For the wider comparison
require complete ±300 ms windows with no other intended tap within 600 ms.
Scrapes and unclassified sounds stay in those windows. The labels are sparse.
These are isolated opportunities, not actual trials or proof of attack identity.
"""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from itertools import islice
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

import numpy as np

EVAL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(EVAL))
import mic_comparison as mic
import onset_stability as onset
import scrape_replay as scrape
from round13 import read, write

LIMIT = .005 + 1e-9  # MicComparison.issue allows 1 ns for floating point.
RADIUS = .300


def first(times, center):
    i = np.searchsorted(times, center - RADIUS)
    return times[i] if i < len(times) and times[i] <= center + RADIUS else None


def measure(marks, streams, cut, end, indoor=False):
    """Keep both directions of change. A later substitute may be unlabeled."""
    assigned = [scrape.labels_at(marks, ts, indoor) for ts in streams]
    ids = [i for i, (_, kind) in enumerate(marks) if kind == "hit"]
    c = Counter(taps=len(ids), usual=0, trial=0, both=0, moved=0, lost=0, gained=0,
                isolated=0, wide_both=0, wide_moved=0, late=0, early=0, still_present=0, now_on_target=0)
    for j, i in enumerate(ids):
        t = marks[i][0]
        a, b = (row[i] for row in assigned)
        old, new = np.isfinite(a), np.isfinite(b)
        c["usual"] += int(old)
        c["trial"] += int(new)
        c["both"] += int(old and new)
        c["moved"] += int(old and new and abs(a-b) > LIMIT)
        c["lost"] += int(old and not new)
        c["gained"] += int(new and not old)
        # Treat touching windows as overlapping, including decimal roundoff.
        if (t - RADIUS < cut or t + RADIUS >= end
                or (j and t - marks[ids[j-1]][0] <= 2*RADIUS + 1e-12)
                or (j+1 < len(ids) and marks[ids[j+1]][0] - t <= 2*RADIUS + 1e-12)):
            continue
        c["isolated"] += 1
        x, y = (first(ts, t) for ts in streams)
        if x is None or y is None:
            continue
        c["wide_both"] += 1
        if abs(x-y) <= LIMIT:
            continue
        c["wide_moved"] += 1
        # Usual first was assigned to this tap. Trial lost that assignment,
        # yet a response outside the narrow window occupies the same cue.
        if x == a and not new:
            c["late"] += int(y > t + .035)
            c["early"] += int(y < t - .035)
        # These can overlap. An earlier extra can precede the same attack,
        # or replacing an off-target first response can improve timing.
        c["still_present"] += int(np.any(np.abs(streams[1] - x) <= LIMIT))
        c["now_on_target"] += int(x != a and y == b)
    return c


def replay(job, refs, callback, guide):
    part, name, session, scene, folder, rate, pcm, marks, cut, end = job
    indoor = part.startswith("indoor-")
    if end - len(pcm)/rate >= .5/rate:
        raise ValueError("Incomplete input")
    end = min(end, len(pcm)/rate)
    hints = None
    for q in (64, 32):
        modes = {"raw": (0, 0)}
        if scene is not None:
            times = onset.scan(guide, np.pad(pcm, (64, 0)), rate, q, mic.USUAL, 0)
            sides = scrape.indoor_prompts(scene, times, end) if indoor else scrape.acquire(scene, times, cut)
            ref = refs[q, scene["name"]]
            if (any(t >= cut for side in sides for t in side)
                    or "|".join(str(len(side)) for side in sides) != ref["accepted"]):
                raise ValueError("Guide changed")
            modes["guided"] = tuple(scrape.strike_floor(sides, pcm, rate, t) for t in (mic.USUAL, mic.HIGH))
            if max(modes["guided"]) > 2*mic.USUAL and hints is None:
                hints = scrape.approach_times(scene, folder)
        for mode, (floor, less) in modes.items():
            approaches = hints if mode == "guided" and hints is not None else ()
            # Setup.strikeFloor halves both the guide and the partial-kit cap
            # at .009. The existing R40 helper handles .018 and .036.
            for trial, other in ((mic.LOW, floor/2), (mic.HIGH, less)):
                streams = mic.compare(callback, pcm, rate, q, cut, end, trial, floor, other, approaches)
                if trial == mic.LOW:
                    normal = streams[0]
                elif not np.array_equal(normal, streams[0]):
                    raise ValueError("Ordinary input changed between directions")
                detail = scrape.scored(marks, streams, indoor)
                if mode == "guided" and (detail["usual_emitted"] != int(ref["triggers"])
                                          or detail["hit_usual"] != int(ref["onsets_matched"])):
                    raise ValueError("Ordinary guided run changed")
                counts = measure(marks, streams, cut, end, indoor)
                if (counts["usual"], counts["trial"], counts["lost"], counts["gained"]) != tuple(
                        detail["hit" + suffix] for suffix in ("_usual", "_trial", "_lost", "_new")):
                    raise ValueError("Tap assignments disagree")
                yield (part, mode, q, trial), (name, session), detail, counts


def collect(refs, callback, guide):
    old = {(r["dataset"], r["mode"], int(r["quantum"]), r["take"], int(r["field_session"])): r
           for r in read(EVAL / "r40/mic.csv")}
    totals, raw = defaultdict(Counter), defaultdict(Counter)

    def run(job):
        return list(replay(job, refs, callback, guide))

    jobs = scrape.jobs(refs)
    with ThreadPoolExecutor(max_workers=2) as pool:
        while batch := list(islice(jobs, 2)):
            for result in pool.map(run, batch):
                for key, take, detail, counts in result:
                    part, mode, q, trial = key
                    if trial == mic.HIGH:
                        prior = old.pop((part, mode, q, *take))
                        if any(int(prior[k]) != v for k, v in detail.items()):
                            raise ValueError("R40 per-take counts changed")
                    if mode == "raw":
                        raw[part, q, trial].update(detail)
                    totals[key].update(counts)
                    totals[key]["takes"] += 1
    if old or sum(c["takes"] for c in totals.values()) != 408:
        raise ValueError("Missing R40 inputs")
    for ref in read(EVAL / "r34/comparison.csv"):
        c = raw[ref["dataset"], int(ref["quantum"]), float(ref["trial"])]
        if any(c[k] != int(v) for k, v in ref.items() if k not in ("dataset", "quantum", "usual", "trial")):
            raise ValueError("R34 aggregate changed")
    return [dict(dataset=part, mode=mode, q=q, threshold=trial, **counts)
            for (part, mode, q, trial), counts in totals.items()]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--replays", required=True, type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    src = Path("Sources/DrumDSP")
    with TemporaryDirectory(dir=args.out.parent) as tmp:
        rows = collect(scrape.references(args.replays), mic.detector(src, Path(tmp)), onset.detector(src, Path(tmp)))
    write(args.out, rows)
    print("Verified 408 paired comparisons, including R34 and R40 counts.")
