"""Run only the prespecified operating point. Archive engines with a shared SceneBench."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import json
import os
from pathlib import Path
import shutil
import subprocess

from r10_data import BUILD, DATA, OLD
from round9 import BASELINES
from round9_summary import group, paired, totals, write
import release

BASES = dict(BASELINES, r9="0822572d398045afc8ac8c3020e7286d05db2f17")


def build(version):
    root = BUILD/version
    root.mkdir(exist_ok=True, parents=True)
    archive = subprocess.check_output(["git", "archive", BASES[version], "Package.swift", "Sources",
                                       "Tests", "eval/Info.plist"])
    subprocess.run(["tar", "-xf", "-"], cwd=root, input=archive, check=True)
    path = Path("Sources/DrumsEval/SceneBench.swift")
    shutil.copyfile(path, root/path)
    flags = ["-Xswiftc", "-DROUND7"] if version == "r7" else []
    subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"]+flags, cwd=root, check=True)


def run(version, part, out, trace=False, binary=None):
    if binary is None:
        binary = (BUILD/version if version in BASES else Path("."))/".build/release/couch-drums-eval"
    scenes = (OLD[:22] if part == "fixed" else OLD[22:] if part == "blind" else
              json.loads((DATA/f"{part}.json").read_text()))
    env = dict(os.environ, COUCH_PRIMARY="1")
    if trace:
        (BUILD/"trace").mkdir(exist_ok=True)
        env["COUCH_TRACE"] = str(BUILD/"trace")
    def one(scene):
        result = subprocess.check_output([binary, "scenes", part], env=dict(env, COUCH_SCENE=scene["name"]))
        print(version, part, scene["name"], flush=True)
        rows = list(csv.DictReader(result.decode().splitlines()))
        if [r["mode"] for r in rows] != ["vision","assisted"]:
            raise ValueError("Missing condition")
        return rows
    with ThreadPoolExecutor(5) as pool:
        rows = [row for group in pool.map(one, scenes) for row in group]
    if version in BASES and part != "indoor":
        archive = [r for subset in ("fixed","blind") for r in release.read(Path("eval/r9")/f"{version}-{subset}.csv")]
        primary = {(r["scene"],r["mode"]):r for mode in release.TARGETS for r in group(archive,mode)}
        for row in rows:
            if row != primary[row["scene"],row["mode"]]:
                raise ValueError(f"Archive disagreement: {row}")
    write(out/f"{version}-{part}.csv", rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["build","audit","home","indoor"])
    parser.add_argument("--out", type=Path, default=BUILD/"results")
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    if args.stage == "build":
        for version in BASES:
            build(version)
    elif args.stage == "audit":
        for part in ("fixed","blind"):
            run("r9", part, args.out, trace=True)
    else:
        for version in [*BASES, "r10"]:
            run(version, args.stage, args.out)
