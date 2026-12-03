# SPDX-License-Identifier: GPL-3.0-or-later
"""File sizes in words never read "1000.0 KB" or "1 bytes".

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import backup_store, sizes  # noqa: E402


class Sizes(unittest.TestCase):
    def test_words(self):
        for size, words in ((0, "0 bytes"), (1, "1 byte"), (999, "999 bytes"), (1000, "1.0 KB"), (1234, "1.2 KB"),
                            (999_949, "999.9 KB"), (999_999, "1.0 MB"), (999_960_000, "1.0 GB"),
                            (5 * 10**15, "5,000.0 TB")):
            self.assertEqual(sizes.words(size), words)
        self.assertEqual(sizes.words(2 * 10**12, largest="GB"), "2,000.0 GB")

    def test_used(self):
        self.assertEqual(backup_store.size_words(999_999), "1.0 MB")
        try:
            from freemac_shell import cove, drawer, drawer_glance, drawer_info, seek, transfer
        except (ImportError, ValueError):   # no gi bindings for this Python
            self.skipTest("needs Python's gi bindings")
        for words in (cove.human_size, drawer.human_size, drawer_glance.human_size, drawer_info.nice_size,
                      seek.size_text, transfer._size):
            self.assertEqual((words(1), words(999_999)), ("1 byte", "1.0 MB"))


if __name__ == "__main__":
    unittest.main()
