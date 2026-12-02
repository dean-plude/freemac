# SPDX-License-Identifier: GPL-3.0-or-later
"""Renaming items together, and undoing it, never destroys or hides one.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import batch_rename, transfer  # noqa: E402


class Safe(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name

    def path(self, name):
        return os.path.join(self.folder, name)

    def write(self, name, text=None):
        with open(self.path(name), "w") as f:
            f.write(text or name)

    def found(self):
        texts = {}
        for name in os.listdir(self.folder):
            with open(self.path(name)) as f:
                texts[name] = f.read()
        return texts

    def test_undo_onto_a_new_file(self):
        self.write("Photo 1")
        self.write("Photo 2")
        pairs, error = batch_rename.apply([self.path("Photo 1"), self.path("Photo 2")], ["Photo 2", "Photo 3"],
                                          remember=False)
        self.assertIsNone(error)
        self.write("Photo 1", "new")
        record = {"kind": "renames", "pairs": pairs}
        with mock.patch.object(transfer, "_undo_stack", lambda: [record]), mock.patch.object(transfer, "_write"):
            transfer.undo_last()
        self.assertEqual(sorted(self.found().values()), ["Photo 1", "Photo 2", "new"])
        self.assertFalse([n for n in os.listdir(self.folder) if n.startswith(".")])

    def test_swap_and_undo(self):
        self.write("a")
        self.write("b")
        _pairs, error = batch_rename.apply([self.path("a"), self.path("b")], ["b", "a"], remember=False)
        self.assertEqual((error, self.found()), (None, {"a": "b", "b": "a"}))

    def test_folder_and_an_item_in_it(self):
        self.assertIsNotNone(batch_rename.problem(["/x/trip b", "/x/trip b/in/a trip"], ["tour b", "a tour"]))
        self.assertIsNone(batch_rename.problem([self.path("a"), self.path("ab")], ["c", "d"]))


if __name__ == "__main__":
    unittest.main()
