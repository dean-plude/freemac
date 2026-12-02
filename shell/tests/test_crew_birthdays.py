# SPDX-License-Identifier: GPL-3.0-or-later
"""Crew's birthdays follow Dials > Language & Region: 3/4/1990 is March 4 in
the United States and 3 April where the region writes the day first, and a
birthday is shown the region's way and reads back as it was. Run from the
repository with

    python3 -m unittest discover -s shell/tests

(with a Python that has the gi bindings).
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import crew
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class Birthdays(unittest.TestCase):
    def test_numbers_in_the_regions_order(self):
        self.assertEqual(crew.parse_birthday("3/4/1990", month_first=True), "1990-03-04")
        self.assertEqual(crew.parse_birthday("3/4/1990", month_first=False), "1990-04-03")
        self.assertEqual(crew.parse_birthday("15/3", month_first=False), "--03-15")
        self.assertIsNone(crew.parse_birthday("15/3/1990", month_first=True))

    def test_words_read_the_same_everywhere(self):
        for month_first in (True, False):
            self.assertEqual(crew.parse_birthday("March 15, 1990", month_first), "1990-03-15")
            self.assertEqual(crew.parse_birthday("15 Mar 1990", month_first), "1990-03-15")
            self.assertEqual(crew.parse_birthday("29 February", month_first), "--02-29")
            self.assertEqual(crew.parse_birthday("", month_first), "")

    def test_shown_the_regions_way_and_read_back(self):
        self.assertEqual(crew.birthday_text("1990-03-15", month_first=True), "March 15, 1990")
        self.assertEqual(crew.birthday_text("1990-03-15", month_first=False), "15 March 1990")
        self.assertEqual(crew.birthday_text("--02-29", month_first=False), "29 February")
        for value in ("1990-03-15", "--02-29"):
            for month_first in (True, False):
                self.assertEqual(crew.parse_birthday(crew.birthday_text(value, month_first), month_first), value)


if __name__ == "__main__":
    unittest.main()
