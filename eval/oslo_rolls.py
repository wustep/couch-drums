"""Independent optical reference for real two-mallet rolls on one ringing cymbal."""
from pathlib import Path
import csv
import sys
import io
import subprocess
from tempfile import TemporaryDirectory
import wave
import zipfile

import numpy as np

from oslo import ROOT

# Optical exports have unnamed trajectories. These zero-based marker indices
# were identified by position, alternating vertical excursions and continuity.
TRACKS = {"center_strong": (28, 31), "kant_strong": (29, 30),
          "center_soft": (28, 30), "kant_soft": (27, 31)}
START, END, OFFSET = 1.40, 5.50, .170
DRIVER = r"""
#include "DrumDSP.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    int q = atoi(argv[1]), n;
    CDDetector d = {0};
    float x[64];
    for (int i = 0; (n = fread(x, sizeof(float), q, stdin)) > 0; i += q) {
        CDOnset hit = cd_detect(&d, x, n, i/44100., 44100., .018, 0, INFINITY);
        if (hit.peak > 0) printf("%.12f\n", hit.time);
    }
}
"""


def contacts(data, ids):
    """Vertical minima with a 2 mm excursion on each side. No audio input."""
    rows = data.decode().splitlines()
    if rows[4].strip() != "FREQUENCY\t200":
        raise ValueError("Unexpected capture rate")
    xyz = np.loadtxt(io.StringIO("\n".join(rows[11:]))).reshape(len(rows)-11, -1, 3)
    events = []
    for marker in ids:
        z = xyz[:, marker, 2]
        if not np.all((z[280:1100] > 800) & (z[280:1100] < 1300)):
            raise ValueError("Discontinuous mallet trajectory")
        for i in range(round(START*200), round(END*200)):
            if (z[i] == z[i-11:i+12].min()
                    and min(z[i-12:i-4].max(), z[i+4:i+13].max()) - z[i] >= 2):
                events.append((i, marker))
    events.sort()
    if any(a[1] == b[1] for a, b in zip(events, events[1:])):
        raise ValueError("Unexpected sticking or ambiguous trajectory")
    return [i/200 for i, _ in events]


def counts(events, predictions, offset):
    remaining = [t+offset for t in events]
    emitted = 0
    for t in predictions:
        if START+offset <= t < END+offset:
            emitted += 1
            if remaining:
                nearest = min(remaining, key=lambda x: abs(x-t))
                if abs(t-nearest) <= .035:
                    remaining.remove(nearest)
    return len(events), emitted, len(events)-len(remaining)


def alignment(archive):
    """Estimate the fixed cross-clock offset using separate isolated strokes."""
    markers = [28, 11, 20, 18, 27, 10, 19, 30]
    delays = []
    paths = sorted(ROOT.glob("suspeso_attack_*_video2.wav"))
    if len(paths) != len(markers):
        raise ValueError("Expected eight separate synchronization examples")
    for path, marker in zip(paths, markers):
        with wave.open(str(path)) as w:
            level = abs(np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(float))
        t = np.argmax(level > level.max()*.06)/44100
        rows = archive.read("tsv_unidentified/"+path.stem[:-7]+".tsv").decode().splitlines()
        z = np.genfromtxt(io.StringIO("\n".join(rows[11:])), delimiter="\t")[:, 3*marker+2]
        start = round((t-.4)*200)
        low = start + np.nanargmin(z[start:round(t*200)])
        delays.append(t-low/200)
    if abs(np.median(delays) - OFFSET) > .005:
        raise ValueError("Check clock alignment")
    print("Independent offsets (ms)", [round(t*1000) for t in delays], file=sys.stderr)


def run():
    with TemporaryDirectory() as folder, zipfile.ZipFile(ROOT/"QTM_tsv.zip") as archive:
        alignment(archive)
        exe = Path(folder)/"onsets"
        subprocess.run(["clang", "-O3", "-ISources/DrumDSP/include", "-x", "c", "-",
                        "Sources/DrumDSP/Detector.c", "-o", exe], input=DRIVER.encode(), check=True)
        writer = csv.writer(sys.stdout, lineterminator="\n")
        writer.writerow("take quantum offset_ms reference emitted matched".split())
        for name, ids in TRACKS.items():
            stem = "suspeso_tremolo_"+name+"0001"
            events = contacts(archive.read("tsv_unidentified/"+stem+".tsv"), ids)
            with wave.open(str(ROOT/(stem+"_video2.wav"))) as w:
                if w.getparams()[:3] != (1, 2, 44100):
                    raise ValueError("Unexpected recording")
                raw = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype("<f4")/32768
            for q in (64, 32):
                output = subprocess.check_output([exe, str(q)], input=raw.tobytes())
                times = list(map(float, output.splitlines()))
                for shift in (OFFSET, OFFSET-.020, OFFSET+.020):
                    writer.writerow([name, q, round(shift*1000), *counts(events, times, shift)])


if __name__ == "__main__":
    run()
