"""Check the published per-drum comparison without rendering or opening a device."""
import csv
import math
import unittest

from kit_waveforms import DRUMS, ROOT, VELOCITIES


class KitWaveformTests(unittest.TestCase):
    def test_felt_has_three_alternates_and_shorter_quieter_hits(self):
        with (ROOT/"eval/r16/kit_metrics.csv").open() as stream:
            rows = list(csv.DictReader(stream))
        pairs = {(r["instrument"], int(r["velocity"])): r for r in rows}
        self.assertEqual(len(rows), len(pairs))
        self.assertEqual(set(pairs), {(name, velocity) for name in DRUMS for velocity in VELOCITIES})
        for name in DRUMS:
            last = 0
            for velocity in VELOCITIES:
                row = pairs[name, velocity]
                with self.subTest(instrument=name, velocity=velocity):
                    for field in ("peak", "rms", "t90_ms"):
                        felt, acoustic = float(row["felt_"+field]), float(row["acoustic_"+field])
                        self.assertTrue(0 < felt < acoustic < math.inf)
                    self.assertEqual((row["felt_variants"], row["acoustic_variants"]), ("3", "3"))
                    self.assertLess(float(row["acoustic_peak"]), 1)
                    rms = float(row["felt_rms"])
                    self.assertGreater(rms, last)
                    last = rms
                    # RMS is rounded to six decimal places in the published table.
                    db = 20 * math.log10(rms / float(row["acoustic_rms"]))
                    self.assertAlmostEqual(db, float(row["felt_energy_delta_db"]), delta=0.004)
