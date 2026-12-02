# SPDX-License-Identifier: GPL-3.0-or-later
"""Post removes the old draft only when the new one is saved, and the window
stays open until then.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import post
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")

OLD = ("account", "Drafts", 7)


class Drafts(unittest.TestCase):
    def close(self, drafts="Drafts", fails=False):
        """Close a changed message and choose Save. (window, what was done)"""
        log = []

        class Worker:
            def submit(self, work, done=None, failed=None):
                session = mock.Mock()
                work(session)
                for call in session.method_calls:
                    log.append(call[0])
                if fails:
                    failed("over quota")
                elif done:
                    done(None)
        app = mock.Mock(box_of=lambda *_: drafts, worker=lambda _a: Worker())
        app.save_draft = lambda *a: post.Post.save_draft(app, *a)
        app._drop_draft = lambda d: post.Post._drop_draft(app, d)
        window = mock.Mock(app=app, draft=OLD, sending=False, saved_state=None)
        window._state.return_value = ("a", "", "", "", "", 0)
        window._message.return_value.as_bytes.return_value = b"x"
        window.save_draft = lambda **k: post.Compose.save_draft(window, **k)
        with mock.patch.object(post.alert, "ask", return_value=post.Gtk.ResponseType.OK), \
                mock.patch.object(post.alert, "tell") as tell:
            self.assertTrue(post.Compose._closing(window))   # not closed by this
        return window, log, tell

    def test_saved(self):
        window, log, tell = self.close()
        self.assertEqual(log, ["append", "erase"])
        window.destroy.assert_called_once()
        tell.assert_not_called()

    def test_not_saved(self):
        for options, log_ in (({"fails": True}, ["append"]), ({"drafts": None}, [])):
            window, log, tell = self.close(**options)
            self.assertEqual(log, log_)
            window.destroy.assert_not_called()
            window.set_sensitive.assert_called_with(True)
            self.assertEqual((window.draft, window.sending), (OLD, False))
            tell.assert_called_once()


class SavedTwice(unittest.TestCase):
    def test_one_draft(self):
        """Each save replaces the one before it."""
        box = {}

        class Worker:
            def submit(self, work, done=None, failed=None):
                session = mock.Mock()
                session.append.side_effect = lambda _name, raw, _flags: box.update({len(log): raw}) or len(log)
                session.erase.side_effect = lambda _name, uid: box.pop(uid)
                log.append(1)
                result = work(session)
                if done:
                    done(result)
        log = []
        app = mock.Mock(box_of=lambda *_: "Drafts", worker=lambda _a: Worker())
        app.save_draft = lambda *a: post.Post.save_draft(app, *a)
        app._drop_draft = lambda d: post.Post._drop_draft(app, d)
        window = mock.Mock(app=app, draft=None, sending=False)
        for text in (b"one", b"two", b"three"):
            window._message.return_value.as_bytes.return_value = text
            post.Compose.save_draft(window)
            self.assertEqual(list(box.values()), [text])

    def test_number(self):
        for answer, uid in ((b"[APPENDUID 38505 3955] APPEND completed", 3955), (b"APPEND completed", None), (None, None)):
            session = post.store.Session(post.store.Account(), "")
            session.conn = mock.Mock()
            session.conn.append.return_value = ("OK", [answer])
            self.assertEqual(session.append("Drafts", b"x"), uid)


if __name__ == "__main__":
    unittest.main()
