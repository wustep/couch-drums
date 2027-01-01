"""Three synthetic performances of the app's eight-cue check at 25 and 30 fps.

The first performance can offer a trial. Only the second can qualify it.
The third is a separate check for transfer, including rejected offers.
No network, live capture, device output, or private input is used.

From the repository root, reproduce eval/r41/baseline.csv with
    python3 eval/pair_cadence.py --ref fff2ab6 --work build/r41/baseline
Use a fresh --work for each run. The generated media stay there. Use
--reuse-inputs build/r41/baseline/inputs to repeat the exact same scenarios
on a different revision. Use --prepare, the printed Swift command and then
--collect on the same directory if running Swift separately.
"""
import argparse
from collections import Counter
from dataclasses import replace
from hashlib import sha256
from itertools import product
import json
from math import ceil
import os
from pathlib import Path
import shlex
import shutil
import subprocess
from unittest.mock import patch

import numpy as np

import r13_synthetic as sim
from round13 import LAGS, input_digest, read, write
import sticking_pairs as stick

REFERENCE = Path(__file__).resolve().parent / "r41"
ROOMS = range(5)
RATES = (25, 30)
QUANTA = (64, 32)
PASSES = ("check", "repeat", "follow")
ORDER = (0, 1, 0, 1, 0, 0, 1, 1)
DURATION = 9.9
LEVELS = (73, 88, 101, 114)


def scene_name(room, fps, take):
    return f"cadence-{room}-{fps}" + ("" if take == 0 else "-" + PASSES[take])


def gestures(index, fps, take):
    """Use the original sticking geometry and guide. Only the suffix varies."""
    if index not in ROOMS or fps not in RATES or take not in range(len(PASSES)):
        raise ValueError("Unknown exercise")
    room, centers, wrists, contacts, poses, cut, _ = stick.choreography(2 * index)
    room = replace(room, fps=fps)
    guide = [h for h in contacts if h.time < cut]
    motion = [s for s in poses if s.time < cut]
    rng = np.random.default_rng(400013 + 31 * index + 10007 * take)
    played = []
    for i, target in enumerate(ORDER):
        hand = (index + target) % 2
        offset = i % 5 - 2 if take == 0 else int(rng.integers(-2, 3))
        strength = LEVELS[i % 4] if take == 0 else int(rng.choice(LEVELS))
        t = round(cut + 1.5 + .8 * i + offset * .017, 6)
        for side, velocity in [(hand, strength)] + ([(1-hand, 0)] if i % 2 else []):
            x, y, z = centers[side+1]
            pose = sim.Stroke(t, side, side+1, velocity, x + rng.uniform(-.019, .019),
                              y + rng.uniform(-.021, .021), z if velocity else z + .028)
            motion.append(pose)
            if velocity:
                played.append(pose)
    return room, centers, wrists, guide, played, sorted(motion, key=lambda s: s.time), cut


