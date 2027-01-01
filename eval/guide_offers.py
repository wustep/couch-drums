"""When should the learning guide offer earlier camera motion on a two-pad setup?

Two signals come from the same guide taps. The timing votes say an earlier
picture matched the requested pad and the latest one did not. The guide review
says the app's own camera choice also got those taps wrong, with each reviewed
tap withheld from its own profile. Compare offering on the votes alone with
requiring both. Scores come from the later passage, which never picks a timing.

The notebook's left guide recorded four taps, so the app's six-tap guide would
still be waiting. `--partial` takes an evaluator that lets a four-tap guide
finish, and adds those rows under a separate label.

Replay is silent and offline. The ledger holds totals only.
"""
import argparse
import csv
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from round13 import LAGS, PRIVATE, binary, read, write

LEDGER = Path("eval/opus1/offers.csv")
TABLETOPS = ("board-center", "board-edges", "desk-paper", "pen-table")
NOTEBOOK = ("paper-lines", "paper-return")
GENERATED = {"standard": 15, "rebound": 15, "window": 20, "sticking": 24}
REPLAY = dict(COUCH_PAIR_REPLAY="1", COUCH_GUIDE_REVIEW="1")


def pair(text):
    values = tuple(map(int, text.split("|")))
    if len(values) != 2 or min(values) < 0:
        raise ValueError("Expected two pads")
    return values


def votes_offer(row):
    """Same rule as PairMotionReview. The first four accepted taps per pad vote."""
    if pair(row["used"]) != (4, 4) or min(pair(row["reversed"])) < 3:
        return 0
    best = max(range(1, 4), key=lambda k: min(pair(row[f"frame_{k}"])))
    return best if min(pair(row[f"frame_{best}"])) >= 3 else 0


def review_failed(row):
    """Same rule as GuideTiming. Both pads were reviewed and neither won a majority."""
    return all(n >= 4 and 2 * right <= n for n, right in zip(pair(row["reviewed"]), pair(row["review_correct"])))


def offer(row):
    return votes_offer(row) if review_failed(row) else 0


