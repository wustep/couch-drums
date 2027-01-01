"""Check the live MIDI completion fence against the last engine without it.

From the repository root run
    python3 -B eval/r44/midi_finish.py build/astra44-midi-eval/generated.csv
    cmp eval/r44/generated.csv build/astra44-midi-eval/generated.csv

The immediate column is a hypothetical Finish that only polls notes already
rendered at the cutoff. Round 43 had no live MIDI file recorder. Both engines
continue playing, so the full old stream is the independent in-window oracle.
The caller simulates delayed camera submission and surface routing in C. It
does not exercise a physical device, the Swift UI or MIDI file encoding.
"""
import argparse
import csv
import ctypes as ct
from hashlib import sha256
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

BASELINE = "5e4193e0250b7e6d5f5aefe0f6db4f2cac4a13ec"
PROBE = Path(__file__).with_suffix(".c")
DSP = Path("Sources/DrumDSP")


class Result(ct.Structure):
    _fields_ = [(k, ct.c_int) for k in "total before mic commands after immediate retained wait".split()] + [
        ("events", ct.c_double * 9 * 128), ("left", ct.c_float * 30720), ("right", ct.c_float * 30720)]


def build(work, old):
    source = DSP
    if old:
        source = work / "r43"
        (source / "include").mkdir(parents=True)
        for file in ("Engine.c", "Detector.c", "include/DrumDSP.h"):
            (source / file).write_bytes(subprocess.check_output(["git", "show", f"{BASELINE}:{DSP / file}"]))
    dest = work / ("old.dylib" if old else "new.dylib")
    flags = ["-DREFERENCE"] if old else []
    subprocess.run(["clang", "-O2", "-dynamiclib", "-Wall", *flags, "-I", source / "include",
                    PROBE, source / "Engine.c", source / "Detector.c", "-o", dest], check=True)
    library = ct.CDLL(str(dest))
    library.result_size.restype = ct.c_size_t
    if library.result_size() != ct.sizeof(Result):
        raise ValueError("C and Python replay layouts differ")
    replay = library.replay
    replay.argtypes = [ct.c_int, ct.c_int, ct.c_int, ct.POINTER(Result)]
    replay.restype = ct.c_int
    return replay


def compare(engines, q, path, ms):
    old, new = Result(), Result()
    for run, result in zip(engines, (old, new)):
        line = run(q, path, ms, ct.byref(result))
        if line:
            raise ValueError(f"{q} frames, path {path}, lag {ms} failed at {PROBE.name}:{line}")
    pcm = bytes(old.left) + bytes(old.right)
    if pcm != bytes(new.left) + bytes(new.right) or not any(pcm):
        raise ValueError("Changed or silent stereo render")
    if new.total != old.total or bytes(new.events) != bytes(old.events):
        raise ValueError("Changed note or timing")
    if not old.immediate < new.retained == old.commands + old.mic:
        raise ValueError("Missing final notes")
    return dict(frames=q, path=("camera", "direct", "surface")[path], lookahead_ms=ms,
                events=old.total, pre_arm=old.before, post_cutoff=old.after,
                mic_notes=old.mic, manual_camera_notes=old.commands, immediate=old.immediate,
                retained=new.retained, finish_wait_frames=new.wait, pcm_sha256=sha256(pcm).hexdigest(),
                events_sha256=sha256(bytes(old.events)[:old.total * ct.sizeof(old.events[0])]).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.out.parent) as work:
        engines = [build(Path(work), old) for old in (True, False)]
        rows = [compare(engines, q, path, ms) for q in (64, 32)
                for path in range(3) for ms in ((0, 150) if path else (0,))]
    with args.out.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0], lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(f"{len(rows)} paired replays, identical stereo samples and note events")
