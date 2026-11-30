# SPDX-License-Identifier: GPL-3.0-or-later
# Makes the zips tests/foundation/ditto.m unpacks: one as a Mac app's update
# zip is (a program, a deflated file, a link, an empty folder, __MACOSX),
# and one with an entry whose name climbs out of the destination.
import sys, zipfile, stat
def add(z, name, data, mode, method=zipfile.ZIP_STORED):
    i = zipfile.ZipInfo(name, (2026, 1, 2, 3, 4, 6)); i.create_system = 3
    i.external_attr = mode << 16; i.compress_type = method
    if name.endswith('/'): i.external_attr |= 0x10
    z.writestr(i, data)
good, bad = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(good, 'w') as z:
    add(z, 'App/', b'', stat.S_IFDIR | 0o755)
    add(z, 'App/run', b'#!/bin/sh\n', stat.S_IFREG | 0o755)
    add(z, 'App/notes.txt', b'hello ' * 50 + b'\n', stat.S_IFREG | 0o644, zipfile.ZIP_DEFLATED)
    add(z, 'App/link', b'notes.txt', stat.S_IFLNK | 0o777)
    add(z, 'App/empty/', b'', stat.S_IFDIR | 0o755)
    add(z, '__MACOSX/App/._notes.txt', b'mac metadata', stat.S_IFREG | 0o644)
with zipfile.ZipFile(bad, 'w') as z:
    add(z, 'ok.txt', b'fine\n', stat.S_IFREG | 0o644)
    add(z, '../evil', b'bad\n', stat.S_IFREG | 0o644)
