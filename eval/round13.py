"""Run archived and current engines on identical offline inputs. No capture or playback."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from round11 import replay, verify_sources
from round12 import BASE
from round9_summary import write

BUILD = Path("build/r13")
OUT = BUILD / "results"
PRIVATE = Path("eval/private_clips")
ARCHIVES = {"r11": BASE, "r12": "840e4bfc7b1ab11b15a3cba1ee392352d20f225e"}
VERSIONS = (*ARCHIVES, "default", "ensemble")
PARTS = ("couch", "all", "confirm", "synthetic", "private")
LAGS = (0, 30, 50, 80)
MEDIA = ("scene.json", "frames.gray", "mic.f32")
COUNTS = ("expected", "detected", "matched", "correct", "groups", "triggers", "onsets_matched",
          "complete", "chords", "singles", "single_correct", "single_extras")


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def input_digest(folder):
    return hashlib.sha256("".join(sha256(folder/f) for f in MEDIA).encode()).hexdigest()


def binary(version):
    if version in ARCHIVES:
        return BUILD / "engines" / version / "couch-drums-eval"
    return Path(".build/release/couch-drums-eval")


def build(version):
    cmd = ["swift", "build", "-c", "release", "--product", "couch-drums-eval"]
    if version not in ARCHIVES:
        subprocess.run(cmd, check=True)
        return
    # A reused package directory can pick up a stale source or package override.
    # Save only the resulting binary for explicitly requested --skip-build runs.
    binary(version).parent.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=BUILD, prefix=f"{version}-") as temp:
        root = Path(temp)
        files = ("Package.swift", "Sources", "Tests", "eval/Info.plist")
        archive = subprocess.check_output(["git", "archive", ARCHIVES[version], *files])
        subprocess.run(["tar", "-xf", "-"], input=archive, cwd=root, check=True)
        # Never overlay anything in the core or DSP.
        for source in ("main.swift", "Continuous.swift", "Sweep.swift", "MultiLimb.swift"):
            path = Path("Sources/DrumsEval") / source
            shutil.copyfile(path, root / path)
        cmd += ["-Xswiftc", "-DHISTORICAL_ENGINE"]
        subprocess.run(cmd, cwd=root, check=True)
        shutil.copy2(root / ".build/release/couch-drums-eval", binary(version))


def read(path):
    with path.open() as stream:
        return list(csv.DictReader(stream))


def scenes(part):
    folder = PRIVATE if part == "private" else BUILD / "synthetic"
    inputs = sorted(path.parent for path in folder.glob("*/scene.json"))
    if not inputs:
        raise ValueError(f"No {part} inputs under {folder}. Missing clips are never scored as zero.")
    if len({json.loads((d/"scene.json").read_text())["name"] for d in inputs}) != len(inputs):
        raise ValueError("Duplicate scene name")
    return inputs


def new_replay(version, part, flags, out=OUT, *, executable=None):
    def one(folder):
        # Raw private materials, IDs and per-event predictions stay local.
        trace = (folder if part == "private" else BUILD/folder.name) / "trace" / version
        trace.mkdir(parents=True, exist_ok=True)
        digest = input_digest(folder)
        output = subprocess.check_output([executable or binary(version), "multi-limb", folder, *flags],
                                         env=dict(os.environ, COUCH_TRACE=str(trace)), text=True)
        rows = [json.loads(line) for line in output.splitlines()]
        if [row["lag_ms"] for row in rows] != list(LAGS):
            raise ValueError(f"Missing lag in {folder}")
        for row in rows:
            row["input_sha256"] = digest
        return rows

    with ThreadPoolExecutor(3) as pool:
        rows = [r for block in pool.map(one, scenes(part)) for r in block]
    write(out/f"{version}-{part}.csv", rows)


def run(version, parts, *, out=OUT, mode=None, quantum=64):
    if quantum not in (32, 64):
        raise ValueError("Expected 32 or 64 frames")
    flags = ("--ensemble",) if (mode or version) == "ensemble" else ()
    for part in parts:
        print(f"Scoring {version} · {part}", flush=True)
        if part in ("synthetic", "private"):
            extra = ("--quantum", str(quantum)) if quantum != 64 else ()
            new_replay(version, part, flags + extra, out)
        else:
            replay(binary(version), version, part, out, BUILD/"trace", flags=flags, quantum=quantum)


def validate_inputs(parts):
    if "couch" in parts and sha256(Path("fixtures/couch-drums.mp4")) != (
            "5fec442a24616687e09dd04eb81ab67f0ebba35ce8379ef0f754567d689a322e"):
        raise ValueError("Edited couch fixture changed")
    for part in parts:
        if part in ("all", "confirm"):
            verify_sources(part == "confirm")
        if part in ("private", "synthetic"):
            scenes(part)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--parts", nargs="+", choices=PARTS, default=PARTS)
    parser.add_argument("--versions", nargs="+", choices=VERSIONS, default=VERSIONS)
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--build-only", action="store_true")
    args = parser.parse_args()
    OUT.mkdir(exist_ok=True, parents=True)
    if not args.build_only:
        validate_inputs(args.parts)
    built = set()
    for version in args.versions:
        if not args.skip_build and binary(version) not in built:
            build(version)
            built.add(binary(version))
        if not args.build_only:
            run(version, args.parts)
