"""Post-run ablation only. Rebuild the frozen replay with the historical motion map.

Use a disposable package under build/. Leave the product, archived measurements,
scene labels, detector, calibration, connected tips and scoring procedure intact.
"""
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import round8


def source(commit, name):
    return subprocess.check_output(["git", "show", f"{commit}:{name}"]).decode()


def run():
    output = Path("build/grid-comparison")
    output.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=output) as folder:
        root = Path(folder)
        files = subprocess.check_output(["git", "ls-tree", "-r", "--name-only", "302eacf", "--",
                                         "Package.swift", "Sources", "Tests", "eval/Info.plist"]).decode()
        for name in files.splitlines():
            dest = root/name
            dest.parent.mkdir(exist_ok=True, parents=True)
            dest.write_bytes(subprocess.check_output(["git", "show", f"302eacf:{name}"]))
        name = "Sources/CouchDrumsCore/SceneMotion.swift"
        boundary = "/// Same prompt debounce"
        old = source("1044d44", name).split(boundary)[0]
        current = source("302eacf", name).split(boundary)[1]
        (root/name).write_text(old + boundary + current)
        subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"], cwd=root, check=True)
        round8.BIN = str(root/".build/release/couch-drums-eval")
        round8.collect("fresh", output, None, 4)
        for q in [64, 32]:
            cmd = [round8.BIN, "fixture", "fixtures/couch-drums.mp4", "--sweep", "--r7", "--visual-guide",
                   "--split", "validation", "--quantum", str(q)]
            (output/f"guided-{q}.csv").write_bytes(subprocess.check_output(cmd))


if __name__ == "__main__":
    run()
