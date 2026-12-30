import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import release


class SceneGateTests(unittest.TestCase):
    def setUp(self):
        self.labels = release.support()
        self.row = dict(
            scene="synthetic-0", split="synthetic", mode="vision", lag_ms="30", quantum="32",
            model="automatic", lookahead_ms="0", retrigger_ms="55", attack_ms="0", expected="64",
            detected="64", matched="64", correct="64", complete="0", chords="0", groups="64",
            triggers="64", onsets_matched="64", zones="hiHat=8/8|rackTom=5/5|ride=7/7|snare=32/32|rightKick=12/12",
            accepted="6|6|6|6|6", visual_profiles="5", audio_profiles="0",
            zoned_precision="1", zoned_recall="1", macro="1", minimum="1", f1="1", zoned_f1="1")

    def test_counts_and_protocol(self):
        support = self.labels["synthetic", "synthetic-0"]
        release.verify(self.row, support)
        for changed in [dict(zones=self.row["zones"].replace("ride=7/7", "ride=7/8")),
                        dict(lookahead_ms=5), dict(detected=90), dict(zoned_recall="nan"),
                        dict(audio_profiles=5), dict(attack_ms=5), dict(model="forecast"),
                        dict(accepted="6|6|6|6|7"), dict(visual_profiles=6)]:
            with self.assertRaises(ValueError):
                release.verify(dict(self.row, **changed), support)

    def test_guide_and_metrics_are_independent_vetoes(self):
        self.assertEqual(release.failures(self.row), [])
        self.assertEqual(release.failures(dict(self.row, detected=72)), ["zoned_precision"])
        self.assertEqual(release.failures(dict(self.row, correct=57, detected=57, matched=57)), ["zoned_recall"])
        self.assertEqual(release.failures(dict(self.row, visual_profiles=4)), ["incomplete-guide"])
        self.assertIn("minimum", release.failures(dict(self.row, zones="a=9/10|b=0/1")))
        self.assertIn("chords", release.failures(dict(self.row, complete=10, chords=16)))
        self.assertRaises(ValueError, release.check_controls, [self.row, dict(self.row, triggers=65)])

    def test_all_scenes_lags_modes_and_both_buffers_are_required(self):
        rows = dict(dev=[], sealed=[], synthetic=[])
        for (split, name), support in self.labels.items():
            n = sum(support.values())
            chords = 16 if name.startswith("chords-") else 0
            for q in release.QUANTA:
                for lag in release.LAGS:
                    for mode in release.MODES:
                        trained = mode in release.TARGETS
                        rows[split].append(dict(
                            self.row, split=split, scene=name, mode=mode, lag_ms=str(lag), quantum=str(q),
                            model="round6" if mode == "round6" else "automatic",
                            attack_ms="5" if mode == "assisted" else "0",
                            correct=str(n), expected=str(n), detected=str(n), matched=str(n),
                            chords=str(chords), complete=str(chords), triggers=str(n-chords),
                            onsets_matched=str(n-chords), groups=str(n-chords),
                            zones="|".join(f"{z}={k}/{k}" for z, k in support.items()),
                            accepted="|".join(["6"]*len(support)) if trained else "",
                            visual_profiles=str(len(support)) if trained else "0",
                            audio_profiles=str(len(support)) if mode == "assisted" else "0"))
        # Constructed perfect rows only. Never open actual test results here.
        with TemporaryDirectory() as root, patch("release.read", side_effect=lambda p: rows[p.stem]), \
                patch("release.check_fixture"):
            self.assertEqual(release.gate(Path(root)), [])
            dropped = rows["sealed"].pop()
            self.assertRaises(ValueError, release.gate, Path(root))
            rows["sealed"].extend([dropped, dropped])
            self.assertRaises(ValueError, release.gate, Path(root))

    def test_round8_uses_distinct_takes_and_requires_the_new_guard(self):
        scenes = release.support(round8=True)
        self.assertEqual(len(scenes), 28)
        self.assertEqual(sum(sum(v.values()) for (part, _), v in scenes.items() if part == "fresh"), 188)
        support = scenes["synthetic", "synthetic-0"]
        self.assertRaises(ValueError, release.verify, self.row, support, 16)
        release.verify(dict(self.row, retrigger_ms="16"), support, 16)

    def test_couch_guide_cannot_add_audio_or_change_onsets(self):
        def row(q, ms, guided):
            return dict(self.row, scene="fixture", split="validation", quantum=str(q), lag_ms=str(ms),
                        trigger="Mic + camera", predict="1", expected="210", chords="24", surface_audio="0",
                        retrigger_ms="16", default_model="automatic", groups="184", raw_onsets="180",
                        onsets_matched="179", accepted="6|6|6|6|6|6|6|0|3" if guided else "",
                        visual_profiles="7" if guided else "0")
        tables = {kind+suffix: [row(q, ms, kind == "guided") for ms in release.LAGS]
                  for kind in ("fixture", "guided") for q, suffix in ((32, "-32"), (64, ""))}
        with patch("release.read", side_effect=lambda path: tables[path.stem]):
            release.check_fixture(Path(), round8=True)
            for change in [dict(audio_profiles="1"), dict(onsets_matched="180"), dict(accepted="7|2")]:
                original = tables["guided"][0]
                tables["guided"][0] = dict(original, **change)
                self.assertRaises(ValueError, release.check_fixture, Path(), True)
                tables["guided"][0] = original
