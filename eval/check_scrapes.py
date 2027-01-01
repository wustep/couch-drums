"""Audit R40 same-input mic comparisons using anonymous counts only."""
import csv
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent
KINDS = ("hit", "scrape", "other", "noise", "bounce")
TAKES = {"field": 29, "rolls": 4, "generated-control": 11, "indoor-all": 9, "indoor-confirm": 6,
         "synthetic": 5, "private": 4, "holdout": 1, "paper": 1, "return": 1, "wood": 1, "tile": 1}
GUIDED = TAKES.keys() - {"field", "rolls", "generated-control"}


def read(path):
    with path.open(newline="") as stream:
        return list(csv.DictReader(stream))


def audit(rows):
    seen, totals = defaultdict(set), defaultdict(Counter)
    takes = {}
    for row in rows:
        part, mode, q = row["dataset"], row["mode"], int(row["quantum"])
        key = part, mode, q
        if row["take"] in seen[key]:
            raise ValueError("Repeated take")
        seen[key].add(row["take"])
        n = {k: int(v) for k, v in row.items() if k not in {"take", "dataset", "mode", "quantum", "field_session"}}
        if n["takes"] != 1 or min(n.values()) < 0:
            raise ValueError("Invalid counts")
        session = int(row["field_session"])
        if not (1 <= session <= 15 if part == "field" else session == 0):
            raise ValueError("Invalid recording group")
        marks = (session, *(n[k] for k in KINDS))
        if takes.setdefault((part, row["take"]), marks) != marks:
            raise ValueError("Changed recording group or annotations between conditions")
        for kind in KINDS:
            held = n[kind + "_usual"] - n[kind + "_lost"]
            if (not 0 <= n[kind + "_retimed"] <= held or held + n[kind + "_new"] != n[kind + "_trial"]
                    or n[kind + "_usual"] + n[kind + "_new"] > n[kind]):
                raise ValueError("Lost, gained and retained marks disagree")
        for arm in ("usual", "trial"):
            marked = sum(n[kind + "_" + arm] for kind in KINDS)
            if n[arm + "_emitted"] != marked + n[arm + "_outside_or_repeat"]:
                raise ValueError("Missing crossings")
        fewer = n["scrape_trial"] < n["scrape_usual"]
        stable = all(n[k+"_"+s] == 0 for k in KINDS if k != "scrape" for s in ("new", "lost"))
        only = fewer and not n["scrape_new"] and stable and n["usual_outside_or_repeat"] == n["trial_outside_or_repeat"]
        if (n["fewer_scrape"] != fewer or n["fewer_scrape_loses_hit"] != (fewer and n["hit_lost"] > 0)
                or n["fewer_scrape_preserves_hits"] != (fewer and n["hit_lost"] == 0)
                or n["only_scrape_counts_change"] != only):
            raise ValueError("Misreported tradeoff")
        totals[key].update(n)

    expected = {(name, mode, q): count for name, count in TAKES.items()
                for mode in (("raw", "guided") if name in GUIDED else ("raw",)) for q in (64, 32)}
    if {k: len(v) for k, v in seen.items()} != expected:
        raise ValueError("Incomplete replay grid")
    if {marks[0] for marks in takes.values()} != set(range(16)):
        raise ValueError("Incomplete recording groups")
    for name, mode, q in expected:
        if seen[name, mode, q] != seen[name, "raw", 64]:
            raise ValueError("Changed takes between conditions")
    verified = 0
    for ref in read(ROOT / "r34/comparison.csv"):
        if float(ref["trial"]) != .036:
            continue
        group = totals[ref["dataset"], "raw", int(ref["quantum"])]
        if any(group[k] != int(v) for k, v in ref.items() if k not in ("dataset", "quantum", "usual", "trial")):
            raise ValueError("R34 aggregate mismatch")
        verified += int(ref["takes"])
    if verified != 88:
        raise ValueError("Incomplete R34 baseline")
    return totals


if __name__ == "__main__":
    rows = read(ROOT / "r40/mic.csv")
    totals = audit(rows)
    print(f"Verified {len(rows)} paired takes, including 88 R34 lower-sensitivity comparisons")
    print("cohort                  mode     q      matched tap groups      marked scrapes    fewer   also lost taps")
    for (dataset, mode, q), counts in totals.items():
        def measure(kind):
            return f"{counts[kind+'_usual']} -{counts[kind+'_lost']} +{counts[kind+'_new']} / {counts[kind]}"
        print(f"{dataset:<23} {mode:6} {q} {measure('hit'):>22} {measure('scrape'):>19}"
              f" {counts['fewer_scrape']:>7} {counts['fewer_scrape_loses_hit']:>16}")
