"""Render isolated strikes on macOS, compare both stereo channels, and verify the saved R43 ledger.

Run python3 eval/damping.py from the checkout. --write refreshes the ledger.
The archived engine and the selected engine each use the corresponding public
CDRoute layout. Only aggregate metrics and hashes leave memory.

Every built-in slot gets three alternates at each velocity. Direct hits use
velocities 32 and 115. The queued mic-impact path supplies 80. The paired
pans are -0.6, +0.6 and center, with respective built-in tunings of -3, 0
and +3 semitones. One generated noise import plays untuned. Tail deltas
use 10 log10 of the pooled stereo energy ratio after the 5 ms attack.
"""
import argparse
from contextlib import contextmanager
import csv
import ctypes as ct
from functools import lru_cache
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

import numpy as np

from kit_waveforms import ROOT, VELOCITIES

BEFORE = "fac394173423cec2c9f899075aa4fabd982b2c3f"
OUT = ROOT / "eval/r43"
FRAMES = 120_000  # Whole 32f and 64f buffers, including silence after the longest strike.
KITS = ("Metal", "Acoustic", "Electronic", "Felt")
DEPTHS = (.5, 1.0)


@contextmanager
def renderer(source, target, legacy=False):
    subprocess.run(["clang", "-O2", "-dynamiclib", *(["-DLEGACY"] if legacy else []),
                    "-I", source/"include", source/"Engine.c", source/"Detector.c",
                    OUT/"render.c", "-o", target], check=True)
    lib = ct.CDLL(str(target))
    lib.damping_kit.argtypes = []
    lib.damping_kit.restype = ct.c_void_p
    lib.cd_destroy.argtypes = [ct.c_void_p]
    lib.cd_destroy.restype = None
    lib.damping_strike.argtypes = [ct.c_void_p, *([ct.c_int]*4), *([ct.c_float]*3), ct.c_int,
                                   np.ctypeslib.ndpointer(dtype=np.float32, flags="C_CONTIGUOUS")]
    kit = lib.damping_kit()
    if not kit:
        raise ValueError("Could not prepare the built-in sounds and import")

    def play(q, rate, slot, velocity, pan, tuning, damping):
        stereo = np.empty((2, FRAMES), dtype=np.float32)
        if not lib.damping_strike(kit, q, rate, slot, velocity, pan, tuning, damping, FRAMES, stereo):
            raise ValueError(f"Changed strike or event at {q=} {rate=} {slot=} {velocity=} {damping=}")
        if not np.isfinite(stereo).all() or not 0 < np.abs(stereo).max() < 1 or stereo[:, -1].any():
            raise ValueError("Empty, clipped, nonfinite or truncated output")
        return stereo

    try:
        yield play
    finally:
        lib.cd_destroy(kit)


@lru_cache
def envelope(rate, depth):
    # Evaluate directly from elapsed output time, independent of the
    # recurrence and pitch increment used by the voice renderer.
    attack = int(np.ceil(.005*rate))
    db = 60 * np.arange(1, FRAMES-attack+1) / (rate * (.060/depth**2))
    return attack, np.power(10., -db/20), int(np.searchsorted(db, 100.))


def energy(pcm):
    return np.einsum("ij,ij->", pcm, pcm, dtype=np.float64)


def check(original, damped, rate, depth):
    attack, gain, stop = envelope(rate, depth)
    if original[:, :attack].tobytes() != damped[:, :attack].tobytes():
        raise ValueError("Changed attack bytes")
    tail = damped[:, attack:]
    expected = original[:, attack:] * gain
    # At exactly -100 dB a floating-point recurrence can round to either
    # side of the cut. Permit this one frame to be either rendered or zero.
    limit = stop if not tail[:, stop].any() else stop+1
    if not np.allclose(tail[:, :limit], expected[:, :limit], rtol=5e-7, atol=0) or tail[:, limit:].any():
        raise ValueError("Changed tone, stereo balance, exponential gain, or -100 dB stop")
    return energy(tail)


