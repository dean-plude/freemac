# SPDX-License-Identifier: GPL-3.0-or-later
"""Standard accounts and the Guest User can't read the Wi-Fi passwords
saved for everyone: the polkit rule leaves settings.modify.system (which
NetworkManager asks for before it hands out a saved password) to an
administrator, and a network a standard account joins is saved as its own.
Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))

from freemac_shell import wifi_owner  # noqa: E402

RULES = os.path.join(HERE, "..", "..", "build", "overlay", "etc", "polkit-1", "rules.d", "50-freemac-network.rules")


class Owner(unittest.TestCase):
    def test_who_owns_a_new_network(self):
        self.assertEqual(wifi_owner.permissions(admin=True), [])
        self.assertEqual(wifi_owner.permissions(admin=False, user="guest"), ["user:guest"])

    def test_claim(self):
        try:
            import gi
            gi.require_version("NM", "1.0")
            from gi.repository import NM
        except (ImportError, ValueError):
            self.skipTest("needs NetworkManager's gi bindings")
        mine = wifi_owner.claim(NM.SimpleConnection.new(), NM, admin=False, user="guest")
        self.assertEqual(mine.get_setting_connection().get_num_permissions(), 1)
        everyone = wifi_owner.claim(NM.SimpleConnection.new(), NM, admin=True)
        self.assertIsNone(everyone.get_setting_connection())


class Rule(unittest.TestCase):
    def test_saved_networks_need_an_administrator(self):
        with open(RULES, encoding="utf-8") as f:
            text = f.read()
        admin_only = re.search(r"FREEMAC_ADMIN_ONLY = \[(.*?)\]", text, re.S).group(1)
        self.assertIn('"org.freedesktop.NetworkManager.settings.modify.system"', admin_only)
        self.assertIn("subject.local && subject.active", text)
        self.assertIn("FREEMAC_ADMIN_ONLY.indexOf(action.id) < 0", text)


if __name__ == "__main__":
    unittest.main()
