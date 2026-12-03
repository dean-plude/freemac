# SPDX-License-Identifier: GPL-3.0-or-later
"""An Outlook invitation's time zone has Windows' name ("W. Europe Standard
Time"); its time is moved into local time as an IANA zone's is.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import time
import unittest
import zoneinfo
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import calendar_store  # noqa: E402


class WindowsZones(unittest.TestCase):
    def setUp(self):
        patcher = mock.patch.dict(os.environ, {"TZ": "America/New_York"})
        patcher.start()
        time.tzset()
        self.addCleanup(time.tzset)
        self.addCleanup(patcher.stop)

    def start(self, zone):
        text = ("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:a\r\nSUMMARY:Call\r\n"
                f"DTSTART;TZID={zone}:20261201T090000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
        return calendar_store.parse(text)[0].start.strftime("%H:%M")

    def test_same_as_iana(self):
        for windows, iana, local in (("W. Europe Standard Time", "Europe/Berlin", "03:00"),
                                     ("Pacific Standard Time", "America/Los_Angeles", "12:00"),
                                     ("GMT Standard Time", "Europe/London", "04:00")):
            self.assertEqual(self.start(windows), local)
            self.assertEqual(self.start(iana), local)
            self.assertEqual(self.start(f'"{windows}"'), local)

    def test_unknown_zone_stays_as_written(self):
        self.assertEqual(self.start("Somewhere Else"), "09:00")

    def test_every_zone_exists(self):
        from freemac_shell import windows_zones
        for zone in windows_zones.ZONES.values():
            zoneinfo.ZoneInfo(zone)

    def test_display_names(self):
        # Outlook's display names, quoted because of their commas and colons
        # (freemac 1.305).
        for zone, local in (('"(UTC+01:00) Amsterdam, Berlin, Bern, Rome, Stockholm, Vienna"', "03:00"),
                            ('"(GMT+01.00) Amsterdam / Berlin / Bern / Rome / Stockholm / Vienna"', "03:00"),
                            ('"(UTC-08:00) Pacific Time (US & Canada)"', "12:00"),
                            ('"(GMT) Greenwich Mean Time : Dublin, Edinburgh, Lisbon, London"', "04:00"),
                            ('"(UTC+03:00) A place not listed"', "01:00")):
            self.assertEqual(self.start(zone), local, zone)

    def test_every_place_exists(self):
        from freemac_shell import windows_zones
        for zone in windows_zones.PLACES.values():
            zoneinfo.ZoneInfo(zone)


if __name__ == "__main__":
    unittest.main()
