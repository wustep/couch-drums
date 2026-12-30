#!/usr/bin/env python3
"""Round 7 and 8 cross-scene gate. Recompute performance from raw counts and locked support."""
import csv
from collections import Counter, defaultdict
from itertools import product
import json
from pathlib import Path
from statistics import mean
import sys

LAGS = (0, 30, 50, 80)
QUANTA = (64, 32)
MODES = ("round6", "cold", "vision", "assisted")
TARGETS = ("vision", "assisted")
PADS = ("hiHat", "rackTom", "ride", "snare", "rightKick")
SYNTHETIC = {
    "synthetic-0": (8, 5, 7, 32, 12), "synthetic-1": (8, 5, 8, 31, 12), "synthetic-2": (8, 5, 8, 32, 11),
    "chords-0": (10, 9, 14, 9, 22), "chords-1": (6, 15, 10, 12, 21), "chords-2": (6, 10, 14, 11, 23),
}


def support(round8=False):
    records = json.loads(Path(__file__).with_name("scenes.json").read_text())
    if (len(set(s["stem"] for s in records)) != 14 or len(set(s["name"] for s in records)) != 14
            or Counter(s["split"] for s in records) != {"dev": 7, "sealed": 7}):
        raise ValueError("Expected 14 distinct scenes partitioned 7 + 7")
    if round8:
        fresh = json.loads(Path(__file__).with_name("r8").joinpath("scenes.json").read_text())
        records += fresh
        old = Path(__file__).with_name("r7")
        exposed = (old/"screening.sha256").read_text() + (old/"media.sha256").read_text()
        if (len(records) != 22 or any(r["split"] != "fresh" or r["stem"] in exposed for r in fresh)
                or len({s["stem"] for s in records}) != 22 or len({s["name"] for s in records}) != 22):
            raise ValueError("Round 8 requires eight previously unseen takes")
    scenes = {}
    for record in records:
        labels = {}
        used = set()
        last_prompt, first_test = 0, float("inf")
        for z in record["zones"]:
            for phase in ("guide", "play"):
                n = 0
                for a, b in z[phase]:
                    block = set(range(a, b + 1))
                    if a <= 0 or b < a or used & block:
                        raise ValueError("Overlapping or invalid block")
                    used |= block
                    n += len(block)
                    if phase == "guide":
                        last_prompt = max(last_prompt, b)
                    else:
                        first_test = min(first_test, a)
                if (phase == "guide" and not 6 <= n <= 8) or (phase == "play" and not n):
                    raise ValueError("Invalid guide or absent play support")
            labels[z["id"]] = n
        if last_prompt >= first_test or len(labels) != len(record["zones"]) or len(labels) < 2:
            raise ValueError("Guide must precede play and cover distinct targets")
        scenes[record["split"], record["name"]] = labels
    for name, counts in SYNTHETIC.items():
        scenes["synthetic", name] = dict(zip(PADS, counts))
    return scenes


def breakdown(row):
    entries = [item.split("=") for item in row["zones"].split("|")]
    zones = {z: tuple(map(int, pair.split("/"))) for z, pair in entries}
    if len(entries) != len(zones) or any(not 0 <= k <= n or n == 0 for k, n in zones.values()):
        raise ValueError("Invalid per-zone counts")
    return zones


def metrics(rows):
    def total(key):
        return sum(int(r[key]) for r in rows)
    correct, detected, expected = map(total, ("correct", "detected", "expected"))
    recall = [k/n for r in rows for k, n in breakdown(r).values()]
    return dict(zoned_precision=correct/max(1, detected), zoned_recall=correct/expected, macro=mean(recall),
                minimum=min(recall), f1=2*total("matched")/(expected+detected),
                zoned_f1=2*correct/(expected+detected))


