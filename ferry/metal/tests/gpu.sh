#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests for Metal on the graphics card (freemac 1.NEXT, step G1):
#  - Ferry's own Vulkan declarations (fw/MTLVk.h) against this system's
#    <vulkan/vulkan_core.h>, where it is installed;
#  - ferry-gpuc, the kernel translator, on the kernels of the shader tests:
#    each becomes valid SPIR-V (checked with spirv-val where installed) or is
#    refused with exit status 2, which leaves it on the processor;
#  - a kernel that reads a texture is refused.
# Needs glslangValidator (glslang-tools); without it, says so and passes.
set -e
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [ -f /usr/include/vulkan/vulkan_core.h ] && command -v cc > /dev/null; then
    cc -o "$tmp/vk-ferry" "$here/vkcheck.c"
    cc -DSYSTEM_HEADER -o "$tmp/vk-system" "$here/vkcheck.c"
    "$tmp/vk-ferry" > "$tmp/vk-ferry.txt"
    "$tmp/vk-system" > "$tmp/vk-system.txt"
    diff -u "$tmp/vk-system.txt" "$tmp/vk-ferry.txt"
    echo "MTLVk.h matches <vulkan/vulkan_core.h>"
else
    echo "skip: no <vulkan/vulkan_core.h> (libvulkan-dev) to check MTLVk.h against"
fi
if ! command -v glslangValidator > /dev/null; then
    echo "skip: ferry-gpuc needs glslangValidator (glslang-tools)"
    exit 0
fi
n=0
for f in basic qt-style spirv-cross-style; do
    FERRY_MSLC_KEEP="$tmp/$f.clcpp" "$here/../ferry-mslc" build "$here/$f.metal" -o "$tmp/$f.dylib" \
        --fc 0=true --fc 1=2.0 > /dev/null
    for s in $(grep -o '__ferry_cs_[A-Za-z0-9_]*' "$tmp/$f.dylib.clcpp" | sort -u); do
        rc=0
        "$here/../ferry-gpuc" "$tmp/$f.dylib.clcpp" "$s" -o "$tmp/$s.spv" 2> "$tmp/err" || rc=$?
        case $rc in
            0) if command -v spirv-val > /dev/null; then spirv-val --target-env vulkan1.1 "$tmp/$s.spv"; fi
               n=$((n + 1)) ;;
            2) echo "$f: $s stays on the processor: $(cat "$tmp/err")" ;;
            *) echo "FAIL: ferry-gpuc broke on $f $s"; cat "$tmp/err"; exit 1 ;;
        esac
    done
done
[ "$n" -ge 3 ] || { echo "FAIL: only $n kernels translated"; exit 1; }
cat > "$tmp/tex.metal" <<'MSL'
#include <metal_stdlib>
using namespace metal;
kernel void k(texture2d<float, access::read> t [[texture(0)]], device float4 *o [[buffer(0)]],
              uint2 p [[thread_position_in_grid]]) { o[p.y * 8 + p.x] = t.read(p); }
MSL
FERRY_MSLC_KEEP="$tmp/tex.clcpp" "$here/../ferry-mslc" build "$tmp/tex.metal" -o "$tmp/tex.dylib" > /dev/null
rc=0
"$here/../ferry-gpuc" "$tmp/tex.clcpp" __ferry_cs_k -o "$tmp/tex.spv" 2> "$tmp/err" || rc=$?
[ "$rc" = 2 ] || { echo "FAIL: a kernel with a texture wasn't refused (exit $rc)"; cat "$tmp/err"; exit 1; }
echo "ferry-gpuc: $n kernels translated, a texture kernel refused; all tests passed"
