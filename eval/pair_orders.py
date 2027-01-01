"""Compare guide-selected motion on later repeats and switches. No live check is inferred."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from itertools import groupby
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from camera_timing import prompts
from holdout import check_input
from onset_stability import detector, scan
from pair_replay import verify_selection, verify_shared_prefix
from round13 import LAGS, PRIVATE, binary, read, write
from stroke_replay import FOLDERS, controls
from surface_comparison import digest
from two_pad_replay import outcomes

# These are the same public aliases and input fingerprints as the source ledgers.
FAMILIES = {"standard": "r30/two", "rebound": "r31/rebound", "window": "r31/window", "sticking": "r33/sticking"}


def jobs(args):
    verify_shared_prefix()
    refs = {(r["scene"], int(r["quantum"]), int(r["lag_ms"])): (r, r["after"], r["new_trace"])
            for r in read(Path("eval/r31/surface.csv")) if r["mode"] == "vision" and r["pattern"] == "constant"}
    for name, sha in sorted(controls(64)[1].items()):
        yield "private", name, FOLDERS.get(name, PRIVATE/name), sha, refs
    for group, roster in FAMILIES.items():
        refs = {(r["scene"], int(r["q"]), int(r["ms"])): (r, r["vision_candidate"], r["vision_new_digest"])
                for r in read(Path(f"eval/r33/{group}.csv"))}
        for r in read(Path(f"eval/{roster}-frozen.csv")):
            yield group, r["scene"], getattr(args, group)/r["scene"], r["sha256"], refs


def windows(labels):
    """Count contiguous eight-single windows in either orientation, without resampling."""
    groups = [(t, [m["zone"] for m in g]) for t, g in groupby(sorted(labels, key=lambda m: m["time"]),
                                                             key=lambda m: m["time"])]
    order, samples = {}, Counter()
    for i, (t, voices) in enumerate(groups):
        single = len(voices) == 1 and i > 0 and len(groups[i-1][1]) == 1
        order[t] = ("repeat" if voices == groups[i-1][1] else "switch") if single else "other"
        run = groups[i:i+8]
        if len(run) == 8 and all(len(v) == 1 for _, v in run):
            samples["runs"] += 1
            word = "".join("A" if side == voices else "B" for _, side in run)
            samples[word] += 1
            offsets = [time - j*.8 for j, (time, _) in enumerate(run)]
            samples["cadence"] += max(offsets)-min(offsets) <= .6 + 1e-9
    return order, {k: samples[k] for k in ("runs", "ABABABAB", "ABABAABB", "cadence")}


def compare(labels, order, raw, earlier, review):
    if [(n["time"], n["velocity"]) for n in raw] != [(n["time"], n["velocity"]) for n in earlier]:
        raise ValueError("Changed trigger timing or velocity")
    matched, before = outcomes(raw, labels)
    total, after = outcomes(earlier, labels)
    if (matched != total or (len(after), len(after-before), len(before-after)) !=
            tuple(review[k] for k in ("corrected", "fixed", "spoiled"))):
        raise ValueError("Transition result disagrees with Swift")
    # Timing assignments depend only on remaining capacity at each reference
    # time. Chord voices share the same category, regardless of their order.
    remaining = Counter(r["time"] for r in labels)
    timed = Counter()
    for hit in raw:
        t = hit["time"]
        nearest = min((x for x in remaining if remaining[x] and abs(x-t) <= .035),
                      key=lambda x: (abs(x-t), x), default=None)
        if nearest is not None:
            timed[order[nearest]] += 1
            remaining[nearest] -= 1
    if sum(timed.values()) != matched:
        raise ValueError("Inconsistent timing assignments")
    fields = dict(expected=len(labels), emitted=len(raw), matched=matched, ordinary=len(before),
                  earlier=len(after), fixed=len(after-before), spoiled=len(before-after))
    for group in ("repeat", "switch", "other"):
        keys = {(m["time"], m["zone"]) for m in labels if order[m["time"]] == group}
        for field, n in (("targets", len(keys)), ("matched", timed[group]), ("ordinary", len(keys & before)),
                         ("earlier", len(keys & after)), ("fixed", len(keys & (after-before))),
                         ("spoiled", len(keys & (before-after)))):
            fields[group+"_"+field] = n
    return fields


def replay(exe, folder, q, chords):
    # pair-delivery emits both note lists but accepts only single targets.
    # Every frozen passage with chords keeps ordinary timing at every delay.
    cmd = ["multi-limb", folder] if chords else ["pair-delivery", folder, "constant", "0"]
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    with TemporaryDirectory() as root:
        proc = subprocess.run([exe, *cmd, "--quantum", str(q)], capture_output=True,
                              env=dict(env, COUCH_TRACE=root, COUCH_PAIR_REPLAY="1"))
        if proc.returncode:
            raise ValueError("Replay failed. Local output withheld.")
        trials = [json.loads(s) for s in proc.stdout.splitlines()]
        if [r["lag_ms"] for r in trials] != list(LAGS):
            raise ValueError("Incomplete camera delay grid")
        for r in trials:
            ms = r["lag_ms"]
            if chords:
                review = r["pair"]
                if review["shift"] or review["rerouted"]:
                    raise ValueError("A chord exercise now needs a paired trace")
                raw = earlier = json.loads((Path(root)/f"notes-{ms}.json").read_bytes())
                score = r["detected"], r["correct"]
            else:
                review = r
                raw, earlier = json.loads((Path(root)/f"delivery-{ms}.json").read_bytes())
                score = r["emitted"], r["original"]
            verify_selection(review, r["accepted"])
            yield r, review, raw, earlier, score


def measure(job, exe, detect):
    family, name, folder, sha, refs = job
    check_input(folder, sha)
    spec = json.loads((folder/"scene.json").read_bytes())
    if len({m["time"] for m in spec["guide"]}) != len(spec["guide"]):
        raise ValueError("Expected single-contact guide")
    labels = spec["labels"]
    order, support = windows(labels)
    _, guide = windows(spec["guide"])
    samples = np.pad(np.fromfile(folder/"mic.f32", "<f4"), (64, 0))
    rows = []
    for q in (64, 32):
        # Use the accepted crossing order, not simply the first eight annotations.
        taps = prompts(spec, scan(detect, samples, spec["rate"], q, .018, 0))
        prefix = sorted((t, side) for side, group in enumerate(taps) for t in group[:4])
        repeats = sum(x[1] == y[1] for x, y in zip(prefix, prefix[1:]))
        for r, review, raw, earlier, score in replay(exe, folder, q, len(order) < len(labels)):
            ms = r["lag_ms"]
            ref, correct, trace = refs[name, q, ms]
            accepted = "|".join(str(len(x)) for x in taps)
            if (r["scene"] != name or accepted != ref["accepted"] or r["accepted"] != accepted
                    or digest(raw) != trace or r["expected"] != int(ref["expected"])
                    or r["matched"] != int(ref["matched"]) or score != (int(ref["emitted"]), int(correct))):
                raise ValueError("Changed guide, baseline score or event fingerprint")
            fields = compare(labels, order, raw, earlier, review)
            if (fields["expected"], fields["matched"], fields["emitted"], fields["ordinary"]) != (
                    r["expected"], r["matched"], *score):
                raise ValueError("Different ordinary assignment")
            rows.append(dict(family=family, scene=name, q=q, ms=ms, accepted=accepted,
                             prefix_repeats=repeats, prefix_switches=max(0, len(prefix)-1)-repeats,
                             **{k: review[k] for k in ("used", "eligible", "reversed", "frame_0", "frame_1",
                                                       "frame_2", "frame_3", "shift", "rerouted")}, **fields))
    check_input(folder, sha)
    return dict(family=family, scene=name, **support, **{"guide_"+k: v for k, v in guide.items()}), rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for family in FAMILIES:
        parser.add_argument("--"+family, type=Path, required=True)
    parser.add_argument("--exe", type=Path, default=binary("default"))
    parser.add_argument("--out", type=Path, default=Path("build/r35"))
    parser.add_argument("--jobs", type=int, default=1)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    support, scores = [], []
    with TemporaryDirectory() as root, ThreadPoolExecutor(args.jobs) as pool:
        detect = detector(Path("Sources/DrumDSP"), Path(root))
        results = pool.map(lambda job: measure(job, args.exe, detect), jobs(args))
        for coverage, rows in results:
            support.append(coverage)
            scores.extend(rows)
    if len(support) != 83 or len({(r["scene"], r["q"], r["ms"]) for r in scores}) != 664:
        raise ValueError("Duplicate or missing exercises")
    write(args.out/"orders.csv", scores)
    write(args.out/"order-support.csv", support)


if __name__ == "__main__":
    main()
