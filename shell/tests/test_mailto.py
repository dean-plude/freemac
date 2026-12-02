# SPDX-License-Identifier: GPL-3.0-or-later
"""A mailto: link keeps "+" as a plus (RFC 6068): plus-addresses, subjects
and bodies come through as written, and it never attaches a file. Run from the
repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import mail_store, post, share  # noqa: E402


class Mailto(unittest.TestCase):
    def test_plus_stays_a_plus(self):
        self.assertEqual(mail_store.mailto_fields("mailto:?to=jane+news@example.com&subject=1+1%3D2&body=C++%20rocks"),
                         ("jane+news@example.com", "", "1+1=2", "C++ rocks"))

    def test_path_and_fields(self):
        self.assertEqual(mail_store.mailto_fields("mailto:ann@example.com?CC=bo@example.com&Subject=Hi%20there"),
                         ("ann@example.com", "bo@example.com", "Hi there", ""))
        self.assertEqual(mail_store.mailto_fields("mailto:///?subject=&body=a%26b%3Dc"), ("", "", "", "a&b=c"))

    def test_files_come_only_from_share(self):
        """Any web page or message can hold a mailto: link; none can attach
        this computer's files. Share can."""
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "C++ notes.txt")
            open(path, "w").close()
            app = mock.Mock(accounts=[mock.Mock()], window=None)
            app.compose = lambda **how: post.Post.compose(app, **how)
            with mock.patch.object(post, "Compose") as compose:
                for key in ("attach", "attachment"):
                    app.compose(mailto=f"mailto:a@example.com?subject=Hi&{key}={path.replace(' ', '%20')}")
                    args, kwargs = compose.call_args
                    self.assertFalse((args[6:] and args[6]) or kwargs.get("files"))
                post.Post.attach(app, [path, "relative.txt", os.path.join(folder, "gone.txt")])
                self.assertEqual(compose.call_args.kwargs, {"subject": "C++ notes.txt", "files": [path]})

    def test_files_wait_for_an_account(self):
        app = mock.Mock(accounts=[], waiting=None)
        post.Post.compose(app, files=["/a"])
        post.Post.compose(app)
        self.assertEqual(app.waiting, {"mailto": None, "files": ["/a"]})

    def test_share(self):
        with mock.patch.object(share.subprocess, "Popen") as run:
            share.mail(["/tmp/a & b.txt"])
        self.assertEqual(run.call_args.args[0], ["freemac-post", "--attach", "/tmp/a & b.txt"])


if __name__ == "__main__":
    unittest.main()