def render(root, index, fps, take):
    room, centers, wrists, guide, played, motion, cut = gestures(index, fps, take)
    frames = ceil((cut + DURATION) * 5) * (fps // 5)
    name = scene_name(index, fps, take)
    folder = root / name
    folder.mkdir(parents=True, exist_ok=True)
    pcm = sim.pressure(room, guide + played, frames)
    first = root / scene_name(index, fps, 0)
    # Interpolation towards the first new gesture can otherwise change the tail
    # of the guide. Preserve the original samples and images through the cut.
    if take:
        n = ceil(cut * sim.RATE)
        pcm[:n] = np.fromfile(first / "mic.f32", dtype="<f4", count=n)
    pcm.tofile(folder / "mic.f32")

    def wrist(path, t):
        return stick._pose(path, t, wrists)

    with stick._render_lock, patch.object(sim, "CENTERS", centers), patch.object(sim, "pose", wrist):
        renderer = sim.Renderer(room, motion)
        zones = renderer.camera.zones()[1:3]
        with (folder / "frames.gray").open("wb") as stream:
            for j in range(frames):
                stream.write(renderer.frame(j / fps).tobytes())
    if take:
        n = ceil(cut * fps) * sim.W * sim.H
        with (first / "frames.gray").open("rb") as src, (folder / "frames.gray").open("r+b") as dst:
            dst.write(src.read(n))
    spec = dict(name=name, width=sim.W, height=sim.H, fps=fps, rate=sim.RATE, zones=zones, cut=cut,
                guide=[s.mark() for s in guide], labels=[s.mark() for s in played])
    (folder / "scene.json").write_text(json.dumps(spec, indent=2) + "\n")


def manifest(root):
    """Refuse missing, copied, mislabeled, truncated or unpaired exercises."""
    rows = []
    for index in ROOMS:
        audio = {}
        for fps in RATES:
            guides, images, signals = set(), set(), set()
            for take, role in enumerate(PASSES):
                name = scene_name(index, fps, take)
                folder = root / name
                spec = json.loads((folder / "scene.json").read_bytes())
                room, _, _, guide, played, _, cut = gestures(index, fps, take)
                frames = ceil((cut + DURATION) * 5) * (fps // 5)
                if (spec["name"] != name or spec["cut"] != cut or spec["fps"] != fps or
                        (spec["width"], spec["height"], spec["rate"]) != (sim.W, sim.H, sim.RATE) or
                        spec["labels"] != [s.mark() for s in played] or spec["guide"] != [s.mark() for s in guide] or
                        len(spec["zones"]) != 2):
                    raise ValueError(f"Changed pair geometry, cues or guide in {name}")
                pcm = (folder / "mic.f32").read_bytes()
                gray = (folder / "frames.gray").read_bytes()
                if len(gray) != frames * sim.W * sim.H or len(pcm) != round(frames * sim.RATE / fps) * 4:
                    raise ValueError(f"Incomplete media in {name}")
                hashed = sha256(pcm).hexdigest()
                if hashed != audio.setdefault(role, hashed):
                    raise ValueError(f"Camera rate changed microphone input in {name}")
                prefix = sha256(json.dumps(spec["zones"], sort_keys=True).encode())
                prefix.update(pcm[:ceil(cut * sim.RATE) * 4])
                prefix.update(gray[:ceil(cut * fps) * sim.W * sim.H])
                guides.add(prefix.digest())
                signals.add(hashed)
                images.add(sha256(gray).digest())
                rows.append(dict(scene=name, room=room.name, fps=fps, take=role, sha256=input_digest(folder)))
            if len(guides) != 1 or len(signals) != len(PASSES) or len(images) != len(PASSES):
                raise ValueError("Repeat needs the identical guide and a new physical performance")
    return rows


def jobs():
    return [[scene_name(i, fps, j) for j in range(3)] for i, fps in product(ROOMS, RATES)]


def check_inputs(root):
    expected = read(REFERENCE / "inputs.csv")
    if [{k: str(v) for k, v in row.items()} for row in manifest(root)] != expected:
        raise ValueError("Rendered input differs from the frozen R41 manifest")


def fingerprint(package):
    return {str(p.relative_to(package)): sha256(p.read_bytes()).hexdigest()
            for p in sorted(package.rglob("*")) if p.is_file()}


def prepare(root, ref):
    """Copy only the selected package, library and CLI into a new test target."""
    package = root / "probe"
    package.mkdir()
    if ref == "WORKTREE":
        shutil.copyfile("Package.swift", package / "Package.swift")
        shutil.copytree("Sources", package / "Sources")
        (package / "eval").mkdir()
        shutil.copyfile("eval/Info.plist", package / "eval/Info.plist")
        revision = "WORKTREE"
    else:
        revision = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                            f"{ref}^{{commit}}"], text=True).strip()
        archive = subprocess.check_output(["git", "archive", revision, "Package.swift", "Sources", "eval/Info.plist"])
        subprocess.run(["tar", "-xf", "-"], cwd=package, input=archive, check=True)
    target = package / "Tests/CouchDrumsCoreTests"
    target.mkdir(parents=True)
    shutil.copyfile(REFERENCE / "Cadence.swift", target / "Cadence.swift")
    files = fingerprint(package)
    (root / "snapshot.json").write_text(json.dumps(dict(ref=revision, files=files), indent=2) + "\n")
    (root / "jobs.json").write_text(json.dumps(jobs()))
    command = ["swift", "test", "--package-path", str(package), "--scratch-path", str(root / "swift"),
               "--jobs", "2", "-c", "release", "--filter", "CadenceProbe"]
    if "public enum PairAdjustment" in (package / "Sources/CouchDrumsCore/PairTiming.swift").read_text():
        command += ["-Xswiftc", "-DPAIR_ADJUSTMENT_REVIEW"]
    return command


