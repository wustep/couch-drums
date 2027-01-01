"""Pair the normal camera and optional surface classifier at identical microphone crossings."""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from itertools import groupby
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from holdout import check_input
from pair_orders import FAMILIES, jobs, windows
from round13 import LAGS, binary, read, write
from surface_comparison import digest
from two_pad_replay import outcomes


def replay(exe, folder, q, root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    with TemporaryDirectory(dir=root) as temp:
        proc = subprocess.run([exe, "multi-limb", folder, "--quantum", str(q)], capture_output=True,
                              env=dict(env, COUCH_COMPARE_SURFACE="1", COUCH_TRACE=temp))
        if proc.returncode:
            raise ValueError("Replay failed. Local output withheld.")
        rows = [json.loads(line) for line in proc.stdout.splitlines()]
        if [r["lag_ms"] for r in rows] != list(LAGS):
            raise ValueError("Incomplete delay grid")
        for row in rows:
            ms = row["lag_ms"]
            names = [f"surface-{ms}.json", f"notes-{ms}.json", f"surface-{ms}.notes.json"]
            yield row, *(json.loads((Path(temp)/p).read_bytes()) for p in names)


def verify(name, q, refs, private, trial, surface, vision, sound):
    ms = trial["lag_ms"]
    key = name, q, ms
    ref, correct, camera_hash = refs[key]
    if private:
        saved = private[key]
        sound_hash, assisted, played = saved["new_trace"], saved["after"], saved["played_after"]
        if (int(saved["matched"]), int(saved["emitted"]), int(saved["played_matched"])) != (
                surface["matched"], len(sound), surface["delayed_matched"]):
            raise ValueError("Changed private surface timing")
    else:
        sound_hash, assisted, played = ref["assisted_new_digest"], ref["assisted_candidate"], ref["played_candidate"]
        if (trial["chords"], trial["complete"], surface["complete"]) != (
                int(ref["chords"]), int(ref["complete"]), int(ref["complete"])):
            raise ValueError("Changed generated chord result")
    if (trial["scene"] != name or trial["accepted"] != ref["accepted"] or surface["lag_ms"] != ms
            or digest(vision) != camera_hash or digest(sound) != sound_hash
            or (trial["expected"], len(vision), trial["matched"], trial["correct"]) !=
                (int(ref["expected"]), int(ref["emitted"]), int(ref["matched"]), int(correct))
            or (surface["vision"], surface["correct"], surface["delayed_correct"]) !=
                (trial["correct"], int(assisted), int(played))
            or (len(vision), len(sound), surface["triggers"]) !=
                (trial["detected"], surface["emitted"], trial["triggers"])):
        raise ValueError("Changed baseline, guide or event digest")


def groups(notes):
    return {t: tuple(sorted(n["zone"] for n in g))
            for t, g in groupby(sorted(notes, key=lambda n: n["time"]), key=lambda n: n["time"])}


def capture(job, args, private):
    family, name, folder, sha, refs = job
    check_input(folder, sha)
    spec = json.loads((folder/"scene.json").read_bytes())
    rows = []
    for q in (64, 32):
        for trial, surface, camera, sound in replay(args.exe, folder, q, args.out):
            verify(name, q, refs, private if family == "private" else {}, trial, surface, camera, sound)
            rows.append((q, trial, surface, camera, sound))
    check_input(folder, sha)
    return family, name, spec["rate"], spec["labels"], spec["guide"], rows


def collect(args):
    args.out.mkdir(parents=True, exist_ok=True)
    refs = {(r["scene"], int(r["quantum"]), int(r["lag_ms"])): r
            for r in read(Path("eval/r31/surface.csv")) if r["pattern"] == "constant" and r["mode"] == "assisted"}
    with ThreadPoolExecutor(args.jobs) as pool:
        for result in pool.map(lambda job: capture(job, args, refs), jobs(args)):
            yield result


def routing(camera, assisted, meta):
    times = camera.keys() | assisted.keys()
    result = Counter(triggers=meta["triggers"], silent_both=meta["triggers"]-len(times),
                     same_single=0, changed_single=0, same_chord=0, changed_chord=0,
                     silent_single=0, silent_chord=0, single_silent=0, single_chord=0,
                     chord_silent=0, chord_single=0)
    for t in times:
        a, b = camera.get(t, ()), assisted.get(t, ())
        def kind(zones):
            return ("silent", "single", "chord")[min(2, len(zones))]
        if kind(a) == kind(b):
            result[("same_" if a == b else "changed_")+kind(a)] += 1
        else:
            result[kind(a)+"_"+kind(b)] += 1
    changed = sum(camera.get(t) != assisted.get(t) for t in times)
    if (meta["truncated"] or result["silent_both"] < 0 or changed != meta["rerouted"]
            or sum(len(zones) == 1 for zones in camera.values()) != meta["singles"]):
        raise ValueError("Cannot account for every microphone crossing")
    result["changes"] = changed
    return result


def clean_singles(targets, a, b, triggers):
    """One unambiguous one-voice response on both routes, with all trigger times known."""
    times = a.keys() | b.keys()
    singles = {}
    if len(times) == triggers:
        for t, zones in targets.items():
            candidates = [x for x in times if abs(t-x) <= .035]
            if len(zones) != 1 or len(candidates) != 1:
                continue
            x = candidates[0]
            if (len(a.get(x, ())) == len(b.get(x, ())) == 1
                    and sum(abs(x-y) <= .035 for y in targets) == 1):
                singles[t] = x
    return singles


def mixed_runs(targets):
    groups = sorted(targets)
    for i in range(len(groups)-7):
        run = groups[i:i+8]
        if all(len(targets[t]) == 1 for t in run):
            word = "".join("A" if targets[t] == targets[run[0]] else "B" for t in run)
            if word == "ABABAABB":
                yield run


def support(targets, singles, times, fixed, spoiled, after, active):
    fields = Counter(exact_order=0, ready_order=0, ready_clean=0, ready_cadence=0, clean_both_improved=0,
                     clean_two_without_losses=0, clean_also_three_per_pad=0,
                     clean_both_pads_improved=0, clean_both_kinds_and_pads_improved=0,
                     clean_repeat_fixed=0, clean_repeat_spoiled=0, clean_switch_fixed=0, clean_switch_spoiled=0)
    for run in mixed_runs(targets):
        fields["exact_order"] += 1
        if not active:
            continue
        fields["ready_order"] += 1
        offsets = [t-i*.8 for i, t in enumerate(run)]
        fields["ready_cadence"] += max(offsets)-min(offsets) <= .6 + 1e-9
        if not all(t in singles for t in run) or sum(singles[run[0]] <= t <= singles[run[-1]] for t in times) != 8:
            continue
        fields["ready_clean"] += 1
        improved = True
        for kind, positions in (("repeat", (5, 7)), ("switch", (1, 2, 3, 4, 6))):
            keys = {(run[i], targets[run[i]][0]) for i in positions}
            good, bad = len(fixed & keys), len(spoiled & keys)
            fields["clean_"+kind+"_fixed"] += good
            fields["clean_"+kind+"_spoiled"] += bad
            improved &= good > bad
        fields["clean_both_improved"] += improved
        pads = [{(t, targets[t][0]) for t in run if targets[t] == side} for side in (targets[run[0]], targets[run[1]])]
        # Only the within-repeat decision can be measured. These overlapping
        # windows have neither a first check nor a guaranteed quiet rest.
        marks = pads[0] | pads[1]
        if len(fixed & marks) >= 2 and not spoiled & marks:
            fields["clean_two_without_losses"] += 1
            fields["clean_also_three_per_pad"] += all(len(after & pad) >= 3 for pad in pads)
        both = all(len(fixed & pad) > len(spoiled & pad) for pad in pads)
        fields["clean_both_pads_improved"] += both
        fields["clean_both_kinds_and_pads_improved"] += both and improved
    return fields


def compare(labels, order, trial, meta, camera, sound, delay):
    matched, before = outcomes(camera, labels)
    detected, after = outcomes(sound, labels)
    fixed, spoiled = after-before, before-after
    play = [dict(n, time=n["time"] + (delay if meta["active"] else 0)) for n in sound]
    played, heard = outcomes(play, labels)
    if (matched, len(before), detected, len(after), len(fixed), len(spoiled), played, len(heard)) != (
            trial["matched"], trial["correct"], meta["matched"], meta["correct"], meta["fixed"], meta["spoiled"],
            meta["delayed_matched"], meta["delayed_correct"]):
        raise ValueError("Per-target comparison disagrees with Swift")
    a, b, targets = groups(camera), groups(sound), groups(labels)
    transitions = routing(a, b, meta)
    if meta["active"] != int(meta["profiles"] >= 2) or (not meta["active"] and (a != b or before != heard)):
        raise ValueError("Inactive route changed")
    singles = clean_singles(targets, a, b, meta["triggers"])
    clean = {(t, targets[t][0]) for t in singles}
    fields = Counter(takes=1, ready=meta["active"], expected=len(labels), emitted=len(camera),
                     assisted_emitted=len(sound), matched=matched, assisted_matched=detected, vision=len(before),
                     assisted=len(after), fixed=len(fixed), spoiled=len(spoiled), played=len(heard),
                     played_matched=played, played_fixed=len(heard-before), played_spoiled=len(before-heard),
                     wait_fixed=len(heard-after), wait_spoiled=len(after-heard),
                     better=int(len(after)>len(before)), worse=int(len(after)<len(before)),
                     balanced_changes=int(bool(fixed) and len(after)==len(before)))
    for k in ("repeat", "switch", "other"):
        keys = {(t, zone) for t in targets if order[t] == k for zone in targets[t]}
        for suffix, chosen in (("targets", keys), ("vision", before), ("assisted", after),
                               ("fixed", fixed), ("spoiled", spoiled), ("paired", clean),
                               ("paired_fixed", clean & fixed), ("paired_spoiled", clean & spoiled)):
            fields[k+"_"+suffix] = len(keys & chosen)
    for k in ("repeat", "switch"):
        fields[k+"_better"] = int(fields[k+"_fixed"] > fields[k+"_spoiled"])
        fields[k+"_worse"] = int(fields[k+"_fixed"] < fields[k+"_spoiled"])
    fields["both_improved"] = fields["repeat_better"] * fields["switch_better"]
    fields["opposite"] = (fields["repeat_better"] * fields["switch_worse"]
                          + fields["repeat_worse"] * fields["switch_better"])
    fields["paired_both_improved"] = int(all(fields[k+"_paired_fixed"] > fields[k+"_paired_spoiled"]
                                             for k in ("repeat", "switch")))
    for k in ("expected", "vision", "assisted", "played", "repeat_targets", "switch_targets", "other_targets"):
        fields["ready_"+k] = fields[k] * meta["active"]
    return fields, transitions, support(targets, singles, a.keys() | b.keys(), fixed, spoiled, after, meta["active"])


def report(results, dest):
    previous = {(r["family"], r["scene"]): r for r in read(Path("eval/r35/order-support.csv"))}
    ordinary = {(r["family"], r["scene"], int(r["q"]), int(r["ms"])): r
                for r in read(Path("eval/r35/orders.csv"))}
    totals = [defaultdict(Counter) for _ in range(3)]
    coverage = defaultdict(Counter)
    for family, name, rate, labels, guide, rows in results:
        order, sample = windows(labels)
        _, prefix = windows(guide)
        expected = previous.pop((family, name))
        facts = dict(**sample, **{"guide_"+k: v for k, v in prefix.items()})
        if any(int(expected[k]) != n for k, n in facts.items()):
            raise ValueError("Unexpected eight-cue coverage")
        coverage[family].update(takes=1, **facts)
        for q, trial, surface, vision, sound in rows:
            ms = trial["lag_ms"]
            compare_to = ordinary.pop((family, name, q, ms))
            data = compare(labels, order, trial, surface, vision, sound, int(rate*.005+.5)/rate)
            if (data[2]["exact_order"] != sample["ABABAABB"]
                    or any(data[0][k+"_"+suffix] != int(compare_to[k+"_"+prior])
                           for k in ("repeat", "switch", "other")
                           for suffix, prior in (("targets", "targets"), ("vision", "ordinary")))):
                raise ValueError("Changed R35 order or assignment")
            for group, counts in zip(totals, data):
                group[family, q, ms].update(counts)
    if previous or ordinary or len(totals[0]) != 40:
        raise ValueError("Missing paired conditions")
    for filename, groups in zip(("scores", "routes", "mixed"), totals):
        write(dest/(filename+".csv"), [dict(family=f, q=q, ms=ms, **fields)
                                      for (f, q, ms), fields in groups.items()])
    write(dest/"coverage.csv", [dict(family=f, **v) for f, v in coverage.items()])
    print("Verified both routes in 664 paired comparisons on 83 inputs.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for family in FAMILIES:
        parser.add_argument("--"+family, type=Path, required=True)
    parser.add_argument("--exe", type=Path, default=binary("default"))
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=1)
    args = parser.parse_args()
    report(collect(args), args.out)
