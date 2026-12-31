"""Pair full-scene counts and verify the frozen baselines before publishing aggregates."""
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path

from round11 import CONFIRM, ROSTER
from round13 import BUILD, COUNTS, LAGS, OUT, PARTS, VERSIONS, input_digest, read, scenes, write

DATA = Path("eval/r13")
COSTS = {"video_p50_ms", "video_p95_ms", "audio_p95_ms"}
INDOOR = {"all": [r["name"] for r in ROSTER], "confirm": CONFIRM}
NEW = ("synthetic", "private")


def metrics(row):
    correct, emitted, expected = (int(row[key]) for key in ("correct", "detected", "expected"))
    return dict(precision=round(correct/max(1, emitted), 6), recall=round(correct/max(1, expected), 6),
                f1=round(2*correct/max(1, emitted+expected), 6))


def normalize(part, version, row):
    """Use input crossing time for all sets. The indoor controls contain only singles."""
    if part in INDOOR:
        row = dict(row, lag_ms=0, fps=30000/1001, chords=0, complete=0, groups=row["expected"],
                   singles=row["expected"], single_correct=row["correct"])
    elif part == "couch":
        row = dict(row, fps=60, triggers=row["raw_onsets"], singles=int(row["groups"])-int(row["chords"]))
    counts = {key: int(row[key]) if key in row else "" for key in COUNTS}
    return dict(dataset=part, scene=row["scene"], lag_ms=int(row["lag_ms"]), mode=row.get("mode", "vision"),
                version=version, fps=round(float(row["fps"]), 6), accepted=row["accepted"],
                profiles=int(row["visual_profiles"]), **counts, **metrics(row),
                unmatched=counts["detected"]-counts["matched"], wrong=counts["matched"]-counts["correct"],
                # New replays have zero look-ahead and no assisted wait. As in
                # Sweep, this counter shifts by configured wait, not device latency.
                playback_correct=int(row.get("playback_correct", row["correct"])),
                zones=row.get("zones", ""), input_sha256=row.get("input_sha256", ""))


def tables(versions=VERSIONS, parts=PARTS, out=OUT):
    result = []
    for part in parts:
        folders = {json.loads((d/"scene.json").read_text())["name"]: d for d in scenes(part)} if part in NEW else {}
        digests = {name: input_digest(folder) for name, folder in folders.items()}
        for version in versions:
            raw = read(out/f"{version}-{part}.csv")
            if part in NEW and {r["scene"] for r in raw} != set(folders):
                raise ValueError(f"Rerun all {part} scenes for {version}")
            if version in ("r11", "r12") and part not in NEW:
                original = read(Path("eval/r12")/f"{version}-{part}.csv")
                def stable(rows):
                    return [{k: v for k, v in r.items() if k not in COSTS} for r in rows]
                if stable(original) != stable(raw):
                    raise ValueError(f"Archived scores changed for {version} {part}")
            for r in raw:
                if r.get("span", "full") != "full":
                    continue
                row = normalize(part, version, r)
                if part in NEW:
                    if row["input_sha256"] != digests[row["scene"]]:
                        raise ValueError(f"Inputs changed since scoring {part} {row['scene']}")
                    root = folders[row["scene"]] if part == "private" else BUILD/folders[row["scene"]].name
                    path = root / "trace" / version / f"notes-{row['lag_ms']}.json"
                elif part in INDOOR:
                    path = BUILD/"trace"/version/f"{row['scene']}-{row['mode']}.json"
                else:
                    path = BUILD/"trace"/version/f"validation-{row['lag_ms']}.json"
                trace = json.loads(path.read_bytes())
                if part == "couch":
                    size = Counter(ref["time"] for ref, _ in trace)
                    row["single_correct"] = sum(1 for ref, pred in trace if size[ref["time"]] == 1
                                                and pred and ref["zone"] == pred["zone"])
                elif len(trace) != row["detected"]:
                    raise ValueError(f"Emission trace count differs for {path}")
                # Retain a digest to reveal changed assignments even when the totals tie.
                row["trace_sha256"] = hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest()
                result.append(row)
    return result


def summarize(rows):
    pairs, aggregate = defaultdict(dict), defaultdict(list)
    for row in rows:
        dataset, scene, mode, ms, version = (row[k] for k in ("dataset", "scene", "mode", "lag_ms", "version"))
        key = (dataset, scene, mode, int(ms))
        if version in pairs[key]:
            raise ValueError(f"Duplicate condition {key}")
        pairs[key][version] = row
        aggregate[dataset, mode, int(ms), version].append(row)
    protected = ("fps", "expected", "groups", "chords", "singles", "accepted", "profiles", "input_sha256")
    for key, pair in pairs.items():
        if set(pair) != set(VERSIONS) or any(len({r[k] for r in pair.values()}) != 1 for k in protected):
            raise ValueError(f"Unpaired conditions {key}")
    for part in PARTS:
        names = {k[1] for k in pairs if k[0] == part}
        required = set(INDOOR[part]) if part in INDOOR else {"fixture"} if part == "couch" else names
        modes = ("vision", "assisted") if part in INDOOR else ("vision",)
        delays = (0,) if part in INDOOR else LAGS
        expected = {(part, name, mode, lag) for name in required for mode in modes for lag in delays}
        if not names or expected != {k for k in pairs if k[0] == part}:
            raise ValueError(f"Missing recordings, delays or modes for {part}")
    totals = []
    for (part, mode, lag, version), group in aggregate.items():
        def total(key):
            return "" if any(r[key] == "" for r in group) else sum(int(r[key]) for r in group)
        counts = {k: total(k) for k in (*COUNTS, "unmatched", "wrong", "playback_correct")}
        totals.append(dict(dataset=part, mode=mode, lag_ms=lag, version=version, takes=len(group),
                           **counts, **metrics(counts)))
    return sorted(totals, key=lambda r: (PARTS.index(r["dataset"]), r["mode"], r["lag_ms"], VERSIONS.index(r["version"])))


if __name__ == "__main__":
    rows = tables()
    pooled = summarize(rows)
    DATA.mkdir(exist_ok=True)
    write(DATA/"scores.csv", rows)
    write(DATA/"pooled.csv", pooled)