def verify(rows):
    """Check both independent-engine outcomes and the in-trial mic comparison."""
    expected = {(group[0], q, ms) for group in jobs() for q, ms in product(QUANTA, LAGS)}
    for r in rows:
        key = r["scene"], int(r["q"]), int(r["ms"])
        if key not in expected:
            raise ValueError("Unknown or duplicate pair")
        expected.remove(key)
        counts = [int(x) for x in r["accepted"].split("|")]
        if len(counts) != 2 or any(n < 0 or n > 6 for n in counts) or not 0 <= int(r["profiles"]) <= 2:
            raise ValueError("Invalid guide count")
        offer, decision = r["offer"], r["decision"]
        allowed = {"none": {"none"}, "timing": {"keep", "incomplete", "timingRejected"},
                   "surface": {"keep", "incomplete", "unchanged", "oneFix", "spoiled", "weakPad", "firstCheck"}}
        if (decision not in allowed.get(offer, set())
                or (offer == "timing") != (int(r["frames_back"]) in (1, 2, 3))
                or (offer != "timing" and int(r["frames_back"]) != 0)):
            raise ValueError("Invalid trial selection")
        if offer != "none" and (int(r["check_hits"]) != 8 or int(r["check_extras"]) != 0
                or int(r["check"]) > (2 if offer == "timing" else 6)
                or (offer == "surface" and int(r["profiles"]) != 2)):
            raise ValueError("Ineligible first check")
        for role in PASSES + (("repeat_trial", "follow_trial") if offer != "none" else ()):
            if not (0 <= int(r[role]) <= int(r[role+"_hits"]) <= 8
                    and 0 <= int(r[role+"_rest"]) <= int(r[role+"_extras"])):
                raise ValueError("Invalid coverage")
        for role in PASSES[1:]:
            if offer == "none" and any(r.get(role + "_" + field, "") != ""
                                       for field in ("trial", "fixed", "spoiled", "alternative", "camera_fixed", "camera_spoiled")):
                raise ValueError("Invented alternative")
            for prefix in ("", "camera_"):
                fixed, spoiled = [r.get(role+"_"+prefix+k, "") for k in ("fixed", "spoiled")]
                if fixed == spoiled == "":
                    if role == "repeat" and decision not in ("none", "incomplete") and not prefix:
                        raise ValueError("Missing same-attack confirmation")
                    continue
                fixed, spoiled = int(fixed), int(spoiled)
                base = int(r[role] if prefix else r[role+"_alternative"])
                if (not 0 <= fixed <= 8-base or not 0 <= spoiled <= base or
                        base + fixed - spoiled != int(r[role+"_trial"])):
                    raise ValueError("Paired counts disagree")
                if not prefix:
                    repeats, switches = (int(r[role+"_"+k+"_gain"]) for k in ("repeat", "switch"))
                    if (abs(repeats) > 2 or abs(switches) > 5 or
                            abs(fixed-spoiled-repeats-switches) > 1):
                        raise ValueError("Transition gains disagree")
            if str(r.get(role+"_disagreements")) == "0" and r.get(role+"_fixed", "") != "":
                if any(int(r[role+"_"+k]) != int(r[role+"_camera_"+k]) for k in ("fixed", "spoiled")):
                    raise ValueError("Shadow and independent choices disagree")
        if decision == "keep":
            if (int(r["repeat_trial"]) <= int(r["check"]) or int(r["repeat_trial"]) < 6
                    or int(r["repeat_trial_hits"]) != 8 or int(r["repeat_trial_extras"]) != 0
                    or (offer == "surface" and (int(r["repeat_fixed"]) < 2 or int(r["repeat_spoiled"]) != 0))
                    or (offer == "timing" and min(int(r["repeat_" + k + "_gain"])
                                                 for k in ("repeat", "switch")) <= 0)):
                raise ValueError("Invalid confirmation")
    if expected:
        raise ValueError("Missing conditions")


