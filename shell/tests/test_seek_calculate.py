# SPDX-License-Identifier: GPL-3.0-or-later
"""Seek's calculator gives no answer, rather than failing, for sums it
can't show.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import seek
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class Calculate(unittest.TestCase):
    def test_answers(self):
        for sum_, answer in (("2+2", "4"), ("10/4", "2.5"), ("2**64", "18,446,744,073,709,551,616"), ("9*(2+1)", "27")):
            self.assertEqual(seek.calculate(sum_), answer)

    def test_no_answer(self):
        for sum_ in ("(9**100)**100", "((9**100)**100)**100", "1e308*10", "(0-8)**0.5", "1/0"):
            self.assertIsNone(seek.calculate(sum_), sum_)

    def test_too_long_a_chain(self):
        # freemac 1.304: thousands of operators in a row are no sum, not a
        # RecursionError that stops Seek.
        for sum_ in ("1+" * 2000 + "1", "1*" * 20000 + "1", "(" * 5000 + "1" + ")" * 5000):
            self.assertIsNone(seek.calculate(sum_))
        self.assertEqual(seek.calculate("1+" * 300 + "1"), "301")


if __name__ == "__main__":
    unittest.main()
