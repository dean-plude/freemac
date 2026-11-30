/* SPDX-License-Identifier: GPL-3.0-or-later
 * Metal compute kernels that Ferry can run on the graphics card (freemac
 * 1.NEXT, step G1): tests/run.sh runs this once on the processor and once
 * with FERRY_METAL_GPU=any on this system's Vulkan (Mesa's software one in
 * the tests), and both must print the same. The kernels use threadgroup
 * memory (declared in the body and set by the encoder) with barriers,
 * loops, 8- and 16-bit stores side by side, half floats, signed division,
 * vectors, maths functions, atomics, setBytes: data, buffers bound at an
 * offset that isn't aligned, and a grid that isn't whole threadgroups.
 * Written from Apple's public Metal documentation. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>

static NSString *const source = @
    "#include <metal_stdlib>\nusing namespace metal;\n"
    "kernel void add(device float *a [[buffer(0)]], device const float *b [[buffer(1)]],\n"
    "                uint gid [[thread_position_in_grid]], uint lid [[thread_index_in_threadgroup]]) {\n"
    "  threadgroup float tmp[64];\n"
    "  tmp[lid % 64] = b[gid];\n"
    "  threadgroup_barrier(mem_flags::mem_threadgroup);\n"
    "  a[gid] += tmp[(lid + 1) % 64];\n"
    "}\n"
    "kernel void sum(device const float *a [[buffer(0)]], device float *out [[buffer(1)]],\n"
    "                threadgroup float *t [[threadgroup(0)]], uint i [[thread_position_in_threadgroup]],\n"
    "                uint g [[threadgroup_position_in_grid]], uint n [[threads_per_threadgroup]]) {\n"
    "  t[i] = a[g * n + i];\n"
    "  for (uint s = n / 2; s > 0; s /= 2) {\n"
    "    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
    "    if (i < s) t[i] += t[i + s];\n"
    "  }\n"
    "  if (i == 0) out[g] = t[0];\n"
    "}\n"
    "struct Params { int div; float scale; uint count; };\n"
    "kernel void mixed(device uchar *bytes [[buffer(0)]], device ushort *shorts [[buffer(1)]],\n"
    "                  device half *halves [[buffer(2)]], device int *ints [[buffer(3)]],\n"
    "                  device float4 *vecs [[buffer(4)]], constant Params &p [[buffer(5)]],\n"
    "                  device atomic_uint *counter [[buffer(6)]], uint i [[thread_position_in_grid]]) {\n"
    "  if (i >= p.count) return;\n"
    "  bytes[i] = uchar(i * 37 + 5);\n"
    "  shorts[i] = ushort(i * 1000 + 7);\n"
    "  halves[i] = half(float(i) * 0.25 + 0.5);\n"
    "  ints[i] = (int(i) - 20) / p.div + (int(i) - 20) % p.div * 100;\n"
    "  float4 v = vecs[i];\n"
    "  vecs[i] = float4(sqrt(v.x), sin(v.y) * p.scale, max(v.z, 2.0f), v.w > 1.0f ? -v.w : v.w * 3.0f);\n"
    "  atomic_fetch_add_explicit(counter, i, memory_order_relaxed);\n"
    "}\n"
    "kernel void square(device float *a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = a[i] * a[i]; }\n";

static id<MTLComputePipelineState> make_pipe(id<MTLDevice> dev, id<MTLLibrary> lib, NSString *name)
{
    NSError *err = nil;
    id<MTLComputePipelineState> p = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:name]
                                                                       error:&err];
    if (!p) printf("%s: %s\n", [name UTF8String], [[err description] UTF8String]);
    return p;
}

int main(void)
{
    @autoreleasepool {
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        if (!dev) {
            printf("no device\n");
            return 1;
        }
        NSError *err = nil;
        id<MTLLibrary> lib = [dev newLibraryWithSource:source options:nil error:&err];
        if (!lib) {
            printf("library: %s\n", [[err description] UTF8String]);
            return 1;
        }
        id<MTLCommandQueue> q = [dev newCommandQueue];

        /* add: threadgroup memory declared in the body, a barrier */
        enum { N = 256 };
        id<MTLBuffer> a = [dev newBufferWithLength:N * 4 options:MTLResourceStorageModeShared];
        id<MTLBuffer> b = [dev newBufferWithLength:N * 4 options:MTLResourceStorageModeShared];
        float *pa = a.contents, *pb = b.contents;
        for (int i = 0; i < N; i++) {
            pa[i] = i;
            pb[i] = 1000 + i;
        }
        id<MTLCommandBuffer> cb = [q commandBuffer];
        id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
        [e setComputePipelineState:make_pipe(dev, lib, @"add")];
        [e setBuffer:a offset:0 atIndex:0];
        [e setBuffer:b offset:0 atIndex:1];
        [e dispatchThreadgroups:MTLSizeMake(N / 64, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
        [e endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        printf("add: %g %g %g %g\n", pa[0], pa[63], pa[64], pa[255]);

        /* sum: threadgroup memory set by the encoder, a loop around a barrier */
        id<MTLBuffer> in = [dev newBufferWithLength:1024 * 4 options:MTLResourceStorageModeShared];
        id<MTLBuffer> out = [dev newBufferWithLength:8 * 4 options:MTLResourceStorageModeShared];
        float *pi = in.contents, *po = out.contents;
        for (int i = 0; i < 1024; i++) pi[i] = (float)(i % 17);
        cb = [q commandBuffer];
        e = [cb computeCommandEncoder];
        [e setComputePipelineState:make_pipe(dev, lib, @"sum")];
        [e setBuffer:in offset:0 atIndex:0];
        [e setBuffer:out offset:0 atIndex:1];
        [e setThreadgroupMemoryLength:128 * 4 atIndex:0];
        [e dispatchThreadgroups:MTLSizeMake(8, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
        [e endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        printf("sum:");
        for (int i = 0; i < 8; i++) printf(" %g", po[i]);
        printf("\n");

        /* mixed: narrow stores, halves, signed maths, vectors, atomics,
         * setBytes, buffers bound at an unaligned offset, a ragged grid */
        enum { M = 40 };
        id<MTLBuffer> bytes = [dev newBufferWithLength:64 options:MTLResourceStorageModeShared];
        id<MTLBuffer> shorts = [dev newBufferWithLength:128 options:MTLResourceStorageModeShared];
        id<MTLBuffer> halves = [dev newBufferWithLength:128 options:MTLResourceStorageModeShared];
        id<MTLBuffer> ints = [dev newBufferWithLength:12 + M * 4 options:MTLResourceStorageModeShared];
        id<MTLBuffer> vecs = [dev newBufferWithLength:M * 16 options:MTLResourceStorageModeShared];
        id<MTLBuffer> counter = [dev newBufferWithLength:4 options:MTLResourceStorageModeShared];
        float *pv = vecs.contents;
        for (int i = 0; i < M; i++) {
            pv[4 * i] = i * i;
            pv[4 * i + 1] = i * 0.1f;
            pv[4 * i + 2] = i * 0.5f;
            pv[4 * i + 3] = i * 0.07f;
        }
        struct { int div; float scale; unsigned count; } params = {7, 2.0f, M};
        cb = [q commandBuffer];
        e = [cb computeCommandEncoder];
        [e setComputePipelineState:make_pipe(dev, lib, @"mixed")];
        [e setBuffer:bytes offset:0 atIndex:0];
        [e setBuffer:shorts offset:0 atIndex:1];
        [e setBuffer:halves offset:0 atIndex:2];
        [e setBuffer:ints offset:12 atIndex:3];
        [e setBuffer:vecs offset:0 atIndex:4];
        [e setBytes:&params length:sizeof params atIndex:5];
        [e setBuffer:counter offset:0 atIndex:6];
        [e dispatchThreads:MTLSizeMake(M + 3, 1, 1) threadsPerThreadgroup:MTLSizeMake(16, 1, 1)];
        [e endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        const unsigned char *pbyte = bytes.contents;
        const unsigned short *pshort = shorts.contents;
        const __fp16 *phalf = halves.contents;
        const int *pint = (const int *)((const char *)ints.contents + 12);
        printf("bytes:");
        for (int i = 0; i < M + 4; i++) printf(" %u", pbyte[i]);
        printf("\nshorts:");
        for (int i = 0; i < M + 2; i++) printf(" %u", pshort[i]);
        printf("\nhalves:");
        for (int i = 0; i < M + 2; i++) printf(" %g", (double)phalf[i]);
        printf("\nints:");
        for (int i = 0; i < M; i++) printf(" %d", pint[i]);
        printf("\nvecs:");
        for (int i = 0; i < M; i += 7)
            printf(" (%.4f %.4f %.4f %.4f)", pv[4 * i], pv[4 * i + 1], pv[4 * i + 2], pv[4 * i + 3]);
        printf("\ncounter: %u\n", *(unsigned *)counter.contents);

        /* square: a buffer bound twice at different offsets, one dispatch each */
        id<MTLBuffer> sq = [dev newBufferWithLength:64 * 4 options:MTLResourceStorageModeShared];
        float *ps = sq.contents;
        for (int i = 0; i < 64; i++) ps[i] = i;
        cb = [q commandBuffer];
        e = [cb computeCommandEncoder];
        [e setComputePipelineState:make_pipe(dev, lib, @"square")];
        [e setBuffer:sq offset:4 atIndex:0];
        [e dispatchThreads:MTLSizeMake(10, 1, 1) threadsPerThreadgroup:MTLSizeMake(8, 1, 1)];
        [e setBufferOffset:40 * 4 atIndex:0];
        [e dispatchThreads:MTLSizeMake(3, 1, 1) threadsPerThreadgroup:MTLSizeMake(8, 1, 1)];
        [e endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        printf("square:");
        for (int i = 0; i < 12; i++) printf(" %g", ps[i]);
        printf(" | %g %g %g %g\n", ps[40], ps[41], ps[42], ps[43]);
    }
    return 0;
}
