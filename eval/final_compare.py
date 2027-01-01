"""Compare two archived release evaluators at native timing, without reusing predictions.

Run from the repository root with the local replay media. Results go to build/astra46.
Pass --inputs DIR repeatedly to reuse rendered two-pad inputs (DIR/<scene>/scene.json).
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
from dataclasses import dataclass
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from r13_summary import INDOOR
from round13 import PRIVATE, input_digest, read, sha256, validate_inputs, write
from stroke_replay import FOLDERS, controls
from surface_comparison import digest

OUT = Path("build/astra46")
FAMILIES = {"standard": "r30/two", "rebound": "r31/rebound", "window": "r31/window",
            "sticking": "r33/sticking"}
ROUTES = ("camera", "surface")

# Both versions already score both routes. Export their exact target order and
# correctness bits locally, after scoring, to compare versions within each route.
REPORTER = """
    if ms == 0 {
        let report: [String: Any] = [
            "targets": refs.map { [$0.zone, String($0.time.bitPattern)] },
            "camera": visual.pairs.map { $0.reference.zone == $0.prediction?.zone },
            "surface": score.pairs.map { $0.reference.zone == $0.prediction?.zone }
        ]
        try JSONSerialization.data(withJSONObject: report).write(
            to: URL(fileURLWithPath: root).appendingPathComponent("paired.json"))
    }
