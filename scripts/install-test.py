#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Install a freemac ISO onto an empty disk in QEMU and start the installed
computer, with Secure Boot on throughout, as a new PC comes (UEFI firmware
built for Secure Boot, with Microsoft's keys enrolled).

1. The ISO starts as a DVD beside an empty 20 GB disk; once the live desktop
   runs, the serial console (logged in as the live user) runs the installer's
   own backend, freemac-install, with a request as Keel would send it.
2. For this test only, the installed system is told to use the serial port
   too (a console on the kernel's command line, and the test user logged in
   on it), so this script can ask it questions.
3. The computer starts again from the disk alone: shim, the base's signed
   GRUB and kernel, as the firmware's boot entry the installer made says.
   It passes when the installed desktop (Wayfire, Topline, Pier) runs and
   the running system says Secure Boot is on.

    scripts/install-test.py ISO [--work DIR] [--timeout SECONDS]

Exits 0 when it passes, 1 otherwise. Uses KVM when it can. Original
freemac code (freemac 1.314).
"""
import base64
import json
import os
import socket
import subprocess
import sys
import tempfile
import time

SECURE_BOOT_VAR = "/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
USER = "tester"
REQUEST = {"disk": "/dev/vda", "fullname": "Test", "username": USER, "password": "freemac-test",
           "hostname": "test-pc", "timezone": "UTC", "autologin": True, "encrypt": False}

# Run as root in the live session after the install: the installed system's
# root is the disk's third partition (no encryption).
PREPARE = f"""set -e
mount /dev/vda3 /mnt
mkdir -p /mnt/etc/default/grub.d /mnt/etc/systemd/system/serial-getty@ttyS0.service.d
echo 'GRUB_CMDLINE_LINUX="console=ttyS0,115200 console=tty0"' > /mnt/etc/default/grub.d/99-install-test.cfg
cat > /mnt/etc/systemd/system/serial-getty@ttyS0.service.d/install-test.conf <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin {USER} --noclear --keep-baud %I 115200 $TERM
EOF
for d in dev proc sys; do mount --bind /$d /mnt/$d; done
chroot /mnt update-grub
umount -R /mnt
sync
"""


class Serial:
    """The guest's serial console, through QEMU's socket."""

    def __init__(self, path):
        start = time.time()
        while not os.path.exists(path):
            time.sleep(0.5)
            if time.time() - start > 30:
                raise RuntimeError("QEMU never opened its serial port")
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(path)
        self.s.settimeout(2)
        self.seen = ""

    def run_until(self, command, markers, limit, every=15):
        """Type the command (again every `every` seconds) until every marker
        has been printed on a line of its own; True when they all were."""
        start, asked = time.time(), 0.0
        mark = len(self.seen)
        while time.time() - start < limit:
            if every and time.time() - asked > every or not asked:
                self.s.sendall(b"\r\n" + command.encode() + b"\r\n")
                asked = time.time()
            try:
                chunk = self.s.recv(65536)
            except socket.timeout:
                continue
            if not chunk:
                return False
            text = chunk.decode("utf-8", "replace")
            sys.stdout.write(text)
            sys.stdout.flush()
            self.seen += text
            out = self.seen[mark:]
            if all(m + "\r" in out or m + "\n" in out for m in markers):
                return True
        return False


def qemu(work, iso=None, disk=None):
    sock = os.path.join(work, f"serial-{time.time():.0f}.sock")
    command = ["qemu-system-x86_64", "-m", "4096", "-smp", "2", "-vga", "virtio", "-display", "none",
               "-machine", "q35,smm=on", "-global", "driver=cfi.pflash01,property=secure,value=on",
               "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd",
               "-drive", f"if=pflash,format=raw,unit=1,file={os.path.join(work, 'vars.fd')}",
               "-drive", f"if=virtio,format=raw,file={disk}",
               "-netdev", "user,id=n", "-device", "virtio-net-pci,netdev=n",
               "-serial", f"unix:{sock},server,nowait"]
    if iso:
        command += ["-cdrom", iso, "-boot", "d"]
    if os.access("/dev/kvm", os.W_OK):
        command += ["-enable-kvm", "-cpu", "host"]
    print("starting:", " ".join(command), flush=True)
    return subprocess.Popen(command), Serial(sock)


def main():
    args = sys.argv[1:]
    limit = int(args[args.index("--timeout") + 1]) if "--timeout" in args else 3000
    iso = next(a for a in args if a.endswith(".iso"))
    work = tempfile.mkdtemp(prefix="freemac-install-",
                            dir=args[args.index("--work") + 1] if "--work" in args else None)
    with open("/usr/share/OVMF/OVMF_VARS_4M.ms.fd", "rb") as src, \
            open(os.path.join(work, "vars.fd"), "wb") as dst:
        dst.write(src.read())
    disk = os.path.join(work, "disk.img")
    with open(disk, "wb") as f:
        f.truncate(20 * 1024 ** 3)   # sparse: takes only what's written
    start = time.time()

    proc, serial = qemu(work, iso=iso, disk=disk)
    try:
        if not serial.run_until('pgrep -f freemac-pier >/dev/null && echo LIVE-"up"', ["LIVE-up"], 1200):
            print("\ninstall test failed: the live desktop didn't start")
            return 1
        request = base64.b64encode(json.dumps(REQUEST).encode()).decode()
        print(f"\nlive desktop running after {time.time() - start:.0f} s; installing", flush=True)
        if not serial.run_until(f"echo {request} | base64 -d | sudo -n freemac-install > /tmp/install.log 2>&1; "
                                'echo INSTALLED-"$?"; tail -n 5 /tmp/install.log', ["INSTALLED-0"],
                                1800, every=0):
            print("\ninstall test failed: the installer didn't finish")
            serial.run_until("cat /tmp/install.log", [], 10, every=0)
            return 1
        print(f"\ninstalled after {time.time() - start:.0f} s", flush=True)
        prepare = base64.b64encode(PREPARE.encode()).decode()
        if not serial.run_until(f'echo {prepare} | base64 -d | sudo -n sh; echo PREPARED-"$?"',
                                ["PREPARED-0"], 300, every=0):
            print("\ninstall test failed: couldn't set up the installed system's serial console")
            return 1
    finally:
        proc.kill()
        proc.wait()

    proc, serial = qemu(work, disk=disk)
    try:
        check = ('pgrep -x wayfire >/dev/null && echo UP-"wayfire"; '
                 'pgrep -f freemac-topline >/dev/null && echo UP-"topline"; '
                 'pgrep -f freemac-pier >/dev/null && echo UP-"pier"; '
                 f'[ "$(od -An -tu1 {SECURE_BOOT_VAR} 2>/dev/null | awk \'{{print $NF}}\')" = 1 ] '
                 '&& echo UP-"secureboot"')
        wanted = ["UP-wayfire", "UP-topline", "UP-pier", "UP-secureboot"]
        if serial.run_until(check, wanted, max(300, limit - (time.time() - start))):
            print(f"\ninstall test passed in {time.time() - start:.0f} s: the installed computer "
                  "started with Secure Boot on and its desktop runs")
            return 0
        print("\ninstall test failed: the installed computer didn't show its desktop with Secure Boot on")
        return 1
    finally:
        proc.kill()


if __name__ == "__main__":
    sys.exit(main())
