# SPDX-License-Identifier: GPL-3.0-or-later
"""A recording whose name has quotes in it can be measured and trimmed.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import echo
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")

Gst = echo.Gst


class Names(unittest.TestCase):
    def test_quotes(self):
        Gst.init(None)
        for name in ("opusenc", "oggmux", "oggdemux", "opusdec", "level", "audiotestsrc"):
            if Gst.ElementFactory.find(name) is None:
                self.skipTest(f"needs GStreamer's {name}")
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'My "best" take.ogg')
            make = Gst.parse_launch("audiotestsrc num-buffers=100 ! audioconvert ! audioresample ! opusenc ! oggmux ! "
                                    "filesink name=sink")
            make.get_by_name("sink").set_property("location", path)
            make.set_state(Gst.State.PLAYING)
            make.get_bus().timed_pop_filtered(10 * Gst.SECOND, Gst.MessageType.EOS | Gst.MessageType.ERROR)
            make.set_state(Gst.State.NULL)
            with mock.patch.object(echo, "_cache_path", lambda _path: None):
                levels, length = echo.waveform(path)
                self.assertGreater(length, 1.5)
                self.assertTrue(levels)
                echo.trim(path, 0.5, 1.5)
                self.assertLess(echo.waveform(path)[1], 1.5)
            self.assertEqual(os.listdir(folder), ['My "best" take.ogg'])


if __name__ == "__main__":
    unittest.main()
