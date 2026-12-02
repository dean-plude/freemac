# SPDX-License-Identifier: GPL-3.0-or-later
"""An alarm the computer slept through is told of, and one that rings once
doesn't ring the next day instead.

    python3 -m unittest discover -s shell/tests
"""
import datetime
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import chime  # noqa: E402


class Missed(unittest.TestCase):
    def tick(self, late, days=()):
        """The app wakes `late` minutes after an alarm was due."""
        now = datetime.datetime.now().replace(second=0, microsecond=0)
        due = now - datetime.timedelta(minutes=late)
        alarm = {"hour": due.hour, "minute": due.minute, "on": True, "days": list(days), "label": "Up"}
        app = mock.Mock(data={"alarms": [alarm]}, last_check=due - datetime.timedelta(minutes=3), window=None)
        with mock.patch.object(chime, "next_ring", lambda _a, _after: due), \
                mock.patch.object(chime.beacon, "send") as told:
            chime.Chime.tick(app)
        return alarm["on"], app.ring.called, told.called

    def test_slept_through(self):
        self.assertEqual(self.tick(20), (False, False, True))

    def test_repeating_stays_on(self):
        self.assertEqual(self.tick(20, range(7)), (True, False, True))

    def test_on_time(self):
        self.assertEqual(self.tick(1), (False, True, False))


if __name__ == "__main__":
    unittest.main()
