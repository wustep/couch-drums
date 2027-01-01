"""Two ideas for closing the gap between guide taps and playing. Neither shipped.

averages: rebuild the 52 ms and 150 ms motion averages from fewer frames, or drop
them, in case they still hold the previous stroke. The guide is unchanged.
phrase: add the first 16 heard notes of a passage to the guide, as a fast check
could, and score only the notes after them.

Both compare the same targets before and after. Generated families are summed.
The ledger holds totals only. Replay is silent and offline.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from guide_offers import GENERATED, TABLETOPS
from round13 import LAGS, PRIVATE, read, write

REVISION = "46c834d"
PATCH = Path("eval/opus4/study.diff")
LEDGER = Path("eval/opus4/scores.csv")
AVERAGES = ("noctx", "now", "trunc:1", "trunc:2", "trunc:3", "corr:2", "corr:3")
PHRASES = ("16:add", "16:only", "16:add:chords", "16:only:chords")
FAST = .25
# These recordings hold too few audible guide taps, so at least one pad never
# finishes its guide and the learned comparison stays off. The app waits instead.
UNFINISHED = ("pen-table", "pen-patterns", "paper-lines", "paper-return")


def build(root):
    archive = subprocess.check_output(["git", "archive", REVISION, "Package.swift", "Sources", "Tests",
                                       "eval/Info.plist"])
    subprocess.run(["tar", "-xf", "-"], input=archive, cwd=root, check=True)
    subprocess.run(["patch", "-s", "-p1"], input=PATCH.read_bytes(), cwd=root, check=True)
    subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"], cwd=root, check=True)
    return root/".build/release/couch-drums-eval"


def replay(exe, folder, q, **extra):
    """Delay -> sorted (target time, target pad, played pad or '', seconds since the last onset)."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")} | {"COUCH_NOTES": "1"} | extra
    run = subprocess.run([exe, "multi-limb", folder, "--quantum", str(q)], env=env, text=True,
                         capture_output=True, check=True)
    notes = {ms: [] for ms in LAGS}
    for line in run.stdout.splitlines():
        if line.startswith("note,"):
            _, ms, time, pad, played, gap, *_ = line.split(",")
            notes[int(ms)].append((float(time), pad, played, float(gap)))
    for trial in (json.loads(line) for line in run.stdout.splitlines() if line.startswith("{")):
        found = notes[trial["lag_ms"]]
        if len(found) != trial["expected"] or sum(n[1] == n[2] for n in found) != trial["correct"]:
            raise ValueError("Notes disagree with the score")
    return {ms: sorted(found) for ms, found in notes.items()}


def after_phrase(notes, count):
    """Targets following the first `count` heard ones."""
    heard = [i for i, n in enumerate(notes) if n[2]]
    return range(heard[count-1]+1, len(notes)) if len(heard) > count else range(0)


def compare(before, after, chosen):
    if [n[:2] for n in before] != [n[:2] for n in after]:
        raise ValueError("Different targets")
    group = Counter(n[0] for n in before)
    total = Counter()
    for i in chosen:
        old, new = (n[2] == n[1] for n in (before[i], after[i]))
        total.update(targets=1, before=old, after=new, fixed=new and not old, lost=old and not new,
                     heard=bool(before[i][2]), chord_notes=group[before[i][0]] > 1)
    return total


def scene(task):
    kind, name, folder, q, exe = task
    base = replay(exe, folder, q)
    if replay(exe, folder, q, COUCH_STUDY="same") != base:
        raise ValueError("The hook changed a result")
    rows = []
    for variant in AVERAGES:
        new = replay(exe, folder, q, COUCH_STUDY=variant)
        for ms in LAGS:
            # A variant may emit a chord, so take the gap from whichever run heard the target.
            gaps = [a[3] if a[2] else b[3] for a, b in zip(base[ms], new[ms], strict=True)]
            for label, limit in (("all", float("inf")), ("fast", FAST)):
                chosen = [i for i, gap in enumerate(gaps) if gap < limit]
                rows.append(((kind, name, q, ms, "averages-"+label, variant), compare(base[ms], new[ms], chosen)))
    for variant in PHRASES:
        new = replay(exe, folder, q, COUCH_PHRASE=variant)
        for ms in LAGS:
            rows.append(((kind, name, q, ms, "phrase", variant),
                         compare(base[ms], new[ms], after_phrase(base[ms], 16))))
    return rows


def collect(groups):
    """Keep real excerpts apart and sum each generated family."""
    totals, scenes, worse = {}, Counter(), Counter()
    for rows in groups:
        for (kind, name, *rest), score in rows:
            key = (kind, name if kind == "real" else "all", *rest)
            totals.setdefault(key, Counter()).update(score)
            scenes[key] += score["targets"] > 0
            worse[key] += score["after"] < score["before"]
    fields = ("targets", "heard", "chord_notes", "before", "after", "fixed", "lost")
    return [dict(zip(("kind", "scene", "quantum", "lag_ms", "study", "variant"), key), scenes=scenes[key],
                 worse=worse[key], **{f: int(total[f]) for f in fields}) for key, total in totals.items()]


def summarize(rows):
    for study, variant in dict.fromkeys((r["study"], r["variant"]) for r in rows):
        for ms in LAGS:
            text = []
            for kind in ("real", *GENERATED):
                group = [r for r in rows if (r["study"], r["variant"], int(r["lag_ms"]), r["kind"], int(r["quantum"]))
                         == (study, variant, ms, kind, 64)]
                n = Counter()
                for r in group:
                    n.update({k: int(r[k]) for k in ("before", "after", "fixed", "lost")})
                text.append(f"{kind} {n['before']}→{n['after']} (+{n['fixed']} -{n['lost']})")
            print(f"{study:13} {variant:14} {ms:2} ms · " + " · ".join(text))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", type=Path, help="Folder holding the four rendered families")
    parser.add_argument("--out", type=Path, default=Path("build/opus4/scores.csv"))
    parser.add_argument("--jobs", type=int, default=8)
    args = parser.parse_args()
    if not args.generated:
        summarize(read(LEDGER))
        raise SystemExit
    from holdout import check_input
    from stroke_replay import FOLDERS, controls
    _, inputs = controls(64)
    folders = {**{name: PRIVATE/name for name in TABLETOPS}, **FOLDERS}
    for name, folder in folders.items():
        check_input(folder, inputs[name])
    tasks = [("real", name, folder) for name, folder in folders.items()]
    for family, count in GENERATED.items():
        found = sorted(p.parent for p in (args.generated/family).glob("*/scene.json"))
        if len(found) != count:
            raise ValueError(f"Expected {count} scenes in {family}")
        tasks += [(family, folder.name, folder) for folder in found]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as scratch, ThreadPoolExecutor(args.jobs) as pool:
        exe = build(Path(scratch))
        rows = collect(pool.map(scene, [(*t, q, exe) for t in tasks for q in (64, 32)]))
    write(args.out, rows)
    summarize(rows)
