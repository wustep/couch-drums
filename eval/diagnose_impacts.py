"""Reproduce the 3-zone bins onset audit without consulting the camera or zone labels."""
from pathlib import Path
from tempfile import TemporaryDirectory
import csv
import sys
import subprocess
import statistics

import numpy as np

BASELINE = "99762fe1002df9e68ea4af1a3560d151f9afaef3"
STEM = Path("build/eval-media/vis-data/2015-09-18-04-24-32-123")
RATE = 96000
DRIVER = r"""
#include "DrumDSP.h"
#include <math.h>
#include <stdio.h>
int main(void) {
    CDDetector d = {0};
    float x[64];
    int n;
    for (int i = 0; (n = fread(x, sizeof(float), 64, stdin)) > 0; i += 64) {
        CDOnset hit = cd_detect(&d, x, n, i/96000., 96000., .018, 0, INFINITY);
        if (hit.peak > 0) printf("%.12f\n", hit.time);
    }
}
"""


def detect(pcm, revision):
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        (folder/"run.c").write_text(DRIVER)
        for name in ["Detector.c", "include/DrumDSP.h"]:
            source = Path("Sources/DrumDSP")/name
            data = subprocess.check_output(["git", "show", f"{revision}:{source}"]) if revision else source.read_bytes()
            (folder/source.name).write_bytes(data)
        subprocess.run(["clang", "-O3", "run.c", "Detector.c", "-o", "detect"], cwd=tmp, check=True)
        output = subprocess.check_output(["./detect"], cwd=tmp, input=pcm.tobytes())
    return [t for t in map(float, output.splitlines()) if 0 <= t < 44 or 47.4 <= t < 56.8]


def audit(pcm, refs, version, events):
    remaining = set(refs)
    rows = []
    for t in events:
        nearest = min(refs, key=lambda r: abs(t-r))
        match = min(remaining, key=lambda r: (abs(t-r), r), default=None)
        matched = match is not None and abs(t-match) <= .035
        if matched:
            remaining.remove(match)
        start = round(t*RATE)
        attack = pcm[start:start+480]
        rows.append((version, f"{t:.7f}", int(matched), f"{(t-nearest)*1000:.2f}",
                     f"{abs(attack).max():.7f}", f"{abs(np.diff(attack)).max():.7f}"))
    print(version, len(events), "crossings,", len(refs)-len(remaining), "matches,", len(remaining), "misses")
    for status in [1, 0]:
        subset = [r for r in rows if r[2] == status]
        if not subset:
            continue
        level, edge = (statistics.median(float(r[k]) for r in subset) for k in [4, 5])
        weak = sum(float(r[5]) < .01 for r in subset)
        print("  matched" if status else "  extra", len(subset), "median 5 ms peak", round(level, 5),
              "median edge", round(edge, 5), "edge < .01", weak)
    return rows


if __name__ == "__main__":
    times = Path(str(STEM)+"_times.txt").read_text().splitlines()
    refs = [float(row.split()[0]) for i, row in enumerate(times, 1) if i <= 68 or 71 <= i <= 84]
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(STEM)+"_mic.wav",
                                   "-af", "pan=mono|c0=c0", "-f", "f32le", "-"])
    samples = np.frombuffer(raw, "<f4")
    current = "--r8" in sys.argv
    r7 = "1044d44253c9e4f51f677daff58df4c8a2927180"
    versions = [("r7", r7), ("r8", None)] if current else [("r6", BASELINE), ("r7", r7)]
    with Path("eval/r8/bins.csv" if current else "eval/r7/bins.csv").open("w") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["detector", "seconds", "matched", "nearest_offset_ms", "peak_5ms", "max_delta_5ms"])
        for tag, revision in versions:
            writer.writerows(audit(samples, refs, tag, detect(samples, revision)))