"""


def build(ref, root):
    commit = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                      ref+"^{commit}"], text=True).strip()
    print("Building", commit, flush=True)
    root.mkdir()
    archive = subprocess.check_output(["git", "archive", commit, "Package.swift", "Sources",
                                       "Tests", "eval/Info.plist"])
    subprocess.run(["tar", "-xf", "-"], input=archive, cwd=root, check=True)
    source = root/"Sources/DrumsEval/SurfaceComparison.swift"
    code = source.read_text()
    marker = "    try JSONEncoder().encode(counts).write(to: path.appendingPathExtension(\"json\"))"
    if code.count(marker) != 1:
        raise ValueError(f"Cannot attach paired reporter to {commit}")
    source.write_text(code.replace(marker, marker + REPORTER))
    subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"],
                   cwd=root, check=True)
    return root/".build/release/couch-drums-eval"


@dataclass(frozen=True)
class Input:
    family: str
    name: str
    targets: int
    fingerprint: str
    folder: Path | None = None


def real_inputs():
    # Verify the source bytes against the manifests, then bind each room to
    # its verified collection, guide and review ledger as well as its name.
    validate_inputs(("couch", *INDOOR))
    metadata = {
        "all": ["r10/play.sha256", "r10/indoor.json", "r11/review.csv"],
        "confirm": ["r11/confirmation.sha256", "r10/home.json", "r11/confirmation.txt",
                    "r11/confirmation.csv"],
        "couch": ["labels/couch-drums-labels.json"],
    }
    hashes = {part: [sha256(Path("eval")/f) for f in files] for part, files in metadata.items()}
    hashes["couch"].append(sha256(Path("fixtures/couch-drums.mp4")))
    counts, fingerprints = controls(64)
    groups = {"wood-walk": "wood", "pen-patterns": "pen", "tile-pairs": "tile",
              "paper-lines": "notebook", "paper-return": "notebook"}
    items = [Input(groups.get(name, "tabletop"), name, int(counts[name, 0]["expected"]),
                   fingerprint, FOLDERS.get(name, PRIVATE/name))
             for name, fingerprint in fingerprints.items()]
    for r in roster():
        part, name = r["dataset"], r["scene"]
        if part in hashes:
            items.append(Input("couch" if part == "couch" else "indoor", name,
                               int(r["expected"]), digest([name, *hashes[part]])))
    return items


def roster():
    # Only input names, target counts and fingerprints come from older ledgers.
    return [r for r in read(Path("eval/r22/scores.csv"))
            if r["version"] == "default" and r["mode"] == "vision" and r["lag_ms"] == "0"]


def render(family, i, root):
    import challenging_pairs
    import rebound_pairs
    import sticking_pairs
    import two_pad_replay
    import window_pairs

    if family == "standard":
        return two_pad_replay.render(i, root) if i < 5 else challenging_pairs.render(i-5, root)
    return {"rebound": rebound_pairs, "window": window_pairs, "sticking": sticking_pairs}[family].render(i, root)


def generated_inputs(roots):
    import r13_synthetic as sim

    items = []
    for family, manifest in FAMILIES.items():
        for i, row in enumerate(read(Path(f"eval/{manifest}-frozen.csv"))):
            name = row["scene"]
            folder = next((p/name for p in roots if (p/name/"scene.json").is_file()), None)
            if folder is None:
                folder = render(family, i, OUT/"inputs")
            items.append(Input(family, name, int(row["expected"]), row["sha256"], folder))
    for r in roster():
        if r["dataset"] == "synthetic":
            name = r["scene"]
            folder = sim.OUTPUT/name
            if not (folder/"scene.json").exists():
                room, = [room for room in sim.ROOMS if room.name == name]
                sim.render(room)
            items.append(Input("six-pad", name, int(r["expected"]), r["input_sha256"], folder))
    return items


def replay(exe, item, q, root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    env.update(COUCH_COMPARE_SURFACE="1", COUCH_TRACE=str(root))
    if item.family == "indoor":
        args = ["scenes", "continuous"]
        env.update(COUCH_SCENE=item.name, COUCH_CONFIRM=str(int(item.name in INDOOR["confirm"])))
    elif item.family == "couch":
        args = ["fixture", "fixtures/couch-drums.mp4", "--sweep", "--r7", "--r9", "--split",
                "validation", "--lookahead", "0", "--visual-guide"]
    else:
        args = ["multi-limb", item.folder]
    output = subprocess.check_output([exe, *args, "--quantum", str(q)], env=env, text=True)
    lines = output.splitlines()
    trials = map(json.loads, lines) if item.folder else csv.DictReader(lines)
    camera, = [r for r in trials if int(r.get("lag_ms", 0)) == 0 and r.get("span", "full") == "full"
               and r.get("mode", "vision") == "vision"]
    prefix = item.name+"-" if item.family == "indoor" else ""
    surface = json.loads((root/f"{prefix}surface-0.json").read_bytes())
    result = json.loads((root/"paired.json").read_bytes())
    if (camera["scene"] != item.name or surface["lag_ms"] != 0 or len(result["targets"]) != item.targets
            or surface["vision"] != int(camera["correct"])):
        raise ValueError(f"Unexpected scene or native score for {item.name}")
    for route, trial, emitted in (("camera", camera, "detected"), ("surface", surface, "emitted")):
        bits = result[route]
        if (len(bits) != item.targets or int(trial["expected"]) != item.targets
                or sum(bits) != int(trial["correct"])):
            raise ValueError(f"Unpaired {route} score for {item.name}")
        result[route+"_extra"] = int(trial[emitted]) - int(trial["matched"])
    result.update(accepted=camera["accepted"], active=surface["active"])
    return result


def compare(item, q, builds, work):
    results = []
    for exe in builds:
        if item.folder and input_digest(item.folder) != item.fingerprint:
            raise ValueError(f"Changed input for {item.name}")
        with TemporaryDirectory(dir=work) as scratch:
            results.append(replay(exe, item, q, Path(scratch)))
    before, after = results
    if before["targets"] != after["targets"]:
        raise ValueError(f"Target identities changed for {item.name}")
    for route in ROUTES:
        a, b = before[route], after[route]
        yield dict(family=item.family, scene=item.name, quantum=q, route=route, targets=item.targets,
                   before=sum(a), after=sum(b), fixed=sum(y and not x for x, y in zip(a, b)),
                   spoiled=sum(x and not y for x, y in zip(a, b)), extra_before=before[route+"_extra"],
                   extra_after=after[route+"_extra"], accepted_before=before["accepted"],
                   accepted_after=after["accepted"], surface_before=before["active"],
                   surface_after=after["active"], input_sha256=item.fingerprint)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", required=True)
    parser.add_argument("--after", required=True)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--inputs", type=Path, action="append", default=[OUT/"inputs"])
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "check-ignore", "-q", str(OUT/"paired.csv")], check=True)
    with TemporaryDirectory(dir=OUT.resolve()) as tmp, ThreadPoolExecutor(args.jobs) as pool:
        work = Path(tmp)
        builds = [build(args.before, work/"before"), build(args.after, work/"after")]
        rows = []
        for kind in ("real", "generated"):
            items = real_inputs() if kind == "real" else generated_inputs(args.inputs)
            if len({i.name for i in items}) != len(items) or len(items) != (25 if kind == "real" else 79):
                raise ValueError(f"Incomplete {kind} roster")
            for q in (64, 32):
                print(f"Replaying {len(items)} {kind} inputs at {q} frames", flush=True)
                for pair in pool.map(lambda item: list(compare(item, q, builds, work)), items):
                    rows.extend(pair)
                if kind == "real" and items != real_inputs():
                    raise ValueError("Real inputs changed during replay")
                if kind == "real" and q == 64:
                    write(OUT/"real64.csv", rows)
                print(f"Completed {len(rows)} rows", flush=True)
        write(OUT/"paired.csv", rows)


if __name__ == "__main__":
    main()
