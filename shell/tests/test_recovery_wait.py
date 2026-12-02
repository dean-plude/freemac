# SPDX-License-Identifier: GPL-3.0-or-later
"""Recovery's wait after wrong passwords holds for Enter as well as the button.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import recovery  # noqa: E402


class Wait(unittest.TestCase):
    def test_enter(self):
        with mock.patch.object(recovery, "Gtk"), mock.patch.object(recovery, "label"), \
                mock.patch.object(recovery, "GLib") as glib, mock.patch.object(recovery, "store") as store:
            store.administrators.return_value = [("ann", 1000, 1000, "Ann", "/home/ann")]
            store.password_matches.return_value = False
            window = mock.Mock()
            recovery.Recovery._lock(window)
            go = window.page.return_value.go.connect.call_args.args[1]
            for _ in range(20):
                go()
            self.assertEqual(store.password_matches.call_count, 3)
            seconds, again = glib.timeout_add_seconds.call_args.args
            self.assertEqual((seconds, again()), (5, False))
            go()
            self.assertEqual(store.password_matches.call_count, 4)


if __name__ == "__main__":
    unittest.main()
