# SPDX-License-Identifier: GPL-3.0-or-later
"""Drawer never puts two items on the same name: moving or copying
a/notes.txt and b/notes.txt into one folder (from Recents, a search or a
tag) keeps both, the second as "notes 2.txt". Run from the repository with

    python3 -m unittest discover -s shell/tests

(with a Python that has the gi bindings).
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import transfer
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class SameName(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dest = self.folder("dest")
        self.a = self.file("a/notes.txt", "ONE")
        self.b = self.file("b/notes.txt", "TWO")

    def folder(self, name):
        path = os.path.join(self.tmp.name, name)
        os.makedirs(path, exist_ok=True)
        return path

    def file(self, name, text):
        path = os.path.join(self.tmp.name, name)
        self.folder(os.path.dirname(name))
        with open(path, "w") as f:
            f.write(text)
        return path

    def read(self, name):
        with open(os.path.join(self.dest, name)) as f:
            return f.read()

    def run_job(self, **kwargs):
        job = transfer.Job([self.a, self.b], self.dest, **kwargs)
        job._work()
        self.assertEqual(job.errors, [])
        return {name: self.read(name) for name in os.listdir(self.dest)}

    def test_move_keeps_both(self):
        self.assertEqual(self.run_job(move=True), {"notes.txt": "ONE", "notes 2.txt": "TWO"})

    def test_copy_keeps_both(self):
        self.assertEqual(self.run_job(), {"notes.txt": "ONE", "notes 2.txt": "TWO"})

    def test_keep_both_with_one_already_there(self):
        self.file("dest/notes.txt", "OLD")
        job = transfer.Job([self.a, self.b], self.dest, move=True)
        job.apply_all = transfer.KEEP
        job._work()
        found = {name: self.read(name) for name in os.listdir(self.dest)}
        self.assertEqual(found, {"notes.txt": "OLD", "notes 2.txt": "ONE", "notes 3.txt": "TWO"})


class ThroughASymlink(unittest.TestCase):
    """Pasting into the folder an item is already in, opened through a
    symlink, makes a copy beside it; it never puts the original in the
    Trash to 'replace' it with itself."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.real = os.path.join(self.tmp.name, "real")
        os.mkdir(self.real)
        self.file = os.path.join(self.real, "a.txt")
        with open(self.file, "w") as f:
            f.write("PRECIOUS")
        self.link = os.path.join(self.tmp.name, "link")
        os.symlink(self.real, self.link)
        # Never the real Trash: record what would have gone there.
        self.trashed = []
        patcher = mock.patch.object(transfer, "to_trash", lambda paths: (self.trashed.extend(paths) or (paths, None)))
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_copy_beside_itself(self):
        job = transfer.Job([self.file], self.link)
        job.apply_all = transfer.REPLACE
        job._work()
        self.assertEqual((job.errors, job.replaced, self.trashed), ([], [], []))
        self.assertEqual(sorted(os.listdir(self.real)), ["a copy.txt", "a.txt"])

    def test_move_does_nothing(self):
        job = transfer.Job([self.file], self.link, move=True)
        job.apply_all = transfer.REPLACE
        job._work()
        self.assertEqual((job.errors, job.replaced, self.trashed, os.listdir(self.real)), ([], [], [], ["a.txt"]))


if __name__ == "__main__":
    unittest.main()
