# SPDX-License-Identifier: GPL-3.0-or-later
"""Compress keeps everything when the items come from different folders.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import drawer_archive
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class Mixed(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name

    def file(self, name, text):
        path = os.path.join(self.root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)
        return path

    def there_and_back(self, *names):
        folder = drawer_archive.extract(drawer_archive.compress([os.path.join(self.root, n) for n in names]))
        found = {}
        for top, _dirs, files in os.walk(folder):
            for name in files:
                path = os.path.join(top, name)
                with open(path) as f:
                    found[os.path.relpath(path, folder)] = f.read()
        return found

    def test_folder_from_elsewhere(self):
        self.file("a/notes.txt", "notes")
        self.file("b/Photos/in/pic.jpg", "pic")
        self.assertEqual(self.there_and_back("a/notes.txt", "b/Photos"),
                         {"notes.txt": "notes", "Photos/in/pic.jpg": "pic"})

    def test_same_names(self):
        self.file("a/notes.txt", "one")
        self.file("b/notes.txt", "two")
        self.file("a/In/x", "three")
        self.file("b/In/x", "four")
        self.assertEqual(self.there_and_back("a/notes.txt", "b/notes.txt", "a/In", "b/In"),
                         {"notes.txt": "one", "notes 2.txt": "two", "In/x": "three", "In 2/x": "four"})

    def test_one_folder(self):
        self.file("a/In/x", "x")
        self.file("a/In/deep/y", "y")
        # Expanding names the folder after the archive, so In isn't repeated.
        self.assertEqual(self.there_and_back("a/In"), {"x": "x", "deep/y": "y"})


if __name__ == "__main__":
    unittest.main()
