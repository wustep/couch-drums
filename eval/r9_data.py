"""Round 9 splits and staged retrieval. Run from the repository root."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import zipfile

from greatest_hits import ROOT, SIZE, Tail, extract, fetch

DATA = Path("eval/r9")
BUILD = Path("build/r9")


def records(split):
    if split == "fixed":
        return json.loads(Path("eval/scenes.json").read_text()) + json.loads(Path("eval/r8/scenes.json").read_text())
    if split == "blind":
        return json.loads((DATA/"blind.json").read_text())
    raise ValueError(split)


def membership():
    prior = {Path(line.split()[-1]).name.split("_")[0]
             for name in ("r7/media", "r7/screening", "r8/media")
             for line in Path(f"eval/{name}.sha256").read_text().splitlines()}
    fixed, blind = [[s["stem"] for s in records(split)] for split in ("fixed", "blind")]
    train = (DATA/"training.txt").read_text().splitlines()
    if (len(set(fixed)) != 22 or len(set(blind)) != 16 or len(set(train)) != 112
            or not set(fixed) <= prior or prior.intersection(blind + train) or set(train).intersection(blind)):
        raise ValueError("Unexpected split or media overlap")
    return train, blind


def download(stage):
    train, blind = membership()
    stems = train if stage == "train" else blind
    suffixes = ["_times.txt", "_mic.mp4"]
    if stage != "guide":
        suffixes.append("_mic.wav")
    if stage == "play" and any(len(z["rect"]) != 4 for s in records("blind") for z in s["zones"]):
        raise ValueError("Freeze the guide geometry before opening play")
    ROOT.mkdir(parents=True, exist_ok=True)
    BUILD.mkdir(parents=True, exist_ok=True)
    tail = ROOT.parent/"tail.zip"
    if not tail.exists():
        tail.write_bytes(fetch(SIZE - 1048576, 1048576))
    with zipfile.ZipFile(Tail(tail.read_bytes())) as index:
        def retrieve(stem):
            result = []
            for suffix in suffixes:
                name = stem + suffix
                path = ROOT/name
                extract(index.getinfo("vis-data/" + name), path, cached=BUILD/"sealed-ranges"/(name+".range"))
                result.append(f"{sha256(path.read_bytes()).hexdigest()}  {path}\n")
            return result

        with ThreadPoolExecutor(max_workers=5) as pool:
            lines = [line for block in pool.map(retrieve, stems) for line in block]
    (BUILD/f"{stage}.sha256").write_text("".join(lines))
    if stage == "guide":
        from guide_sheet import guide
        from PIL import Image
        with ThreadPoolExecutor(max_workers=4) as pool:
            tiles = list(pool.map(guide, records("blind")))
        w, h = tiles[0].size
        for row in range(0, len(tiles), 4):
            page = Image.new("RGB", (w, h*4))
            for i, tile in enumerate(tiles[row:row+4]):
                page.paste(tile, (0, i*h))
            page.save(BUILD/f"guide-{row}.jpg", quality=94)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["train", "guide", "play"])
    download(parser.parse_args().stage)
