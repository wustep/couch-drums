"""Validate complete matched tables before pooling or resampling anything."""
import json
from pathlib import Path
import sys

import release
from r10_data import DATA, OLD, roster, training
from r10_review import separated
from round9_summary import group, paired, totals, write

VERSIONS = ["r7", "r8", "r9", "r10"]


def manifest(part):
    rows = json.loads((DATA/f"{part}.json").read_text())
    candidates = OLD if part == "home" else roster()
    all_stems = [r["stem"] for r in OLD + roster()] + training()
    if len(set(all_stems)) != len(all_stems) or {s[:19] for s in training()} & {r["stem"][:19] for r in OLD + roster()}:
        raise ValueError("Training overlap")
    decisions = release.read(DATA/("old-screen.csv" if part == "home" else "guide-screen.csv"))
    if [e["scene"] for e in decisions] != [r["name"] for r in candidates]:
        raise ValueError("Incomplete screening")
    chosen = [r for r,e in zip(candidates, decisions) if e["decision"]=="include"]
    if len(chosen) != len(rows) or not chosen:
        raise ValueError("Invalid selection")
    expected = {}
    for r, original in zip(rows,chosen):
        if part == "indoor":
            original = dict(original, zones=[dict(z,rect=o["rect"]) for z,o in zip(original["zones"],r["zones"])])
        if r != original or not separated(r["zones"]):
            raise ValueError("Changed roster or overlapping targets")
        used, labels = set(), {}
        end, start = 0, float("inf")
        for zone in r["zones"]:
            x,y,w,h = zone["rect"]
            if not (0<=x<x+w<=1 and 0<=y<y+h<=1):
                raise ValueError("Invalid rectangle")
            for phase in ("guide","play"):
                n = 0
                for a,b in zone[phase]:
                    indices = set(range(a,b+1))
                    if a<1 or not indices or used & indices:
                        raise ValueError("Invalid or reused mark")
                    used.update(indices)
                    n += len(indices)
                    if phase=="guide":
                        end = max(end,b)
                    else:
                        start = min(start,a)
                if not n or (phase=="guide" and n not in (range(6,9) if part=="home" else [6])):
                    raise ValueError("Unexpected support")
            labels[zone["id"]] = n
        if end>=start or len(labels)!=2:
            raise ValueError("Guide leakage or missing target")
        expected[r["split"],r["name"]] = labels
    return expected


def controls(rows, shared=False):
    fields = ["groups","triggers","onsets_matched","accepted"]
    if not shared:
        fields.append("visual_profiles")
    if len({tuple(r[f] for f in fields) for r in rows}) != 1:
        raise ValueError("Detector counts or guide mismatch")


def checked(root,part,version):
    expected = manifest(part)
    rows = release.read(root/f"{version}-{part}.csv")
    keys = [(r["split"],r["scene"],r["mode"]) for r in rows]
    if len(keys)!=len(set(keys)) or set(keys)!={(s,n,m) for s,n in expected for m in release.TARGETS}:
        raise ValueError("Incomplete or duplicate conditions")
    for r in rows:
        release.verify(r,expected[r["split"],r["scene"]],55 if version=="r7" else 16)
        if (r["quantum"], r["lag_ms"], r["lookahead_ms"]) != ("64","0","0"):
            raise ValueError("Wrong operating point")
        if not 0 <= int(r["playback_correct"]) <= int(r["playback_matched"]) <= min(int(r["expected"]),int(r["detected"])):
            raise ValueError("Invalid playback count")
    for _,name in expected:
        controls([r for r in rows if r["scene"]==name])
    return rows


def summarize(root):
    pooled, contrasts, vetoes = [],[],[]
    for part in ("home","indoor"):
        tables = {v:checked(root,part,v) for v in VERSIONS}
        for mode in release.TARGETS:
            for version in VERSIONS:
                rows = group(tables[version],mode)
                pooled.append(dict(part=part,version=version,mode=mode,**totals(rows)))
                if version!="r10":
                    contrasts.append(dict(part=part,mode=mode,before=version,after="r10",
                                          **paired(rows,group(tables["r10"],mode))))
                else:
                    for r in rows:
                        vetoes.append(dict(part=part,scene=r["scene"],mode=mode,
                                           failures="|".join(release.failures(r))))
        for _,name in manifest(part):
            controls([r for v in ("r8","r9","r10") for r in tables[v] if r["scene"]==name],shared=True)
    write(root/"pooled.csv",pooled)
    write(root/"paired.csv",contrasts)
    write(root/"checks.csv",vetoes)
    for part in ("home","indoor"):
        subset = [r for r in vetoes if r["part"]==part]
        print(part, sum(bool(r["failures"]) for r in subset),"of",len(subset),"vetoes")


if __name__ == "__main__":
    summarize(Path(sys.argv[1]))
