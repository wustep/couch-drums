"""Verify the procedural replays without a native engine or saved media."""
from collections import Counter, defaultdict
import unittest

import numpy as np

from r13_synthetic import Camera, H, LIMBS, RATE, ROOMS, Renderer, W, ZONES, choreography, pose, pressure


class SyntheticInputTests(unittest.TestCase):
    def test_split_polyphony_and_feasible_stroke_spacing(self):
        self.assertEqual({room.fps for room in ROOMS}, {30, 60})
        self.assertGreaterEqual(len({room.sticks for room in ROOMS}), 3)
        for room in ROOMS:
            with self.subTest(room=room.name):
                strokes, cut, frames = choreography(room)
                self.assertEqual(choreography(room), (strokes, cut, frames))
                guide = [s for s in strokes if s.time < cut]
                play = [s for s in strokes if s.time >= cut]
                self.assertEqual(Counter(s.zone for s in guide), {i: 6 for i in range(len(ZONES))})
                self.assertGreater(min(np.diff([s.time for s in guide])), .35)
                self.assertLess(guide[-1].time + .35, cut)
                self.assertGreater(play[0].time, cut + .35)
                self.assertLess(play[-1].time + .5, frames/room.fps)
                self.assertEqual({s.zone for s in play}, set(range(len(ZONES))))
                groups = defaultdict(list)
                for s in play:
                    self.assertIn(s.zone, LIMBS[s.limb])
                    groups[s.time].append(s.limb)
                self.assertEqual(set(map(len, groups.values())), {1, 2, 3})
                self.assertLess(min(np.diff(list(groups))), .085)
                self.assertTrue(all(len(set(g)) == len(g) for g in groups.values()))
                for limb in range(4):
                    times = [s.time for s in strokes if s.limb == limb]
                    self.assertGreater(min(np.diff(times)), .10 if limb < 2 else .16)

    def test_each_projected_contact_lands_inside_its_polygon(self):
        for room in ROOMS:
            with self.subTest(room=room.name):
                strokes, _, _ = choreography(room)
                camera = Camera(room)
                zones = camera.zones()
                polygons = np.asarray([zone["polygon"] for zone in zones])
                self.assertTrue(((0 < polygons) & (polygons < 1)).all())
                for limb in range(4):
                    path = [s for s in strokes if s.limb == limb]
                    for s in path:
                        tip = pose(path, s.time)
                        np.testing.assert_allclose(tip, (s.x, s.y, s.z), rtol=0, atol=1e-12)
                        uv = np.asarray(camera(tip)) / (W, H)
                        # Sorted convex faces must have a consistent winding
                        # around the projected point, including angled views.
                        poly = polygons[s.zone]
                        edge = np.roll(poly, -1, axis=0)-poly
                        cross = edge[:, 0]*(uv[1]-poly[:, 1]) - edge[:, 1]*(uv[0]-poly[:, 0])
                        self.assertTrue((cross > 0).all() or (cross < 0).all())

    def test_waveform_clock_and_temporal_motion_are_repeatable(self):
        room = ROOMS[0]
        strokes, _, frames = choreography(room)
        waveform = pressure(room, strokes, frames)
        self.assertEqual(waveform.dtype, np.dtype("<f4"))
        self.assertEqual(len(waveform)*room.fps, frames*RATE)
        self.assertLess(np.max(abs(waveform)), 1)
        for s in strokes:
            i = round(s.time*RATE)
            self.assertGreater(np.max(abs(waveform[i:i+240])), .01)
        self.assertLess(np.max(abs(waveform[:round(.5*RATE)])), .01)
        np.testing.assert_array_equal(waveform, pressure(room, strokes, frames))
        view = Renderer(room, strokes)
        other = Renderer(room, strokes)
        for a in range(4):
            t = next(s.time for s in strokes if s.limb == a)
            before, contact = view.frame(t-.1), view.frame(t)
            np.testing.assert_array_equal(before, other.frame(t-.1))
            np.testing.assert_array_equal(contact, other.frame(t))
            self.assertEqual(contact.shape, (H, W))
            self.assertEqual(contact.dtype, np.uint8)
            self.assertGreater((np.abs(contact.astype(int)-before) > 30).sum(), 60)
