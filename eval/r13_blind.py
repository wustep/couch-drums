"""Negative controls for the multi-limb evaluator. Uses only a generated room."""
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from round13 import BUILD, LAGS, binary


def audit(version):
    source = BUILD/"synthetic"/"lounge"
    reference = BUILD/"lounge"/"trace"/version
    scene = json.loads((source/"scene.json").read_text())
    original = {ms: json.loads((reference/f"notes-{ms}.json").read_text()) for ms in LAGS}
    flags = ["--ensemble"] if version == "ensemble" else []
    with TemporaryDirectory(dir=BUILD) as temp:
        root = Path(temp)

        def replay():
            (root/"scene.json").write_text(json.dumps(scene))
            subprocess.run([binary(version), "multi-limb", root, *flags], check=True,
                           env=dict(os.environ, COUCH_TRACE=str(root)), stdout=subprocess.DEVNULL)
            return {ms: json.loads((root/f"notes-{ms}.json").read_text()) for ms in LAGS}

        # Rotate all scored zone IDs. Keep every guide, timestamp and sample intact.
        ids = [z["id"] for z in scene["zones"]]
        rotate = dict(zip(ids, ids[1:]+ids[:1]))
        for mark in scene["labels"]:
            mark["zone"] = rotate[mark["zone"]]
        for name in ("mic.f32", "frames.gray"):
            (root/name).symlink_to((source/name).resolve())
        if replay() != original:
            raise ValueError(f"{version} emissions depend on scored labels or the baseline changed")

        # Physically remove future input at a frame boundary. Compare every
        # earlier emission up to one full processing block before the cut.
        frame = int(scene["labels"][len(scene["labels"])//2]["time"] * scene["fps"])
        end = frame/scene["fps"]
        scene["labels"] = [mark for mark in scene["labels"] if mark["time"] < end]
        sizes = {"frames.gray": frame * scene["width"] * scene["height"],
                 "mic.f32": round(end * scene["rate"]) * 4}
        for name, size in sizes.items():
            (root/name).unlink()
            with (source/name).open("rb") as stream:
                (root/name).write_bytes(stream.read(size))
        shortened = replay()
        for ms in LAGS:
            def prefix(events):
                return [hit for hit in events if hit["time"] < end - 64/scene["rate"]]
            expected = prefix(original[ms])
            if not expected or expected != prefix(shortened[ms]):
                raise ValueError(f"{version} depends on future media at {ms} ms")
        print(version, "· label rotation and truncation preserved all eligible emissions at four delays")


if __name__ == "__main__":
    for mode in ("default", "ensemble"):
        audit(mode)
