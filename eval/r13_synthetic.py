"""Render deterministic four-limb replays, independent of the app and detector.

Coordinates are metres in a seated player's frame (+y towards the camera, +z
up). A pinhole camera projects both the moving joints and the marked surfaces.
The contact clock drives motion, the pressure waveform and the reference. No
predictions, recorded media, kit samples or hand-labelled fixtures are inputs.
"""
from bisect import bisect_left
from dataclasses import dataclass
import json
from math import ceil, cos, pi, radians, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUTPUT = Path("build/r13/synthetic")
W, H, RATE = 320, 180, 48000
ZONES = ("outerL", "innerL", "innerR", "outerR", "toeL", "toeR")
# Six independently marked objects. Each hand can reach two, each foot one.
LIMBS = ((0, 1), (2, 3), (4,), (5,))
# Contact is at the centroid of the top face, plus small per-stroke drift.
CENTERS = ((-.58, .17, .615), (-.304, .405, .59), (.304, .405, .59),
           (.58, .17, .615), (-.14, .415, .012), (.14, .415, .012))


@dataclass(frozen=True)
class Room:
    name: str
    seed: int
    fps: int
    yaw: float
    pitch: float
    sticks: tuple[bool, bool]
    surfaces: tuple[str, str, str, str]
    light: float
    shutter: float
    rt60: float


ROOMS = (
    Room("lounge", 1321, 60, -7, 25, (True, True), ("foam", "book", "wood", "foam"), 1, .45, .25),
    Room("side-desk", 1322, 30, -31, 32, (False, False), ("wood", "wood", "book", "book"), .88, .65, .43),
    Room("sunroom", 1323, 60, 28, 39, (True, True), ("book", "wood", "book", "wood"), 1.12, .32, .55),
    Room("night-sofa", 1324, 30, 14, 18, (False, False), ("foam", "foam", "book", "foam"), .53, .88, .18),
    Room("workbench", 1325, 60, -21, 42, (True, False), ("wood", "book", "wood", "wood"), .78, .73, .38),
)


@dataclass(frozen=True)
class Stroke:
    time: float
    limb: int
    zone: int
    velocity: int
    x: float
    y: float
    z: float

    def mark(self):
        return dict(time=self.time, zone=ZONES[self.zone], velocity=self.velocity)


def choreography(room):
    rng = np.random.default_rng(room.seed)
    strokes = []
    t = .52

    def touch(limb, zone, velocity):
        x, y, z = CENTERS[zone]
        jitter = .012 if limb >= 2 else .042
        strokes.append(Stroke(round(t, 6), limb, zone, int(velocity),
                              x + rng.uniform(-jitter, jitter), y + rng.uniform(-.024, .024), z))

    # A dedicated, unscored prefix. Each pad gets six single-limb prompts.
    for limb, pads in enumerate(LIMBS):
        for zone in pads:
            for level in (73, 92, 65, 102, 79, 88):
                touch(limb, zone, level)
                t += rng.uniform(.377, .437)
            t += .15
    cut = round(t, 6)
    t += .46
    last = [-1.] * 4
    # Independent non-quantized intervals, then short bursts. Constrain the
    # return time of each limb, even when two other limbs can strike together.
    for block, interval in enumerate((.215, .153, .108, .076)):
        if block:
            t += .24
        for _ in range(20):
            available = [i for i in range(4) if t - last[i] > (.11 if i < 2 else .165)]
            size = min(len(available), int(rng.choice([1, 2, 3], p=[.60, .30, .10])))
            rng.shuffle(available)
            for limb in sorted(available[:size]):
                touch(limb, int(rng.choice(LIMBS[limb])), rng.integers(39, 120))
                last[limb] = t
            t += interval * rng.uniform(.92, 1.09)
    return strokes, cut, ceil((t + .6) * room.fps)


def polygon(zone):
    x, y, z = CENTERS[zone]
    w, d = (.098, .114) if zone >= 4 else (.121, .141)
    return [(x + u*w, y + v*d, z) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]


