"""Measure cold detector sensitivity to block alignment and input level, with no audio I/O."""
import argparse
import ctypes as ct
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from attack_controls import QUANTA, recordings
from holdout import EXERCISES
from oslo_rolls import START, END
from round13 import input_digest, read, scenes, write

# Exact same PCM. At half or twice the threshold, relative level changes by
# about 6 dB without introducing clipping, AGC or quantization artifacts.
THRESHOLDS = (.009, .018, .036)
PHASES = 8
DRIVER = r"""
#include "DrumDSP.h"
#include <math.h>
int replay(const float *x, int n, double rate, int q, float level, int offset, double *times, int capacity) {
    CDDetector state = {0};
    int found = 0;
    for (int i = 0; i < n; i += q) {
        int length = n - i < q ? n - i : q;
        CDOnset e = cd_detect(&state, x+i, length, (i-offset)/rate, rate, level, 0, INFINITY);
        if (e.peak > 0) {
            if (found == capacity) return -1;
            times[found++] = e.time;
        }
    }
    return found;
}
"""


def detector(src, scratch):
    dest = scratch/"detector.dylib"
    subprocess.run(["clang", "-O3", "-dynamiclib", "-I", src/"include", "-x", "c", "-", src/"Detector.c",
                    "-o", dest], input=DRIVER.encode(), check=True)
    run = ct.CDLL(str(dest)).replay
    run.argtypes = [ct.c_void_p, ct.c_int, ct.c_double, ct.c_int, ct.c_float, ct.c_int, ct.c_void_p, ct.c_int]
    run.restype = ct.c_int
    return run


def scan(run, padded, rate, quantum, level, phase):
    # Move the block boundary, never the source clock or label times.
    offset = phase * quantum // PHASES
    audio = padded[64-offset:]
    out = np.empty(2 + int(len(audio) / (.012 * rate)), dtype="f8")
    n = run(audio.ctypes.data, len(audio), rate, quantum, level, offset, out.ctypes.data, len(out))
    if not 0 <= n <= len(out):
        raise ValueError("Detector output overflow")
    return out[:n]


def matches(targets, emitted):
    """One-to-one nearest timing assignment, including overlapping windows."""
    remaining = set(range(len(targets)))
    found = np.zeros(len(targets), dtype=bool)
    for t in emitted:
        lo, hi = np.searchsorted(targets, (t - .035000001, t + .035000001))
        idx = min((i for i in range(lo, hi) if i in remaining), default=None,
                  key=lambda i: (abs(t - targets[i]), i))
        if idx is not None and abs(t - targets[idx]) <= .035 + 1e-12:
            remaining.remove(idx)
            found[idx] = True
    return found


def exercise_inputs():
    for part, name, rate, pcm, marks, offset in recordings():
        if offset is not None:
            yield part, name, rate, pcm, [(t + offset, "hit") for t in marks], START + offset, END + offset
        else:
            yield part, name, rate, pcm, marks, 0, len(pcm) / rate
    frozen = {(r["dataset"], r["scene"]): r["input_sha256"] for r in read(Path("eval/r22/scores.csv"))}
    jobs = [(part, folder, None) for part in ("private", "synthetic") for folder in scenes(part)]
    jobs += [(c.dataset, c.folder, c.digest) for c in EXERCISES.values()]
    for part, folder, digest in jobs:
        data = json.loads((folder/"scene.json").read_bytes())
        name = data["name"]
        if input_digest(folder) != (digest or frozen[part, name]):
            raise ValueError("Input fingerprint changed")
        samples = np.memmap(folder/"mic.f32", dtype="<f4", mode="r")
        marks = [(t, "hit") for t in sorted({r["time"] for r in data["labels"]})]
        yield part, name, data["rate"], samples, marks, data["cut"], len(samples)/data["rate"]


def summary(flags, counts, labels):
    votes = np.stack(flags)
    totals = votes.sum(axis=0)
    fields = dict(emitted=int(sum(counts)), outside_or_repeat=int(sum(counts) - totals.sum()))
    for group, name in (("hit", "hit"), ("scratch", "scrape"), ("None", "other")):
        hit = totals[labels == group]
        fields[name] = len(hit)
        fields[name+"_matched"] = int(hit.sum())
        fields[name+"_always"] = int((hit == len(flags)).sum())
        fields[name+"_never"] = int((hit == 0).sum())
        fields[name+"_zero"] = int(votes[0, labels == group].sum())
    if fields["outside_or_repeat"] < 0 or sum(fields[k] for k in ("hit", "scrape", "other")) != len(labels):
        raise ValueError("Unknown or duplicate assignment")
    return fields


def measure(run, inputs):
    for part, name, rate, pcm, marks, cut, end in inputs:
        padded = np.pad(np.ascontiguousarray(pcm, dtype="f4"), (64, 0))
        times = np.array([m[0] for m in marks])
        labels = np.array([m[1] for m in marks])
        if (not len(times) or np.any(np.diff(times) <= 0) or not 0 <= cut < end
                or times[0] < cut or times[-1] >= end):
            raise ValueError("Expected ordered reference groups inside the interval")
        for q in QUANTA:
            for level in THRESHOLDS:
                flags, counts = [], []
                for phase in range(PHASES):
                    ts = scan(run, padded, rate, q, level, phase)
                    selected = ts[(ts >= cut) & (ts < end)]
                    flags.append(matches(times, selected))
                    counts.append(len(selected))
                yield dict(dataset=part, scene=name, quantum=q, threshold=level, phases=PHASES,
                           **summary(flags, counts, labels))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--dsp", type=Path, default=Path("Sources/DrumDSP"))
    args = parser.parse_args()
    with TemporaryDirectory() as scratch:
        run = detector(args.dsp, Path(scratch))
        rows = list(measure(run, exercise_inputs()))
    write(args.out, rows)
    print(f"{len(rows)} aggregate rows, {len(rows)*PHASES} cold starts")
