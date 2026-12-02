# SPDX-License-Identifier: GPL-3.0-or-later
"""When the server numbers a mailbox afresh (a new UIDVALIDITY, as after
the mailbox is made again), Mail forgets the messages it kept under the old
numbers, so opening the new message 1 never shows the old message 1. Run
from the repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import mail_store  # noqa: E402


def message(subject, body):
    return f"From: a@example.com\r\nSubject: {subject}\r\n\r\n{body}\r\n".encode()


class FakeIMAP:
    def __init__(self, validity, messages):
        self.validity, self.messages = validity, messages

    def select(self, name, readonly=False):
        return "OK", [b"1"]

    def response(self, code):
        return code, [self.validity]

    def uid(self, command, *args):
        if command == "SEARCH":
            return "OK", [" ".join(str(u) for u in self.messages).encode()]
        if command == "FETCH" and args[1] == "(BODY.PEEK[])":
            return "OK", [(f"{args[0]} (UID {args[0]} BODY[] {{1}}".encode(), self.messages[int(args[0])])]
        if command == "FETCH":
            items = [(f"{u} (UID {u} FLAGS () INTERNALDATE \"02-Dec-2026 09:00:00 +0000\" BODY[HEADER] {{1}}".encode(),
                      self.messages[u].split(b"\r\n\r\n")[0] + b"\r\n\r\n") for u in self.messages]
            return "OK", items
        return "OK", []


class Validity(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict(os.environ, {"XDG_DATA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.session = mail_store.Session(mail_store.Account(address="me@example.com"), "")

    def connect(self, validity, messages):
        self.session.conn = FakeIMAP(validity, messages)
        self.session.selected = None

    def test_new_numbers_new_bodies(self):
        self.connect(b"111", {1: message("Old", "OLD BODY")})
        self.session.refresh("INBOX")
        self.assertIn(b"OLD BODY", self.session.body("INBOX", 1))
        self.connect(b"222", {1: message("New", "NEW BODY")})
        index = self.session.refresh("INBOX")
        self.assertEqual([m["subject"] for m in index["messages"]], ["New"])
        self.assertIn(b"NEW BODY", self.session.body("INBOX", 1))

    def test_same_numbers_keep_bodies(self):
        self.connect(b"111", {1: message("Old", "OLD BODY")})
        self.session.refresh("INBOX")
        self.session.body("INBOX", 1)
        self.assertIsNotNone(mail_store.cached_body(self.session.account, "INBOX", 1))
        self.session.refresh("INBOX")
        self.assertIsNotNone(mail_store.cached_body(self.session.account, "INBOX", 1))


if __name__ == "__main__":
    unittest.main()
