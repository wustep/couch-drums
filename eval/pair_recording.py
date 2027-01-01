"""Check new generated pair folders with two evaluators. Never read a player's takes."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def run(binary, *args):
    return subprocess.run([str(binary), *args], capture_output=True, text=True, check=True).stdout


def measures(report):
    # The new CLI explains saved pair scores. Prior versions skip that header.
    lines = report.splitlines()
    first = next(i for i, line in enumerate(lines) if line.startswith("Recorded live output"))
    return [line for line in lines[first:] if line and not line.startswith(("Video/frame", "Audio/buffer"))]


def legacy(path):
    session = json.loads((path / "session.json").read_bytes())
    # Each new take creates fresh library UUIDs, independently of its contents.
    del session["setup"]["id"]
    for sound in session["setup"]["sounds"]:
        del sound["id"]
    return session


def compare(before, after, work):
    a, b = work / "old.drumsession", work / "new.drumsession"
    for binary, path in [(before, a), (after, b)]:
        run(binary, "guided-check", path)
    old = {p.name: p.read_bytes() for p in a.iterdir() if p.name != "session.json"}
    new = {p.name: p.read_bytes() for p in b.iterdir() if p.name != "session.json"}
    if old != new or legacy(a) != legacy(b):
        raise ValueError("Legacy 24-tap recording changed")
    print("Legacy 24 taps · matching streams and normalized session metadata")
    for quantum in (64, 32):
        path = work / f"pair{quantum}.drumsession"
        run(after, "pair-check", path, "--quantum", str(quantum))
        session = json.loads((path / "session.json").read_bytes())
        play = session["playtest"]
        expected = ["snare", "hiHat"] * 2 + ["snare"] * 2 + ["hiHat"] * 2
        if session["quantum"] != quantum or not play["pair"]["complete"] or play["duration"] != 9.9:
            raise ValueError("Incomplete pair")
        if play["score"]["correct"] != 8 or play["score"]["extras"] != 0 or play["pair"]["restHits"] != 0:
            raise ValueError("Unexpected played notes")
        for items in [session["prompts"], session["labels"], session["output"], play["events"]]:
            if [item["zone"] for item in items] != expected:
                raise ValueError("Different pair order")
        for stream in ["mic", "speaker", "slope"]:
            if (path / f"{stream}.f32").stat().st_size != 475200 * 4:
                raise ValueError("Missing rest or unexpected audio tail")
        old, new = (measures(run(binary, "session", path, "--compare")) for binary in (before, after))
        if old != new:
            raise ValueError(f"Replay changed at {quantum} frames")
        scores = [line for line in new if " predictions," in line]
        if len(scores) != 8 or any("8 predictions, 8/8 matches" not in line for line in scores):
            raise ValueError("Incomplete comparison grid")
        print(f"{quantum} frames · all eight recorded and replay reports matched")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory() as root:
        compare(args.before.resolve(), args.after.resolve(), Path(root))
