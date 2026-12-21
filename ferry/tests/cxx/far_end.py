# SPDX-License-Identifier: GPL-3.0-or-later
"""Adds an address to the closing entry of a Mach-O library's unwind table.

    far_end.py LIBRARY [ADDRESS]

A library linked at an address of its own by an older linker can have that
address added into the last entry of its __unwind_info index, the one that
only says where the last function ends. LibreOffice's libfbclient is one
(linked at 0x30000000). This makes such a library out of an ordinary one,
for tests/cxx/far_end.cpp.
"""
import struct
import sys

path = sys.argv[1]
add = int(sys.argv[2], 16) if len(sys.argv) > 2 else 0x30000000
data = bytearray(open(path, "rb").read())
if data[:4] != b"\xcf\xfa\xed\xfe":
    sys.exit("far_end.py: not a 64-bit Mach-O file")
ncmds = struct.unpack_from("<I", data, 16)[0]
at = 32
table = None
for _ in range(ncmds):
    cmd, size = struct.unpack_from("<II", data, at)
    if cmd == 0x19:  # LC_SEGMENT_64
        nsects = struct.unpack_from("<I", data, at + 64)[0]
        for s in range(nsects):
            sect = at + 72 + 80 * s
            if data[sect:sect + 16].rstrip(b"\0") == b"__unwind_info":
                table = struct.unpack_from("<I", data, sect + 48)[0]
    at += size
if table is None:
    sys.exit("far_end.py: no __unwind_info")
index_off, index_count = struct.unpack_from("<II", data, table + 20)
last = table + index_off + 12 * (index_count - 1)
end = struct.unpack_from("<I", data, last)[0]
struct.pack_into("<I", data, last, end + add)
open(path, "wb").write(data)
print("closing entry: 0x%x -> 0x%x" % (end, end + add))
