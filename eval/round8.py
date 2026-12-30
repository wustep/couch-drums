"""Run independent scene replays concurrently, keeping manifest order in each CSV."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess

BIN = ".build/release/couch-drums-eval"


def collect(split, output, fixture, workers):
    if split == "fixture":
        for q in [64, 32]:
            for guided in [False, True]:
                name = ("guided" if guided else "fixture") + ("" if q == 64 else "-32")
                cmd = [BIN, "fixture", fixture, "--sweep", "--r7", "--split", "validation", "--quantum", str(q)]
                data = subprocess.check_output(cmd + (["--visual-guide"] if guided else []))
                (output/(name+".csv")).write_bytes(data)
        return
    if split == "synthetic":
        data = subprocess.check_output([BIN, "scenes", split])
    else:
        records = json.loads(Path("eval/r8/scenes.json" if split == "fresh" else "eval/scenes.json").read_text())

        def evaluate(record):
            rows = subprocess.check_output([BIN, "scenes", split], env=dict(os.environ, COUCH_SCENE=record["name"]))
            if len(rows.splitlines()) != 33:
                raise ValueError("Incomplete replay of "+record["name"])
            print(record["name"], flush=True)
            return rows

        with ThreadPoolExecutor(max_workers=workers) as pool:
            tables = list(pool.map(evaluate, (s for s in records if s["split"] == split)))
        data = tables[0] + b"".join(table.split(b"\n", 1)[1] for table in tables[1:])
    (output/(split+".csv")).write_bytes(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--fixture", default="fixtures/couch-drums.mp4")
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--parts", nargs="+", default=["synthetic", "dev", "sealed", "fixture", "fresh"],
                        choices=["dev", "sealed", "fresh", "synthetic", "fixture"])
    args = parser.parse_args()
    args.output.mkdir(exist_ok=True, parents=True)
    for part in args.parts:
        collect(part, args.output, args.fixture, args.workers)
