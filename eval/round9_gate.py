"""Audit the paired replay and print all default-setting release failures."""
from collections import defaultdict
from itertools import product
from pathlib import Path
import sys

import release
from r9_data import membership, records


def support(part):
    if part != "blind":
        return {name: labels for name, labels in release.support(True).items()
                if (name[0] == "synthetic") == (part == "control")}
    targets = {}
    for take in records(part):
        used, labels = set(), {}
        end, start = 0, float("inf")
        for pad in take["zones"]:
            x, y, w, h = pad["rect"]
            if not (0 <= x < x+w <= 1 and 0 <= y < y+h <= 1):
                raise ValueError("Invalid guide geometry")
            for phase in ("guide", "play"):
                n = 0
                for a, b in pad[phase]:
                    group = set(range(a, b + 1))
                    if not group or a < 1 or used & group:
                        raise ValueError("Invalid range")
                    used.update(group)
                    n += len(group)
                    if phase == "guide":
                        end = max(end, b)
                    else:
                        start = min(start, a)
                if not n or (phase == "guide" and n != 8):
                    raise ValueError("Wrong guide or play support")
            labels[pad["id"]] = n
        if take["split"] != "blind" or end >= start or len(labels) != 2:
            raise ValueError("Invalid split")
        targets["blind", take["name"]] = labels
    if len(targets) != 16 or sum(sum(z.values()) for z in targets.values()) != 281:
        raise ValueError("Wrong test size")
    return targets


def key(row):
    return (row["split"], row["scene"], row["mode"], int(row["quantum"]),
            int(row["lag_ms"]), int(row["lookahead_ms"]))


def audit(root, version, part):
    targets = support(part)
    expected = {(s, name, mode, q, lag, wait)
                for (s, name), mode, q, lag in product(targets, release.TARGETS, release.QUANTA, release.LAGS)
                for wait in ([0, 10, 20, 30] if q == 64 and part != "control" else [0])}
    rows = release.read(root/f"{version}-{part}.csv")
    if len(rows) != len(expected) or {key(r) for r in rows} != expected:
        raise ValueError("Missing, unexpected or duplicate measurements")
    grouped = defaultdict(list)
    for r in rows:
        s, name, _, q, _, _ = key(r)
        release.verify(dict(r, lookahead_ms="0"), targets[s, name], 55 if version == "r7" else 16)
        if not 0 <= int(r["playback_correct"]) <= int(r["playback_matched"]) <= min(int(r["detected"]), int(r["expected"])):
            raise ValueError("Invalid shifted matching")
        grouped[s, name, q].append(r)
    for group in grouped.values():
        if len({r["triggers"] for r in group}) != 1:
            raise ValueError("Wait changed onsets")
        for wait in {r["lookahead_ms"] for r in group}:
            release.check_controls([r for r in group if r["lookahead_ms"] == wait])
    return rows


def historical(root, version):
    old = ["dev", "sealed", "synthetic"] + (["fresh"] if version == "r8" else [])
    replay = {key(r): r for part in ("fixed", "control") for r in audit(root, version, part)}
    count = 0
    for split in old:
        for row in release.read(Path("eval")/version/f"{split}.csv"):
            if row["mode"] not in release.TARGETS:
                continue
            diff = [k for k, v in row.items() if replay[key(row)][k] != v]
            if diff:
                raise ValueError((version, key(row), diff))
            count += 1
    return count


def couch(root):
    counts = {}
    for kit, cold in product(("couch", "starter"), ("", "-cold")):
        rows = release.read(root/(kit+cold+".csv"))
        want = {(q, lag, wait) for q in release.QUANTA for lag in release.LAGS
                for wait in ([0, 10, 20, 30] if q == 64 and not cold else [0])}
        if len(rows) != len(want):
            raise ValueError("Wrong number of fixture runs")
        for r in rows:
            q = int(r["quantum"])
            want.remove((q, int(r["lag_ms"]), float(r["lookahead_ms"])))
            onset = r["raw_onsets"], r["onsets_matched"]
            if counts.setdefault(q, onset) != onset:
                raise ValueError("Layout changed onsets")
            taps = list(map(int, r["accepted"].split("|"))) if r["accepted"] else []
            if (r["split"] != "validation" or r["expected"] != "210" or r["groups"] != "184"
                    or r["chords"] != "24" or r["surface_audio"] != "0" or r["audio_profiles"] != "0"
                    or r["model"] != "automatic" or float(r["retrigger_ms"]) != 16
                    or len(taps) != (0 if cold else 9 if kit == "couch" else 5)
                    or any(not 0 <= t <= 6 for t in taps) or int(r["visual_profiles"]) > taps.count(6)
                    or sum(int(r[k]) for k in ("no_onset", "wrong_zone", "missing_voice", "correct")) != 210):
                raise ValueError("Wrong fixture protocol or partition")


def gate(root):
    membership()
    couch(root)
    for baseline in ("r7", "r8"):
        print(baseline, historical(root, baseline), "archived rows reproduced")
    bad, total, checked = 0, 0, 0
    for v, part in product(("r7", "r8", "r9"), ("fixed", "blind", "control")):
        for r in audit(root, v, part):
            checked += 1
            if v != "r9" or part == "fixed" or int(r["lookahead_ms"]):
                continue
            total += 1
            why = release.failures(r)
            if why:
                bad += 1
                print(*key(r), ",".join(why))
    print(checked, "scene measurements and 56 fixture rows checked")
    print(f"{bad}/{total} failed", "BLOCKED" if bad else "PASS")
    return int(bool(bad))


if __name__ == "__main__":
    sys.exit(gate(Path(sys.argv[1])))