class Camera:
    def __init__(self, room):
        self.s, self.c = sin(radians(room.yaw)), cos(radians(room.yaw))
        self.up, self.front = sin(radians(room.pitch)), cos(radians(room.pitch))

    def __call__(self, point):
        x, y, z = point
        y -= .25
        z -= .60
        near = x*self.s + y*self.c
        scale = 315 / (2.67 - near*self.front - z*self.up)
        return W/2 + (x*self.c - y*self.s)*scale, H/2 + (near*self.up - z*self.front)*scale

    def zones(self):
        def normalized(p):
            x, y = self(p)
            return [round(x/W, 7), round(y/H, 7)]
        return [dict(id=z, polygon=list(map(normalized, polygon(i)))) for i, z in enumerate(ZONES)]


def pose(path, t):
    """Lateral transit between targets, decelerating rebound and a fast return."""
    k = bisect_left(path, t, key=lambda s: s.time)
    a, b = path[max(0, k-1)], path[min(k, len(path)-1)]
    foot = a.limb >= 2
    u = min(1., max(0., (t-a.time) / max(.001, b.time-a.time)))
    u = u*u*(3 - 2*u)
    # The limb remains in frame at rest. Truncate the arc for faster repeats.
    after = t-a.time if k else 10.
    before = b.time-t if k < len(path) else 10.
    # Relax between gestures instead of freezing both feet in mid-air.
    height = .081 if foot else .205
    nearest = min(after, before)
    relax = max(0., min(1., (nearest-.15)/.22))
    height *= 1 - (.95 if foot else .56)*relax
    lift = min(1., after/.111, before/.152)
    lift = max(0., sin(lift * pi/2)) * height
    # Small shifts and anticipatory lift when a player hovers off the pad.
    x = a.x + u*(b.x-a.x) + lift*.08*sin(7*t + a.limb)
    y = a.y + u*(b.y-a.y) - lift*.16
    z = a.z + u*(b.z-a.z) + lift
    return x, y, z


