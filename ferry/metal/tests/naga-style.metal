/* SPDX-License-Identifier: GPL-3.0-or-later
 * Shader code as naga writes it for wgpu's Metal backend (Lapce's floem,
 * freemac 1.NEXT): every scalar, vector, packed and matrix type named in
 * namespace metal (metal::uint, metal::float3x2, metal::packed_float3),
 * without "using namespace metal". */
#include <metal_stdlib>
#include <simd/simd.h>

struct _mslBufferSizes { metal::uint size0; };
struct Instance { metal::packed_float3 pos; metal::uint color; metal::float3x2 xform; metal::uchar4 flags; };
struct VertexOutput { metal::float4 position [[position]]; metal::float4 color; };

static_assert(sizeof(metal::packed_float3) == 12 && sizeof(metal::float3x2) == sizeof(float3x2), "metal's names are the types");

vertex VertexOutput vs_main(metal::uint vi [[vertex_id]], const device Instance *inst [[buffer(0)]],
                            constant _mslBufferSizes &sizes [[buffer(24)]])
{
    const Instance in = inst[vi];
    metal::float2 p = in.xform * metal::float3(in.pos);
    metal::uint c = in.color;
    metal::half4 h = metal::half4(metal::float4(metal::uint4(c, c >> 8u, c >> 16u, c >> 24u) & metal::uint4(255u)) / 255.0);
    return VertexOutput{metal::float4(p, 0.0, 1.0), metal::float4(h) * metal::float4(in.flags.x != 0 ? 1.0 : 0.5)};
}

fragment metal::float4 fs_main(VertexOutput in [[stage_in]]) { return in.color; }
