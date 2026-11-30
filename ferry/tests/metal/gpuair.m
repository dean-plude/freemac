/* SPDX-License-Identifier: GPL-3.0-or-later
 * A precompiled Metal library's shaders on the graphics card (freemac
 * 1.NEXT, step G2): the .metallib tests/run.sh builds from the LLVM IR in
 * tests/metal/air (written by hand, as Metal's compiler would leave it) is
 * loaded, and a compute kernel and three drawings are each run twice in
 * this one program, once on the processor and once with
 * FERRY_METAL_GPU=any (Metal on this system's Vulkan, Mesa's software one
 * in the tests), and compared. Where there is no Vulkan both run on the
 * processor, so the output is the same either way; tests/run.sh checks
 * separately that the card ran them. The shaders: a kernel with a loop
 * and maths functions; a vertex function reading attributes and a buffer;
 * fragment functions sampling a texture with a sampler argument and with
 * a constant sampler at a given level, asking a texture's width, and using
 * derivatives (fwidth, dfdx) and discard. Written from Apple's public
 * Metal documentation. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float pos[2]; float col[4]; } Vert;
enum { W = 48, H = 40, GW = 16, GH = 8 };

static id<MTLDevice> dev;
static id<MTLLibrary> lib;
static id<MTLCommandQueue> queue;
static int differ;

static void gpu(BOOL on)
{
    if (on) setenv("FERRY_METAL_GPU", "any", 1);
    else unsetenv("FERRY_METAL_GPU");
}

static NSData *kernel(BOOL on, id<MTLComputePipelineState> p, id<MTLBuffer> in)
{
    gpu(on);
    id<MTLBuffer> out = [dev newBufferWithLength:GW * GH * 4 options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
    [e setComputePipelineState:p];
    [e setBuffer:out offset:0 atIndex:0];
    [e setBuffer:in offset:0 atIndex:1];
    [e dispatchThreads:MTLSizeMake(GW, GH, 1) threadsPerThreadgroup:MTLSizeMake(4, 4, 1)];
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    gpu(NO);
    return [NSData dataWithBytes:out.contents length:out.length];
}

static id<MTLRenderPipelineState> pipeline(NSString *fs)
{
    MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
    vd.attributes[0].format = MTLVertexFormatFloat2;
    vd.attributes[1].format = MTLVertexFormatFloat4;
    vd.attributes[1].offset = 8;
    vd.layouts[0].stride = sizeof(Vert);
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = [lib newFunctionWithName:@"vs_air"];
    pd.fragmentFunction = [lib newFunctionWithName:fs];
    pd.vertexDescriptor = vd;
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    NSError *err = nil;
    id<MTLRenderPipelineState> p = [dev newRenderPipelineStateWithDescriptor:pd error:&err];
    if (!p) printf("pipeline %s: %s\n", fs.UTF8String, err.localizedDescription.UTF8String);
    return p;
}

static id<MTLTexture> pattern(int w, int h, BOOL mips)
{
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                  width:w height:h mipmapped:mips];
    id<MTLTexture> t = [dev newTextureWithDescriptor:td];
    for (NSUInteger l = 0; l < t.mipmapLevelCount; l++) {
        int lw = w >> l ? w >> l : 1, lh = h >> l ? h >> l : 1;
        unsigned char *p = malloc((size_t)lw * lh * 4);
        for (int y = 0; y < lh; y++)
            for (int x = 0; x < lw; x++)
                for (int c = 0; c < 4; c++)
                    p[(y * lw + x) * 4 + c] = (unsigned char)(((x * 37 + y * 91 + c * 53 + (int)l * 80) * 7) & 255);
        [t replaceRegion:MTLRegionMake2D(0, 0, lw, lh) mipmapLevel:l withBytes:p bytesPerRow:(NSUInteger)lw * 4];
        free(p);
    }
    return t;
}

typedef void (^scene_fn)(id<MTLRenderCommandEncoder> e);

static NSData *draw(BOOL on, scene_fn body)
{
    gpu(on);
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                  width:W height:H mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> color = [dev newTextureWithDescriptor:td];
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = color;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0.1, 0.2, 0.3, 0.5);
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:rp];
    body(e);
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    NSMutableData *px = [NSMutableData dataWithLength:W * H * 4];
    [color getBytes:px.mutableBytes bytesPerRow:W * 4 fromRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0];
    gpu(NO);
    return px;
}

/* both ways, compared: the same within one step of 255 everywhere */
static void scene(const char *name, scene_fn body)
{
    NSData *cpu = draw(NO, body), *card = draw(YES, body);
    const unsigned char *a = cpu.bytes, *b = card.bytes;
    int n = 0, worst = 0, wx = 0, wy = 0;
    unsigned long sum = 0;
    for (int i = 0; i < W * H; i++) {
        int d = 0;
        for (int c = 0; c < 4; c++) {
            int x = abs(a[4 * i + c] - b[4 * i + c]);
            if (x > d) d = x;
            sum += a[4 * i + c] * (unsigned)(i % 13 + c + 1);
        }
        if (d > 1) n++;
        if (d > worst) { worst = d; wx = i % W; wy = i / W; }
    }
    if (n) {
        differ++;
        printf("%s: %d pixels differ, by up to %d (at %d,%d: cpu %d %d %d %d, gpu %d %d %d %d)\n", name, n, worst, wx,
               wy, a[4 * (wy * W + wx)], a[4 * (wy * W + wx) + 1], a[4 * (wy * W + wx) + 2], a[4 * (wy * W + wx) + 3],
               b[4 * (wy * W + wx)], b[4 * (wy * W + wx) + 1], b[4 * (wy * W + wx) + 2], b[4 * (wy * W + wx) + 3]);
    } else {
        printf("%s: same (checksum %lu)\n", name, sum);
    }
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 2) {
            printf("usage: gpuair LIBRARY.metallib\n");
            return 1;
        }
        dev = MTLCreateSystemDefaultDevice();
        NSError *err = nil;
        lib = [dev newLibraryWithURL:[NSURL fileURLWithPath:@(argv[1])] error:&err];
        if (!lib) {
            printf("library: %s\n", err.localizedDescription.UTF8String);
            return 1;
        }
        NSArray *names = [lib.functionNames sortedArrayUsingSelector:@selector(compare:)];
        printf("functions: %s\n", [names componentsJoinedByString:@", "].UTF8String);
        queue = [dev newCommandQueue];

        /* the kernel */
        id<MTLComputePipelineState> k = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"k_wave"]
                                                                           error:&err];
        if (!k) {
            printf("kernel: %s\n", err.localizedDescription.UTF8String);
            return 1;
        }
        float vals[GW * GH];
        for (int i = 0; i < GW * GH; i++) vals[i] = (float)((i * 37) % 23) * 0.73f - 5.0f;
        id<MTLBuffer> in = [dev newBufferWithBytes:vals length:sizeof vals options:MTLResourceStorageModeShared];
        NSData *kc = kernel(NO, k, in), *kg = kernel(YES, k, in);
        const float *a = kc.bytes, *b = kg.bytes;
        int bad = 0;
        double sum = 0;
        for (int i = 0; i < GW * GH; i++) {
            float d = a[i] - b[i];
            if (d < -1e-4f || d > 1e-4f) {
                if (!bad) printf("k_wave: [%d] cpu %g, gpu %g\n", i, a[i], b[i]);
                bad++;
            }
            sum += a[i];
        }
        if (bad) differ++;
        printf("k_wave: %s (out[0] %.4f, out[37] %.4f, sum %.2f)\n", bad ? "differs" : "same", a[0], a[37], sum);

        /* drawing */
        static const float ident[4] = {1, 1, 0, 0};
        static const Vert quad[4] = {{{-0.61f, -0.33f}, {1, 1, 0, 0.6f}}, {{0.53f, -0.41f}, {0, 1, 1, 0.6f}},
                                     {{-0.47f, 0.57f}, {1, 0, 1, 0.6f}}, {{0.66f, 0.49f}, {1, 1, 1, 0.6f}}};
        id<MTLBuffer> qb = [dev newBufferWithBytes:quad length:sizeof quad options:MTLResourceStorageModeShared];
        id<MTLRenderPipelineState> tex = pipeline(@"fs_air_tex"), lod = pipeline(@"fs_air_lod"),
                                   ring = pipeline(@"fs_air_ring");
        if (!tex || !lod || !ring) return 1;
        id<MTLTexture> small = pattern(8, 6, NO), mips = pattern(64, 32, YES);
        MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new];
        sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear;
        sd.sAddressMode = MTLSamplerAddressModeRepeat;
        sd.tAddressMode = MTLSamplerAddressModeMirrorRepeat;
        id<MTLSamplerState> smp = [dev newSamplerStateWithDescriptor:sd];
        scene("a texture and a sampler", ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:tex];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e setFragmentTexture:small atIndex:0];
          [e setFragmentSamplerState:smp atIndex:0];
          [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        });
        scene("a constant sampler at a level", ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:lod];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e setFragmentTexture:mips atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        });
        scene("fwidth, dfdx and discard", ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:ring];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        });
        printf("%s\n", differ ? "the card and the processor differ" : "the card runs them as the processor does");
    }
    return 0;
}
