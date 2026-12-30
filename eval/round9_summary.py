"""Pool the frozen scene CSVs and describe paired differences by take. No model selection."""
import argparse
import csv
from itertools import product
from pathlib import Path
from random import Random

import release
from round9_gate import audit


def group(rows, mode, quantum=64, lag=0, wait=0):
    return [r for r in rows if r["mode"] == mode and int(r["quantum"]) == quantum
            and int(r["lag_ms"]) == lag and int(r["lookahead_ms"]) == wait]


def totals(rows):
    keys = ("expected", "detected", "matched", "correct", "groups", "triggers", "onsets_matched",
            "complete", "chords", "playback_correct", "playback_matched", "visual_profiles")
    n = {k: sum(int(r[k]) for r in rows) for k in keys}
    n["targets"] = sum(len(release.breakdown(r)) for r in rows)
    return {**n, **{k: round(v, 7) for k, v in release.metrics(rows).items()}}


def paired(before, after):
    # A descriptive interval only. Recordings in a session can be correlated.
    def counts(rows):
        return {r["scene"]: tuple(map(int, (r["correct"], r["detected"], r["expected"]))) for r in rows}
    a, b = counts(before), counts(after)
    if a.keys() != b.keys() or any(a[k][2] != b[k][2] for k in a):
        raise ValueError("Unpaired takes")
    delta = [b[k][0] - a[k][0] for k in a]
    result = dict(won=sum(x > 0 for x in delta), tied=delta.count(0), lost=sum(x < 0 for x in delta),
                  net_notes=sum(delta))

    def shift(keys, n):
        def score(table):
            return sum(table[k][0] for k in keys) / max(1, sum(table[k][n] for k in keys))
        return 100*(score(b)-score(a))

    for name, n in (("precision", 1), ("recall", 2)):
        rng = Random(912)
        ids = sorted(a)
        draws = sorted(shift(rng.choices(ids, k=len(ids)), n) for _ in range(10000))
        for label, value in (("pp", shift(ids, n)), ("low", draws[249]), ("high", draws[9749])):
            result[f"{name}_{label}"] = round(value, 3)
    return result


def write(path, rows):
    with path.open("w") as out:
        writer = csv.DictWriter(out, fieldnames=rows[0], lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def summarize(root):
    pooled, contrasts = [], []
    for part in ("fixed", "blind", "control"):
        data = {v: audit(root, v, part) for v in ("r7", "r8", "r9")}
        for mode, q, lag in product(release.TARGETS, release.QUANTA, release.LAGS):
            for wait in ([0, 10, 20, 30] if q == 64 and part != "control" else [0]):
                for v, rows in data.items():
                    row = dict(part=part, version=v, mode=mode, quantum=q, lag_ms=lag, lookahead_ms=wait)
                    pooled.append({**row, **totals(group(rows, mode, q, lag, wait))})
        if part != "control":
            for mode in release.TARGETS:
                contrasts.append(dict(part=part, mode=mode, before="r8", after="r9",
                                      **paired(group(data["r8"], mode), group(data["r9"], mode))))
            contrasts.append(dict(part=part, mode="r9", before="vision", after="assisted",
                                  **paired(group(data["r9"], "vision"), group(data["r9"], "assisted"))))
    write(root/"pooled.csv", pooled)
    write(root/"paired.csv", contrasts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    summarize(parser.parse_args().root)
