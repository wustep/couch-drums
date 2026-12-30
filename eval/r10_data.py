"""Reconstruct the prospective screen from the local Greatest Hits text index."""
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from itertools import combinations
import json
from pathlib import Path
import sys
import zipfile

from greatest_hits import ROOT, Tail, extract, fetch
from r9_data import records, membership

BUILD = Path("build/r10")
DATA = Path("eval/r10")
OLD = records("fixed") + records("blind")


def blocks(lines):
    result = []
    for i in lines:
        if result and result[-1][1] == i-1:
            result[-1][1] = i
        else:
            result.append([i, i])
    return result


def candidates():
    seen = {Path(line.split()[-1]).name.split("_")[0]
            for name in ("r7/media", "r7/screening", "r8/media", "r9/play", "r9/train")
            for line in Path(f"eval/{name}.sha256").read_text().splitlines()}
    files = sorted(ROOT.glob("*_times.txt"))
    if len(files) != 977:
        raise ValueError("Need the full local index of 977 timings")
    ranked = []
    for file in files:
        stem = file.name.split("_")[0]
        if stem in seen:
            continue
        marks = defaultdict(list)
        for i, line in enumerate(file.read_text().splitlines(), 1):
            _, material, action, _ = line.split()
            if action == "hit" and material not in {"None","dirt","leaf","grass","rock","gravel","water","sand"}:
                marks[material].append(i)
        pairs = []
        for keys in combinations(sorted(marks), 2):
            if min(len(marks[k]) for k in keys) < 7:
                continue
            end = max(marks[k][5] for k in keys)
            counts = [sum(t > end for t in marks[k]) for k in keys]
            if min(counts):
                pairs.append((min(counts), sum(counts), stem, keys, end))
        if pairs:
            a, b, stem, keys, end = max(pairs)
            zones = [dict(id=k, rect=[], guide=blocks(marks[k][:6]),
                          play=blocks(t for t in marks[k] if t > end)) for k in keys]
            ranked.append((a,b,stem,zones))
    return [dict(name=f"room{i:02}", stem=stem, split="indoor", zones=zones)
            for i, (_, _, stem, zones) in enumerate(sorted(ranked, reverse=True), 1)]


def write(path, rows):
    path.write_text("[\n" + ",\n".join("  "+json.dumps(r) for r in rows) + "\n]\n")


def roster():
    return json.loads((DATA/"candidates.json").read_text())


def training():
    # Multiple clips taken from the same long recording share this prefix.
    avoid = {r["stem"][:19] for r in OLD + roster()}
    return [s for s in membership()[0] if s[:19] not in avoid]


def retrieve(stage):
    index = zipfile.ZipFile(Tail((ROOT.parent/"tail.zip").read_bytes()))
    rows = roster() if stage != "play" else json.loads((DATA/"indoor.json").read_text())
    def get(record):
        lines = []
        for suffix in (["_mic.mp4", "_mic.wav"] if stage == "stage" else
                       ["_times.txt", "_mic.mp4"] + (["_mic.wav"] if stage == "play" else [])):
            name = record["stem"] + suffix
            entry = index.getinfo("vis-data/"+name)
            cache = BUILD/(name+".range")
            if stage == "stage":
                size = entry.compress_size+256
                if not cache.exists() or cache.stat().st_size != size:
                    cache.write_bytes(fetch(entry.header_offset, size))
                print("staged", name, flush=True)
            else:
                extract(entry, ROOT/name, cached=cache)
                lines.append(f"{sha256((ROOT/name).read_bytes()).hexdigest()}  {ROOT/name}\n")
        return "".join(lines)
    with ThreadPoolExecutor(5) as pool:
        hashes = "".join(pool.map(get, rows))
    if hashes:
        (BUILD/f"{stage}.sha256").write_text(hashes)


if __name__ == "__main__":
    BUILD.mkdir(exist_ok=True, parents=True)
    stage = sys.argv[1]
    if stage == "index":
        write(DATA/"candidates.json", candidates())
        print(len(roster()), "candidates,", len(training()), "separate training takes")
    elif stage in {"stage", "guide", "play"}:
        retrieve(stage)
    else:
        raise ValueError(stage)
