"""Offline checks on the synthetic R41 designs, frozen ledger and transfer accounting."""
from collections import Counter
from copy import deepcopy
from itertools import product
import unittest

from pair_cadence import (LAGS, ORDER, PASSES, QUANTA, RATES, REFERENCE, ROOMS, gestures,
                          jobs, read, summarize, verify)


class CadenceTests(unittest.TestCase):
    def setUp(self):
        self.rows = read(REFERENCE / "baseline.csv")

    def test_three_performances_share_only_the_setup_and_guide(self):
        inputs = read(REFERENCE / "inputs.csv")
        self.assertEqual([r["scene"] for r in inputs], [scene for group in jobs() for scene in group])
        self.assertEqual(len({r["sha256"] for r in inputs}), 30)
        self.assertEqual("".join("AB"[side] for side in ORDER), "ABABAABB")
        for i in ROOMS:
            performances = set()
            reference = None
            for take, fps in product(range(len(PASSES)), RATES):
                room, centers, wrists, guide, played, motion, cut = gestures(i, fps, take)
                self.assertEqual(room.fps, fps)
                self.assertEqual(Counter(h.limb for h in guide), {0: 6, 1: 6})
                prefix = centers, wrists, guide, [h for h in motion if h.time < cut], cut
                if reference is None:
                    reference = prefix
                self.assertEqual(prefix, reference)
                self.assertEqual([s.limb for s in played], [(side+i) % 2 for side in ORDER])
                self.assertEqual(sum(not s.velocity for s in motion if s.time >= cut), 4)
                for j, s in enumerate(played):
                    self.assertLessEqual(abs(s.time - cut - (1.5 + .8*j)), .034001)
                performances.add(tuple(played))
            self.assertEqual(len(performances), 3)  # both frame rates share the contacts

    def test_ordinary_coverage_and_eligibility(self):
        verify(self.rows)
        self.assertEqual(len(self.rows), len(jobs()) * len(QUANTA) * len(LAGS))
        self.assertTrue(all(r["accepted"] == "6|6" and r["profiles"] == "2" for r in self.rows))
        for q, repeat, kept, fixes in ((64, 228, 14, 50), (32, 225, 15, 52)):
            s = summarize(self.rows, q)
            self.assertEqual((s["check"], s["repeat"], s["follow"]), (214, repeat, 216))
            for role in PASSES:
                self.assertEqual((s[role+"_hits"], s[role+"_extras"], s[role+"_rest"]), (320, 0, 0))
            self.assertEqual((s["timing"], s["surface"], s["kept"]), (0, 29, kept))
            self.assertEqual((s["kept_follow_fixed"], s["kept_follow_spoiled"]), (fixes, 0))
            for key in ("follow_unpaired", "repeat_unpaired", "disagreements", "missing_alternative"):
                self.assertEqual(s[key], 0)
            # The two same-material setups qualify for trials, but no confirmed change.
            same = [r for r in self.rows if r["scene"].split("-")[1] in ("1", "3")]
            self.assertEqual((summarize(same, q)["offers"], summarize(same, q)["kept"]), (10, 0))

    def test_missing_duplicate_or_contradictory_results_fail(self):
        for rows in (self.rows[1:], self.rows + self.rows[:1]):
            with self.assertRaises(ValueError):
                verify(rows)
        i = next(i for i, r in enumerate(self.rows) if r["decision"] == "keep")
        for changes in ({"profiles": 1}, {"check_hits": 7}, {"follow_camera_fixed": 0},
                        {"repeat_fixed": "", "repeat_spoiled": ""}, {"repeat_trial_extras": 1},
                        {"frames_back": 2}, {"repeat_repeat_gain": 3}, {"accepted": "7|6"}):
            with self.subTest(changes=changes):
                rows = deepcopy(self.rows)
                rows[i].update(changes)
                with self.assertRaises(ValueError):
                    verify(rows)

    def test_bad_follow_up_cannot_revoke_or_hide_a_keep(self):
        rows = [r for r in self.rows if r["q"] == "64"]
        case = next(r for r in rows if r["decision"] == "keep")
        case.update(follow_trial=int(case["follow"])-1, follow_fixed=0, follow_spoiled=1,
                    follow_camera_fixed=0, follow_camera_spoiled=1, follow_repeat_gain=0, follow_switch_gain=-1)
        verify(self.rows)
        s = summarize(rows, 64)
        self.assertEqual((s["kept"], s["kept_any_loss"], s["kept_net_loss"]), (14, 1, 1))
        self.assertEqual(s["kept_follow_spoiled"], 1)

    def test_unpaired_follow_up_is_not_a_victory(self):
        case = next(r for r in self.rows if r["decision"] == "keep")
        for key in ("follow_camera_fixed", "follow_camera_spoiled", "follow_disagreements"):
            case[key] = ""
        verify(self.rows)
        s = summarize(self.rows, int(case["q"]))
        self.assertEqual(s["kept_follow_unpaired"], 1)
        self.assertEqual(s["kept_follow_fixed"], 50 - int(case["follow_fixed"]))


if __name__ == "__main__":
    unittest.main()