def summarize(rows, q):
    subset = [r for r in rows if int(r["q"]) == q]
    result = Counter(conditions=len(subset), cues=8*len(subset))
    for r in subset:
        for role in PASSES:
            for suffix in ("", "_hits", "_extras", "_rest"):
                result[role+suffix] += int(r[role+suffix])
        if r["offer"] == "none":
            continue
        result[r["offer"]] += 1
        result["offers"] += 1
        kept = r["decision"] == "keep"
        result["kept"] += kept
        for role in PASSES[1:]:
            if r.get(role+"_camera_fixed", "") == "":
                result[role+"_unpaired"] += 1
                result["kept_"+role+"_unpaired"] += kept
                continue
            if r.get(role+"_disagreements", "") == "":
                result["missing_alternative"] += 1
            else:
                result["disagreements"] += int(r[role+"_disagreements"])
            for field in ("fixed", "spoiled"):
                count = int(r[role+"_camera_"+field])
                result[role+"_"+field] += count
                result["kept_"+role+"_"+field] += count * kept
            if role == "follow" and kept:
                result["kept_any_loss"] += int(r["follow_camera_spoiled"]) > 0
                result["kept_net_loss"] += int(r["follow_trial"]) < int(r["follow"])
    return result


def collect(root):
    snapshot = json.loads((root / "snapshot.json").read_bytes())
    if fingerprint(root / "probe") != snapshot["files"] or json.loads((root / "jobs.json").read_bytes()) != jobs():
        raise ValueError("Source snapshot or exercise order changed during replay")
    check_inputs(root / "inputs")
    rows = json.loads((root / "scores.json").read_bytes())
    verify(rows)
    fields = ["scene", "q", "ms", "accepted", "profiles", "offer", "frames_back", "decision"]
    fields += sorted(set().union(*(r.keys() for r in rows)) - set(fields))
    write(root / "scores.csv", [{k: row.get(k, "") for k in fields} for row in rows])
    for q in QUANTA:
        s = summarize(rows, q)
        print(f"{q}f ordinary {s['check']}, {s['repeat']}, {s['follow']} of {s['cues']} each · "
              f"{s['timing']} timing and {s['surface']} surface offers · {s['kept']} kept · "
              f"follow-up on keeps {s['kept_follow_fixed']} fixed, {s['kept_follow_spoiled']} spoiled, "
              f"{s['kept_follow_unpaired']} unpaired")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, default=Path("build/r41/cadence"))
    parser.add_argument("--ref", default="HEAD", help="local git revision or WORKTREE for uncommitted changes")
    parser.add_argument("--reuse-inputs", type=Path, help="reuse an existing, hash-checked R41 inputs directory")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--prepare", action="store_true", help="print the Swift test command and stop before scoring")
    action.add_argument("--collect", action="store_true", help="verify and summarize a completed Swift run")
    args = parser.parse_args()
    root = args.work.resolve()
    if root == Path("build").resolve() or not root.is_relative_to(Path("build").resolve()):
        parser.error("choose a fresh directory under build/")
    if not args.collect:
        root.mkdir(parents=True, exist_ok=False)
        if args.reuse_inputs:
            (root / "inputs").symlink_to(args.reuse_inputs.resolve(), target_is_directory=True)
        else:
            for i, fps, take in product(ROOMS, RATES, range(3)):
                render(root / "inputs", i, fps, take)
        check_inputs(root / "inputs")
        cmd = prepare(root, args.ref)
        if args.prepare:
            print(shlex.join(cmd))
            return
        env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
        subprocess.run(cmd, env=env, check=True)
    collect(root)


if __name__ == "__main__":
    main()
