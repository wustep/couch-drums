"""`couch-drums-eval takes` on generated recordings. Needs a release build."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

EXE = Path(".build/release/couch-drums-eval").resolve()


def run(*args):
    return subprocess.run([EXE, *map(str, args)], text=True, capture_output=True)


@unittest.skipUnless(EXE.exists(), "Build first with swift build -c release")
class Takes(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.temp.cleanup)
        cls.take = Path(cls.temp.name)/"made.drumsession"
        made = run("fast-check", cls.take)
        if made.returncode: raise RuntimeError(made.stderr)

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(dir=self.temp.name))

    def add(self, name):
        shutil.copytree(self.take, self.folder/f"{name}.drumsession")
        return self.folder/f"{name}.drumsession"

    def test_totals_cover_every_take(self):
        self.add("Fast-1"), self.add("Fast-2")
        out = run("takes", self.folder).stdout
        self.assertIn("Fast-1  live 16/16 · relearned 16/16 · 32 frames 16/16 · 0 extra", out)
        self.assertIn("Total, 2 takes · live 32/32 · relearned 32/32 · 32 frames 32/32 · 0 extra", out)
        self.assertIn("Nothing is kept back.", out)

    def test_kept_back_takes_are_counted_and_never_scored(self):
        self.add("Fast-1")
        (self.folder/"Kept back").mkdir()
        self.add("Kept back/Fast-2")
        out = run("takes", self.folder).stdout
        self.assertIn("Total, 1 take ·", out)
        self.assertIn("1 take kept back, not scored.", out)
        self.assertNotIn("Fast-2", out)
        final = run("takes", self.folder, "--kept-back").stdout
        self.assertIn("Fast-2  live 16/16", final)
        self.assertNotIn("Fast-1", final)

    def test_a_damaged_take_does_not_stop_the_rest(self):
        self.add("Fast-1")
        (self.add("Fast-2")/"camera.gray").unlink()
        out = run("takes", self.folder)
        self.assertEqual(out.returncode, 0)
        self.assertIn("Fast-2  can't be read", out.stdout)
        self.assertIn("Total, 1 take ·", out.stdout)

    def test_other_recordings_are_left_out(self):
        self.add("Fast-1")
        self.assertEqual(run("pair-check", self.folder/"Pair-1.drumsession").returncode, 0)
        out = run("takes", self.folder).stdout
        self.assertIn("Total, 1 take ·", out)
        self.assertIn("Left out 1 recording without fast phrases.", out)

    def test_empty_and_missing_folders(self):
        self.assertIn("No take has a finished guide", run("takes", self.folder).stdout)
        self.assertEqual(run("takes", self.folder/"nowhere").returncode, 1)


if __name__ == "__main__":
    unittest.main()
