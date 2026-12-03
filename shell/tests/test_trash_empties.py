# SPDX-License-Identifier: GPL-3.0-or-later
"""Emptying the Trash deletes locked folders, and what can't be deleted can
still be put back.

    python3 -m unittest discover -s shell/tests
"""
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import sounds, transfer  # noqa: E402


class Empty(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(subprocess.run, ["rm", "-rf", self.root], check=False)
        self.addCleanup(subprocess.run, ["chmod", "-R", "u+rwx", self.root], check=False)
        self.trash = os.path.join(self.root, "Trash")       # never the real one
        self.outside = os.path.join(self.root, "outside")
        os.makedirs(self.outside)
        self.inner = os.path.join(self.trash, "files", "mod", "inner")
        os.makedirs(self.inner)
        os.makedirs(os.path.join(self.trash, "info"))
        for path in (os.path.join(self.inner, "a.go"), os.path.join(self.outside, "kept"),
                     os.path.join(self.trash, "info", "mod.trashinfo")):
            with open(path, "w") as f:
                f.write("[Trash Info]\nPath=/x\nDeletionDate=2020-01-01T00:00:00\n")
        os.symlink(self.outside, os.path.join(self.inner, "link"))
        os.chmod(self.outside, 0o555)
        os.chmod(self.inner, 0o555)
        patcher = mock.patch.object(sounds, "effect")
        patcher.start()
        self.addCleanup(patcher.stop)

    def left(self):
        return os.listdir(os.path.join(self.trash, "files")), os.listdir(os.path.join(self.trash, "info"))

    # Root goes into folders whatever their permissions, so as root these
    # two would pass with or without the fix (freemac 1.304).
    @unittest.skipIf(os.geteuid() == 0, "as root, locked folders aren't locked")
    def test_locked_folder(self):
        transfer.empty_trash(self.trash)
        self.assertEqual(self.left(), ([], []))
        self.assertEqual((os.listdir(self.outside), os.stat(self.outside).st_mode & 0o777), (["kept"], 0o555))

    @unittest.skipIf(os.geteuid() == 0, "as root, locked folders aren't locked")
    def test_old_items(self):
        self.assertEqual(transfer.purge_old_trash(30, trash=self.trash), 1)
        self.assertEqual(self.left(), ([], []))

    def test_what_is_left_keeps_its_note(self):
        with mock.patch.object(transfer.shutil, "rmtree", side_effect=PermissionError("no")):
            left = transfer.empty_trash(self.trash)
        self.assertEqual(self.left(), (["mod"], ["mod.trashinfo"]))
        self.assertEqual(left, ["mod"])


if __name__ == "__main__":
    unittest.main()
