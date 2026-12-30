import unittest
import numpy as np
from gate import decide
from validate import folds, heap, choose, tree_predictions


class ValidationTests(unittest.TestCase):
    def test_purge_chords_and_chronology(self):
        times = np.arange(235) * 8
        covered = []
        for train, valid in folds(times):
            self.assertEqual(len(valid), 47)
            self.assertGreater(np.abs(times[train, None] - times[valid]).min(), 60)
            covered.extend(valid)
        self.assertEqual(covered, list(range(235)))

    def test_veto_at_either_quantum(self):
        def result(zone, zoned_f1):
            return dict(zone=zone, zoned_f1=zoned_f1)
        control = result(.765, .681)
        baseline = dict(regional=control, conservative=control, temporal=result(.731, .559))
        win = dict(**baseline, boosted=result(.801, .71))
        self.assertEqual(decide([win, win]), "boosted")
        self.assertEqual(decide([win, dict(**baseline, boosted=result(.9, .64))]), "conservative")
        self.assertEqual(decide([win, dict(**baseline, boosted=result(.74, .85))]), "conservative")

    def test_pruned_nodes_and_three_voice_limit(self):
        tree = [0, .5, -.2, .3]
        self.assertEqual(heap(tree)[14:], [-.2]*4 + [.3]*4)
        p = tree_predictions(np.arange(6)[:, None], [tree])
        self.assertGreater(p[1], p[0])
        self.assertEqual(choose(p[None], 0).sum(), 3)
        self.assertEqual(choose(p[None], 1).sum(), 1)


class Round6ReleaseTests(unittest.TestCase):
    def test_perfect_run_can_pass_and_missing_or_dead_pads_cannot(self):
        from round6_release import ZONES, verify_metrics
        support = [39, 58, 40, 16, 10, 41, 5, 1, 0]
        row = dict(scene='fixture', expected=210, detected=210, matched=210,
                   correct=210, complete=24, chords=24)
        row.update({name: f'{n}/{n}' for name, n in zip(ZONES, support)})
        self.assertTrue(verify_metrics(row))
        self.assertFalse(verify_metrics(dict(row, crash1='0/1', correct=209)))
        self.assertFalse(verify_metrics(dict(row, snare='0/40', correct=170)))
        self.assertFalse(verify_metrics(dict(row, snare='0/0')))
        self.assertFalse(verify_metrics(dict(row, complete=0)))
        self.assertFalse(verify_metrics(dict(row, detected=300)))

    def test_lead_metrics_are_independent_vetoes(self):
        from round6_release import ZONES, failures
        support = [39, 58, 40, 16, 10, 41, 5, 1, 0]
        row = dict(scene='fixture', expected=210, detected=210, matched=210,
                   correct=210, complete=24, chords=24)
        row.update({name: f'{n}/{n}' for name, n in zip(ZONES, support)})
        self.assertEqual(failures(dict(row, detected=234)), ['zoned-precision'])
        self.assertEqual(failures(dict(row, detected=188, matched=188, correct=188,
                                       rightKick='36/58')), ['zoned-recall'])
        self.assertEqual(failures(dict(row, detected=189, matched=189, correct=189,
                                       rightKick='37/58')), [])

    def test_default_must_win_complete_comparable_sweeps(self):
        from round6_release import compare_defaults
        rows = [dict(scene='fixture', split='validation', quantum=64, trigger='Mic + camera',
                     predict='1', expected=210, chords=24, raw_onsets=176, onset_f1=.97,
                     surface_audio=0, lookahead_ms=0, retrigger_ms=32, default_model='automatic',
                     model=m, lag_ms=lag, correct=200, detected=210)
                for m in ('automatic', 'round5', 'forecast') for lag in (0, 30, 50, 80)]
        self.assertIsNone(compare_defaults(rows))
        self.assertTrue(compare_defaults(rows[:-1]))
        self.assertTrue(compare_defaults([dict(rows[0], correct=199)] + rows[1:]))
        self.assertTrue(compare_defaults([dict(rows[0], default_model='round5')] + rows[1:]))
        self.assertTrue(compare_defaults([dict(rows[0], lookahead_ms=20)] + rows[1:]))
