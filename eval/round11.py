"""Replay both native engines with the same continuous scorer and original dense sweep."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess

from round9_summary import write

BASE = "8c1feae54538c1ce1853a5f1c6970ee482655124"
BUILD = Path("build/r11")
DATA = Path("eval/r11")
ROSTER = json.loads(Path("eval/r10/indoor.json").read_text())
DEV = {"room01", "room02"}
CONFIRM = (DATA/"confirmation.txt").read_text().splitlines()
HOME = [r for r in json.loads(Path("eval/r10/home.json").read_text()) if r["name"] in CONFIRM]


def build(version):
    root = Path(".")
    if version == "r10":
        root = BUILD/"r10"
        root.mkdir(parents=True, exist_ok=True)
        files = ["Package.swift", "Sources", "Tests", "eval/Info.plist"]
        archive = subprocess.check_output(["git", "archive", BASE, *files])
        subprocess.run(["tar", "-xf", "-"], input=archive, cwd=root, check=True)
        for source in ("main.swift", "SceneBench.swift", "Continuous.swift", "Sweep.swift"):
            path = Path("Sources/DrumsEval")/source
            (root/path).write_bytes(subprocess.check_output(["git", "show", f"8b5d78b:{path}"]))
    subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"], check=True, cwd=root)
    return root/".build/release/couch-drums-eval"


def verify_sources(confirm):
    manifest = DATA/"confirmation.sha256" if confirm else Path("eval/r10/play.sha256")
    lines = manifest.read_text().splitlines()
    expected = {r["stem"] + suffix for r in (HOME if confirm else ROSTER) for suffix in ("_times.txt", "_mic.mp4", "_mic.wav")}
    for line in lines:
        digest, path = line.split()
        expected.remove(Path(path).name)
        with open(path, "rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != digest:
                raise ValueError(f"Changed source: {path}")
    if expected:
        raise ValueError("Missing media hashes")


def run(version, part, out, skip_build=False):
    root = BUILD/"r10" if version == "r10" else Path(".")
    binary = root/".build/release/couch-drums-eval" if skip_build else build(version)
    replay(binary, version, part, out, BUILD/"trace")


def replay(binary, version, part, out, trace_root, *, flags=(), quantum=64):
    if quantum not in (32, 64):
        raise ValueError("Expected 32 or 64 frames")
    trace = trace_root/version
    trace.mkdir(exist_ok=True, parents=True)
    if part in ("couch", "varying"):
        args = [binary, "fixture", "fixtures/couch-drums.mp4", "--sweep", "--r7", "--r9",
                "--split", "validation", "--quantum", str(quantum), "--lookahead", "0", "--visual-guide"]
        if part == "varying":
            args.append("--vary-lag")
        data = subprocess.check_output([*args, *flags], env=dict(os.environ, COUCH_TRACE=str(trace)))
        (out/f"{version}-{part}.csv").write_bytes(data)
        return

    if quantum != 64:
        flags = (*flags, "--quantum", str(quantum))

    def one(name):
        data = subprocess.check_output([binary, "scenes", "continuous", *flags],
                                       env=dict(os.environ, COUCH_TRACE=str(trace), COUCH_SCENE=name,
                                                COUCH_CONFIRM="1" if part == "confirm" else "0"))
        rows = list(csv.DictReader(data.decode().splitlines()))
        if len(rows) != (4 if name in DEV else 2) or any(row["scene"] != name for row in rows):
            raise ValueError(f"Missing recording: {name}")
        return rows

    names = CONFIRM if part == "confirm" else [
        r["name"] for r in ROSTER if part == "all" or r["name"] in DEV
    ]
    # Each video decoder can already run several threads per recording.
    with ThreadPoolExecutor(2) as pool:
        rows = [r for block in pool.map(one, names) for r in block]
    write(out/f"{version}-{part}.csv", rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("part", choices=["dev", "all", "confirm", "couch"])
    parser.add_argument("--versions", nargs="+", choices=["r10", "r11"], default=["r10", "r11"])
    parser.add_argument("--out", type=Path, default=BUILD/"results")
    parser.add_argument("--skip-build", action="store_true", help="Reuse previously built paired binaries")
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    if args.part != "couch":
        verify_sources(args.part == "confirm")
    for version in args.versions:
        run(version, args.part, args.out, args.skip_build)
