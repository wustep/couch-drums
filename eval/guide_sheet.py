"""Draw only predeclared guide frames for blind setup placement, without inference."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess

from PIL import Image, ImageDraw
from greatest_hits import ROOT


def guide(record):
    base = record["stem"]
    times = [float(row.split()[0]) for row in (ROOT/(base+"_times.txt")).read_text().splitlines()]
    # Match the movie frame clock used by SceneBench. Stop at the final prompt.
    targets = [[round(times[i-1]*30000/1001) for a, b in z["guide"] for i in range(a, b+1)]
               for z in record["zones"]]
    wanted = sorted(set(sum(targets, [])))
    selection = "+".join(f"eq(n\\,{n})" for n in wanted)
    w, h = 224, 126
    data = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", ROOT/(base+"_mic.mp4"), "-an", "-vf",
        f"select={selection},scale={w}:{h}:flags=area", "-frames:v", str(len(wanted)),
        "-fps_mode", "passthrough", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
    if len(data) != len(wanted)*3*w*h:
        raise ValueError("Missing guide frames")
    tile = Image.new("RGB", (w*8, (h+19)*2))
    draw = ImageDraw.Draw(tile)
    for j, frames in enumerate(targets):
        y = (h+19)*j
        draw.text((0, y+2), record["name"]+" / "+record["zones"][j]["id"], fill="white")
        for k, frame in enumerate(frames):
            start = wanted.index(frame)*3*w*h
            tile.paste(Image.frombytes("RGB", (w, h), data[start:start+3*w*h]), (k*w, y+19))
    return tile


if __name__ == "__main__":
    records = json.loads(Path("eval/r8/scenes.json").read_text())
    out = Path("build/r8")
    out.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        tiles = list(pool.map(guide, records))
    for row in (0, 4):
        w, h = tiles[0].size
        page = Image.new("RGB", (w, h*4))
        for i, tile in enumerate(tiles[row:row+4]):
            page.paste(tile, (0, i*h))
        page.save(out/f"guide-{row}.jpg", quality=93)
