# SPDX-License-Identifier: GPL-3.0-or-later
"""Review Files says "1 file", and no module writes a date day first
whatever the region.

    python3 -m unittest discover -s shell/tests
"""
import glob
import os
import sys
import unittest

SHELL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, SHELL)


class Words(unittest.TestCase):
    def test_one_and_many(self):
        try:
            from freemac_shell import dials_storage
        except (ImportError, ValueError):   # no gi bindings for this Python
            self.skipTest("needs Python's gi bindings")
        self.assertTrue(dials_storage.found_text(1, 6e7).startswith("1 file of 50.0 MB or more, 60.0 MB. "))
        self.assertTrue(dials_storage.found_text(2, 12e7).startswith("2 files of 50.0 MB or more, 120 MB in all. "))

    def test_dates(self):
        for path in glob.glob(os.path.join(SHELL, "freemac_shell", "*.py")):
            if os.path.basename(path) != "region.py":
                with open(path, encoding="utf-8") as f:
                    self.assertNotIn("%-d %b %Y", f.read(), path)


if __name__ == "__main__":
    unittest.main()
