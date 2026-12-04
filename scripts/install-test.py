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

With --encrypt the install asks for an encrypted disk, as "Encrypt the disk"
in Keel does (freemac 1.316). The recovery key the installer prints must
open the disk in step 2, and in step 3 the password is typed at the
start-up screen's prompt (on the serial console, or on the keyboard if the
prompt never shows there); it passes only when the installed system's root
is the unlocked encrypted volume.

    scripts/install-test.py ISO [--encrypt] [--work DIR] [--timeout SECONDS]

Exits 0 when it passes, 1 otherwise. Uses KVM when it can. Original
freemac code (freemac 1.314; --encrypt from 1.316).
"""
import base64
import json
import re
import os
import socket
import subprocess
import sys
import tempfile
import time

SECURE_BOOT_VAR = "/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
USER = "tester"
PASSWORD = "freemac-test"
MAPPER = "freemac_root"
REQUEST = {"disk": "/dev/vda", "fullname": "Test", "username": USER, "password": PASSWORD,
           "hostname": "test-pc", "timezone": "UTC", "autologin": True, "encrypt": False}

# How the installed system's disk is opened in the live session: its root is
# the third partition, or, encrypted, the fourth (LUKS2), opened here with
# the recovery key the installer printed, with /boot on the third.
MOUNT_PLAIN = "mount /dev/vda3 /mnt"
MOUNT_ENCRYPTED = f"""key=$(sed -n 's/^RECOVERYKEY //p' /tmp/install.log | tail -n 1)
[ -n "$key" ] || {{ echo "no recovery key in the installer's output"; exit 1; }}
printf %s "$key" | cryptsetup open --key-file - /dev/vda4 {MAPPER}
echo RECOVERY-"opens"
mount /dev/mapper/{MAPPER} /mnt
mount /dev/vda3 /mnt/boot"""

# Run as root in the live session after the install.
PREPARE = """set -e
@MOUNT@
mkdir -p /mnt/etc/default/grub.d /mnt/etc/systemd/system/serial-getty@ttyS0.service.d
echo 'GRUB_CMDLINE_LINUX="console=ttyS0,115200 console=tty0"' > /mnt/etc/default/grub.d/99-install-test.cfg
cat > /mnt/etc/systemd/system/serial-getty@ttyS0.service.d/install-test.conf <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin @USER@ --noclear --keep-baud %I 115200 $TERM
EOF
for d in dev proc sys; do mount --bind /$d /mnt/$d; done
chroot /mnt update-grub
umount -R /mnt
@CLOSE@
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


KEYS = {"-": "minus", ".": "dot", " ": "spc", "_": "shift-minus"}


def type_on_keyboard(monitor, text):
    """Type text, then Return, on the PC's keyboard through QEMU's monitor."""
    try:
        m = socket.socket(socket.AF_UNIX)
        m.connect(monitor)
        m.settimeout(2)
        for ch in text:
            key = KEYS.get(ch, ch.lower() if ch.isalnum() else None)
            if key and ch.isupper():
                key = "shift-" + key
            if key:
                m.sendall(f"sendkey {key}\n".encode())
                time.sleep(0.1)
        m.sendall(b"sendkey ret\n")
        time.sleep(0.5)
        m.close()
    except OSError as e:
        print(f"\n(couldn't type on the keyboard: {e})", flush=True)


def unlock(serial, limit):
    """Type the disk password at the start-up screen's prompt: on the serial
    console once it asks there, or on the keyboard if it hasn't asked there
    after a while (the graphical prompt doesn't always show on the serial
    port). True once the password has been typed."""
    start, mark = time.time(), len(serial.seen)
    asked = re.compile(r"(please unlock disk|enter passphrase|passphrase for)", re.I)
    while time.time() - start < limit:
        try:
            chunk = serial.s.recv(65536)
        except socket.timeout:
            chunk = None
        if chunk == b"":
            return False
        if chunk:
            text = chunk.decode("utf-8", "replace")
            sys.stdout.write(text)
            sys.stdout.flush()
            serial.seen += text
            if asked.search(serial.seen[mark:]):
                time.sleep(2)
                print(f"\n(the start-up screen asks for the password after {time.time() - start:.0f} s; "
                      "typing it on the serial console)", flush=True)
                serial.s.sendall(PASSWORD.encode() + b"\r")
                return True
        if time.time() - start > 240:
            print("\n(no password prompt on the serial console after 240 s; typing it on the keyboard)",
                  flush=True)
            type_on_keyboard(serial.monitor, PASSWORD)
            return True
    return False


