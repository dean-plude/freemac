# SPDX-License-Identifier: GPL-3.0-or-later
"""What's new in a release, as Dials > Software Update and the release notes
list it: the roadmap's items, without the rows that are only tests or docs.
Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scripts"))

import whats_new  # noqa: E402

ROADMAP = """# Roadmap

## 1.401 "Sample" (done)

| # | Item | Component | Status |
| --- | --- | --- | --- |
| 1 | `open` for programs that start it | Ferry (src/open.c) | done |
| 2 | freemac-agents runs the background jobs | Shell | done |
| 3 | Tests (HEIF, `open`), notes, README row and screenshot | Tests, Docs | done |
| 4 | A [guide](docs/guide.md) topic for Stage Manager | Docs, Guide | done |
| 5 | A test of sliders | tests/appkit/sliders.m | done |
| 6 | README screenshots retaken | docs | done |

## 1.400 "Before" (done)

| # | Item | Component | Status |
| --- | --- | --- | --- |
| 1 | Something older | Shell | done |
"""


class WhatsNew(unittest.TestCase):
    def test_items_without_tests_and_docs(self):
        with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False) as f:
            f.write(ROADMAP)
        self.addCleanup(os.remove, f.name)
        self.assertEqual(whats_new.items("1.401.0", f.name),
                         ["Open for programs that start it", "freemac-agents runs the background jobs",
                          "A guide topic for Stage Manager"])
        self.assertEqual(whats_new.items("v1.400.2", f.name), ["Something older"])
        self.assertEqual(whats_new.items("1.402.0", f.name), [])


if __name__ == "__main__":
    unittest.main()
