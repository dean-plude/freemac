# SPDX-License-Identifier: GPL-3.0-or-later
"""Recovery's Restore never deletes a file it couldn't replace.

    python3 -m unittest discover -s shell/tests
"""
import errno
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import recovery_store as store  # noqa: E402


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name
        self.home = os.path.join(tmp.name, "home")
        self.backup = os.path.join(tmp.name, "backup")
        os.makedirs(self.home)
        os.makedirs(self.backup)

    def make(self, name, text):
        path = os.path.join(self.root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)
        return path

    def read(self, name):
        with open(os.path.join(self.root, name)) as f:
            return f.read()

    def restore(self, **options):
        return store.restore(self.backup, self.home, os.getuid(), os.getgid(), **options)


class Restore(Base):
    def test_full_disk(self):
        self.make("backup/thesis", "older")
        self.make("home/thesis", "NEWER GOOD")
        self.make("backup/thing", "a file")
        self.make("home/thing/inside", "KEEP")

        def full(_src, out):
            os.write(out, b"ol")
            raise OSError(errno.ENOSPC, "No space left on device")
        failed = []
        with mock.patch.object(store, "_copy_data", full):
            self.assertEqual(self.restore(failed=failed), 0)
        self.assertEqual(sorted(failed), ["thesis", "thing"])
        self.assertEqual((self.read("home/thesis"), self.read("home/thing/inside")), ("NEWER GOOD", "KEEP"))
        self.assertEqual(sorted(os.listdir(self.home)), ["thesis", "thing"])

    def test_brought_back(self):
        self.make("backup/a/one", "old one")
        self.make("home/a/one", "new one")
        self.make("home/a/mine", "since then")
        self.make("backup/thing", "a file")
        self.make("home/thing/inside", "x")
        os.symlink("a/one", os.path.join(self.backup, "link"))
        failed = []
        self.assertEqual((self.restore(failed=failed), failed), (3, []))
        self.assertEqual((self.read("home/a/one"), self.read("home/a/mine"), self.read("home/thing")),
                         ("old one", "since then", "a file"))
        self.assertEqual(os.readlink(os.path.join(self.home, "link")), "a/one")
        self.assertEqual(sorted(os.listdir(self.home)), ["a", "link", "thing"])


class Links(Base):
    def test_stays_in_the_home_folder(self):
        self.make("backup/docs/passwd", "from the backup")
        self.make("outside/passwd", "SYSTEM")
        os.symlink(os.path.join(self.root, "outside"), os.path.join(self.home, "docs"))
        self.assertEqual(self.restore(), 1)
        self.assertEqual((self.read("outside/passwd"), self.read("home/docs/passwd")), ("SYSTEM", "from the backup"))
        self.assertFalse(os.path.islink(os.path.join(self.home, "docs")))

    def test_home_is_a_link(self):
        self.make("backup/a", "x")
        os.rmdir(self.home)
        os.makedirs(os.path.join(self.root, "outside"))
        os.symlink(os.path.join(self.root, "outside"), self.home)
        with self.assertRaises(OSError):
            self.restore()
        self.assertEqual(os.listdir(os.path.join(self.root, "outside")), [])


class Root(Base):
    """freemac 1.304: Restore runs as root, so what it writes stays in the
    home folder even when a folder is swapped for a link while it works, and
    a copy never keeps a set-user-ID bit."""

    def test_no_set_id_bits(self):
        tool = self.make("backup/bin/tool", "#!/bin/sh\n")
        os.chmod(tool, 0o6755)
        os.chmod(os.path.join(self.backup, "bin"), 0o2755)
        self.assertEqual(self.restore(), 1)
        self.assertEqual(os.stat(os.path.join(self.home, "bin", "tool")).st_mode & 0o7777, 0o755)
        self.assertEqual(os.stat(os.path.join(self.home, "bin")).st_mode & 0o7777, 0o755)

    def swap_during(self, folder_name):
        """Swap home/folder_name for a link to outside while the first file
        is put back."""
        real = store._put_back
        outside = os.path.join(self.root, "outside")
        os.makedirs(outside, exist_ok=True)

        def swap(*args):
            target = os.path.join(self.home, folder_name)
            if not os.path.islink(target):
                os.rename(target, target + "-moved")
                os.symlink(outside, target)
            return real(*args)
        return mock.patch.object(store, "_put_back", swap), outside

    def test_swapped_before_its_files(self):
        self.make("backup/a.txt", "top")
        self.make("backup/sub/passwd", "from the backup")
        patch, outside = self.swap_during("sub")
        failed = []
        with patch:
            self.restore(failed=failed)
        self.assertEqual(os.listdir(outside), [])
        self.assertEqual(failed, ["sub"])

    def test_swapped_while_its_files_go_back(self):
        self.make("backup/sub/one", "1")
        self.make("backup/sub/two", "2")
        patch, outside = self.swap_during("sub")
        with patch:
            self.assertEqual(self.restore(), 2)
        self.assertEqual(os.listdir(outside), [])
        self.assertEqual(sorted(os.listdir(os.path.join(self.home, "sub-moved"))), ["one", "two"])


class FolderInTheWay(Base):
    def test_a_file_where_the_backup_has_a_folder(self):
        # freemac 1.304: the file is kept, the folder reported, the rest restored.
        self.make("home/notes", "MINE")
        self.make("backup/notes/old", "old")
        self.make("backup/other", "other")
        failed = []
        self.assertEqual(self.restore(failed=failed), 1)
        self.assertEqual(failed, ["notes"])
        self.assertEqual((self.read("home/notes"), self.read("home/other")), ("MINE", "other"))


if __name__ == "__main__":
    unittest.main()
