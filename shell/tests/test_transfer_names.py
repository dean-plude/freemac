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

    def run_job(self, **kwargs):
        job = transfer.Job([self.a, self.b], self.dest, **kwargs)
        job._work()
        self.assertEqual(job.errors, [])
        return {name: open(os.path.join(self.dest, name)).read() for name in os.listdir(self.dest)}

    def test_move_keeps_both(self):
        self.assertEqual(self.run_job(move=True), {"notes.txt": "ONE", "notes 2.txt": "TWO"})

    def test_copy_keeps_both(self):
        self.assertEqual(self.run_job(), {"notes.txt": "ONE", "notes 2.txt": "TWO"})

    def test_keep_both_with_one_already_there(self):
        self.file("dest/notes.txt", "OLD")
        job = transfer.Job([self.a, self.b], self.dest, move=True)
        job.apply_all = transfer.KEEP
        job._work()
        found = {name: open(os.path.join(self.dest, name)).read() for name in os.listdir(self.dest)}
        self.assertEqual(found, {"notes.txt": "OLD", "notes 2.txt": "ONE", "notes 3.txt": "TWO"})


if __name__ == "__main__":
    unittest.main()
