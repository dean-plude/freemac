# SPDX-License-Identifier: GPL-3.0-or-later
"""A bad link in one feed doesn't stop Buoy reading it, or the others.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import buoy_feeds as feeds  # noqa: E402

BAD = "http://[bad/x"
FEED = f"""<rss version="2.0"><channel><title>T</title><link>{BAD}</link>
<item><title>One</title><link>{BAD}</link><description>&lt;a href="{BAD}"&gt;x&lt;/a&gt;</description></item>
</channel></rss>""".encode()


class BadLinks(unittest.TestCase):
    def test_feed_is_read(self):
        _info, items = feeds.parse(FEED, "https://example.com/feed")
        self.assertEqual([i["title"] for i in items], ["One"])

    def test_addresses(self):
        self.assertIsNone(feeds.normal_url(BAD))
        self.assertIn('href="#"', feeds.clean_html(f'<a href="{BAD}">x</a>', "https://example.com"))
        self.assertIn('href="https://example.com/a"', feeds.clean_html('<a href="/a">x</a>', "https://example.com"))

    def test_others_still_refresh(self):
        try:
            from freemac_shell import buoy
        except (ImportError, ValueError):   # no gi bindings for this Python
            self.skipTest("needs Python's gi bindings")
        window = mock.Mock(checking=0)
        window.library.feeds = [{"url": "odd"}, {"url": "good"}]

        def fetch(url):
            if url == "odd":
                raise ValueError("odd")
            return FEED, "", "https://example.com/feed"

        class Now:   # the thread's work, done at once
            def __init__(self, target, daemon):
                self.start = target
        with mock.patch.object(buoy.feeds, "fetch", fetch), mock.patch.object(buoy.threading, "Thread", Now), \
                mock.patch.object(buoy.GLib, "idle_add") as later:
            buoy_window = next(c for c in vars(buoy).values() if isinstance(c, type) and hasattr(c, "refresh_all")
                               and hasattr(c, "_refreshed"))
            buoy_window.refresh_all(window)
        results = later.call_args.args[1]
        self.assertEqual([(r[0], r[3] is None) for r in results], [("odd", False), ("good", True)])


if __name__ == "__main__":
    unittest.main()
