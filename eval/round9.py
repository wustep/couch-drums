"""Replay identical guide and scoring code against three complete native engines."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import subprocess

from r9_data import BUILD, membership, records

BASELINES = {"r7": "1044d44253c9e4f51f677daff58df4c8a2927180", "r8": "10d4d01ca4565ee6195f77d02430255a12f3e47e"}


def build(version):
    root = Path(".")
    cmd = ["swift", "build", "-c", "release", "--product", "couch-drums-eval"]
    if version in BASELINES:
        root = BUILD/version
        root.mkdir(exist_ok=True, parents=True)
        data = subprocess.check_output(["git", "archive", BASELINES[version], "Package.swift", "Sources",
                                        "Tests", "eval/Info.plist"])
        subprocess.run(["tar", "-xf", "-"], input=data, cwd=root, check=True)
        # The only overlay is the measurement harness. No DSP or core edits.
        harness = Path("Sources/DrumsEval/SceneBench.swift")
        shutil.copyfile(harness, root/harness)
        if version == "r7":
            cmd += ["-Xswiftc", "-DROUND7"]
    subprocess.run(cmd, cwd=root, check=True)


def replay(version, split, out, workers):
    binary = (BUILD/version if version in BASELINES else Path("."))/".build/release/couch-drums-eval"
    if split == "control":
        data = subprocess.check_output([binary, "scenes", split])
    else:
        def evaluate(record):
            rows = subprocess.check_output([binary, "scenes", split], env=dict(os.environ, COUCH_SCENE=record["name"]))
            if len(rows.splitlines()) != 41:
                raise ValueError("Incomplete replay of "+record["name"])
            print(version, split, record["name"], flush=True)
            return rows

        with ThreadPoolExecutor(max_workers=workers) as pool:
            tables = list(pool.map(evaluate, records(split)))
        data = tables[0] + b"".join(table.split(b"\n", 1)[1] for table in tables[1:])
    (out/f"{version}-{split}.csv").write_bytes(data)


def fixture(out, workers):
    binary = Path(".build/release/couch-drums-eval")
    jobs = [(kit, guided, q, wait) for kit in ("couch", "starter") for guided in (True, False)
            for q in (64, 32) for wait in ([0, 10, 20, 30] if q == 64 and guided else [0])]

    def evaluate(job):
        kit, guided, q, wait = job
        cmd = [binary, "fixture", "fixtures/couch-drums.mp4", "--sweep", "--r7", "--r9", "--split",
               "validation", "--quantum", str(q), "--lookahead", str(wait)]
        if guided:
            cmd.append("--visual-guide")
        if kit == "starter":
            cmd.append("--starter")
        rows = subprocess.check_output(cmd)
        if len(rows.splitlines()) != 5:
            raise ValueError("Incomplete fixture")
        print(job, flush=True)
        return rows

    tables = {}
    with ThreadPoolExecutor(max_workers=workers) as pool:
        for (kit, guided, _, _), rows in zip(jobs, pool.map(evaluate, jobs)):
            name = kit + ("" if guided else "-cold") + ".csv"
            tables[name] = tables[name] + rows.split(b"\n", 1)[1] if name in tables else rows
    for name, data in tables.items():
        (out/name).write_bytes(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--versions", nargs="+", choices=["r7", "r8", "r9"], default=["r7", "r8", "r9"])
    parser.add_argument("--parts", nargs="+", choices=["fixed", "blind", "control", "couch"], default=["fixed", "blind", "control", "couch"])
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--skip-build", action="store_true")
    args = parser.parse_args()
    membership()
    args.out.mkdir(exist_ok=True, parents=True)
    for version in args.versions:
        if not args.skip_build:
            build(version)
        for part in args.parts:
            if part != "couch":
                replay(version, part, args.out, args.workers)
            elif version == "r9":
                fixture(args.out, args.workers)
