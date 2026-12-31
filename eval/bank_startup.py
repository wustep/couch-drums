"""Measure DSP construction and first Metal setup on macOS, without audio I/O.

Each pair launches one fresh process per version, alternating the order. Wall
time excludes process launch and footprint queries. Footprint is incremental
MiB per stage. repeat_ns is the mean per call over 10,000 ready-mask requests,
with one footprint delta for the entire batch. acoustic_ms adds the equivalent
Acoustic routes while the Metal samples stay resident. The eager baseline
already has all four kits ready at construction. Savings are paired differences.
"""
import argparse
import statistics
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = "dabd0fda0f3bc9f6ff6b2c3efe606452f2688232"
# Setup.swift Instrument order and the factory layouts, before user remapping.
DRUMS = "leftKick rightKick snare rackTom floorTom hiHat ride crash1 crash2".split()
LAYOUTS = {
    "Couch": DRUMS,
    "Starter": "rightKick hiHat rackTom snare floorTom".split(),
    "Tabletop": "hiHat rackTom ride snare rightKick".split(),
}


def build(work):
    (work/"include").mkdir()
    for file in ("Engine.c", "Detector.c", "include/DrumDSP.h"):
        blob = subprocess.check_output(["git", "show", f"{BASE}:Sources/DrumDSP/{file}"], cwd=ROOT)
        (work/file).write_bytes(blob)
    for name, src, flags in [(BASE[:7], work, []), ("current", ROOT/"Sources/DrumDSP", ["-DON_DEMAND"])]:
        subprocess.run(["clang", "-O2", *flags, "-I", src/"include", src/"Engine.c", src/"Detector.c",
                        ROOT/"eval/bank_startup.c", "-o", work/name], check=True)


def sample(exe, mask):
    output = subprocess.check_output([exe, str(mask)], text=True)
    return {stage: (float(wall), float(mib)) for stage, wall, mib in
            (line.split() for line in output.splitlines())}


def collect(work, mask, iterations):
    rows = {}
    for i in range(iterations):
        order = [BASE[:7], "current"]
        if i % 2:
            order.reverse()
        pair = {name: sample(work/name, mask) for name in order}
        old, new = pair[BASE[:7]]["first_ms"], pair["current"]["first_ms"]
        saved = (old[0] - new[0], old[1] - new[1])
        for stage, result in [(BASE[:7]+"_ms", old), ("first_ms", new), ("saved_ms", saved),
                              ("repeat_ns", pair["current"]["repeat_ns"]),
                              ("acoustic_ms", pair["current"]["acoustic_ms"])]:
            rows.setdefault(stage, []).append(result)
    return rows


def summary(values):
    return ",".join(f"{fn(values):.3f}" for fn in (statistics.median, min, max))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--iterations", type=int, default=5, help="Fresh pairs per setup (default 5)")
    args = parser.parse_args()
    if args.iterations < 1:
        parser.error("Use at least one pair per setup")
    scratch = ROOT/"build/r18/bench"
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as folder:
        work = Path(folder)
        build(work)
        print("layout,stage,pairs,wall_median,wall_min,wall_max,delta_MiB_median,delta_MiB_min,delta_MiB_max")
        for layout, drums in LAYOUTS.items():
            mask = sum(1 << DRUMS.index(drum) for drum in drums)
            for stage, pairs in collect(work, mask, args.iterations).items():
                times, footprints = zip(*pairs)
                print(layout, stage, len(pairs), summary(times), summary(footprints), sep=",")