def measure(before, current, source, q, rate, slots):
    imported = source == "Import"
    attack = int(np.ceil(.005*rate))
    old_hash, off_hash, half_hash, full_hash = (sha256() for _ in range(4))
    natural = 0.
    tails = [0., 0.]
    count = 0
    for slot in slots:
        for velocity, pan, pitch in zip(VELOCITIES, (-.6, .6, 0.), (-3, 0, 3), strict=True):
            args = q, rate, slot, velocity, pan, 0 if imported else pitch
            # A full three-strike cycle returns the slot/layer to its first
            # alternate. The import has just one waveform.
            old = [before(*args, 0) for _ in range(1 if imported else 3)]
            if len({sha256(x).digest() for x in old}) != len(old):
                raise ValueError("Expected three distinct built-in alternates")
            for original in old:
                off = current(*args, 0)
                if not np.array_equal(original.view("u4"), off.view("u4")):
                    raise ValueError(f"Default PCM changed at {args=}")
                left, right = (energy(channel[None, :]) for channel in off)
                if abs((right-left)/(right+left) - pan) > 5e-7:
                    raise ValueError("Unexpected equal-power pan")
                old_hash.update(original)
                off_hash.update(off)
                natural += energy(original[:, attack:])
                count += 1
            for i, (depth, digest) in enumerate(zip(DEPTHS, (half_hash, full_hash), strict=True)):
                for original in old:
                    test = current(*args, depth)
                    digest.update(test)
                    tails[i] += check(original, test, rate, depth)
    if not 0 < tails[1] < tails[0] < natural:
        raise ValueError("Expected progressively lower post-attack energy")
    return dict(source=source, rate=rate, quantum=q, strikes=count,
                old_sha256=old_hash.hexdigest(), off_sha256=off_hash.hexdigest(),
                half_sha256=half_hash.hexdigest(), full_sha256=full_hash.hexdigest(),
                half_tail_db=f"{10*np.log10(tails[0]/natural):.3f}", full_tail_db=f"{10*np.log10(tails[1]/natural):.3f}")


def audit(source):
    scratch = ROOT / "build/astra43-sound"
    scratch.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=scratch) as folder:
        base = Path(folder)
        (base/"include").mkdir()
        for file in ("Engine.c", "Detector.c", "include/DrumDSP.h"):
            old = subprocess.check_output(["git", "show", f"{BEFORE}:Sources/DrumDSP/{file}"], cwd=ROOT)
            (base/file).write_bytes(old)
        with renderer(base, base/"before.dylib", legacy=True) as before, \
                renderer(source, base/"current.dylib") as current:
            for i, name in enumerate((*KITS, "Import")):
                slots = range(9*i, 9*i+9) if i < 4 else [36]
                for rate in ((48000,) if i < 4 else (48000, 44100)):
                    a, b = [measure(before, current, name, q, rate, slots) for q in (64, 32)]
                    if {**a, "quantum": 32} != b:
                        raise ValueError("Changing the audio block size changed the render")
                    yield a
                    yield b


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=ROOT/"Sources/DrumDSP")
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    rows = list(audit(args.source))
    path = OUT/"damping.csv"
    if args.write:
        with path.open("w", newline="") as out:
            writer = csv.DictWriter(out, fieldnames=rows[0], lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
    with path.open() as stream:
        if list(csv.DictReader(stream)) != [{k: str(v) for k, v in r.items()} for r in rows]:
            raise ValueError("Damping metrics differ from the saved ledger")
    print(f"{sum(r['strikes'] for r in rows)} exact natural stereo matches · two protected attacks per strike")
    for r in rows[::2]:
        print(r["source"], r["rate"], "Hz · 64f = 32f · tail at 50% and 100%", r["half_tail_db"], r["full_tail_db"], "dB")
