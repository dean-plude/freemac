# SPDX-License-Identifier: GPL-3.0-or-later
"""A draft opened again keeps its Bcc people and its place in the
conversation.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import mail_store, post
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class Reopened(unittest.TestCase):
    def reopen(self, reply_to):
        """(the saved draft, what it becomes when opened and saved again)."""
        account = mail_store.Account(address="me@example.com")
        first = mail_store.compose(account, "a@b.com", "c@b.com", "secret@b.com", "Hi", "Body", (), reply_to)
        draft = mail_store.parse(first.as_bytes())
        with mock.patch.object(post, "Compose") as made:
            post.Post.compose_from_draft(mock.Mock(), account, "Drafts", 7, draft)
        (_app, _account, to, cc, subject, body, files), options = made.call_args.args, made.call_args.kwargs
        return first, mail_store.compose(account, to, cc, options.get("bcc", ""), subject, body, files,
                                         options.get("reply_to"))

    def test_kept(self):
        for parent in (None, {"Message-ID": "<2@b>", "References": "<0@b> <1@b>"}, {"Message-ID": "<2@b>"}):
            first, again = self.reopen(parent)
            for name in ("To", "Cc", "Bcc", "Subject", "In-Reply-To", "References"):
                self.assertEqual(again.get(name), first.get(name), name)
            self.assertEqual(again["Bcc"], "secret@b.com")


if __name__ == "__main__":
    unittest.main()
