# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes a small compiled asset catalogue (an Assets.car) for
tests/appkit/assetcar.c (freemac 1.285), with a picture kept in each of the
ways Ferry's reader (appkit/AAssetCar.m) takes them:

    Raw     kept as it is
    Runs    rows run-length coded, two rows sharing one (Keka's buttons)
    Banded  two bands of rows, each gzip compressed (Keka's drop picture)

and an app icon's set (freemac 1.409): AppIcon at 4 and 8 points at 2x,
and its biggest picture again at 1x, as Stats's catalogue keeps its own.

    make_car.py OUT.car

The layout is the one AAssetCar.m reads: a BOM store whose named blocks
are the key format, the names (FACETKEYS) and the pictures (RENDITIONS),
each tree a single leaf."""
import gzip
import struct
import sys

ATTRS = (17, 12, 8)    # identifier, scale, a size (dimension)


def pixel(b, g, r, a):
    return bytes((b, g, r, a))


def csi(name, w, h, body, scale=1):
    head = b"ISTC" + struct.pack("<IIIII", 1, 0, w, h, 100 * scale) + b"BGRA"
    head += struct.pack("<II", 0, 0) + struct.pack("<HH", 12, 0)
    head += name.encode().ljust(128, b"\0")
    head += struct.pack("<I", 0) + bytes(12)    # no TLV
    assert len(head) == 184
    return head + body


def mlec(compression, bands, version=0):
    if version == 0:
        (data,) = bands
        return b"MLEC" + struct.pack("<IIII", 0, compression, len(data), 0)[:12] + data
    out = b"MLEC" + struct.pack("<III", version, compression, len(bands))
    for rows, data in bands:
        out += b"KCBC" + bytes(8) + struct.pack("<II", rows, len(data)) + data
    return out


def raw():
    px = pixel(0, 0, 255, 255) + pixel(0, 255, 0, 255) + pixel(255, 0, 0, 255) + pixel(0, 0, 0, 0)
    return csi("Raw.png", 2, 2, mlec(0, [px]))


def runs():
    # 4x3: a row of one pixel four times; a row of two as they are and one
    # twice; then the first row again, sharing its bytes
    red, blue, half = pixel(0, 0, 255, 255), pixel(255, 0, 0, 255), pixel(0, 0, 64, 128)
    row0 = struct.pack("<I", 0x80000004) + red
    row1 = struct.pack("<I", 2) + blue + half + struct.pack("<I", 0x80000002) + blue
    head = struct.pack("<III", 4, 4, 3)
    start = len(head) + 4 * 3
    offs = struct.pack("<III", start, start + len(row0), start)
    return csi("Runs.png", 4, 3, mlec(1, [head + offs + row0 + row1]))


def icon(px, scale):
    return csi("AppIcon.png", px, px, mlec(0, [pixel(255, 0, 0, 255) * (px * px)]), scale)


def banded():
    green = pixel(0, 200, 0, 255) * 3
    grey = pixel(50, 50, 50, 255) * 3
    top = gzip.compress(green * 2, mtime=0)
    bottom = gzip.compress(grey * 2, mtime=0)
    return csi("Banded.png", 3, 4, mlec(2, [(2, top), (2, bottom)], version=1))


class Bom:
    def __init__(self):
        self.blocks = [b""]
        self.names = []

    def add(self, data):
        self.blocks.append(data)
        return len(self.blocks) - 1

    def tree(self, name, pairs):
        leaf = struct.pack(">HHII", 1, len(pairs), 0, 0)
        for key, value in pairs:
            leaf += struct.pack(">II", self.add(value), self.add(key))
        page = self.add(leaf)
        self.names.append((name, self.add(b"tree" + struct.pack(">IIII", 1, page, 4096, len(pairs)) + b"\0")))

    def write(self):
        names = struct.pack(">I", len(self.names))
        for name, idx in self.names:
            names += struct.pack(">IB", idx, len(name)) + name.encode()
        data = b""
        offsets = []
        base = 32
        for b in self.blocks:
            offsets.append((base + len(data), len(b)))
            data += b
        index_at = base + len(data)
        index = struct.pack(">I", len(self.blocks)) + b"".join(struct.pack(">II", o, n) for o, n in offsets)
        vars_at = index_at + len(index)
        head = b"BOMStore" + struct.pack(">IIIIII", 1, len(self.blocks), index_at, len(index), vars_at, len(names))
        return head + data + index + names


def main(out):
    bom = Bom()
    bom.names.append(("KEYFORMAT", bom.add(b"tmfk" + struct.pack("<II", 0, len(ATTRS)) +
                                            b"".join(struct.pack("<I", a) for a in ATTRS))))
    pictures = [("Banded", banded()), ("Raw", raw()), ("Runs", runs())]
    facets = []
    renditions = []
    for ident, (name, rendition) in enumerate(pictures, 1):
        facets.append((name.encode(), bytes(4) + struct.pack("<HHH", 1, 17, ident)))
        renditions.append((struct.pack("<HHH", ident, 1, 0), rendition))
    ident = len(pictures) + 1
    facets.append((b"AppIcon", bytes(4) + struct.pack("<HHH", 1, 17, ident)))
    for size, (px, scale) in enumerate(((8, 2), (16, 2), (16, 1)), 1):
        renditions.append((struct.pack("<HHH", ident, scale, size), icon(px, scale)))
    bom.tree("FACETKEYS", facets)
    bom.tree("RENDITIONS", renditions)
    with open(out, "wb") as f:
        f.write(bom.write())


if __name__ == "__main__":
    main(sys.argv[1])
