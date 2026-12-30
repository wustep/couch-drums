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
