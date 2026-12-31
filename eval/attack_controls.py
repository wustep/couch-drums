"""Pair the real C detector on complete, uncalibrated recordings, rolls and negatives.

Uses local inputs only. The two detector sources are compiled into separate executables.
No camera, calibration, start offset, gain normalization or playback.
"""
import argparse
import csv
import hashlib
import io
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import wave
import zipfile

import numpy as np

import oslo_rolls
from greatest_hits import ROOT
from r10_data import OLD, training
from round11 import ROSTER, HOME

BASE = "3f41982356ecd3ca23e6a2b8e59504b2a8d0c6d0"
QUANTA = (64, 32)
DRIVER = r"""
#include "DrumDSP.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    if (argc != 3) return 1;
    int q = atoi(argv[1]);
    double rate = atof(argv[2]);
    if ((q != 64 && q != 32) || !(rate > 0)) return 1;
    float x[64];
    long i = 0;
    CDDetector d = {0};
    for (;;) {
        int n = (int)fread(x, sizeof(float), q, stdin);
        if (!n) return ferror(stdin) ? 1 : 0;
        CDOnset hit = cd_detect(&d, x, n, i/rate, rate, .018f, 0, INFINITY);
        if (hit.peak > 0) printf("%.12f\n", hit.time);
        i += n;
    }
}
"""


def compile_detector(src, exe):
    subprocess.run(["clang", "-O3", "-I", src/"include", "-x", "c", "-", src/"Detector.c", "-o", exe],
                   input=DRIVER.encode(), check=True)


def archive_detector(folder):
    (folder/"include").mkdir(parents=True)
    for name in ("Detector.c", "include/DrumDSP.h"):
        (folder/name).write_bytes(subprocess.check_output(["git", "show", f"{BASE}:Sources/DrumDSP/{name}"]))


def roster():
    avoid = {r["stem"][:19] for r in ROSTER + HOME} | {s[:19] for s in training()}
    takes = [r["stem"] for r in OLD if r["stem"][:19] not in avoid]
    if len(set(takes)) != len(takes) or len(takes) != 29 or len({s[:19] for s in takes}) != 15:
        raise ValueError("Changed recording split")
    return takes


def hashes():
    result = {}
    for ledger in ("r7/media", "r8/media", "r9/play", "r8/oslo"):
        for line in Path(f"eval/{ledger}.sha256").read_text().splitlines():
            digest, name = line.split()
            if result.setdefault(Path(name), digest) != digest:
                raise ValueError("Conflicting media hashes")
    return result


def checked(path, expected):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected[path]:
        raise ValueError(f"Changed input {path}")
    return data


def left_pcm(data, channels, rate):
    with wave.open(io.BytesIO(data)) as audio:
        width = audio.getsampwidth()
        if audio.getnchannels() != channels or audio.getframerate() != rate or width not in (2, 4):
            raise ValueError("Unexpected mic format")
        pcm = np.frombuffer(audio.readframes(audio.getnframes()), f"<i{width}")
        if len(pcm) != channels * audio.getnframes():
            raise ValueError("Truncated recording")
        return pcm[::channels].astype("<f4") / np.float32(2**(width*8-1))


def tally(marks, triggers):
    """The published annotations here have disjoint ±35 ms windows.

    Annotations are sparse. Preserve unclassified and repeated detections as
    distinct outcomes. A crossing on an unclassified mark has no hit credit.
    """
    if any(b[0] - a[0] <= .070 for a, b in zip(marks, marks[1:])):
        raise ValueError("Overlapping annotation windows")
    if any(kind not in ("hit", "scratch", "None") for _, kind in marks):
        raise ValueError("Unknown mark")
    matched = set()
    repeats = 0
    for t in triggers:
        nearest = min(range(len(marks)), key=lambda i: abs(marks[i][0] - t), default=None)
        if nearest is not None and abs(marks[nearest][0] - t) <= .035 + 1e-12:
            repeats += nearest in matched
            matched.add(nearest)
    counts = {}
    for kind, label in (("hit", "hits"), ("scratch", "scratches"), ("None", "unknown")):
        counts[label] = sum(k == kind for _, k in marks)
        counts[label+"_triggered"] = sum(marks[i][1] == kind for i in matched)
    return dict(**counts, repeated=repeats, outside=len(triggers)-len(matched)-repeats,
                emitted=len(triggers))


