# SPDX-License-Identifier: GPL-3.0-or-later
"""A mailto: link keeps "+" as a plus (RFC 6068): plus-addresses, subjects,
bodies and attached files' paths come through as written. Run from the
repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import mail_store  # noqa: E402


class Mailto(unittest.TestCase):
    def test_plus_stays_a_plus(self):
        self.assertEqual(mail_store.mailto_fields("mailto:?to=jane+news@example.com&subject=1+1%3D2&body=C++%20rocks"),
                         ("jane+news@example.com", "", "1+1=2", "C++ rocks"))

    def test_path_and_fields(self):
        self.assertEqual(mail_store.mailto_fields("mailto:ann@example.com?CC=bo@example.com&Subject=Hi%20there"),
                         ("ann@example.com", "bo@example.com", "Hi there", ""))
        self.assertEqual(mail_store.mailto_fields("mailto:///?subject=&body=a%26b%3Dc"), ("", "", "", "a&b=c"))

    def test_attached_file_with_a_plus(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "C++ notes.txt")
            open(path, "w").close()
            self.assertEqual(mail_store.mailto_files("mailto:?attach=" + path.replace(" ", "%20")), [path])
            self.assertEqual(mail_store.mailto_files("mailto:?attachment=file://" + path.replace(" ", "%20")), [path])


if __name__ == "__main__":
    unittest.main()