def environment(**extra):
    return {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")} | REPLAY | extra


def reviews(text):
    """kind, delay, pad, accepted, reviewed, correct, uncertain, rival, votes"""
    found = {}
    for line in text.splitlines():
        if line.startswith("repeat,"):
            ms, pad, _, total, correct, *_ = map(int, line.split(",")[1:])
            found.setdefault(ms, {})[pad] = (total, correct)
    return found


def result(kind, scene, q, ms, score, timing, review):
    if int(score["correct"]) + timing["fixed"] - timing["spoiled"] != timing["corrected"]:
        raise ValueError("Unpaired result")
    row = dict(kind=kind, scene=scene, quantum=q, lag_ms=ms, accepted=score["accepted"], used=timing["used"],
               reversed=timing["reversed"], **{f"frame_{k}": timing[f"frame_{k}"] for k in range(4)},
               reviewed="|".join(str(review[i][0]) for i in (0, 1)),
               review_correct="|".join(str(review[i][1]) for i in (0, 1)),
               expected=int(score["expected"]), matched=int(score["matched"]), usual=int(score["correct"]),
               earlier=timing["corrected"], fixed=timing["fixed"], spoiled=timing["spoiled"])
    row["votes_offer"], row["offer"] = votes_offer(row), offer(row)
    if row["votes_offer"] != timing["shift"]:
        raise ValueError("The rule here differs from PairMotionReview")
    return row


def excerpt(task):
    kind, scene, folder, q, exe = task
    run = subprocess.run([exe, "multi-limb", folder, "--quantum", str(q)], capture_output=True, text=True,
                         env=environment())
    if run.returncode:
        raise RuntimeError(f"Replay failed on {kind} {scene}")
    trials = [json.loads(line) for line in run.stdout.splitlines() if line.startswith("{")]
    if [t["lag_ms"] for t in trials] != list(LAGS):
        raise ValueError("Changed delay grid")
    found = reviews(run.stdout + run.stderr)
    return [result(kind, scene, q, t["lag_ms"], t, t["pair"], found[t["lag_ms"]]) for t in trials]


def room(task):
    """One indoor room at native timing, checked against its frozen notes."""
    from surface_comparison import digest
    part, name, q, exe, ref = task
    with TemporaryDirectory() as scratch:
        run = subprocess.run([exe, "scenes", "continuous", "--quantum", str(q)], capture_output=True, text=True,
                             env=environment(COUCH_TRACE=scratch, COUCH_SCENE=name,
                                             COUCH_CONFIRM=str(int(part == "confirm"))))
        if run.returncode:
            raise RuntimeError(f"Replay failed on {name}")
        score, = (r for r in csv.DictReader(run.stdout.splitlines()) if r["mode"] == "vision" and r["span"] == "full")
        notes = json.loads((Path(scratch)/f"{name}-vision.json").read_bytes())
        if digest(notes) != ref["trace_sha256"] or score["correct"] != ref["correct"]:
            raise ValueError("Changed indoor notes")
        timing = json.loads((Path(scratch)/f"{name}-pair.json").read_bytes())
    return [result("rooms", f"{part}-{name}", q, 0, score, timing, reviews(run.stdout + run.stderr)[0])]


def audit(rows):
    keys = {(r["kind"], r["scene"], r["quantum"], r["lag_ms"]) for r in rows}
    if len(keys) != len(rows):
        raise ValueError("Duplicate condition")
    for r in rows:
        n = {k: int(r[k]) for k in ("expected", "matched", "usual", "earlier", "fixed", "spoiled")}
        if not (0 <= n["usual"] <= n["matched"] <= n["expected"] and 0 <= n["earlier"] <= n["matched"]
                and n["earlier"] == n["usual"] + n["fixed"] - n["spoiled"]):
            raise ValueError("Inconsistent score")
        if (votes_offer(r), offer(r)) != (int(r["votes_offer"]), int(r["offer"])):
            raise ValueError("Changed offer")
        if not votes_offer(r) and n["earlier"] != n["usual"]:
            raise ValueError("Assignments changed without a selected timing")


def summarize(rows):
    for kind in dict.fromkeys(r["kind"] for r in rows):
        group = [r for r in rows if r["kind"] == kind]
        for name in ("votes_offer", "offer"):
            shown = [r for r in group if int(r[name])]
            change = [int(r["earlier"]) - int(r["usual"]) for r in shown]
            print(f"{kind:18} {len(group):4} conditions · {name:11} {len(shown):3} offered, "
                  f"{sum(c > 0 for c in change)} better, {sum(c < 0 for c in change)} worse, net {sum(change):+}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", type=Path, required=True, help="Folder holding the four rendered families")
    parser.add_argument("--partial", type=Path, help="Evaluator that lets a four-tap guide finish")
    parser.add_argument("--out", type=Path, default=Path("build/guide-timing/offers.csv"))
    parser.add_argument("--jobs", type=int, default=8)
    args = parser.parse_args()
    # Only these imports need the private folders and their frozen fingerprints.
    from holdout import check_input
    from stroke_replay import FOLDERS, controls
    _, inputs = controls(64)
    exe = binary("default")
    folders = {**{name: PRIVATE / name for name in TABLETOPS}, **FOLDERS}
    for name, folder in folders.items():
        check_input(folder, inputs[name])
    tasks = [("real", name, folder, q, exe) for name, folder in folders.items() for q in (64, 32)]
    if args.partial:
        tasks += [("real-four-tap", name, folders[name], q, args.partial) for name in NOTEBOOK for q in (64, 32)]
    for family, count in GENERATED.items():
        found = sorted(p.parent for p in (args.generated / family).glob("*/scene.json"))
        if len(found) != count:
            raise ValueError(f"Expected {count} scenes in {family}")
        tasks += [(family, folder.name, folder, q, exe) for folder in found for q in (64, 32)]
    from pair_replay import references, verify_sources
    for confirm in (True, False):
        verify_sources(confirm)
    rooms = [(part, name, q, exe, ref) for q in (64, 32)
             for (part, name, mode, route, lag), ref in references(q).items()
             if part in ("all", "confirm") and (mode, route, lag) == ("vision", "default", 0)]
    if len(rooms) != 30:
        raise ValueError("Incomplete indoor roster")
    with ThreadPoolExecutor(args.jobs) as pool:
        rows = [row for group in pool.map(excerpt, tasks) for row in group]
    with ThreadPoolExecutor(2) as pool:
        rows += [row for group in pool.map(room, rooms) for row in group]
    audit(rows)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    write(args.out, rows)
    summarize(rows)
