# SPDX-License-Identifier: GPL-3.0-or-later
"""Hail outlives a bad message and an interrupted transfer.

    python3 -m unittest discover -s shell/tests
"""
import io
import os
import sys
import tempfile
import threading
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import hail  # noqa: E402


class Sturdy(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name
        self.app = mock.Mock(session=None, lock=threading.Lock(), peers={}, fingerprint="me")
        self.app._ask = lambda _s, _n, answered, answer: (answer.append(True), answered.set())
        for name in ("saw", "offer", "receive", "_receive", "_stalled", "_drop"):
            member = getattr(hail.Hail, name, None)
            if member is not None:
                static = name in ("_stalled", "_drop")
                setattr(self.app, name, member if static else member.__get__(self.app))
        for patcher in (mock.patch.object(hail, "receiving", lambda: True),
                        mock.patch.object(hail, "downloads", lambda: self.folder),
                        mock.patch.object(hail.GLib, "idle_add", lambda f, *a: f(*a)),
                        mock.patch.object(hail.beacon, "send")):
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_bad_messages(self):
        for message in ({"fingerprint": "x", "port": "abc"}, {"fingerprint": ["x"], "port": 1.5},
                        {"fingerprint": "y", "port": 99999999}, {"fingerprint": {}, "port": [], "alias": 3}):
            self.app.saw("10.0.0.2", message)
        self.app.saw("10.0.0.3", {"fingerprint": "z", "port": 4000})
        self.assertEqual(self.app.peers["z"]["port"], 4000)
        self.assertEqual({p["port"] for k, p in self.app.peers.items() if k != "z"}, {hail.PORT})

    def offer(self, ip="10.0.0.2"):
        return self.app.offer("Phone", {"f": {"fileName": "a.txt", "size": 5}}, ip)

    def send(self, reply, data):
        return self.app.receive(reply["sessionId"], "f", reply["files"]["f"], "10.0.0.2", 5, io.BytesIO(data))

    def test_broken_off(self):
        status, reply = self.offer()
        self.assertEqual((status, self.send(reply, b"ab")), (200, 400))
        self.assertEqual(self.offer("10.0.0.9")[0], 409)     # it may try again
        later = hail.time.monotonic() + 120
        with mock.patch.object(hail.time, "monotonic", lambda: later):
            self.assertEqual(self.offer("10.0.0.9")[0], 200)

    def test_long_transfer_is_not_given_up(self):
        _status, reply = self.offer()
        seen = []

        class Slow(io.BytesIO):
            def read(stream, size=-1):
                later = hail.time.monotonic() + 120
                with mock.patch.object(hail.time, "monotonic", lambda: later):
                    seen.append(self.offer("10.0.0.9")[0])
                return io.BytesIO.read(stream, size)
        self.assertEqual(self.app.receive(reply["sessionId"], "f", reply["files"]["f"], "10.0.0.2", 5,
                                          Slow(b"hello")), 200)
        self.assertEqual(set(seen), {409})
        self.assertIsNone(self.app.session)


if __name__ == "__main__":
    unittest.main()
