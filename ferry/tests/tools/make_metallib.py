#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   make_metallib.py OUT.metallib MODULE.ll...
#
# Builds a small precompiled Metal library for Ferry's tests from LLVM IR
# written by hand (tests/metal/air): llvm-as turns each module into
# bitcode, in LLVM's standard bitcode wrapper (magic 0x0B17C0DE, version,
# offset, size, cpu type: llvm/Bitcode/BitcodeReader, public), and the
# modules follow a "MTLB" magic one after another. That is all of a
# .metallib that ferry-airc reads; the rest of the file's header (its
# function list and the like) is left as zeros, since Ferry doesn't use it.
# No file made by Apple's tools is read or copied.
import os
import struct
import subprocess
import sys


def llvm_as():
    for n in ["llvm-as"] + ["llvm-as-%d" % v for v in range(30, 13, -1)]:
        for d in os.environ.get("PATH", "/usr/bin:/bin").split(":"):
            if os.access(os.path.join(d, n), os.X_OK):
                return os.path.join(d, n)
    for v in range(30, 13, -1):
        p = "/usr/lib/llvm-%d/bin/llvm-as" % v
        if os.access(p, os.X_OK):
            return p
    sys.exit("make_metallib.py: llvm-as isn't installed (package llvm)")


def main(argv):
    if len(argv) < 3:
        sys.exit("usage: make_metallib.py OUT.metallib MODULE.ll...")
    tool = llvm_as()
    out = bytearray(b"MTLB" + bytes(60))
    for ll in argv[2:]:
        r = subprocess.run([tool, ll, "-o", "-"], capture_output=True)
        if r.returncode:
            sys.stderr.write(r.stderr.decode(errors="replace"))
            return 1
        bc = r.stdout
        if bc[:4] != b"\xde\xc0\x17\x0b":
            bc = struct.pack("<IIIII", 0x0B17C0DE, 0, 20, len(bc), 0) + bc
        out += bc
        while len(out) % 16:
            out.append(0)
    with open(argv[1], "wb") as fh:
        fh.write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
