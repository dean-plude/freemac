# SPDX-License-Identifier: GPL-3.0-or-later
"""The menu bar's extras as Ice arranges them (freemac 1.317): items an app
placed with a Mac's preferred position go on the right, lowest first; and a
divider stretched wider than the screen hides the items left of it, until it
shrinks again. Needs a display (Xvfb will do)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
    raise unittest.SkipTest("needs a display")
try:
    from freemac_shell import extras
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class FakeConn:
    def signal_subscribe(self, *_args):
        return 1

    def signal_unsubscribe(self, *_args):
        pass

    def call(self, *_args):
        pass


class FakeWatcher:
    def __init__(self, *_args):
        self.conn = FakeConn()


class ExtrasHiding(unittest.TestCase):
    def setUp(self):
        self.saved = extras.Watcher
        extras.Watcher = FakeWatcher
        self.bar = extras.Extras()

    def tearDown(self):
        extras.Watcher = self.saved

    def add(self, key, **props):
        self.bar._added(key, ":1." + key, "/StatusNotifierItem/1")
        self.set(key, **props)

    def set(self, key, **props):
        button = self.bar.buttons[key]
        button.props = dict({"Status": "Active", "IconName": "", "IconPixmap": []}, **props)
        button.show_props()
        button.on_props()

    def shown(self):
        """The keys right to left, a shown one in capitals."""
        keys = {b: k for k, b in self.bar.buttons.items()}
        return " ".join(keys[b].upper() if b.get_visible() else keys[b]
                        for b in reversed(self.bar.get_children()))   # GTK lists them left to right

    def test_ice(self):
        self.add("a")
        self.add("b")
        self.add("ice", XFreemacPosition=0)
        self.add("divider", XFreemacPosition=1, XFreemacHidesLeft=True)
        self.add("c")
        self.assertEqual(self.shown(), "ICE divider a b c")
        self.set("divider", XFreemacPosition=1, XFreemacHidesLeft=False)
        self.assertEqual(self.shown(), "ICE DIVIDER A B C")
        self.set("divider", XFreemacPosition=1, XFreemacHidesLeft=True)
        self.assertEqual(self.shown(), "ICE divider a b c")
        self.bar._removed("divider")
        self.assertEqual(self.shown(), "ICE A B C")

    def test_passive_divider_hides_nothing(self):
        self.add("a")
        self.add("divider", Status="Passive", XFreemacHidesLeft=True)
        self.add("b")
        self.assertEqual(self.shown(), "A divider B")


if __name__ == "__main__":
    unittest.main()
