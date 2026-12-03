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

        def full(_src, dst, **_k):
            with open(dst, "w") as f:
                f.write("ol")
            raise OSError(errno.ENOSPC, "No space left on device")
        failed = []
        with mock.patch.object(store.shutil, "copy2", full):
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


if __name__ == "__main__":
    unittest.main()
