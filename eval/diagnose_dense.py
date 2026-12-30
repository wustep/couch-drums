"""Post-freeze description of the existing couch onset metric by preceding gap.

The evaluation tables remain authoritative. The driver checks both revisions
independently using just each detector and the fixture's mono audio.
"""
import csv
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

REVISIONS = {"r7": "1044d44", "r8": "302eacf"}
DRIVER = r"""
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include "DrumDSP.h"
int main(int argc, char **argv) {
    CDDetector d = {0};
    float x[64];
    int q = atoi(argv[1]), n;
    for (int i = 0; (n = fread(x, sizeof(float), q, stdin)) > 0; i += n) {
        CDOnset hit = cd_detect(&d, x, n, i/48000., 48000., .018, 0, INFINITY);
        if (hit.peak > 0) printf("%.12f\n", hit.time);
    }
}
"""


def run():
    labels = json.loads(Path("eval/labels/couch-drums-labels.json").read_text())
    times = sorted(v["time"] for v in labels)
    cut = (times[313]+times[314])/2
    groups = sorted(set(times))
    gaps = {t: (t-prev)*1000 for prev, t in zip(groups, groups[1:]) if t >= cut}
    if len(gaps) != 184 or sum(t >= cut for t in times) != 210:
        raise ValueError("Unexpected validation partition")
    pcm = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", "fixtures/couch-drums.mp4",
                                   "-map", "0:a:0", "-vn", "-ac", "1", "-ar", "48000", "-f", "f32le", "-"])
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["version", "quantum", "preceding_gap_ms", "groups", "matched", "total_extras"])
    for revision, commit in REVISIONS.items():
        with TemporaryDirectory() as folder:
            for src in ["Detector.c", "include/DrumDSP.h"]:
                data = subprocess.check_output(["git", "show", f"{commit}:Sources/DrumDSP/{src}"])
                (Path(folder)/Path(src).name).write_bytes(data)
            subprocess.run(["clang", "-O3", "-x", "c", "-", "Detector.c", "-o", "detect"],
                           input=DRIVER.encode(), cwd=folder, check=True)
            for q in (64, 32):
                out = subprocess.check_output(["./detect", str(q)], input=pcm, cwd=folder)
                remaining = set(gaps)
                extras = 0
                for t in map(float, out.splitlines()):
                    if t < cut:
                        continue
                    best = min(remaining, key=lambda v: (abs(v-t), v), default=None)
                    if best is not None and abs(best-t) <= .035:
                        remaining.remove(best)
                    else:
                        extras += 1
                for lo, hi in [(0, 55), (55, 90), (90, 150), (150, float("inf"))]:
                    cohort = {t for t, gap in gaps.items() if lo <= gap < hi}
                    writer.writerow([revision, q, f"[{lo} {hi})", len(cohort), len(cohort-remaining), ""])
                writer.writerow([revision, q, "all", len(gaps), len(gaps)-len(remaining), extras])


if __name__ == "__main__":
    run()
