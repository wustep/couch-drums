"""Fifteen generated pairs with overlapping hand motion during the guide.

Echo uses a silent off-hand beat before each prompt. Shadow alternates
early and simultaneous silent gestures. Flam supplies a pair of real hits
in alternating order, an offline stress test for the guide. Only physical
contacts produce pressure, prompts or labels. All hands make shorter
vertical strokes than in the original R13 renderer.
"""
from dataclasses import replace
import json
from math import ceil
from pathlib import Path
from threading import Lock
from unittest.mock import patch

import numpy as np

import r13_synthetic as sim

FPS = ((25, 30, 24, 25, 30), (30, 24, 25, 30, 25), (24, 25, 30, 24, 30))
FAMILIES = ("echo", "shadow", "flam")
COUNT = len(FAMILIES)*len(sim.ROOMS)
PATTERNS = ((0, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 0), (1, 0)*6, (0, 1)*6)
_BASE_POSE = sim.pose
_render_lock = Lock()


def _exercise(index):
    family, i = divmod(index, len(sim.ROOMS))
    src = sim.ROOMS[i]
    surfaces = list(src.surfaces)
    if index % 2 == 0:
        surfaces[2] = surfaces[1]
    room = replace(src, fps=FPS[family][i], seed=311870+index, surfaces=tuple(surfaces))
    amplitude = (.090, .066, .105)[family]
    shift = index % 2
    rng = np.random.default_rng(room.seed)
    actual, visual, starts = [], [], []

    def stroke(t, pad, velocity):
        x, y, z = sim.CENTERS[1+pad]
        if velocity == 0:
            # The renderer compresses the vertical axis about the pad plane.
            # Keep the silent bottom of the arc 15 to 25 mm above that plane.
            z += rng.uniform(.015, .025)*.205/amplitude
        shot = sim.Stroke(round(t, 6), pad, 1+pad, int(velocity),
                          x+rng.uniform(-.013, .013), y+rng.uniform(-.011, .011), z)
        visual.append(shot)
        if velocity:
            actual.append(shot)

    t = .535
    levels = (78, 96, 82, 103, 72, 91)
    if family == 2:
        for j, level in enumerate(levels):
            lead = (j+shift) % 2
            stroke(t, lead, level)
            stroke(t+rng.uniform(.081, .107), 1-lead, levels[(j+3) % 6])
            t += rng.uniform(.435, .510)
    else:
        for pad in (shift, 1-shift):
            for j, level in enumerate(levels):
                early = family == 0 or j % 2 == 0
                advance = rng.uniform(.082, .111) if early else rng.uniform(-.009, .009)
                stroke(t-advance, 1-pad, 0)
                stroke(t, pad, level)
                t += rng.uniform(.349, .423)
            t += .145
    cut = round(t, 6)
    t += .410
    for block, (interval, pattern) in enumerate(zip((.243, .124, .085), PATTERNS, strict=True)):
        starts.append(round(t, 6))
        for j, slot in enumerate(pattern):
            pad = (slot+shift) % 2
            stroke(t, pad, rng.integers(58, 111))
            if block == 0:
                # The quiet hand can move early, together, or lag its partner.
                # One attack in each group of four has no such accompaniment.
                offset = ((-.104, -.080), (-.008, .008), (.038, .071), None)[j % 4]
                if offset is not None:
                    stroke(t+rng.uniform(*offset), 1-pad, 0)
            t += interval*rng.uniform(.94, 1.06)
        t += .245
    visual.sort(key=lambda s: s.time)
    for hand in (0, 1):
        times = [v.time for v in visual if v.limb == hand]
        assert min(b-a for a, b in zip(times, times[1:])) > .110
    for foot in (2, 3):
        visual.append(sim.Stroke(-100, foot, foot+2, 0, *sim.CENTERS[foot+2]))
    return room, amplitude, actual, visual, cut, ceil((t+.38)*room.fps), starts


def render(index: int, root: Path) -> Path:
    """Write one replayable generated scene under root."""
    if not 0 <= index < COUNT:
        raise IndexError(index)
    room, height, hits, gestures, cut, count, _ = _exercise(index)
    family = FAMILIES[index//len(sim.ROOMS)]
    name = family + "-" + room.name

    def short_stroke(path, t):
        x, y, z = _BASE_POSE(path, t)
        if path[0].limb < 2:
            plane = sim.CENTERS[1][2]
            z = plane + (z-plane)*height/.205
        return x, y, z

    camera = sim.Renderer(room, gestures)
    data = dict(name=name, width=sim.W, height=sim.H, fps=room.fps, rate=sim.RATE,
                zones=camera.camera.zones()[1:3], cut=cut,
                guide=[s.mark() for s in hits if s.time < cut],
                labels=[s.mark() for s in hits if s.time >= cut])
    folder = root/name
    folder.mkdir(exist_ok=True, parents=True)
    sim.pressure(room, hits, count).tofile(folder/"mic.f32")
    with _render_lock, patch.object(sim, "pose", short_stroke), (folder/"frames.gray").open("wb") as stream:
        for frame in range(count):
            stream.write(camera.frame(frame/room.fps).tobytes())
    (folder/"scene.json").write_text(json.dumps(data, indent=2)+"\n")
    return folder
