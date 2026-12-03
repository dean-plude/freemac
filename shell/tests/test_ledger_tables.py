# SPDX-License-Identifier: GPL-3.0-or-later
"""Ledger saves a CSV or TSV file without changing cells nobody touched.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import ledger, ledger_calc  # noqa: E402
from freemac_shell.ledger_calc import Sheet, format_value  # noqa: E402


class Tables(unittest.TestCase):
    def test_kept_as_written(self):
        for text in ("02134,00123\n", "4111111111111111,1234567890.55\n", "15%,$3.50\n", "'quoted,=1+1\n",
                     "5e400,x\n", "a;b\n1;2\n", 'say ""hi"",b\n'.replace('say ""hi""', '"say ""hi"", you"')):
            self.assertEqual(Sheet.from_csv(text).to_csv(), text)

    def test_shown(self):
        sheet = Sheet.from_csv("5e400,'quoted,02134\n")
        self.assertEqual([format_value(sheet.value(c, 0)) for c in range(3)], ["5e400", "'quoted", "2134"])

    def test_formulas(self):
        sheet = Sheet()
        sheet.cells = {(0, 0): "=1/3", (1, 0): "=2+2", (2, 0): "'007", (3, 0): "=0.1+0.2"}
        self.assertEqual(sheet.to_csv(), "0.333333333333333,4,007,0.3\n")


class Files(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name

    def window(self, name, text):
        path = os.path.join(self.folder, name)
        with open(path, "w") as f:
            f.write(text)
        win = mock.Mock(editing=None, path=None)
        win.write = lambda p: ledger.Window.write(win, p)
        with mock.patch.object(ledger.Gtk, "RecentManager"):
            self.assertTrue(ledger.Window.load(win, path))
        return win, path

    def read(self, path):
        with open(path) as f:
            return f.read()

    def test_tsv(self):
        win, path = self.window("d.tsv", "a\tb, c\n1\t02\n")
        win._csv_is_enough.return_value = True
        self.assertTrue(ledger.Window.save(win))
        self.assertEqual(self.read(path), "a\tb, c\n1\t02\n")

    def test_other_files_are_not_written_over(self):
        win, path = self.window("notes.txt", "a,b\n")
        ledger.Window.save(win)
        win.save_as.assert_called_once()
        self.assertEqual(self.read(path), "a,b\n")

    def test_more_than_fits(self):
        with mock.patch.object(ledger_calc, "MAX_ROWS", 2), mock.patch.object(ledger_calc, "MAX_COLS", 2), \
                mock.patch.object(ledger.alert, "tell") as tell:
            for text in ("a\nb\nc\n", "a,b,c\n"):
                win, path = self.window("big.csv", text)
                ledger.Window.save(win)
                win.save_as.assert_called_once()
                self.assertEqual(self.read(path), text)
            self.assertEqual(tell.call_count, 2)
            win, _path = self.window("small.csv", "a,b\nc,d\n")
            ledger.Window.save(win)
            win.save_as.assert_not_called()

    def test_too_large(self):
        path = os.path.join(self.folder, "big.csv")
        with open(path, "wb") as f:
            f.truncate(50 * 1024 * 1024 + 1)
        with mock.patch.object(ledger.alert, "tell") as tell, mock.patch.object(ledger.Sheet, "from_csv") as read, \
                mock.patch.object(ledger.Gtk, "RecentManager"):
            self.assertFalse(ledger.Window.load(mock.Mock(), path))
        tell.assert_called_once()
        read.assert_not_called()


if __name__ == "__main__":
    unittest.main()
