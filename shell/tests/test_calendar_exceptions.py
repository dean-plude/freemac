# SPDX-License-Identifier: GPL-3.0-or-later
"""A repeating event's exceptions, as Google, iCloud and Outlook write
them: a date cancelled with EXDATE isn't shown, and a date moved by its own
VEVENT (same UID, RECURRENCE-ID) shows once, at its new time. Run from the
repository with

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import calendar_store  # noqa: E402

ICS = """BEGIN:VCALENDAR\r
VERSION:2.0\r
BEGIN:VEVENT\r
UID:standup@example.com\r
SUMMARY:Standup\r
DTSTART:20261201T090000\r
DTEND:20261201T091500\r
RRULE:FREQ=DAILY\r
EXDATE:20261203T090000,20261205T090000\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:standup@example.com\r
RECURRENCE-ID:20261202T090000\r
SUMMARY:Standup (moved)\r
DTSTART:20261202T140000\r
DTEND:20261202T141500\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:holiday@example.com\r
SUMMARY:Day off\r
DTSTART;VALUE=DATE:20261201\r
DTEND;VALUE=DATE:20261202\r
RRULE:FREQ=WEEKLY\r
EXDATE;VALUE=DATE:20261208\r
END:VEVENT\r
END:VCALENDAR\r
"""


class Exceptions(unittest.TestCase):
    def setUp(self):
        self.events = calendar_store.parse(ICS)

    def shown(self, title_start, first, last):
        return [(o.event.title, o.start) for o in calendar_store.occurrences(self.events, first, last)
                if o.event.title.startswith(title_start)]

    def test_cancelled_and_moved(self):
        self.assertEqual(self.shown("Standup", dt.date(2026, 12, 1), dt.date(2026, 12, 4)), [
            ("Standup", dt.datetime(2026, 12, 1, 9)),
            ("Standup (moved)", dt.datetime(2026, 12, 2, 14)),
            ("Standup", dt.datetime(2026, 12, 4, 9)),
        ])

    def test_all_day(self):
        self.assertEqual([s.date() for _t, s in self.shown("Day off", dt.date(2026, 12, 1), dt.date(2026, 12, 22))],
                         [dt.date(2026, 12, 1), dt.date(2026, 12, 15), dt.date(2026, 12, 22)])

    def test_kept_when_saved(self):
        text = calendar_store.dump(self.events)
        self.assertIn("EXDATE:20261203T090000,20261205T090000", text)
        self.assertIn("RECURRENCE-ID:20261202T090000", text)

    def test_alerts_follow_the_moved_date(self):
        # freemac 1.304: the repeating Standup has an alert and its moved
        # date doesn't, so 2 December's 9:00 slot (now empty) never alerts.
        standup = [e for e in self.events if e.title == "Standup"][0]
        standup.alert = 10
        since, until = dt.datetime(2026, 12, 2, 0), dt.datetime(2026, 12, 2, 23)
        self.assertEqual(calendar_store.due_alerts(self.events, since, until), [])
        # The other way round: the moved date alerts at its new time only.
        standup.alert = None
        moved = [e for e in self.events if e.title == "Standup (moved)"][0]
        moved.alert = 10
        self.assertEqual([(o.event.title, o.start) for o in calendar_store.due_alerts(self.events, since, until)],
                         [("Standup (moved)", dt.datetime(2026, 12, 2, 14))])


LONDON = """BEGIN:VCALENDAR\r
VERSION:2.0\r
BEGIN:VEVENT\r
UID:london@example.com\r
SUMMARY:London call\r
DTSTART;TZID=Europe/London:20270301T140000\r
DTEND;TZID=Europe/London:20270301T143000\r
RRULE:FREQ=DAILY\r
EXDATE;TZID=Europe/London:20270322T140000\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:london@example.com\r
RECURRENCE-ID;TZID=Europe/London:20270323T140000\r
SUMMARY:London call (moved)\r
DTSTART;TZID=Europe/London:20270323T160000\r
DTEND;TZID=Europe/London:20270323T163000\r
END:VEVENT\r
END:VCALENDAR\r
"""


class OtherZone(unittest.TestCase):
    """New York moves its clocks on 14 March 2027, London on 28 March, so in
    between the event's 14:00 is an hour earlier in New York than it was
    (freemac 1.305)."""

    def setUp(self):
        import time
        self.old_tz = os.environ.get("TZ")
        os.environ["TZ"] = "America/New_York"
        time.tzset()

    def tearDown(self):
        import time
        if self.old_tz is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = self.old_tz
        time.tzset()

    def test_exceptions_between_clock_changes(self):
        events = calendar_store.parse(LONDON)
        shown = [(o.event.title, o.start.date())
                 for o in calendar_store.occurrences(events, dt.date(2027, 3, 21), dt.date(2027, 3, 24))]
        self.assertEqual(shown, [
            ("London call", dt.date(2027, 3, 21)),
            ("London call (moved)", dt.date(2027, 3, 23)),
            ("London call", dt.date(2027, 3, 24)),
        ])


if __name__ == "__main__":
    unittest.main()
