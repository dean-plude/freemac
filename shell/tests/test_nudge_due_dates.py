# SPDX-License-Identifier: GPL-3.0-or-later
"""Nudge's due dates follow Dials > Language & Region: typed and shown
month first (11/28) in the United States and day first (28/11) where the
region writes the day first, on the region's clock; 29 February finds the
next leap year. Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import reminders_store as store  # noqa: E402

TODAY = dt.date(2026, 12, 2)


def due(text, month_first, today=TODAY):
    return store.parse_due(text, today, month_first)


class Typing(unittest.TestCase):
    def test_numbers_in_the_regions_order(self):
        self.assertEqual(due("3/4", True), (dt.datetime(2027, 3, 4), False))
        self.assertEqual(due("3/4", False), (dt.datetime(2027, 4, 3), False))
        self.assertEqual(due("28/11", False), (dt.datetime(2027, 11, 28), False))
        self.assertIsNone(due("28/11", True))
        self.assertEqual(due("25/12/26", False), (dt.datetime(2026, 12, 25), False))
        self.assertEqual(due("12/25/2026", True), (dt.datetime(2026, 12, 25), False))

    def test_words_and_iso_dates_read_the_same_everywhere(self):
        for month_first in (True, False):
            self.assertEqual(due("2026-12-25", month_first), (dt.datetime(2026, 12, 25), False))
            self.assertEqual(due("Dec 25", month_first), (dt.datetime(2026, 12, 25), False))
            self.assertEqual(due("25 December 2027", month_first), (dt.datetime(2027, 12, 25), False))
            self.assertEqual(due("tomorrow 17:30", month_first), (dt.datetime(2026, 12, 3, 17, 30), True))

    def test_29_february(self):
        self.assertEqual(due("2/29", True), (dt.datetime(2028, 2, 29), False))
        self.assertEqual(due("29 Feb", False, dt.date(2028, 3, 1)), (dt.datetime(2032, 2, 29), False))


class Showing(unittest.TestCase):
    def reminder(self, when, has_time=False):
        r = store.Reminder("Pay rent")
        r.due, r.due_time = when, has_time
        return r

    def test_date_and_clock_follow_the_region(self):
        r = self.reminder(dt.datetime(2027, 1, 28, 17, 5), True)
        self.assertEqual(store.due_text(r, TODAY, month_first=True, clock24=False), "1/28/27, 5:05 PM")
        self.assertEqual(store.due_text(r, TODAY, month_first=False, clock24=True), "28/1/27, 17:05")

    def test_what_is_shown_reads_back(self):
        r = self.reminder(dt.datetime(2027, 3, 4, 9, 0), True)
        for month_first, clock24 in ((True, False), (False, True), (False, False)):
            words = store.due_text(r, TODAY, month_first, clock24)
            self.assertEqual(due(words, month_first), (r.due, True), words)


if __name__ == "__main__":
    unittest.main()