def verify(row, labels, guard=55):
    """Data integrity failures apply to controls and development runs as well."""
    zones = breakdown(row)
    if {z: n for z, (_, n) in zones.items()} != labels:
        raise ValueError("Wrong zone support")
    expected, detected, matched, correct, chords, complete, groups, triggers, found = (
        int(row[k]) for k in ("expected", "detected", "matched", "correct", "chords", "complete",
                              "groups", "triggers", "onsets_matched"))
    if (sum(labels.values()) != expected or sum(k for k, _ in zones.values()) != correct
            or not 0 <= correct <= matched <= min(expected, detected)
            or chords != (16 if row["scene"].startswith("chords-") else 0)
            or not 0 <= complete <= chords or complete*2 > correct or groups != expected-chords
            or not 0 <= found <= min(groups, triggers) or detected > 3*triggers):
        raise ValueError("Inconsistent timing, note or chord counts")
    mode = row["mode"]
    if (row["model"] != ("round6" if mode == "round6" else "automatic") or row["lookahead_ms"] != "0"
            or row["retrigger_ms"] != str(guard) or row["attack_ms"] != ("5" if mode == "assisted" else "0")):
        raise ValueError("Model or timing protocol changed")
    accepted = [int(v) for v in row["accepted"].split("|")] if row["accepted"] else []
    if (len(accepted) != (len(labels) if mode in TARGETS else 0) or any(not 0 <= v <= 6 for v in accepted)
            or not 0 <= int(row["visual_profiles"]) <= accepted.count(6)
            or int(row["audio_profiles"]) != (accepted.count(6) if mode == "assisted" else 0)):
        raise ValueError("Wrong guide counts or unauthorized audio")
    for name, value in metrics([row]).items():
        if not abs(float(row[name])-value) <= 0.00000051:
            raise ValueError("Inconsistent " + name)


def failures(row):
    m = metrics([row])
    cutoffs = dict(zoned_precision=.90, zoned_recall=.90, macro=.80, minimum=.50, f1=.90)
    why = [name for name, floor in cutoffs.items() if m[name] < floor]
    if int(row["complete"]) < .65*int(row["chords"]):
        why.append("chords")
    if int(row["visual_profiles"]) != len(breakdown(row)):
        why.append("incomplete-guide")
    return why


def check_controls(rows):
    counts = {(r["groups"], r["triggers"], r["onsets_matched"]) for r in rows}
    if len(counts) != 1:
        raise ValueError("Camera lag or model changed the detector")
    guides = [r for r in rows if r["mode"] in TARGETS]
    if len({r["accepted"] for r in guides}) != 1:
        raise ValueError("Inconsistent prompted samples")
    for lag in LAGS:
        if len({r["visual_profiles"] for r in guides if int(r["lag_ms"]) == lag}) != 1:
            raise ValueError("Vision and assisted profiles differ")


def read(path):
    with path.open() as file:
        return list(csv.DictReader(file))


def check_fixture(root, round8=False):
    # Require both secondary sanity tables, never use their scores for release.
    for q in QUANTA:
        rows = read(root/("fixture.csv" if q == 64 else "fixture-32.csv"))
        if sorted(int(r["lag_ms"]) for r in rows) != list(LAGS):
            raise ValueError("Incomplete couch validation")
        for r in rows:
            if (r["scene"] != "fixture" or r["split"] != "validation" or int(r["quantum"]) != q
                    or r["model"] != "automatic" or r["default_model"] != "automatic" or r["predict"] != "1"
                    or r["surface_audio"] != "0" or r["trigger"] != "Mic + camera" or float(r["lookahead_ms"])
                    or int(r["expected"]) != 210 or int(r["chords"]) != 24 or float(r["retrigger_ms"]) != (16 if round8 else 55)):
                raise ValueError("Invalid couch validation protocol")

        if round8:
            guided = read(root/("guided.csv" if q == 64 else "guided-32.csv"))
            if len(guided) != 4:
                raise ValueError("Incomplete calibrated couch table")
            for cold, r in zip(rows, guided):
                fields = ("scene", "split", "quantum", "model", "lag_ms", "trigger", "default_model",
                          "predict", "expected", "chords", "lookahead_ms", "surface_audio", "retrigger_ms",
                          "raw_onsets", "groups", "onsets_matched")
                accepted = [int(v) for v in r["accepted"].split("|")]
                if (any(cold[k] != r[k] for k in fields) or r["groups"] != "184"
                        or cold["accepted"] or cold["visual_profiles"] != "0" or len(accepted) != 9
                        or any(not 0 <= k <= 6 for k in accepted) or not 1 <= int(r["visual_profiles"]) <= accepted.count(6)
                        or r["audio_profiles"] != "0" or cold["audio_profiles"] != "0"):
                    raise ValueError("Couch guide leaked audio, changed onsets or used invalid support")