def room_layers(room, camera):
    """Static interior and foreground tables, drawn once at 2x resolution."""
    rng = np.random.default_rng(room.seed+20)
    bg = Image.new("L", (2*W, 2*H), 147)
    draw = ImageDraw.Draw(bg)
    horizon = round(192 - room.pitch*2.5)
    draw.rectangle((0, horizon, 640, 360), fill=98)
    for j in range(horizon, 360, 29):
        draw.line((0, j, 640, j), 81, 2)
        for i in range((j*73) % 130, 640, 156):
            draw.line((i, j, i+9, j+29), 82)
    # Shelf, book spines and an off-axis window with reflections.
    for j in range(0, horizon+1, 65):
        x = 2
        while x < 142:
            w = int(rng.integers(6, 19))
            draw.rectangle((x, j+int(rng.integers(1, 26)), x+w-1, j+62), fill=int(rng.integers(54, 174)))
            draw.line((x+1, j+34, x+w-2, j+34), 173, 2)
            x += w
        draw.rectangle((0, j+61, 150, j+65), fill=64)
    draw.rectangle((453, -4, 612, horizon-12), fill=194 if room.light < .7 else 241, outline=90, width=8)
    for y in range(5, horizon-12, 11):
        draw.line((457, y, 610, y+3), 166, 2)
    if room.yaw < 0:
        bg = bg.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    draw = ImageDraw.Draw(bg)
    if "foam" in room.surfaces:
        draw.rounded_rectangle((84, 28, 558, 240), 44, fill=97, outline=71, width=6)
        for x in range(96, 500, 151):
            draw.rounded_rectangle((x, 39, x+152, 183), 24, fill=114, outline=96, width=4)
            draw.ellipse((x+70, 93, x+80, 102), fill=96)
        draw.rounded_rectangle((105, 167, 534, 231), 23, fill=128, outline=94, width=5)
    else:
        if room.name == "sunroom":
            for x in range(0, 640, 85):
                draw.rectangle((x, -5, x+85, 136), fill=207, outline=135, width=5)
                for k in range(4):
                    draw.ellipse((x+6+16*k, 92-9*k, x+38+16*k, 136), fill=114+16*k)
            draw.rectangle((0, 135, 640, 146), fill=171)
        elif room.name == "workbench":
            draw.rectangle((0, 0, 640, 129), fill=85)
            for x in range(8, 640, 16):
                for y in range(7, 127, 16):
                    draw.ellipse((x, y, x+4, y+4), fill=46)
            for x in (74, 137, 190, 465, 510):
                draw.line((x, 25, x, 110), 149, 9)
                draw.rectangle((x-18, 21, x+16, 40), fill=181)
        draw.rounded_rectangle((206, 61, 426, 210), 25, fill=86, outline=47, width=5)
        draw.ellipse((204, 157, 428, 230), fill=74)
    # The camera sees one trouser leg behind each foreground prop.
    fg = Image.new("LA", bg.size)
    deck = ImageDraw.Draw(fg)
    for i in range(6):
        points = [(round(2*x), round(2*y)) for x, y in map(camera, polygon(i))]
        if i >= 4:
            draw.polygon(points, fill=114 if i == 4 else 84, outline=60, width=2)
            continue
        material = room.surfaces[i]
        level = {"wood": 145, "book": 78, "foam": 121}[material]
        depth = {"wood": 9, "book": 16, "foam": 25}[material]
        # A narrow pedestal lets the near table hide a leg without drawing
        # a solid skirt across the entire field of view.
        x, y, z = CENTERS[i]
        foot = [(round(2*u), round(2*v)) for u, v in map(camera, [(x, y, .015), (x, y, z)])]
        deck.line(foot, (57, 255), 17)
        deck.line(foot, (87, 255), 9)
        fx, fy = foot[0]
        deck.ellipse((fx-23, fy-6, fx+23, fy+7), (58, 255))
        for dy in range(43, 0, -1):
            edge = level-38 if dy <= depth else 70
            if material == "book" and 4 <= dy <= depth-3:
                edge = 193 if dy % 4 else 159
            deck.polygon([(x, y+dy) for x, y in points], (edge, 255))
        deck.polygon(points, (level, 255), (level-23, 255), width=2)
        a, b, c, d = points
        for row in range(2, 20, 2 if material == "wood" else 16):
            def along(p, q):
                return tuple(u+(v-u)*row/20 for u, v in zip(p, q))
            deck.line((along(a, d), along(b, c)), (level+int(rng.integers(7, 21)), 255), 2)
    # Fixed fabric weave and grain stay registered with the scene, distinct
    # from independent temporal shot noise in the final camera model.
    def texture(layer):
        y, x = np.indices((2*H, 2*W))
        grain = rng.normal(0, 5, x.shape) + 4*np.sin(.72*x + .06*y) + 3*np.sin(.96*y)
        return Image.fromarray(np.clip(np.asarray(layer)+grain, 0, 255).astype("uint8"))
    return texture(bg), texture(fg.getchannel("L")), fg.getchannel("A")


