"""Compare both mic callback streams on Round 24's aligned PCM, without hardware I/O.

Only detector crossings are scored. Callers can supply learned floors and camera approach times.
The two independent references hear the ordinary prefix before each trial.
"""
import argparse
from collections import Counter, defaultdict
import ctypes as ct
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np

from onset_stability import QUANTA, THRESHOLDS, exercise_inputs, matches
from round13 import read, write

LOW, USUAL, HIGH = THRESHOLDS
GROUPS = (("hit", "hit"), ("scratch", "scrape"), ("None", "other"))
DRIVER = r"""
#include "DrumDSP.h"
#include <stddef.h>

static const char *check(CDKit *kit, const float *x, int n, double rate, int q,
                         double start, double end, float usual, float trial,
                         float floor, float trialFloor, const double *hints, int nHints,
                         double *times, int capacity, int *counts) {
    CDDetector refs[2] = {0};
    cd_prepare(kit, rate, rate);
    cd_settings(kit, usual, 0, 0, 0, true);
    cd_strikeFloor(kit, floor);
    int cursor = 0;
    uint64_t token = 0;
    bool started = false, complete = false;
    for (int i = 0; i < n && !complete; i += q) {
        int len = n-i < q ? n-i : q;
        double t = i/rate, through = t + len/rate;
        while (cursor < nHints && hints[cursor] <= t) {
            refs[0].approach = refs[1].approach = hints[cursor];
            cd_approach(kit, hints[cursor++]);
        }
        if (!token && through > start) {
            token = cd_beginMicComparison(kit, trial, trialFloor, start, end);
            if (!token) return "could not arm";
        }
        CDOnset expected[2];
        bool pending[2];
        for (int j = 0; j < 2; j++) {
            float level = j && token ? trial : usual;
            refs[j].strikeFloor = j && token ? trialFloor : floor;
            expected[j] = cd_detect(&refs[j], x+i, len, t, rate, level, 0, 0);
            pending[j] = expected[j].peak > 0 && expected[j].time >= start && expected[j].time < end;
        }
        cd_input(kit, x+i, len, t);
        // Finish a boundary rounded a fraction of a sample short. Never score padding.
        if (i+len == n && through < end) cd_input(kit, (float[]){0}, 1, n/rate);
        float l, r;
        cd_output(kit, &l, &r, 1, through); // drain attacks with no focused pad
        CDMicComparisonEvent e;
        while (cd_readMicComparison(kit, &e)) {
            if (e.token != token || complete) return "wrong token or event after completion";
            if (e.kind == CDMicStarted) {
                if (started || e.time != start) return "bad start";
                started = true;
            } else if (!started) return "missing start";
            else if (e.kind == CDMicComplete) {
                if (e.time != end || through + .5/rate < end) return "bad completion";
                complete = true;
            } else {
                int j = e.kind - CDMicUsual;
                if (j < 0 || j > 1 || !pending[j] || expected[j].time != e.time)
                    return "extra or mistimed crossing";
                if (counts[j] == capacity) return "output overflow";
                times[j*capacity + counts[j]++] = e.time;
                pending[j] = false;
            }
        }
        if (token && !started) return "late start";
        if (!complete && through >= end) return "late completion";
        if (pending[0] || pending[1]) return "missing crossing";
    }
    if (!complete || !cd_micComparisonValid(kit, token) || cd_dropped(kit)) return "invalid comparison";
    return NULL;
}

const char *replay(const float *x, int n, double rate, int q, double start, double end,
                   float usual, float trial, float floor, float trialFloor,
                   const double *hints, int nHints, double *times, int capacity, int *counts) {
    CDKit *kit = cd_createEmpty();
    const char *error = check(kit, x, n, rate, q, start, end, usual, trial, floor, trialFloor,
                              hints, nHints, times, capacity, counts);
    cd_destroy(kit);
    return error;
}
"""


