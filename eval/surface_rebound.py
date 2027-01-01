"""Pair visual and optional acoustic decisions against the same real onsets and frames."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from itertools import product
import json
from pathlib import Path

from holdout import check_input
from pair_delivery import PATTERNS, PREFIX
from pair_replay import verify_selection
from round13 import LAGS, PRIVATE, binary, read, write
from stroke_replay import FOLDERS, STRESS, capture, controls, paired
from surface_comparison import digest


def grid():
    for q in (64, 32):
        _, inputs = controls(q)
        for scene in sorted(inputs):
            yield q, scene, inputs[scene], None
        for scene, schedule in product(STRESS, PATTERNS[1:]):
            yield q, scene, inputs[scene], schedule


def refs():
    fixed = {(int(r["quantum"]), r["scene"], int(r["lag_ms"]), r["mode"]): r
             for r in read(Path("eval/r30/fixed.csv"))}
    delivery = {(int(r["quantum"]), r["scene"], r["pattern"], int(r["phase"]), int(r["lag_ms"]), r["mode"]): r
                for r in read(Path("eval/r30/delivery.csv"))}
    return fixed, delivery


def compare(task, builds):
    q, scene, fingerprint, schedule = task
    folder = FOLDERS.get(scene, PRIVATE/scene)
    check_input(folder, fingerprint)
    labels = json.loads((folder/"scene.json").read_bytes())["labels"]
    targets = [(m["time"], m["zone"]) for m in labels]
    if len({t for t, _ in targets}) != len(targets):
        raise ValueError("Unexpected simultaneous references")
    a, b = [capture(exe, folder, q, schedule, surface=True) for exe in builds]
    check_input(folder, fingerprint)
    pattern, phase = schedule or PATTERNS[0]
    rows = []
    for x, y in zip(a, b, strict=True):
        ms = x["lag_ms"]
        if x["scene"] != scene or x["expected"] != len(targets):
            raise ValueError("Unpaired take")
        keys = ("scene", "expected", "lag_ms", "accepted", "matched")
        if schedule:
            if (x["pattern"], x["phase"], x["quantum"]) != (pattern, phase, q):
                raise ValueError("Wrong camera schedule")
            keys += (*PREFIX, "quantum", "pattern", "phase", "emitted", "dropped")
            for r in (x, y):
                verify_selection(r, r["accepted"])
        else:
            keys += ("visual_profiles", "detected", "triggers", "onsets_matched", "chords", "complete")
            if any(x["pair"][k] != y["pair"][k] for k in PREFIX if k != "accepted"):
                raise ValueError("Changed guide review")
        if any(x[k] != y[k] for k in keys):
            raise ValueError("Unpaired camera deadlines, calibration or counts")
        left, right = x["surface"], y["surface"]
        if any(left[k] != right[k] for k in left if k not in
               ("vision", "correct", "delayed_correct", "fixed", "spoiled", "rerouted")):
            raise ValueError("Unpaired acoustic onset, guide, delay or chord")

        def record(mode, field, old, new, count, matched, prior, current, *, delayed=False):
            raw = paired(x[field], y[field], targets, count, matched, prior, current)
            played = raw
            if delayed:
                def shift(notes):
                    return [dict(note, time=note["time"]+0.005) for note in notes]
                played = paired(shift(x[field]), shift(y[field]), targets, count, old["delayed_matched"],
                                old["delayed_correct"], new["delayed_correct"])
            rows.append(dict(scene=scene, quantum=q, pattern=pattern, phase=phase, lag_ms=ms, mode=mode,
                             expected=len(targets), accepted=x["accepted"], **raw, played_matched=played["matched"],
                             played_before=played["before"], played_after=played["after"],
                             played_fixed=played["fixed"], played_spoiled=played["spoiled"],
                             old_trace=digest(x[field]), new_trace=digest(y[field])))

        count = x["emitted" if schedule else "detected"]
        if (left["vision"], right["vision"]) != (x["original" if schedule else "correct"],
                                                y["original" if schedule else "correct"]):
            raise ValueError("Acoustic run used a different vision baseline")
        record("vision", "notes", x, y, count, x["matched"], left["vision"], right["vision"])
        if schedule:
            record("earlier", "earlier", x, y, count, x["matched"], x["corrected"], y["corrected"])
        record("assisted", "assisted", left, right, left["emitted"], left["matched"],
               left["correct"], right["correct"], delayed=bool(left["active"]))
    return rows


def audit(rows):
    fixed, delivery = refs()
    expected = {(q, scene, *(schedule or PATTERNS[0]), ms, mode)
                for q, scene, _, schedule in grid() for ms in LAGS
                for mode in (("vision", "earlier", "assisted") if schedule else ("vision", "assisted"))}
    for r in rows:
        key = q, scene, pattern, phase, ms, mode = (int(r["quantum"]), r["scene"], r["pattern"],
                                                   int(r["phase"]), int(r["lag_ms"]), r["mode"])
        if key not in expected:
            raise ValueError("Duplicate or unpaired camera condition")
        expected.remove(key)
        if pattern == "constant" or mode != "assisted":
            ref = fixed[q, scene, ms, mode] if pattern == "constant" else delivery[key]
            if (any(str(r[k]) != ref[k] for k in ("expected", "accepted", "emitted", "matched"))
                    or str(r["before"]) != ref["after"]):
                raise ValueError("Changed reference score")
            if pattern == "constant" and (r["old_trace"] != ref["new_trace"]
                                          or str(r["played_before"]) != ref["played_after"]):
                raise ValueError("Changed fixed-delay reference")
        changed = int(r["rerouted"])
        if (changed != 0) != (r["old_trace"] != r["new_trace"]):
            raise ValueError("Event changes disagree with digests")
        if not 0 <= changed <= int(r["emitted"]):
            raise ValueError("Invalid emission counts")
        for prefix in ("", "played_"):
            a, b, f, s, limit = (int(r[prefix+k]) for k in ("before", "after", "fixed", "spoiled", "matched"))
            if not (0 <= limit <= min(int(r["expected"]), int(r["emitted"]))
                    and 0 <= s <= a <= limit and 0 <= f <= limit-a and f+s <= changed and b == a+f-s):
                raise ValueError("Invalid assignment changes")
    if expected:
        raise ValueError("Missing camera conditions")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, required=True, help="Round 30 with the surface delivery reporter")
    parser.add_argument("--after", type=Path, default=binary("default"))
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--out", type=Path, default=Path("build/r31/surface.csv"))
    args = parser.parse_args()
    args.out.parent.mkdir(exist_ok=True, parents=True)
    builds = (args.before, args.after)
    with ThreadPoolExecutor(args.jobs) as pool:
        results = []
        for i, block in enumerate(pool.map(lambda job: compare(job, builds), grid()), 1):
            results.extend(block)
            if i % 10 == 0:
                print(i, "paired replays", flush=True)
    audit(results)
    write(args.out, results)
    print(len(results), "conditions verified")