class Renderer:
    def __init__(self, room, strokes):
        self.room = room
        self.camera = Camera(room)
        self.paths = [[s for s in strokes if s.limb == i] for i in range(4)]
        self.bg, self.deck, self.mask = room_layers(room, self.camera)
        self.rng = np.random.default_rng(room.seed+50)
        y, x = np.indices((H, W), dtype=np.float32)
        side = -1 if room.yaw < 0 else 1
        self.light = room.light * (1 + side * .20*(x-W/2)/W - .17*((y-H/2)/H)**2)

    def instant(self, t):
        pixels = self.bg.copy()
        draw = ImageDraw.Draw(pixels)
        if self.room.name in ("workbench", "side-desk"):
            # A deliberately unrelated, moving tabletop fan.
            fx = 530 if self.room.yaw < 0 else 90
            draw.ellipse((fx-50, 20, fx+50, 120), fill=87, outline=53, width=5)
            for angle in (0, 2*pi/3, 4*pi/3):
                p = angle + 11*t
                draw.line((fx, 70, fx+39*cos(p), 70+39*sin(p)), 152, 12)
            draw.ellipse((fx-10, 60, fx+10, 80), fill=53)

        def point(p):
            x, y = self.camera(p)
            return round(2*x), round(2*y)

        def limb(start, end, radius, level):
            # A rounded silhouette and a narrow off-centre highlight define
            # each segment even when the background has a similar brightness.
            a, b = point(start), point(end)
            for r, tone, delta in ((radius, level-26, 0), (.80*radius, level, -.12*radius)):
                draw.line([tuple(v+delta for v in p) for p in (a, b)], tone, round(2*r))
                for x, y in (a, b):
                    draw.ellipse((x-r+delta, y-r+delta, x+r+delta, y+r+delta), tone)

        tips = [pose(path, t) for path in self.paths]
        sway = .026*sin(3*t + self.room.seed)
        # Torso, legs, ankle pivots and flexible sneakers. The heel rests on
        # the floor even when the toe lifts. Tables occlude the far shin.
        skin = (179, 144, 131, 186, 168)[self.room.seed % 5]
        shirt = (107, 73, 93, 60, 156)[self.room.seed % 5]
        limb((sway, -.16, .53), (sway, -.15, .95), 46, shirt)
        limb((sway-.166, -.17, 1.01), (sway+.166, -.17, 1.01), 19, shirt)
        limb((sway, -.146, 1.05), (sway, -.12, 1.19), 10, skin)
        limb((sway, -.123, 1.17), (sway, -.107, 1.26), 20, skin)
        limb((sway-.041, -.143, 1.275), (sway+.041, -.135, 1.28), 17, 53)
        for j, side in enumerate((-1, 1)):
            x, y, z = tips[j+2]
            knee = (side*.177, .16, .49 + .18*z)
            ankle = (side*.145, .22, .095 + .22*z)
            limb((sway+side*.13, -.12, .49), knee, 21, 55)
            limb(knee, ankle, 16, 56)
            limb(ankle, (x, y-.02, z+.047), 13, 165)
            limb((side*.145, .20, .032), (x, y, z+.015), 5, 205)
            for f in (.36, .55, .74):
                uy = .22 + f*(y-.24)
                uz = ankle[2] + f*(z+.047-ankle[2])+.027
                limb((x-.033, uy, uz), (x+.033, uy, uz), 2, 87)
        pixels.paste(self.deck, mask=self.mask)
        for j, side in enumerate((-1, 1)):
            x, y, z = tips[j]
            stick = self.room.sticks[j]
            wrist = (x-side*(.104 if stick else .035), y-(.213 if stick else .093),
                     z+(.128 if stick else .058))
            shoulder = (sway+side*.18, -.17, 1.01)
            elbow = (side*(.24+.33*abs(x)), -.12 + .28*y, .775+.44*(z-.6))
            limb(shoulder, elbow, 17, shirt)
            limb(elbow, wrist, 11, skin)
            if stick:
                butt = tuple(w+.31*(w-v) for w, v in zip(wrist, tips[j]))
                limb(butt, tips[j], 3, 227)
                limb(wrist, (wrist[0]+side*.021, wrist[1]+.031, wrist[2]-.006), 10, skin)
            else:
                palm = (x, y-.053, z+.043)
                limb(wrist, palm, 11, skin)
                for finger in (-1, 0, 1, 2):
                    off = .017*finger
                    limb((x+off, y-.053, z+.042), (x+off, y-.005*abs(finger), z+.008*abs(finger)), 3, skin+7)
        return pixels.resize((W, H), Image.Resampling.BOX)

    def frame(self, t):
        # Two trailing shutter samples, never a frame from after its timestamp.
        exposure = self.room.shutter/self.room.fps
        image = Image.blend(self.instant(t-.75*exposure), self.instant(t-.25*exposure), .5)
        luma = np.asarray(image.filter(ImageFilter.GaussianBlur(.51)), dtype=np.float32)
        gain = 1 + .042*sin(t*1.67) + .012*sin(2*pi*99.6*t)
        noise = self.rng.standard_normal(luma.shape, dtype=np.float32)
        return np.clip(luma*self.light*gain + noise*(2.35-self.room.light), 0, 255).astype("uint8")


