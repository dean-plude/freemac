# SPDX-License-Identifier: GPL-3.0-or-later
# Changes one byte of a Mach-O program's __TEXT,__text section, in place,
# for the signature test: its code then no longer matches its signature.
import struct, sys
path = sys.argv[1]
b = bytearray(open(path, 'rb').read())
ncmds = struct.unpack_from('<I', b, 16)[0]
off = 32
for _ in range(ncmds):
    cmd, size = struct.unpack_from('<II', b, off)
    if cmd == 0x19:   # LC_SEGMENT_64
        for k in range(struct.unpack_from('<I', b, off + 64)[0]):
            sect = off + 72 + k * 80
            if b[sect:sect + 7] == b'__text\0':
                b[struct.unpack_from('<I', b, sect + 48)[0]] ^= 0xff
    off += size
open(path, 'wb').write(b)