def recordings():
    digests = hashes()
    for stem in roster():
        marks = [(float(t), kind) for t, _, kind, _ in
                 (line.split() for line in checked(ROOT/(stem+"_times.txt"), digests).decode().splitlines())]
        x = left_pcm(checked(ROOT/(stem+"_mic.wav"), digests), 2, 96000)
        yield "field", stem, 96000, x, marks, None

    # Keep Round 8's independently established optical clock and fixed interval.
    root = oslo_rolls.ROOT
    with zipfile.ZipFile(io.BytesIO(checked(root/"QTM_tsv.zip", digests))) as archive:
        for name, ids in oslo_rolls.TRACKS.items():
            stem = "suspeso_tremolo_" + name + "0001"
            optical = oslo_rolls.contacts(archive.read("tsv_unidentified/"+stem+".tsv"), ids)
            x = left_pcm(checked(root/(stem+"_video2.wav"), digests), 1, 44100)
            yield "rolls", name, 44100, x, optical, oslo_rolls.OFFSET


def controls():
    """Yield (case name, Float32 mono PCM, reference seconds) for the exact initial run."""
    rate = 48000
    rng = np.random.default_rng(21)
    n = 30*rate
    t = np.arange(n)/rate
    for sd in [.008, .03, .12]:
        yield 'stationary-'+str(sd), (rng.normal(size=n)*sd).astype('f4'), ()
    phase = np.mod(t, .5)
    amp = np.sin(np.pi*phase/.5)**2
    yield '60-slow-rubs', (rng.normal(size=n)*.05*amp).astype('f4'), ()
    yield '60-rough-rubs', (rng.normal(size=n)*.05*amp*(.70+.30*np.cos(2*np.pi*27*t))).astype('f4'), ()
    yield '60-tonal-swells', (amp*.12*(np.sin(2*np.pi*210*t)+.5*np.sin(2*np.pi*843*t))).astype('f4'), ()
    points = np.arange(0, 30, .5)
    for tau in [.02, .06, .14]:
        x = rng.normal(size=n)*.125*np.exp(-phase/tau)
        yield '60-decays-'+str(tau), x.astype('f4'), points
    for decay in [.2, .45]:
        x = np.zeros(n)
        first = rng.normal(size=1200)*.15*np.exp(-np.arange(1200)/480)
        for i in points:
            a = round(i*rate)
            b = a + round(rate*rng.uniform(.020, .060))
            x[a:a+len(first)] += first
            x[b:b+len(first)] += decay*first
        yield '60-scaled-repeats-'+str(decay), x.astype('f4'), points


def evaluate(engines, generated_only=False):
    def run(dataset, name, rate, samples, marks, offset):
        for q in QUANTA:
            for version, exe in engines.items():
                data = subprocess.check_output([exe, str(q), str(rate)], input=samples.tobytes())
                triggers = list(map(float, data.splitlines()))
                if offset is None:
                    counts = tally(marks, triggers)
                else:
                    hits, emitted, matched = oslo_rolls.counts(marks, triggers, offset)
                    counts = {k: "" for k in tally([], [])}
                    counts.update(hits=hits, hits_triggered=matched, emitted=emitted, outside=emitted-matched)
                yield dict(dataset=dataset, take=name, rate=rate, quantum=q, version=version, **counts)
    if not generated_only:
        for case in recordings():
            yield from run(*case)
    for name, samples, events in controls():
        yield from run("synthetic", name, 48000, samples, [(t, "hit") for t in events], None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--dsp", type=Path, default=Path("Sources/DrumDSP"))
    parser.add_argument("--generated-only", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory() as scratch:
        root = Path(scratch)
        before = root/"before"
        archive_detector(before)
        engines = {"r20": root/"r20", "candidate": root/"candidate"}
        compile_detector(before, engines["r20"])
        compile_detector(args.dsp, engines["candidate"])
        rows = list(evaluate(engines, args.generated_only))
    with args.output.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0], lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    main()