def qemu(work, iso=None, disk=None):
    stamp = f"{time.time():.0f}"
    sock = os.path.join(work, f"serial-{stamp}.sock")
    monitor = os.path.join(work, f"monitor-{stamp}.sock")
    command = ["qemu-system-x86_64", "-m", "4096", "-smp", "2", "-vga", "virtio", "-display", "none",
               "-machine", "q35,smm=on", "-global", "driver=cfi.pflash01,property=secure,value=on",
               "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd",
               "-drive", f"if=pflash,format=raw,unit=1,file={os.path.join(work, 'vars.fd')}",
               "-drive", f"if=virtio,format=raw,file={disk}",
               "-netdev", "user,id=n", "-device", "virtio-net-pci,netdev=n",
               "-serial", f"unix:{sock},server,nowait",
               "-monitor", f"unix:{monitor},server,nowait"]
    if iso:
        command += ["-cdrom", iso, "-boot", "d"]
    if os.access("/dev/kvm", os.W_OK):
        command += ["-enable-kvm", "-cpu", "host"]
    print("starting:", " ".join(command), flush=True)
    proc = subprocess.Popen(command)
    serial = Serial(sock)
    serial.monitor = monitor
    return proc, serial


def main():
    args = sys.argv[1:]
    limit = int(args[args.index("--timeout") + 1]) if "--timeout" in args else 3000
    iso = next(a for a in args if a.endswith(".iso"))
    encrypt = "--encrypt" in args
    request = dict(REQUEST, encrypt=encrypt)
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
        request = base64.b64encode(json.dumps(request).encode()).decode()
        print(f"\nlive desktop running after {time.time() - start:.0f} s; installing", flush=True)
        if not serial.run_until(f"echo {request} | base64 -d | sudo -n freemac-install > /tmp/install.log 2>&1; "
                                'echo INSTALLED-"$?"; tail -n 5 /tmp/install.log', ["INSTALLED-0"],
                                1800, every=0):
            print("\ninstall test failed: the installer didn't finish")
            serial.run_until("cat /tmp/install.log", [], 10, every=0)
            return 1
        print(f"\ninstalled after {time.time() - start:.0f} s", flush=True)
        prepare = (PREPARE.replace("@MOUNT@", MOUNT_ENCRYPTED if encrypt else MOUNT_PLAIN)
                   .replace("@CLOSE@", f"cryptsetup close {MAPPER}" if encrypt else "")
                   .replace("@USER@", USER))
        prepare = base64.b64encode(prepare.encode()).decode()
        wanted = ["PREPARED-0"] + (["RECOVERY-opens"] if encrypt else [])
        if not serial.run_until(f'echo {prepare} | base64 -d | sudo -n sh; echo PREPARED-"$?"',
                                wanted, 300, every=0):
            print("\ninstall test failed: couldn't set up the installed system's serial console")
            return 1
    finally:
        proc.kill()
        proc.wait()

    proc, serial = qemu(work, disk=disk)
    try:
        if encrypt and not unlock(serial, 600):
            print("\ninstall test failed: the encrypted computer stopped before asking for its password")
            return 1
        check = ('pgrep -x wayfire >/dev/null && echo UP-"wayfire"; '
                 'pgrep -f freemac-topline >/dev/null && echo UP-"topline"; '
                 'pgrep -f freemac-pier >/dev/null && echo UP-"pier"; '
                 f'[ "$(od -An -tu1 {SECURE_BOOT_VAR} 2>/dev/null | awk \'{{print $NF}}\')" = 1 ] '
                 '&& echo UP-"secureboot"')
        wanted = ["UP-wayfire", "UP-topline", "UP-pier", "UP-secureboot"]
        if encrypt:
            check += f'; [ "$(findmnt -no SOURCE /)" = /dev/mapper/{MAPPER} ] && echo UP-"encrypted"'
            wanted.append("UP-encrypted")
        if serial.run_until(check, wanted, max(300, limit - (time.time() - start))):
            print(f"\ninstall test passed in {time.time() - start:.0f} s: the installed computer "
                  "started with Secure Boot on and its desktop runs"
                  + (", from its encrypted disk unlocked with the password" if encrypt else ""))
            return 0
        print("\ninstall test failed: the installed computer didn't show its desktop with Secure Boot on"
              + (" from its unlocked encrypted disk" if encrypt else ""))
        return 1
    finally:
        proc.kill()


if __name__ == "__main__":
    sys.exit(main())
