# SPDX-License-Identifier: GPL-3.0-or-later
"""Dates in Drawer's Get Info, Dials' Software Update and Battery, Chime and
Slipway follow the region (Dials > Language & Region): "November 24" where
the month comes first, "24 November" where the day does (freemac 1.304).
Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import region, slipway_store  # noqa: E402

try:
    from freemac_shell import dials_update, drawer_info
except (ImportError, ValueError):   # no gi bindings for this Python
    dials_update = drawer_info = None

# Forty days ago: neither today nor yesterday.
WHEN = time.time() - 40 * 86400


def made(fmt):
    return time.strftime(fmt, time.localtime(WHEN))


class DatesFollowRegion(unittest.TestCase):
    def region(self, month_first):
        patcher = mock.patch.object(region, "month_first", lambda path=None: month_first)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_slipway(self):
        self.region(True)
        self.assertEqual(slipway_store.when_words(WHEN), made("on %B %-d, %Y"))
        self.region(False)
        self.assertEqual(slipway_store.when_words(WHEN), made("on %-d %B %Y"))

    @unittest.skipIf(drawer_info is None, "needs Python's gi bindings")
    def test_get_info(self):
        self.region(True)
        self.assertTrue(drawer_info.stamp_text(WHEN).startswith(made("%A, %B %-d, %Y at ")))
        self.region(False)
        self.assertTrue(drawer_info.stamp_text(WHEN).startswith(made("%A %-d %B %Y at ")))

    @unittest.skipIf(dials_update is None, "needs Python's gi bindings")
    def test_software_update(self):
        self.region(True)
        self.assertEqual(dials_update._when(WHEN), made("%B %-d"))
        self.region(False)
        self.assertEqual(dials_update._when(WHEN), made("%-d %B"))


if __name__ == "__main__":
    unittest.main()
