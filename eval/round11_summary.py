"""Check the full take, excerpt, and dense pairings before pooling. No recordings required."""
from collections import Counter
from pathlib import Path
import sys

from release import read
from round9_summary import paired, write
from round11 import DATA, DEV, HOME, ROSTER

MODES = ("vision", "assisted")
ENGINES = ("r10", "r11")
COUNTS = ("original", "added", "other", "expected", "detected", "matched", "correct",
          "triggers", "onsets_matched", "physical_matched", "original_matched", "original_correct",
          "playback_correct")


def checked(root, part):
    records = {r["name"]: r for r in (ROSTER if part == "all" else HOME)}
    ledger = read(DATA/("review.csv" if part == "all" else "confirmation.csv"))
    keys = {(s, span, mode) for s in records for mode in MODES
            for span in (["full", "demo"] if s in DEV else ["full"])}
    tables = {}
    for v in ENGINES:
        rows = read(root/f"{v}-{part}.csv")
        table = {(r["scene"], r["span"], r["mode"]): r for r in rows}
        if len(table) != len(rows) or table.keys() != keys:
            raise ValueError("Missing or duplicate scene, span or mode")
        tables[v] = table
        for (scene, span, mode), r in table.items():
            n = {k: int(r[k]) for k in COUNTS}
            start, end = float(r["start"]), float(r["end"])
            zones = records[scene]["zones"]
            marks = sum(b-a+1 for z in zones for a, b in z["play"]) if span == "full" else 7
            extra = Counter(e["kind"] for e in ledger if e["scene"] == scene and start <= float(e["time"]) < end)
            if not (0 < start < end and n["original"] == marks and n["other"] == extra["other"]
                    and n["added"] == extra["hit"] and n["expected"] == marks + n["added"]
                    and 0 <= n["correct"] <= n["matched"] <= min(n["expected"], n["detected"])
                    and 0 <= n["original_correct"] <= n["original_matched"] <= min(marks, n["detected"])
                    and n["onsets_matched"] <= n["physical_matched"] <= min(
                        n["triggers"], n["onsets_matched"] + n["other"])
                    and n["onsets_matched"] <= n["expected"]
                    and 0 <= n["playback_correct"] <= min(n["expected"], n["detected"])):
                raise ValueError(f"Inconsistent reference or match counts for {scene}")
            if mode == "vision" and r["audio_profiles"] != "0":
                raise ValueError("Acoustic profile in vision replay")
            counts = dict(item.split("=") for item in r["zones"].split("|"))
            if (counts.keys() != {z["id"] for z in zones}
                    or [sum(int(value.split("/")[i]) for value in counts.values()) for i in (0, 1)]
                    != [n["correct"], n["expected"]]):
                raise ValueError(f"Zone totals changed for {scene}")
            vision = table[scene, span, "vision"]
            if any(vision[k] != r[k] for k in ("triggers", "onsets_matched", "physical_matched")):
                raise ValueError("Different crossings for assisted routing")
    for scene, span, _ in keys:
        controls = ("start", "end", "accepted", "visual_profiles", "original", "added", "other", "expected")
        if len({tuple(t[scene, span, mode][k] for k in controls) for t in tables.values() for mode in MODES}) != 1:
            raise ValueError("Unpaired interval, guide or references")
    return tables


def dense(root):
    historical = read(DATA.parent/"r10"/"couch.csv")
    tables = {v: read(root/f"{v}-couch.csv") for v in ENGINES}
    for v, rows in tables.items():
        if [r["lag_ms"] for r in rows] != ["0", "30", "50", "80"]:
            raise ValueError("Incomplete lag sweep")
        for r, anchor in zip(rows, historical, strict=True):
            keys = ("split", "trigger", "quantum", "model", "predict", "expected", "groups", "chords",
                    "lookahead_ms", "surface_audio", "retrigger_ms", "accepted", "visual_profiles", "audio_profiles")
            if any(r[k] != anchor[k] for k in keys):
                raise ValueError("Different dense setup")
            if v == "r10" and any(r[k] != anchor[k] for k in anchor if not k.endswith("_ms")):
                raise ValueError("Historical dense score did not reproduce")
    return tables


def totals(rows):
    n = {k: sum(int(r[k]) for r in rows) for k in COUNTS}
    n["seconds"] = round(sum(float(r["end"])-float(r["start"]) for r in rows), 6)
    n["unmatched"] = n["detected"] - n["matched"]
    n["wrong"] = n["matched"] - n["correct"]
    n["nonimpact"] = n["triggers"] - n["physical_matched"]
    n["precision"] = round(n["correct"]/max(1, n["detected"]), 7)
    n["recall"] = round(n["correct"]/n["expected"], 7)
    n["f1"] = round(2*n["correct"]/(n["expected"]+n["detected"]), 7)
    return n


def summarize(root):
    dense(root)
    pool, contrasts = [], []
    main = checked(root, "all")
    extra = checked(root, "confirm")
    for part, source in [("dev", main), ("regression", main), ("all", main), ("confirm", extra),
                         ("combined", {v: main[v] | extra[v] for v in ENGINES})]:
        for mode in MODES:
            compare = []
            for v in ENGINES:
                rows = [r for (s, span, m), r in source[v].items() if span == "full" and m == mode
                        and (part != "dev" or s in DEV) and (part != "regression" or s not in DEV)]
                pool.append(dict(part=part, mode=mode, version=v, takes=len(rows), **totals(rows)))
                compare.append(rows)
            contrasts.append(dict(part=part, mode=mode, **paired(*compare)))
    write(root/"pooled.csv", pool)
    write(root/"paired.csv", contrasts)


if __name__ == "__main__":
    summarize(Path(sys.argv[1]) if len(sys.argv) > 1 else DATA)
