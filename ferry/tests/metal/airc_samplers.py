# SPDX-License-Identifier: GPL-3.0-or-later
#
# ferry-airc's reading of a precompiled library's constant samplers
# (freemac 1.368): each 64-bit state below is one an app's own .metallib
# holds, with the settings its shader source gives it.
import importlib.machinery
import importlib.util
import re
import sys

path = sys.argv[1]
loader = importlib.machinery.SourceFileLoader("ferry_airc", path)
spec = importlib.util.spec_from_loader("ferry_airc", loader)
airc = importlib.util.module_from_spec(spec)
loader.exec_module(airc)

ADDR = {0: "clamp_to_edge", 2: "repeat", 4: "clamp_to_zero"}
cases = [
    # Ghostty's terminal text: coord::pixel, address::clamp_to_edge, filter::nearest
    ("Ghostty's text", 0x807bff0000088049),
    # Ghostty's images: coord::pixel, address::clamp_to_edge, filter::linear
    ("Ghostty's images", 0x807bff0000088a49),
    # Ghostty's background image: coord::pixel, address::clamp_to_zero, filter::linear
    ("Ghostty's background", 0x807bff0000088a00),
    # Zed's atlas: mag_filter::linear, min_filter::linear
    ("Zed's atlas", 0x807bff0000080a49),
    # Java's 2D: address::repeat, mag_filter::nearest, min_filter::nearest
    ("Java's textures", 0x807bff0000080092),
]
for name, value in cases:
    rec = airc.constant_sampler(value - (1 << 64))
    f = [int(x) for x in re.findall(r"i8 (\d+)", rec)]
    print("%s: %s coordinates, %s, %s" % (
        name, "normalized" if f[0] else "pixel", ADDR.get(f[1], f[1]),
        "linear" if f[4] and f[5] else "nearest" if not f[4] and not f[5] else "mixed"))
