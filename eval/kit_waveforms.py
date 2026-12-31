"""Compare legacy stereo renders byte for byte, then measure Acoustic and Felt.

Run on macOS with python3 eval/kit_waveforms.py. Pass --write to refresh the CSV.
Each strike has three seconds at 48 kHz, unity gain, center pan and no tuning.
Peak is the maximum over three alternates. RMS pools all samples including tails
and silence. T90 is the median time to accumulate 90% of each strike's energy.
The energy change is 10 log10 of the Felt to Acoustic energy ratio.
"""
import argparse
import csv
import ctypes as ct
import math
import statistics
import subprocess
import tempfile
from contextlib import contextmanager
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = "ca1a8961911d09a1eb1eb7b0818f34374d861228"
FRAMES = 3 * 48000
DRUMS = "leftKick rightKick snare rackTom floorTom hiHat ride crash1 crash2".split()
VELOCITIES = (32, 80, 115)


@contextmanager
def renderer(src, target):
    subprocess.run(["clang", "-O2", "-dynamiclib", "-I", src/"include", src/"Engine.c",
                    src/"Detector.c", ROOT/"eval/kit_waveforms.c", "-o", target], check=True)
    lib = ct.CDLL(str(target))
    lib.cd_create.argtypes = []
    lib.cd_create.restype = ct.c_void_p
    lib.cd_destroy.argtypes = [ct.c_void_p]
    lib.cd_destroy.restype = None
    lib.kit_measure.argtypes = [ct.c_void_p, ct.c_int, ct.c_int, ct.c_int, ct.c_int,
                                ct.POINTER(ct.c_float), ct.POINTER(ct.c_double)]
    lib.kit_measure.restype = ct.c_int
    dsp = lib.cd_create()
    pcm = (ct.c_float * (2 * FRAMES))()
    metrics = (ct.c_double * 3)()
    strike = 0

    def render(route, velocity):
        nonlocal strike
        if not lib.kit_measure(dsp, strike, route, velocity, FRAMES, pcm, metrics):
            raise ValueError(f"Invalid event or waveform in {target.name} at {route=} {velocity=} {strike=}")
        strike += 1
        return bytes(pcm), tuple(metrics)

    try:
        yield render
    finally:
        lib.cd_destroy(dsp)


def measure(before, current):
    groups = {}
    for route in range(36):
        for velocity in VELOCITIES:
            strikes = [current(route, velocity) for _ in range(4)]
            if route < 27:
                for alt, (pcm, _) in enumerate(strikes):
                    if before(route, velocity)[0] != pcm:
                        raise ValueError(f"Legacy PCM changed at {route=} {velocity=} {alt=}")
            variants = len({pcm for pcm, _ in strikes[:3]})
            if variants != 3 or strikes[3][0] != strikes[0][0]:
                raise ValueError(f"Expected distinct A B C A cycle at {route=} {velocity=}")
            peaks, powers, decay = zip(*(m for _, m in strikes[:3]))
            groups[route, velocity] = (max(peaks), math.sqrt(statistics.mean(powers)),
                                       statistics.median(decay), variants)
    return groups


def audit():
    scratch = ROOT/"build/r16/audit"
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as folder:
        work = Path(folder)
        (work/"include").mkdir()
        for file in ("Engine.c", "Detector.c", "include/DrumDSP.h"):
            blob = subprocess.check_output(["git", "show", f"{BASE}:Sources/DrumDSP/{file}"], cwd=ROOT)
            (work/file).write_bytes(blob)
        with renderer(work, work/"before.dylib") as before, \
                renderer(ROOT/"Sources/DrumDSP", work/"current.dylib") as current:
            return measure(before, current)


def paired(groups):
    for i, drum in enumerate(DRUMS):
        for velocity in VELOCITIES:
            row = dict(instrument=drum, velocity=velocity)
            for kit, start in (("acoustic", 9), ("felt", 27)):
                peak, rms, t90, count = groups[start+i, velocity]
                row.update({kit+"_peak": f"{peak:.6f}", kit+"_rms": f"{rms:.6f}",
                            kit+"_t90_ms": f"{t90:.3f}", kit+"_variants": count})
            db = 20 * math.log10(groups[27+i, velocity][1] / groups[9+i, velocity][1])
            yield dict(row, felt_energy_delta_db=f"{db:.3f}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    rows = list(paired(audit()))
    print("All 243 legacy stereo renders and 81 cycle repeats match", BASE[:7])
    print("All 108 route/velocity groups have finite, unclipped, distinct A B C A cycles")
    for v in VELOCITIES:
        selected = [row for row in rows if row["velocity"] == v]
        db = [float(row["felt_energy_delta_db"]) for row in selected]
        print(f"At velocity {v}, median energy change is {statistics.median(db):+.2f} dB "
              f"(range {min(db):+.2f} to {max(db):+.2f})")
    if args.write:
        path = ROOT/"eval/r16/kit_metrics.csv"
        path.parent.mkdir(exist_ok=True)
        with path.open("w", newline="") as out:
            writer = csv.DictWriter(out, fieldnames=rows[0].keys(), lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