def detector(src, scratch):
    dest = scratch / "comparison.dylib"
    subprocess.run(["clang", "-O3", "-dynamiclib", "-I", src/"include", "-x", "c", "-",
                    src/"Engine.c", src/"Detector.c", "-o", dest], input=DRIVER.encode(), check=True)
    run = ct.CDLL(str(dest)).replay
    run.argtypes = [ct.c_void_p, ct.c_int, ct.c_double, ct.c_int, ct.c_double, ct.c_double,
                    ct.c_float, ct.c_float, ct.c_float, ct.c_float, ct.c_void_p, ct.c_int,
                    ct.c_void_p, ct.c_int, ct.c_void_p]
    run.restype = ct.c_char_p
    return run


def compare(run, pcm, rate, q, cut, end, trial, floor=0, trial_floor=0, hints=()):
    hints = np.ascontiguousarray(hints, dtype="f8")
    if hints.ndim != 1 or not np.all(np.isfinite(hints)) or np.any(np.diff(hints) < 0):
        raise ValueError("Expected ordered camera approach times")
    x = np.ascontiguousarray(pcm, dtype="f4")
    if x.ndim != 1 or q not in QUANTA or rate <= 0 or not 0 <= cut < end <= len(x)/rate:
        raise ValueError("Expected mono input covering the comparison")
    out = np.empty((2, 2 + int(len(x)/(.012*rate))), dtype="f8")
    counts = np.zeros(2, dtype=np.intc)
    error = run(x.ctypes.data, len(x), rate, q, cut, end, USUAL, trial, floor, trial_floor, hints.ctypes.data, len(hints),
                out.ctypes.data, out.shape[1], counts.ctypes.data)
    if error:
        raise ValueError(error.decode())
    return tuple(row[:n] for row, n in zip(out, counts))


def score(marks, usual, trial):
    times = np.array([t for t, _ in marks])
    labels = np.array([kind for _, kind in marks])
    if np.any(np.diff(times) <= 0) or not set(labels) <= {kind for kind, _ in GROUPS}:
        raise ValueError("Unknown or unordered annotation")
    a, b = matches(times, usual), matches(times, trial)
    fields = dict(takes=1, usual_emitted=len(usual), trial_emitted=len(trial),
                  usual_outside_or_repeat=len(usual)-int(a.sum()), trial_outside_or_repeat=len(trial)-int(b.sum()))
    for label, name in GROUPS:
        mask = labels == label
        fields[name] = int(mask.sum())
        for suffix, flags in (("usual", a), ("trial", b), ("new", b & ~a), ("lost", a & ~b)):
            fields[name+"_"+suffix] = int((mask & flags).sum())
    return fields


def measure(run, inputs, baseline):
    aligned = {(r["dataset"], r["scene"], int(r["quantum"]), float(r["threshold"])): r for r in baseline}
    totals = defaultdict(Counter)
    for part, name, rate, pcm, marks, cut, end in inputs:
        if not marks or marks[0][0] < cut or marks[-1][0] >= end:
            raise ValueError("Expected marks inside the interval")
        for q in QUANTA:
            prior = aligned.pop((part, name, q, USUAL))
            for trial in (LOW, HIGH):
                fields = score(marks, *compare(run, pcm, rate, q, cut, end, trial))
                # Round 24's trial thresholds also applied to the prefix, if any.
                arm = aligned.pop((part, name, q, trial))
                for _, kind in GROUPS:
                    if (fields[kind] != int(prior[kind]) or fields[kind+"_usual"] != int(prior[kind+"_zero"])
                            or (not cut and fields[kind+"_trial"] != int(arm[kind+"_zero"]))):
                        raise ValueError("Round 24 aligned counts changed")
                totals[part, q, trial].update(fields)
    if aligned:
        raise ValueError("Missing Round 24 inputs")
    return [dict(dataset=part, quantum=q, usual=USUAL, trial=t, **fields)
            for (part, q, t), fields in totals.items()]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--dsp", type=Path, default=Path("Sources/DrumDSP"))
    args = parser.parse_args()
    with TemporaryDirectory() as scratch:
        run = detector(args.dsp, Path(scratch))
        rows = measure(run, exercise_inputs(), read(Path("eval/r24/stability.csv")))
    write(args.out, rows)
    print(f"{sum(r['takes'] for r in rows)} complete comparisons, {len(rows)} aggregate rows")
