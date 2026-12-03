# SPDX-License-Identifier: GPL-3.0-or-later
"""Rotating a picture keeps the rest of it.

    python3 -m unittest discover -s shell/tests
"""
import os
import stat
import struct
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import locks, photos_store, quick_actions  # noqa: E402
from freemac_shell.quick_actions import GdkPixbuf  # noqa: E402


def exif(orientation):
    """A little-endian EXIF block with an orientation and a date."""
    date = b"2015:06:01 12:00:00\0"
    return (b"Exif\0\0II*\0" + struct.pack("<IH", 8, 2) + struct.pack("<HHIHH", 0x0112, 3, 1, orientation, 0)
            + struct.pack("<HHII", 0x0132, 2, len(date), 38) + struct.pack("<I", 0) + date)


class Rotate(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name

    def picture(self, name, kind):
        path = os.path.join(self.folder, name)
        pixbuf = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, False, 8, 4, 2)
        pixbuf.fill(0xff0000ff)
        pixbuf.savev(path, kind, [], [])
        return path

    def size(self, path):
        pixbuf = GdkPixbuf.Pixbuf.new_from_file(path)
        pixbuf = pixbuf.apply_embedded_orientation() or pixbuf
        return pixbuf.get_width(), pixbuf.get_height()

    def read(self, path):
        with open(path, "rb") as f:
            return f.read()

    def test_date_is_kept_and_picture_upright(self):
        for orientation, size in ((1, (2, 4)), (6, (4, 2))):
            path = self.picture("a.jpg", "jpeg")
            data, block = self.read(path), exif(orientation)
            with open(path, "wb") as f:
                f.write(data[:2] + b"\xff\xe1" + struct.pack(">H", len(block) + 2) + block + data[2:])
            taken = photos_store.taken_date(path)
            self.assertIsNotNone(taken)
            self.assertIsNone(quick_actions.rotate([path], True))
            self.assertEqual((photos_store.taken_date(path), self.size(path)), (taken, size))

    def test_private_and_tagged(self):
        path = self.picture("a.png", "png")
        os.chmod(path, 0o600)
        try:
            os.setxattr(path, "user.test", b"tag")
        except OSError:
            self.skipTest("no attributes here")
        self.assertIsNone(quick_actions.rotate([path], True))
        self.assertEqual((stat.S_IMODE(os.stat(path).st_mode), os.getxattr(path, "user.test")), (0o600, b"tag"))

    def test_locked(self):
        path = self.picture("a.png", "png")
        before = self.read(path)
        with mock.patch.object(locks, "is_locked", lambda _p: True):
            self.assertIsNotNone(quick_actions.rotate([path], True))
        self.assertEqual(self.read(path), before)

    def test_several_pages(self):
        path = self.picture("a.tiff", "tiff")
        self.assertIsNone(quick_actions.rotate([path], True))
        self.assertEqual(self.size(path), (2, 4))
        data = bytearray(self.read(path))
        order = "<" if data[:2] == b"II" else ">"
        at = struct.unpack_from(order + "I", data, 4)[0]
        count = struct.unpack_from(order + "H", data, at)[0]
        struct.pack_into(order + "I", data, at + 2 + count * 12, at)
        with open(path, "wb") as f:
            f.write(data)
        self.assertIsNotNone(quick_actions.rotate([path], True))
        self.assertEqual(self.read(path), bytes(data))

    def test_failure_leaves_nothing_behind(self):
        path = self.picture("a.png", "png")
        with mock.patch.object(quick_actions.os, "replace", side_effect=OSError("no")):
            self.assertIsNotNone(quick_actions.rotate([path], True))
        self.assertEqual(os.listdir(self.folder), ["a.png"])


if __name__ == "__main__":
    unittest.main()
