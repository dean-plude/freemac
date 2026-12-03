#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Boot a freemac ISO in QEMU with no window and check that the live session
comes up: the serial console logs in on its own, and the desktop's
compositor (Wayfire), menu bar (Topline) and dock (Pier) are running.
With --secure-boot it starts on UEFI firmware with Secure Boot on and
Microsoft's keys enrolled, as a new PC comes, and also checks that the
running system says Secure Boot is on.

Then a program is crashed on purpose (a shell that sends itself SIGSEGV),
and the crash reporter must save a report of it within two minutes: that
checks systemd-coredump, the journal entry the person can read, and
freemac-agents' watch, together (freemac 1.313).

    scripts/smoke-test.py ISO [--uefi | --secure-boot] [--timeout SECONDS]
                          [--memory MB] [--cpus N] [--cpu MODEL] [--vga TYPE] [--q35]

The other options make other kinds of PC (freemac 1.314): --memory (3072
by default), --cpus (2), --cpu a QEMU processor model such as Nehalem (an
Intel processor from 2008, before AVX) in place of this computer's own,
--vga std, qxl or virtio (the default), and --q35 for a newer PC's chipset
(PCI Express and AHCI disks) in place of the 1996 one QEMU starts with.

Exits 0 when all three are running and the crash was reported, 1 otherwise. Uses KVM when it can.
"""
import os
import socket
import subprocess
import sys
import tempfile
import time


def main():
    args = sys.argv[1:]
    uefi = "--uefi" in args
    secure = "--secure-boot" in args
    limit = 900
    if "--timeout" in args:
        limit = int(args[args.index("--timeout") + 1])
    def option(name, default):
        return args[args.index(name) + 1] if name in args else default

    memory, cpus, cpu, vga = option("--memory", "3072"), option("--cpus", "2"), option("--cpu", ""), \
        option("--vga", "virtio")
    iso = next(a for a in args if a.endswith(".iso"))
    work = tempfile.mkdtemp(prefix="freemac-smoke-")
    sock = os.path.join(work, "serial.sock")
    command = ["qemu-system-x86_64", "-m", memory, "-smp", cpus, "-cdrom", iso, "-boot", "d",
               "-vga", vga, "-display", "none",
               "-netdev", "user,id=n", "-device", "virtio-net-pci,netdev=n",
               "-serial", f"unix:{sock},server,nowait"]
    if os.access("/dev/kvm", os.W_OK):
        command += ["-enable-kvm", "-cpu", cpu or "host"]
    elif cpu:
        command += ["-cpu", cpu]
    if "--q35" in args and not secure:
        command += ["-machine", "q35"]
    if secure:
        # OVMF built for Secure Boot, with a copy of its variables holding
        # Microsoft's keys (the ovmf package's OVMF_VARS_4M.ms.fd)
        code = "/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
        variables = os.path.join(work, "vars.fd")
        with open("/usr/share/OVMF/OVMF_VARS_4M.ms.fd", "rb") as src, open(variables, "wb") as dst:
            dst.write(src.read())
        command += ["-machine", "q35,smm=on", "-global", "driver=cfi.pflash01,property=secure,value=on",
                    "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={code}",
                    "-drive", f"if=pflash,format=raw,unit=1,file={variables}"]
    elif uefi:
        for firmware in ("/usr/share/ovmf/OVMF.fd", "/usr/share/OVMF/OVMF_CODE.fd",
                         "/usr/share/qemu/OVMF.fd"):
            if os.path.exists(firmware):
                command += ["-bios", firmware]
                break
    print("starting:", " ".join(command), flush=True)
    qemu = subprocess.Popen(command)
    try:
        return check(sock, limit, secure)
    finally:
        qemu.kill()


# The firmware's SecureBoot variable: its last byte is 1 when Secure Boot is on.
SECURE_BOOT_VAR = "/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"


def check(sock, limit, secure=False):
    start = time.time()
    while not os.path.exists(sock):
        time.sleep(0.5)
        if time.time() - start > 30:
            print("QEMU never opened its serial port")
            return 1
    s = socket.socket(socket.AF_UNIX)
    s.connect(sock)
    s.settimeout(2)
    seen = b""
    asked = 0.0
    want = ["wayfire", "freemac-topline", "freemac-pier"]
    ask = (b"\r\nfor p in wayfire freemac-topline freemac-pier; do "
           b"pgrep -f $p >/dev/null && echo UP-$p; done; ")
    if secure:
        want.append("secureboot")
        ask += (b"[ \"$(od -An -tu1 " + SECURE_BOOT_VAR.encode() + b" 2>/dev/null | awk '{print $NF}')\" = 1 ] "
                b"&& echo UP-secureboot; ")
    ask += b"echo CHECKED\r\n"
    while time.time() - start < limit:
        if time.time() - asked > 15:
            # Ask again every 15 s: an early ask can land before the login.
            s.sendall(ask)
            asked = time.time()
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            continue
        if not chunk:
            break
        seen += chunk
        sys.stdout.write(chunk.decode("utf-8", "replace"))
        sys.stdout.flush()
        text = seen.decode("utf-8", "replace")
        if all(f"UP-{p}\r" in text or f"UP-{p}\n" in text for p in want):
            print(f"\ndesktop running after {time.time() - start:.0f} s")
            return crash_check(s, seen)
    print(f"\nsmoke test failed: the desktop wasn't running after {limit} s")
    return 1


def crash_check(s, seen, limit=120):
    """Crash a shell and wait for freemac's crash report of it."""
    start = time.time()
    asked = 0.0
    ask = (b"\r\nsh -c 'kill -SEGV $$'; sleep 5; "
           b"ls ~/.local/share/freemac/crash-reports/ 2>/dev/null | grep -q '^sh_' && echo REPORTED-\"crash\"; "
           b"echo CRASHED\r\n")
    while time.time() - start < limit:
        if time.time() - asked > 20:
            s.sendall(ask)
            asked = time.time()
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            continue
        if not chunk:
            break
        seen += chunk
        sys.stdout.write(chunk.decode("utf-8", "replace"))
        sys.stdout.flush()
        text = seen.decode("utf-8", "replace")
        if "REPORTED-crash\r" in text or "REPORTED-crash\n" in text:
            print(f"\nsmoke test passed: the crash was reported in {time.time() - start:.0f} s")
            return 0
    print(f"\nsmoke test failed: no crash report after {limit} s")
    return 1


if __name__ == "__main__":
    sys.exit(main())