def gate(root, report=False, round8=False):
    scenes = support(round8)
    test = "fresh" if round8 else "sealed"
    index = {}
    comparisons = defaultdict(list)
    totals = defaultdict(list)
    errors = []
    evaluated = 0
    for split in (("dev", "sealed", "fresh", "synthetic") if round8 else ("dev", "sealed", "synthetic")):
        for row in read(root/(split+".csv")):
            name, mode = row["scene"], row["mode"]
            q, ms = int(row["quantum"]), int(row["lag_ms"])
            key = (split, name, q, ms, mode)
            if (row["split"] != split or (split, name) not in scenes or mode not in MODES
                    or q not in QUANTA or ms not in LAGS or key in index):
                raise ValueError(f"Unexpected or duplicate row {key}")
            verify(row, scenes[split, name], 16 if round8 else 55)
            index[key] = row
            comparisons[split, name, q].append(row)
            group = name.split("-")[0] if split == "synthetic" else split
            totals[group, mode, q, ms].append(row)
            if split in (test, "synthetic") and mode in TARGETS:
                evaluated += 1
                why = failures(row)
                if why:
                    errors.append(f"{name} {q}f {ms}ms {mode}  " + " | ".join(why))
    expected = {(s, n, q, ms, m) for (s, n), q, ms, m in product(scenes, QUANTA, LAGS, MODES)}
    if set(index) != expected:
        raise ValueError(f"Missing {len(expected-set(index))} rows")
    for rows in comparisons.values():
        check_controls(rows)
    check_fixture(root, round8)
    if report:
        print("Zero camera look-ahead  ·  5 ms microphone capture in assisted mode only")
        print("split      mode      frames  lag   zoned P  zoned R   macro    min    correct/emitted/reference  chords")
        groups = (test, "synthetic", "chords", "dev") + (("sealed",) if round8 else ())
        for key in product(groups, (*TARGETS, "cold", "round6"), QUANTA, LAGS):
            split, mode, q, ms = key
            rows = totals[key]
            m = metrics(rows)
            c, d, e, k, n = (sum(int(r[x]) for r in rows)
                             for x in ("correct", "detected", "expected", "complete", "chords"))
            print(f"{split:<10} {mode:<9}  {q:>4}  {ms:>3}  {m['zoned_precision']:>7.2%}  {m['zoned_recall']:>7.2%}"
                  f"  {m['macro']:>6.2%} {m['minimum']:>6.2%}      {c:>3} / {d:>3} / {e:>3}            {k}/{n}")
        print(f"\n{len(errors)} of {evaluated} gated scene rows failed. Only the current test split and synthetic guided modes are gated.")
    return errors


if __name__ == "__main__":
    try:
        r8 = "--round8" in sys.argv
        root = next((a for a in sys.argv[1:] if a != "--round8"), "eval/r8" if r8 else "eval/r7")
        problems = gate(Path(root), report=True, round8=r8)
    except (ValueError, OSError, KeyError, TypeError, ZeroDivisionError) as exc:
        problems = [f"Invalid evidence: {exc}"]
    for problem in problems:
        print(problem)
    print("RELEASE BLOCKED" if problems else "PASS")
    sys.exit(bool(problems))
