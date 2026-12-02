# SPDX-License-Identifier: GPL-3.0-or-later
"""Bosun doesn't copy a folder into itself.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import bosun_actions  # noqa: E402


class Copy(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.docs = os.path.join(tmp.name, "Documents")
        self.backup = os.path.join(self.docs, "Backup")
        self.other = os.path.join(tmp.name, "Documents 2")
        os.makedirs(self.backup)
        os.makedirs(self.other)
        self.link = os.path.join(tmp.name, "link")
        os.symlink(self.backup, self.link)

    def copy(self, folder, *files):
        return bosun_actions._copy_to({"folder": folder}, list(files), None)

    def test_into_itself(self):
        for folder in (self.backup, self.docs, self.link):
            try:
                self.copy(folder, self.docs)
                stopped = False
            except bosun_actions.StepFailed:
                stopped = True
            except RecursionError:
                stopped = False
            self.assertTrue(stopped, folder)
            self.assertEqual(os.listdir(self.backup), [])

    def test_elsewhere(self):
        made = self.copy(self.other, self.docs)
        self.assertEqual(os.listdir(made[0]), ["Backup"])


if __name__ == "__main__":
    unittest.main()
