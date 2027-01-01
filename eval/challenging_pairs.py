"""Ten frozen two-pad scenes with similar guide motions.

The first five use one hand on neighboring pads. In the other five, both
hands descend during calibration but only one makes contact. Silent gestures
affect the camera only. Playback always includes slow, medium and fast runs.
"""
from dataclasses import replace
import json
from math import ceil
from pathlib import Path
from threading import Lock
from unittest.mock import patch

import numpy as np

import r13_synthetic as sim

FPS = (25, 30, 30, 25, 30)
COUNT = 2 * len(FPS)
PATTERNS = (
    (0, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 0),
    (1, 0, 1, 1, 0, 0, 1, 0, 1, 0, 1, 0),
    (0, 1) * 6,
)
_CENTERS = sim.CENTERS
_POLYGON = sim.polygon
_projection_lock = Lock()


def _geometry(room_index, parallel):
    if parallel:
        return _CENTERS, _POLYGON

    # Reposition only the two near pads. Use the same outlines for the
    # visible props and the normalized polygons handed to the camera.
    depth = room_index in (1, 3)
    side = (-1, 1)[room_index % 2]
    pads = tuple((side*.21 + (0 if depth else v*.065), .345 + (v*.070 if depth else 0), .59)
                 for v in (-1, 1))
    centers = _CENTERS[:1] + pads + _CENTERS[3:]
    w, d = (.079, .058) if depth else (.055, .084)

    def polygon(index):
        if index not in (1, 2):
            return _POLYGON(index)
        x, y, z = centers[index]
        return [(x+u*w, y+v*d, z) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]

    return centers, polygon


def _choreography(room, room_index, parallel, centers):
    rng = np.random.default_rng(room.seed)
    active = room_index % 2
    contacts, motion = [], []
    t = .52

    def stroke(pad, level, *, lift=None, offset=0):
        x, y, z = centers[1+pad]
        hand = pad if parallel else active
        if lift is not None:
            z += rng.uniform(*lift)
        event = sim.Stroke(round(t+offset, 6), hand, 1+pad, int(level),
                           x+rng.uniform(-.013, .013), y+rng.uniform(-.010, .010), z)
        motion.append(event)
        if lift is None:
            contacts.append(event)

    for pad in (0, 1):
        for level in (84, 96, 77, 103, 88, 91):
            stroke(pad, level)
            if parallel:
                stroke(1-pad, 0, lift=(.02, .04), offset=rng.uniform(-.007, .007))
            t += rng.uniform(.367, .429)
        t += .15
    cut = round(t, 6)
    t += .42

    # Reverse the starting side across rooms. The last run is entirely
    # alternating, with a longer return time for the single playing hand.
    gaps = (.31, .181, .107 if parallel else .142)
    for block, (gap, pattern) in enumerate(zip(gaps, PATTERNS, strict=True)):
        for j, slot in enumerate(pattern):
            pad = (slot + room_index) % 2
            stroke(pad, rng.integers(60, 112))
            if parallel and block < 2:
                if j == 7:
                    stroke(1-pad, rng.integers(66, 104))
                elif room_index in (1, 4) and j % 3 != 1:
                    stroke(1-pad, 0, lift=(.052, .082), offset=rng.uniform(-.020, .020))
            t += gap*rng.uniform(.94, 1.06)
        t += .23

    # The renderer needs one pose for each resting limb. These placeholders
    # never enter the pressure signal, guide prompts or reference labels.
    for foot in (2, 3):
        motion.append(sim.Stroke(-100, foot, foot+2, 0, *centers[foot+2]))
    if not parallel:
        x, y, z = _CENTERS[2-active]
        motion.append(sim.Stroke(-100, 1-active, 2-active, 0, x, y, z+.035))
    motion.sort(key=lambda s: s.time)
    return contacts, motion, cut, ceil((t+.46)*room.fps)


def render(index: int, root: Path) -> Path:
    """Write a multi-limb input folder under root and return its path."""
    if not 0 <= index < COUNT:
        raise IndexError("Unknown challenging pair")
    room_index = index % len(FPS)
    parallel = index >= len(FPS)
    room = replace(sim.ROOMS[room_index], seed=70310+index, fps=FPS[room_index])
    name = ("parallel-" if parallel else "adjacent-") + room.name
    centers, polygon = _geometry(room_index, parallel)
    contacts, motion, cut, count = _choreography(room, room_index, parallel, centers)

    # R13 reads its global geometry only when painting static props and
    # projecting the zone corners. Restore it before rendering any frames.
    with _projection_lock, patch.object(sim, "CENTERS", centers), patch.object(sim, "polygon", polygon):
        renderer = sim.Renderer(room, motion)
        zones = renderer.camera.zones()[1:3]

    data = dict(name=name, width=sim.W, height=sim.H, fps=room.fps, rate=sim.RATE,
                zones=zones, cut=cut, guide=[s.mark() for s in contacts if s.time < cut],
                labels=[s.mark() for s in contacts if s.time >= cut])
    folder = root/name
    folder.mkdir(exist_ok=True, parents=True)
    sim.pressure(room, contacts, count).tofile(folder/"mic.f32")
    with (folder/"frames.gray").open("wb") as stream:
        for frame in range(count):
            stream.write(renderer.frame(frame/room.fps).tobytes())
    (folder/"scene.json").write_text(json.dumps(data, indent=2)+"\n")
    return folder
