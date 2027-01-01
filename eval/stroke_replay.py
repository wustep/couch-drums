"""Compare two offline camera builds on identical local contacts and camera deadlines."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from itertools import groupby, product
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from camera_timing import PAPER, RETURN, references
from holdout import PEN, TILE, check_input
from indoor_errors import take_nearest
from pair_delivery import PATTERNS, PREFIX
from pair_replay import verify_selection, verify_shared_prefix
from round13 import LAGS, PRIVATE, binary, read, write
from surface_comparison import digest
from wood_replay import WOOD

STRESS = ("board-edges", WOOD.scene, PAPER.scene, RETURN.scene)
FOLDERS = {case.scene: case.folder for case in (PEN, TILE, PAPER, RETURN, WOOD)}


def controls(q):
    rows = [r for name in ("pair", "wood-pair") for r in read(Path(f"eval/r28/{name}{q}.csv"))]
    old = {(r["scene"], int(r["lag_ms"])): r for r in rows}
    inputs = {scene: r["input_sha256"] for (part, scene, _, _, ms), r in references(q).items()
              if part == "private" and ms == 0}
    inputs.update({case.scene: case.digest for case in (PEN, TILE, PAPER, RETURN, WOOD)})
    if len(inputs) != 9 or len(rows) != len(old) or set(old) != set(product(inputs, LAGS)):
        raise ValueError("Unexpected private roster")
    return old, inputs


def paired(notes, changed, targets, count, matched, prior, current):
    """Re-score the same time assignment. All test targets are singles."""
    if len(notes) != count or len(notes) != len(changed):
        raise ValueError("Different emission counts")
    remaining = list(targets)
    good = fixed = spoiled = swaps = 0
    for time, items in groupby(zip(notes, changed, strict=True), key=lambda pair: pair[0]["time"]):
        group = list(items)
        # As in Score, prefer the correct member of a simultaneous group.
        # The two-frame rule must never rewrite a chord.
        if len(group) > 1:
            if any(a != b for a, b in group):
                raise ValueError("A chord changed")
            nearest = take_nearest(remaining.copy(), time)
            group.sort(key=lambda pair: (pair[0]["zone"] != nearest, pair[0]["zone"]))
        for a, b in group:
            if (a["time"], a["velocity"]) != (b["time"], b["velocity"]):
                raise ValueError("Changed timing or velocity")
            target = take_nearest(remaining, time)
            good += a["zone"] == target
            if a["zone"] != b["zone"]:
                swaps += 1
                fixed += b["zone"] == target
                spoiled += a["zone"] == target
    if len(targets)-len(remaining) != matched or good != prior or good+fixed-spoiled != current:
        raise ValueError("Event-level scores disagree with Swift")
    return dict(emitted=count, matched=matched, before=prior, after=current,
                fixed=fixed, spoiled=spoiled, rerouted=swaps)


def capture(exe, folder, q, schedule, *, surface=False):
    env = {k:v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    if schedule:
        args = ["pair-delivery", folder, schedule[0], str(schedule[1])]
        if surface:
            env["COUCH_COMPARE_SURFACE"] = "1"
    else:
        args = ["multi-limb", folder]
        env.update(COUCH_COMPARE_SURFACE="1", COUCH_PAIR_REPLAY="1")
    with TemporaryDirectory(dir=folder) as directory:
        result = subprocess.run([exe, *args, "--quantum", str(q)], capture_output=True,
                                env=dict(env, COUCH_TRACE=directory))
        if result.returncode:
            raise RuntimeError("Offline replay failed. Private output withheld.")
        trials = [json.loads(line) for line in result.stdout.splitlines()]
        if [r["lag_ms"] for r in trials] != list(LAGS):
            raise ValueError("Incomplete delay grid")
        def load(path):
            return json.loads((Path(directory)/path).read_bytes())
        for r in trials:
            ms = r["lag_ms"]
            if schedule:
                r["notes"], r["earlier"] = load(f"delivery-{ms}.json")
            else:
                r["notes"] = load(f"notes-{ms}.json")
            if not schedule or surface:
                r["surface"] = load(f"surface-{ms}.json")
                r["assisted"] = load(f"surface-{ms}.notes.json")
    return trials


def replay(task):
    builds, q, scene, fingerprint, schedule, old, steady = task
    folder = FOLDERS.get(scene, PRIVATE/scene)
    check_input(folder, fingerprint)
    labels = json.loads((folder/"scene.json").read_bytes())["labels"]
    targets = [(m["time"], m["zone"]) for m in labels]
    if len(set(t for t, _ in targets)) != len(targets):
        raise ValueError("Expected single-pad targets")
    a, b = [capture(exe, folder, q, schedule) for exe in builds]
    check_input(folder, fingerprint)
    rows = []
    for x, y in zip(a, b, strict=True):
        ms = x["lag_ms"]
        saved = old[scene, ms]
        if x["scene"] != scene or x["expected"] != len(targets):
            raise ValueError("Wrong recording or mark count")
        if any(x[k] != y[k] for k in ("scene", "expected", "accepted", "lag_ms", "matched")):
            raise ValueError("Changed setup or timing")
        common = dict(scene=scene, quantum=q, lag_ms=ms, expected=len(targets), accepted=x["accepted"])
        if not schedule or schedule[0] == "constant":
            if saved["vision_trace"] != digest(x["notes"]) or saved["accepted"] != x["accepted"]:
                raise ValueError("Changed reference recording, guide or event trace")
        if schedule:
            if (x["pattern"], x["phase"]) != schedule or x["quantum"] != q:
                raise ValueError("Unexpected delivery condition")
            if any(x[k] != y[k] for k in (*PREFIX, "quantum", "pattern", "phase", "emitted", "dropped")):
                raise ValueError("Changed delivery, triggers or regional review")
            ref = steady.get((scene, ms, *schedule))
            if scene != "board-edges" and (not ref or any(str(x[k]) != ref[k] for k in ref)):
                raise ValueError("Did not reproduce Round 29")
            for r in (x, y):
                verify_selection(r, r["accepted"])
            common.update(pattern=schedule[0], phase=schedule[1], shift=x["shift"])
            for mode, score in (("notes", "original"), ("earlier", "corrected")):
                counts = paired(x[mode], y[mode], targets, x["emitted"], x["matched"], x[score], y[score])
                rows.append(dict(common, mode="vision" if mode == "notes" else mode, **counts))
        else:
            if any(x[k] != y[k] for k in ("visual_profiles", "detected", "triggers", "onsets_matched", "chords", "complete")):
                raise ValueError("Changed guides, emissions or chord rates")
            if any(x["pair"][k] != y["pair"][k] for k in PREFIX if k != "accepted"):
                raise ValueError("Changed regional timing votes")
            if any(x["surface"][k] != y["surface"][k] for k in
                   ("active", "profiles", "triggers", "emitted", "matched", "delayed_matched", "complete")):
                raise ValueError("Changed surface guide, emissions or matching")
            for mode, notes, left, right in (("vision", "notes", x, y),
                                             ("assisted", "assisted", x["surface"], y["surface"])):
                counts = paired(x[notes], y[notes], targets, left.get("emitted", x["detected"]), left["matched"],
                                left["correct"], right["correct"])
                rows.append(dict(common, mode=mode, **counts, played_before=left.get("delayed_correct", left["correct"]),
                                 played_after=right.get("delayed_correct", right["correct"]),
                                 old_trace=digest(x[notes]), new_trace=digest(y[notes])))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", required=True, type=Path, help="Round 29 build with DeliveryStudy trace output")
    parser.add_argument("--after", type=Path, default=binary("default"))
    parser.add_argument("--out", type=Path, default=Path("build/r30"))
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    verify_shared_prefix()
    with ThreadPoolExecutor(args.jobs) as pool:
        for name in ("fixed", "delivery"):
            tasks = []
            for q in (64, 32):
                old, inputs = controls(q)
                steady = {(r["scene"], int(r["lag_ms"]), r["pattern"], int(r["phase"])): r
                          for r in read(Path(f"eval/r29/delivery{q}.csv"))}
                for scene, schedule in product(sorted(inputs) if name == "fixed" else STRESS,
                                               [None] if name == "fixed" else PATTERNS):
                    tasks.append(((args.before, args.after), q, scene, inputs[scene], schedule, old, steady))
            results = []
            for i, group in enumerate(pool.map(replay, tasks), 1):
                results.extend(group)
                if i % 10 == 0 or i == len(tasks):
                    print(name, i, "/", len(tasks), "paired replays", flush=True)
            write(args.out / f"{name}.csv", results)


if __name__ == "__main__":
    main()
