# SPDX-License-Identifier: GPL-3.0-or-later
"""With Secure Boot pieces installed, the installer copies the grub.cfg
grub-install wrote beside shim into the folder the base's signed GRUB reads,
so freemac's own boot entry (and the one a later GRUB update installs) finds
/boot too, and puts that signed GRUB at the removable-media path in place of
the CD one (freemac 1.312).

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import keel_backend  # noqa: E402


class SecureBoot(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.esp = os.path.join(self.dir.name, "esp")
        os.makedirs(os.path.join(self.esp, "EFI/BOOT"))

    def tearDown(self):
        self.dir.cleanup()

    def grub(self, prefix):
        path = os.path.join(self.dir.name, "grubx64.efi.signed")
        with open(path, "wb") as f:
            f.write(b"MZ\x90\0" + b"\0" * 64 + b"prefix\0" + prefix + b"\0" + b"\xff" * 32)
        return path

    def test_vendor_folder(self):
        self.assertEqual(keel_backend.signed_grub_folder(self.grub(b"/EFI/ubuntu")), "ubuntu")
        self.assertEqual(keel_backend.signed_grub_folder(self.grub(b"/EFI/debian")), "debian")
        self.assertIsNone(keel_backend.signed_grub_folder(self.grub(b"/boot/grub")))
        self.assertIsNone(keel_backend.signed_grub_folder(os.path.join(self.dir.name, "none")))

    def test_real_signed_grub(self):
        signed = "/usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed"
        if not os.path.exists(signed):
            self.skipTest("no signed GRUB on this computer")
        self.assertIn(keel_backend.signed_grub_folder(signed), ("ubuntu", "debian"))

    def test_config_copied(self):
        cfg = "search.fs_uuid 1234 root\nset prefix=($root)'/boot/grub'\nconfigfile $prefix/grub.cfg\n"
        with open(os.path.join(self.esp, "EFI/BOOT/grub.cfg"), "w") as f:
            f.write(cfg)
        with open(os.path.join(self.esp, "EFI/BOOT/grubx64.efi"), "wb") as f:
            f.write(b"the CD GRUB")
        signed = self.grub(b"/EFI/ubuntu")
        keel_backend.secure_boot_config(self.esp, signed)
        with open(os.path.join(self.esp, "EFI/ubuntu/grub.cfg")) as f:
            self.assertEqual(f.read(), cfg)
        # the disk's own signed GRUB at the removable-media path, reading it
        with open(os.path.join(self.esp, "EFI/BOOT/grubx64.efi"), "rb") as a, open(signed, "rb") as b:
            self.assertEqual(a.read(), b.read())

    def test_nothing_without_signed_grub(self):
        with open(os.path.join(self.esp, "EFI/BOOT/grub.cfg"), "w") as f:
            f.write("x\n")
        keel_backend.secure_boot_config(self.esp, os.path.join(self.dir.name, "none"))
        self.assertEqual(sorted(os.listdir(os.path.join(self.esp, "EFI"))), ["BOOT"])

    def test_nothing_without_config(self):
        keel_backend.secure_boot_config(self.esp, self.grub(b"/EFI/ubuntu"))
        self.assertEqual(sorted(os.listdir(os.path.join(self.esp, "EFI"))), ["BOOT"])


if __name__ == "__main__":
    unittest.main()
