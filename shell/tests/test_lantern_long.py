# SPDX-License-Identifier: GPL-3.0-or-later
"""Lantern opens everything it saved, however long.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import lantern
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class Long(unittest.TestCase):
    def test_nothing_is_cut(self):
        slide = {"layout": "points", "title": "t" * 700, "points": "p" * 9000, "picture": None}
        doc = lantern.check_document({"theme": "paper", "slides": [slide] * 600})
        # assertTrue: assertEqual would spend minutes describing a difference this long.
        self.assertTrue(doc["slides"] == [slide] * 600)


if __name__ == "__main__":
    unittest.main()
