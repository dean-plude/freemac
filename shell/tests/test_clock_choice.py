# SPDX-License-Identifier: GPL-3.0-or-later
"""Times follow the 12- or 24-hour choice in Dials > Date & Time, and the
region's own clock when there is no choice: in Drawer's dates, Nudge's due
times and Messages. Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import region  # noqa: E402
from freemac_shell import reminders_store as store  # noqa: E402


class ClockChoice(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.prefs = os.path.join(self.dir.name, "shell.json")
        self.region = os.path.join(self.dir.name, "region.json")

    def write(self, path, values):
        with open(path, "w") as f:
            json.dump(values, f)

    def h24(self):
        return region.h24(self.prefs, self.region)

    def test_the_regions_clock_with_no_choice(self):
        self.assertFalse(self.h24())                       # United States by default
        self.write(self.region, {"region": "en_GB.UTF-8"})
        self.assertTrue(self.h24())

    def test_the_choice_in_date_and_time_wins(self):
        self.write(self.prefs, {"clock": "24"})
        self.assertTrue(self.h24())
        self.write(self.region, {"region": "en_GB.UTF-8"})
        self.write(self.prefs, {"clock": "12"})
        self.assertFalse(self.h24())
        self.write(self.prefs, ["not", "a", "dict"])
        self.assertTrue(self.h24())

    def test_formats(self):
        when = dt.datetime(2026, 12, 2, 17, 5)
        self.assertEqual(when.strftime(region.time_format(True)), "17:05")
        self.assertEqual(when.strftime(region.time_format(False)), "5:05 PM")

    def test_nudge_follows_it(self):
        r = store.Reminder("Call")
        r.due, r.due_time = dt.datetime(2027, 1, 5, 17, 5), True
        self.assertTrue(store.due_text(r, dt.date(2026, 12, 2), month_first=True, clock24=True).endswith("17:05"))

    def test_other_apps_follow_it(self):
        from unittest import mock

        from freemac_shell import backup_store, mail_store
        stamp = dt.datetime(2026, 12, 2, 17, 5).timestamp()
        now = dt.datetime(2026, 12, 2, 18, 0)
        for twenty_four, clock in ((True, "17:05"), (False, "5:05 PM")):
            with mock.patch.object(region, "h24", return_value=twenty_four):
                self.assertEqual(mail_store.date_text(stamp, now), clock)
                self.assertIn(clock, backup_store.describe(stamp, now.timestamp()))


if __name__ == "__main__":
    unittest.main()
