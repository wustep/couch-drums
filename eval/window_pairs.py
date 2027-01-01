"""Twenty two-pad rehearsals with mixed sticking and different capture phases."""
from bisect import bisect_left
from dataclasses import replace
import json
from math import ceil
from pathlib import Path
from threading import Lock
from unittest.mock import patch

import numpy as np
import r13_synthetic as sim

RATES = (22, 24, 27, 31)
COUNT = len(RATES)*len(sim.ROOMS)
SECTIONS = (
    (.144, (0, 0, 1, 0, 1, 1, 0, 1, 0, 0, 1, 1)),
    (.111, (0, 1, 0, 0, 1, 0, 1, 1, 0, 1, 0, 0)),
    (.093, (1, 0, 1, 1, 0, 1, 0, 0, 1, 0, 1, 0)),
    (.077, (1, 0)*6),
)
_CENTERS, _POSE = sim.CENTERS, sim.pose
_render_lock = Lock()


def choreography(index):
    if not 0 <= index < COUNT:
        raise IndexError(index)
    batch, i = divmod(index, len(sim.ROOMS))
    src = sim.ROOMS[i]
    seed = 931007+109*index
    rng = np.random.default_rng(seed)
    materials = list(src.surfaces)
    if (batch+i) % 2 == 0:
        materials[2] = materials[1]
    room = replace(src, seed=seed, fps=RATES[batch], yaw=src.yaw+int(rng.integers(-7, 8)),
                   pitch=src.pitch+int(rng.integers(-3, 6)), surfaces=tuple(materials),
                   shutter=rng.uniform(.30, .90), light=src.light*rng.uniform(.93, 1.06))
    # Move the pair together laterally and stagger one pad in depth.
    half_gap = rng.uniform(.181, .274)
    mid_x, mid_y = rng.uniform(-.038, .038), rng.uniform(.334, .425)
    depth = rng.uniform(-.049, .049)
    pads = tuple((mid_x+s*half_gap, mid_y+s*depth, .59) for s in (-1, 1))
    centers = _CENTERS[:1]+pads+_CENTERS[3:]
    heights = tuple(rng.uniform(.068, .125) for _ in pads)
    contacts, visual = [], []

    def gesture(time, hand, level):
        x, y, z = pads[hand]
        if not level:
            z += rng.uniform(.014, .032)
        event = sim.Stroke(round(time, 6), hand, 1+hand, int(level),
                           x+rng.uniform(-.022, .022), y+rng.uniform(-.017, .017), z)
        visual.append(event)
        if level:
            contacts.append(event)

    t = .493+rng.uniform(0, .048)
    for hand in (0, 1):
        for j, level in enumerate((89, 76, 101, 85, 96, 80)):
            gesture(t, hand, level)
            # Early, synchronous or quiet off hand. The last backdrop of
            # each rotating group is a near-synchronous guide control.
            control = (i+batch) % 5 == 4
            if control or (j+i) % 6 == 4:
                gesture(t+rng.uniform(-.012, .016), 1-hand, 0)
            elif (j+i) % 6 != 5:
                gesture(t-rng.uniform(.075, .118), 1-hand, 0)
            t += rng.uniform(.339, .446)
        t += .172
    cut = round(t, 6)
    t += rng.uniform(.36, .49)
    start = len(contacts)
    for section in range(4):
        gap, pattern = SECTIONS[(section+index) % 4]
        for side in pattern:
            hand = (side+i+section+batch) % 2
            gesture(t, hand, rng.integers(57, 115))
            t += gap*rng.uniform(.949, 1.051)
        t += rng.uniform(.218, .336)
    # Both hands can mark time. Place a silent beat only in a long rest
    # between that hand's own contacts, never using detector predictions.
    for hand in (0, 1):
        path = [s for s in contacts[start:] if s.limb == hand]
        for a, b in zip(path, path[1:]):
            if .286 < b.time-a.time < .505 and rng.uniform() < .55:
                gesture((a.time+b.time)*.5+rng.uniform(-.018, .018), hand, 0)
    visual.sort(key=lambda s: s.time)
    for hand in (0, 1):
        times = [s.time for s in visual if s.limb == hand]
        assert min(b-a for a, b in zip(times, times[1:])) > .087
    for foot in (2, 3):
        visual.append(sim.Stroke(-100, foot, foot+2, 0, *centers[foot+2]))
    return room, centers, heights, contacts, visual, cut, ceil((t+.42)*room.fps)


def render(index: int, root: Path) -> Path:
    """Render physical contact labels and camera-only gestures to an R13 folder."""
    room, centers, heights, hits, gestures, cut, count = choreography(index)
    name = f"window{room.fps}-{room.name}"

    def wrist(path, t):
        x, y, z = _POSE(path, t)
        hand = path[0].limb
        if hand >= 2:
            return x, y, z
        # Scale the free part of the R13 arc around the instantaneous
        # baseline. This preserves each air gesture's physical clearance.
        k = bisect_left(path, t, key=lambda s: s.time)
        a, b = path[max(0, k-1)], path[min(k, len(path)-1)]
        u = min(1., max(0., (t-a.time)/max(.001, b.time-a.time)))
        u = u*u*(3-2*u)
        base = a.z+u*(b.z-a.z)
        return x, y, base + (z-base)*heights[hand]/.205

    folder = root/name
    folder.mkdir(exist_ok=True, parents=True)
    sim.pressure(room, hits, count).tofile(folder/"mic.f32")
    with _render_lock, patch.object(sim, "CENTERS", centers), patch.object(sim, "pose", wrist):
        renderer = sim.Renderer(room, gestures)
        zones = renderer.camera.zones()[1:3]
        with (folder/"frames.gray").open("wb") as stream:
            for frame in range(count):
                stream.write(renderer.frame(frame/room.fps).tobytes())
    data = dict(name=name, width=sim.W, height=sim.H, fps=room.fps, rate=sim.RATE,
                zones=zones, cut=cut, guide=[s.mark() for s in hits if s.time < cut],
                labels=[s.mark() for s in hits if s.time >= cut])
    (folder/"scene.json").write_text(json.dumps(data, indent=2)+"\n")
    return folder
