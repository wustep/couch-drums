"""Decode the 2560x1440, 60 Hz Couch Drums fixture using just FFmpeg and numpy."""
import argparse
import json
import subprocess
from pathlib import Path
import numpy as np

ZONES = ["leftKick", "rightKick", "snare", "rackTom", "floorTom", "hiHat", "ride", "crash1", "crash2"]
CENTERS = [(452,1217), (544,1332), (636,1020), (716,880), (888,940),
           (536,886), (959,1092), (668,782), (1052,890)]

def scan(path):
    proc = subprocess.Popen(["ffmpeg","-loglevel","error","-i",path,"-an","-vf","extractplanes=y",
                             "-f","rawvideo","-"], stdout=subprocess.PIPE)
    counters, digits, lanes, flashes, edges = [], [], [], [], []
    while buf := proc.stdout.read(1440*2560):
        frame = np.frombuffer(buf, np.uint8).reshape(1440,2560)
        counters.append(frame[231:290:2,1589:1736:1].copy())
        digits.append([frame[y-13:y+13,2441:2504].copy() for y in range(726,1335,76)])
        lanes.append([frame[y-11:y+12,2150:2179].mean(axis=0) for y in range(726,1335,76)])
        flashes.append([frame[y-26:y+26,x-55:x+55].mean() for x,y in CENTERS])
        edges.append([frame[y-24:y+24,1589:1595].mean() for y in range(726,1335,76)])
    assert proc.wait() == 0
    return dict(counter=np.array(counters), digits=np.array(digits), lanes=np.array(lanes),
                flashes=np.array(flashes), edges=np.array(edges))

def nearest(glyphs, samples, values):
    distances = np.stack([np.sum(glyphs != sample, axis=(-1,-2)) for sample in samples], axis=-1)
    return np.take(values, distances.argmin(axis=-1)), distances.min(axis=-1)

def decode(counter, digits, lanes, flashes, edges):
    # Seven-pixel history ticks scroll left. A rising edge at the entry column
    # resolves rapid repeats where the map's previous ring is still decaying.
    tick = lanes[:,:,24:26].max(axis=-1) > 130
    entry = tick & ~np.roll(tick,1,axis=0)
    delta = np.diff(flashes,axis=0,prepend=flashes[:1])
    flash = (delta > 5) & (edges > 60)
    # The animated halo itself can cause a second rise. Require the lane's
    # left highlight to brighten as well, then reconcile with new ticks.
    direct = flash & (np.diff(edges,axis=0,prepend=edges[:1]) > 4)
    assert np.all(entry[direct]), "Flash without a corresponding history tick"
    hits = direct | entry
    # Learn monospaced counter templates from the first ten isolated strikes.
    starts = np.flatnonzero(hits.any(axis=1))
    last = starts[-1]+1  # ignore the final fade to black
    glyphs = counter[:last].reshape(-1,30,3,49).swapaxes(1,2) > 125
    refs = glyphs[[25, *starts[:9]],2]
    reading, _ = nearest(glyphs, refs, range(10))
    totals = reading @ [100,10,1]
    assert totals[-1] == 524 and np.array_equal(hits.sum(axis=1)[:last].cumsum(),totals), \
        "Counter and hit map/history disagree. Check source resolution and frame rate."
    # Hand-identified exemplars (frame, row, column) from this particular font.
    # Multiple examples handle subpixel shifts between the three digit cells.
    refs = [(49,1,0),(106,2,0),(79,1,2),(106,2,2),(49,1,2),(364,3,2),
            (157,2,2),(120,2,1),(134,2,2),(49,1,1),(64,1,0),(211,2,0),
            (157,2,1),(267,2,1),(259,2,1),(567,5,1),(64,1,1)]
    cells = digits[:,:,:,:60].reshape(-1,9,26,3,20).swapaxes(2,3) > 140
    reading, errors = nearest(cells[hits], [cells[key] for key in refs], [*range(10),0,1,4,5,6,8,9])
    velocities = reading @ [100,10,1]
    assert errors.max() < 60 and np.all((velocities > 0) & (velocities <= 127))
    print(f"{hits.sum()} strikes at {len(starts)} timestamps, {flash[hits].sum()} map rises, "
          f"max glyph distance {errors.max()}/520, velocities {velocities.min()}–{velocities.max()}")
    print(dict(zip(ZONES, hits.sum(axis=0).tolist())))
    return [dict(time=round(int(f)/60,6), zone=ZONES[i], velocity=int(v),
                 frame=int(f), mapRise=bool(flash[f,i]))
            for (f,i),v in zip(np.argwhere(hits),velocities)]

if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("video")
    cli.add_argument("--output",type=Path,default=Path("eval/labels/couch-drums-labels.json"))
    args = cli.parse_args()
    labels = decode(**scan(args.video))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("[\n"+",\n".join("  "+json.dumps(h) for h in labels)+"\n]\n")