# Inharmonic pressure modes (Hz), approximate decay in seconds and friction.
MODES = {
    "wood": ((203, 527, 1081, 1920), .025, .31),
    "foam": ((118, 287, 683, 1302), .009, .14),
    "book": ((301, 554, 1297, 2370), .014, .37),
    "shoe": ((84, 165, 347, 905), .033, .17),
}


def pressure(room, strokes, frames):
    rng = np.random.default_rng(room.seed+80)
    signal = np.zeros(frames * RATE // room.fps)
    t = np.arange(int(.16*RATE))/RATE
    for s in strokes:
        surface = room.surfaces[s.zone] if s.zone < 4 else "shoe"
        modes, decay, friction = MODES[surface]
        attack = rng.uniform(.00012, .0004) if s.limb < 2 and room.sticks[s.limb] else rng.uniform(.0004, .0011)
        noise = rng.standard_normal(len(t))
        wave = friction * (noise + np.roll(noise, 1)) * np.exp(-t/.0021)
        for i, hz in enumerate(modes):
            freq = hz * rng.uniform(.94, 1.06)
            mode = np.sin(2*pi*freq*t + rng.uniform(-.4, .4))
            wave += .73**i * mode * np.exp(-t*(1+.45*i)/decay)
        wave *= 1-np.exp(-t/attack)
        start = round(s.time*RATE)
        signal[start:start+len(t)] += wave*.105*(s.velocity/90)**1.4
    # Short path reflections and diffuse room decay with independently seeded
    # ambient hiss and HVAC hum. The recording starts before any contact.
    time = np.arange(round(room.rt60*RATE))/RATE
    response = rng.standard_normal(len(time)) * .003 * np.exp(-6.91*time/room.rt60)
    response[:100] = 0
    response[0] = 1
    for seconds, level in ((.004, .17), (.011, -.09), (.024, .06)):
        response[round(seconds * RATE * rng.uniform(.82, 1.18))] += level
    n = 1 << (len(signal)+len(response)-1).bit_length()
    mic = np.fft.irfft(np.fft.rfft(signal, n)*np.fft.rfft(response, n), n)[:len(signal)]
    mic += .0007*rng.standard_normal(len(mic)) + .0011*np.sin(2*pi*60*np.arange(len(mic))/RATE)
    return np.tanh(mic).astype("<f4")


def render(room, output=OUTPUT):
    target = output / room.name
    target.mkdir(parents=True, exist_ok=True)
    strokes, cut, frames = choreography(room)
    camera = Renderer(room, strokes)
    data = dict(name=room.name, width=W, height=H, fps=room.fps, rate=RATE, zones=camera.camera.zones(),
                cut=cut, guide=[s.mark() for s in strokes if s.time < cut],
                labels=[s.mark() for s in strokes if s.time >= cut])
    pressure(room, strokes, frames).tofile(target/"mic.f32")
    with (target/"frames.gray").open("wb") as stream:
        for frame in range(frames):
            stream.write(camera.frame(frame/room.fps).tobytes())
    (target/"scene.json").write_text(json.dumps(data, indent=2)+"\n")
    print(room.name, frames, "frames,", len(data["labels"]), "scored contacts", flush=True)


if __name__ == "__main__":
    for scene in ROOMS:
        render(scene)
