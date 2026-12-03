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

    def test_short(self):
        # freemac 1.304: the installer, About This Computer and Storage share
        # one short form, which says "1 byte" too.
        for size, words in ((1, "1 byte"), (999, "999 bytes"), (1000, "1 KB"), (1500, "1.5 KB"),
                            (99_960, "100 KB"), (512 * 10**9, "512 GB"), (1.5 * 10**12, "1.5 TB"),
                            (999.6 * 10**9, "1 TB"), (5 * 10**15, "5 PB")):
            self.assertEqual(sizes.short(size), words)
        self.assertEqual(sizes.short(5 * 10**15, largest="TB"), "5,000 TB")
        self.assertEqual(sizes.short(5 * 10**7, trim=False), "50.0 MB")

    def test_no_other_counts(self):
        # freemac 1.304: the stores that had their own counting say "1 byte".
        from freemac_shell import gauge_store, hull_store, storage
        for words in (gauge_store.size_words, hull_store.size_words):
            self.assertEqual((words(1), words(999_999)), ("1 byte", "1.0 MB"))
        self.assertEqual((storage.human(0), storage.human(1), storage.human(12.4e9)), ("Zero KB", "1 KB", "12.4 GB"))
        try:
            from freemac_shell import keel, manifest
        except (ImportError, ValueError):   # no gi bindings for this Python
            self.skipTest("needs Python's gi bindings")
        self.assertEqual((keel.human(1), keel.human(500 * 10**9)), ("1 byte", "500 GB"))
        self.assertEqual((manifest.size_text(1), manifest.size_text(1.5 * 10**12)), ("1 byte", "1.5 TB"))

    def test_drawer_says_one_byte(self):
        # Get Info and the summary window used to write "1 bytes".
        import inspect
        try:
            from freemac_shell import drawer_info, drawer_summary
        except (ImportError, ValueError):   # no gi bindings for this Python
            self.skipTest("needs Python's gi bindings")
        for module in (drawer_info, drawer_summary):
            self.assertNotIn(':,} bytes"', inspect.getsource(module).replace("({size:,} bytes)", ""))


if __name__ == "__main__":
    unittest.main()
