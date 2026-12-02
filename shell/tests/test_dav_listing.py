# SPDX-License-Identifier: GPL-3.0-or-later
"""A calendar or address book listing that isn't one (a maintenance page,
a login page or a proxy's error sent with 200) stops the sync instead of
reading as "the server has nothing", which deleted every item here, edits
not yet sent included. Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import dav  # noqa: E402

URL = "https://dav.example.com/cal/My%20Calendar/"


class Client:
    def __init__(self, body):
        self.body = body.encode()

    def propfind(self, url, props, depth=0, extra=""):
        return url, dav.parse_multistatus(self.body)


def listing(*hrefs):
    responses = "".join(
        f"<d:response><d:href>{href}</d:href><d:propstat><d:prop><d:getetag>\"{n}\"</d:getetag>"
        f"<d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>"
        for n, href in enumerate(hrefs))
    return f'<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">{responses}</d:multistatus>'


class Listing(unittest.TestCase):
    def test_items(self):
        client = Client(listing("/cal/My%20Calendar/", "/cal/My%20Calendar/a.ics"))
        self.assertEqual(dav.list_items(client, URL, ".ics"), {URL + "a.ics": '"1"'})

    def test_really_empty(self):
        self.assertEqual(dav.list_items(Client(listing("/cal/My%20Calendar/")), URL, ".ics"), {})
        self.assertEqual(dav.list_items(Client(listing("https://dav.example.com/cal/My%20Calendar")), URL, ".ics"), {})

    def test_not_a_listing(self):
        for body in ("<html><body>Down for maintenance</body></html>", "", listing()):
            with self.assertRaises(dav.DavError):
                dav.list_items(Client(body), URL, ".ics")


if __name__ == "__main__":
    unittest.main()
