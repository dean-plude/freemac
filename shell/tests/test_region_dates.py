# SPDX-License-Identifier: GPL-3.0-or-later
"""Dates in the apps follow Dials > Language & Region: "Nov 24, 2026" and
11/24/26 where the month comes first, "24 Nov 2026" and 24/11/26 where the
day does. Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import os
import sys
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import region  # noqa: E402

WHEN = time.struct_time((2026, 11, 24, 14, 30, 0, 1, 328, 0))


def shown(fmt):
    return time.strftime(fmt, WHEN)


class Dates(unittest.TestCase):
    def test_short_and_full(self):
        self.assertEqual(shown(region.date_format(first=True)), "Nov 24, 2026")
        self.assertEqual(shown(region.date_format(first=False)), "24 Nov 2026")
        self.assertEqual(shown(region.date_format(full=True, first=False)), "24 November 2026")
        self.assertEqual(shown(region.date_format(year=False, first=True)), "Nov 24")
        self.assertEqual(shown(region.date_format(year=False, weekday=True, first=True)), "Tue, Nov 24")
        self.assertEqual(shown(region.date_format(year=False, weekday=True, first=False)), "Tue 24 Nov")

    def test_long(self):
        self.assertEqual(shown(region.long_date_format(first=True)), "Tuesday, November 24")
        self.assertEqual(shown(region.long_date_format(year=True, first=True)), "Tuesday, November 24, 2026")
        self.assertEqual(shown(region.long_date_format(year=True, first=False)), "Tuesday 24 November 2026")

    def test_numbers(self):
        for when in (WHEN, dt.date(2026, 11, 24), dt.datetime(2026, 11, 24, 9)):
            self.assertEqual(region.numeric_date(when, first=True), "11/24/26")
            self.assertEqual(region.numeric_date(when, first=False), "24/11/26")
        self.assertEqual(region.numeric_date(dt.date(2005, 3, 4), first=False), "4/3/05")


if __name__ == "__main__":
    unittest.main()
