"""Twelve generated percussion phrases, each with and without a quiet off-hand beat."""
from bisect import bisect_left
from dataclasses import replace
import json
from math import ceil, pi, sin
from pathlib import Path
from threading import Lock
from unittest.mock import patch

import numpy as np

import r13_synthetic as sim

# Camera rates are independent of sticking speed. The last two are fast-camera controls.
VIEWS = ((0, 23), (1, 26), (2, 28), (3, 31), (4, 24), (3, 29),
         (1, 32), (0, 25), (4, 21), (2, 30), (0, 36), (3, 45))
COUNT = 2*len(VIEWS)
PATTERNS = (
    (0, 0, 1, 1)*3,
    (1, 1, 1, 0, 0, 0)*2,
    (0, 1)*6,
    (1, 0, 0, 1, 0, 1, 1, 0, 1, 0, 0, 1),
)
_CENTERS, _POSE = sim.CENTERS, sim.pose
_render_lock = Lock()


def choreography(index):
    """Generate contacts once per seed and add camera-only movement in odd takes."""
    if not 0 <= index < COUNT:
        raise IndexError(index)
    player, mark_time = divmod(index, 2)
    view, fps = VIEWS[player]
    src = sim.ROOMS[view]
    seed = 339013+223*player
    rng = np.random.default_rng(seed)
    surfaces = list(src.surfaces)
    if player % 2:
        surfaces[2] = surfaces[1]
    room = replace(src, seed=seed, fps=fps, yaw=src.yaw+int(rng.integers(-9, 10)),
                   pitch=src.pitch+int(rng.integers(-4, 7)), shutter=rng.uniform(.33, .86),
                   rt60=src.rt60*rng.uniform(.89, 1.14), surfaces=tuple(surfaces))
    center_x, center_y = rng.uniform(-.04, .04), rng.uniform(.336, .418)
    half_width = rng.uniform(.188, .287)
    stagger = rng.uniform(-.058, .058)
    pads = tuple((center_x+s*half_width, center_y+s*stagger, rng.uniform(.566, .607)) for s in (-1, 1))
    centers = _CENTERS[:1]+pads+_CENTERS[3:]
    wrists = tuple((rng.uniform(.076, .123), rng.uniform(.078, .107), rng.uniform(.113, .158))
                   for _ in pads)
    played, poses = [], []

    def gesture(when, hand, velocity, source):
        x, y, z = pads[hand]
        if not velocity:
            z += source.uniform(.017, .033)
        shot = sim.Stroke(round(when, 6), hand, hand+1, int(velocity),
                          x+source.uniform(-.019, .019), y+source.uniform(-.021, .021), z)
        poses.append(shot)
        if velocity:
            played.append(shot)

    t = rng.uniform(.505, .585)
    for side in (0, 1):
        for j, level in enumerate((86, 98, 79, 91, 104, 73)):
            gesture(t, side, level, rng)
            if (j+side+player) % 6 != 5:
                advance = rng.uniform(-.011, .013) if (j+player) % 3 == 1 else rng.uniform(.079, .116)
                gesture(t-advance, 1-side, 0, rng)
            t += rng.uniform(.353, .448)
        t += .18
    cut = round(t, 6)
    t += rng.uniform(.374, .535)
    phrases = []
    speed = (rng.uniform(.102, .134), rng.uniform(.128, .165),
             rng.uniform(.080, .109), rng.uniform(.109, .146))
    for block in range(4):
        kind = (block+player) % 4
        lead = (block+player//2) % 2
        phrase = PATTERNS[kind]
        if player % 3 == 1:
            phrase = phrase[::-1]
        for pos, side in enumerate(phrase):
            # The first contact of a group is accented. Subsequent contacts
            # use a softer bounce, including a third contact in the triple run.
            repeated = pos and side == phrase[pos-1]
            level = rng.integers(57, 87) if repeated else rng.integers(76, 111)
            gesture(t, (side+lead) % 2, level, rng)
            t += speed[kind]*rng.uniform(.943, 1.057)
        phrases.append(played[-len(phrase):])
        t += rng.uniform(.258, .373)

    if mark_time:
        # A separate stream keeps all actual hits and their waveform paired.
        air = np.random.default_rng(seed+71)
        for phrase in phrases:
            for side in (0, 1):
                path = [s for s in phrase if s.limb == side]
                for a, b in zip(path, path[1:]):
                    span = b.time-a.time
                    if .274 < span < .700 and air.uniform() < .80:
                        gap = min(span-.110, max(.110, span*air.uniform(.48, .68)))
                        gesture(a.time+gap, side, 0, air)
    poses.sort(key=lambda s: s.time)
    for foot in (2, 3):
        poses.append(sim.Stroke(-100, foot, foot+2, 0, *centers[foot+2]))
    return room, centers, wrists, played, poses, cut, ceil((t+.40)*room.fps)


def _pose(path, t, wrists):
    """Make the lift and return meet at a smooth apex between successive contacts."""
    hand = path[0].limb
    if hand >= 2:
        return _POSE(path, t)
    k = bisect_left(path, t, key=lambda s: s.time)
    a, b = path[max(0, k-1)], path[min(len(path)-1, k)]
    u = min(1., max(0., (t-a.time)/max(.001, b.time-a.time)))
    u = u*u*(3-2*u)
    after = t-a.time if k else 10.
    before = b.time-t if k < len(path) else 10.
    height, rise, fall = wrists[hand]
    scale = min(1., (before+after)/(rise+fall))
    position = max(0., min(1., after/(scale*rise), before/(scale*fall)))
    relax = min(1., max(0., (min(after, before)-.155)/.20))
    lift = height*scale*sin(position*pi/2)*(1-.46*relax)
    return (a.x+u*(b.x-a.x)+lift*.12*sin(6*t+hand),
            a.y+u*(b.y-a.y)-lift*.20,
            a.z+u*(b.z-a.z)+lift)


def render(index: int, root: Path) -> Path:
    """Return the generated R13 input folder. Even indices are paired controls."""
    room, centers, wrists, hits, motion, cut, frames = choreography(index)
    suffix = "mark" if index % 2 else "free"
    name = f"sticking{index//2:02d}-{room.name}-{suffix}"
    folder = root/name
    folder.mkdir(exist_ok=True, parents=True)
    sim.pressure(room, hits, frames).tofile(folder/"mic.f32")

    def wrist(path, t):
        return _pose(path, t, wrists)

    with _render_lock, patch.object(sim, "CENTERS", centers), patch.object(sim, "pose", wrist):
        renderer = sim.Renderer(room, motion)
        zones = renderer.camera.zones()[1:3]
        with (folder/"frames.gray").open("wb") as stream:
            for j in range(frames):
                stream.write(renderer.frame(j/room.fps).tobytes())
    data = dict(name=name, width=sim.W, height=sim.H, fps=room.fps, rate=sim.RATE,
                zones=zones, cut=cut, guide=[s.mark() for s in hits if s.time < cut],
                labels=[s.mark() for s in hits if s.time >= cut])
    (folder/"scene.json").write_text(json.dumps(data, indent=2)+"\n")
    return folder
