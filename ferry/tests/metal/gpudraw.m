/* SPDX-License-Identifier: GPL-3.0-or-later
 * Drawing on the graphics card (freemac 1.NEXT, step G3): each scene is
 * drawn twice in this one program, once on the processor and once with
 * FERRY_METAL_GPU=any (Metal on this system's Vulkan, Mesa's software one
 * in the tests), and every pixel of the two is compared. Where there is
 * no Vulkan both draw on the processor, so the output is the same either
 * way; tests/run.sh checks separately that the card drew. The scenes:
 * smooth colors with blending and a scissor, an indexed strip, a depth
 * test, textures sampled with filtering, mipmaps, repeat and border
 * addressing, an A8 texture, per-instance attributes and flat values,
 * derivatives (fwidth), culling by winding, discard and setVertexBytes.
 * Written from Apple's public Metal documentation. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static NSString *const source = @
    "#include <metal_stdlib>\nusing namespace metal;\n"
    "struct V { float2 pos [[attribute(0)]]; float4 col [[attribute(1)]]; };\n"
    "struct O { float4 position [[position]]; float4 col; float2 uv; uint id [[flat]]; };\n"
    "vertex O vs_main(V in [[stage_in]], uint vid [[vertex_id]], uint iid [[instance_id]],\n"
    "                 constant float4 &xf [[buffer(1)]]) {\n"
    "  O o; o.position = float4(in.pos * xf.xy + xf.zw * float(iid), 0.25 * float(iid), 1);\n"
    "  o.col = in.col; o.uv = in.pos * 1.5 + 0.5; o.id = vid * 7 + iid; return o;\n"
    "}\n"
    "fragment float4 fs_col(O in [[stage_in]]) { return in.col; }\n"
    "fragment float4 fs_flat(O in [[stage_in]]) { return float4(float(in.id % 5) / 4.0, 0.5, 0, 1); }\n"
    "fragment float4 fs_tex(O in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) {\n"
    "  return t.sample(s, in.uv) * in.col;\n"
    "}\n"
    "fragment float4 fs_lod(O in [[stage_in]], texture2d<float> t [[texture(2)]]) {\n"
    "  constexpr sampler s(filter::linear, mip_filter::linear, address::repeat);\n"
    "  return t.sample(s, in.uv * 3.0);\n"
    "}\n"
    "fragment float4 fs_a8(O in [[stage_in]], texture2d<float> t [[texture(1)]]) {\n"
    "  constexpr sampler s(filter::nearest, address::clamp_to_border, border_color::opaque_white);\n"
    "  float4 g = t.sample(s, in.uv);\n"
    "  return float4(in.col.rgb * g.a, g.a) + float4(t.read(uint2(1, 2)).a, 0, 0, 0) * 0.25;\n"
    "}\n"
    "fragment float4 fs_ring(O in [[stage_in]]) {\n"
    "  float d = length(in.uv - 0.5) - 0.3;\n"
    "  float w = fwidth(d);\n"
    "  float a = 1.0 - smoothstep(-w, w, abs(d) - 0.05);\n"
    "  if (a < 0.02) discard_fragment();\n"
    "  return float4(a, dfdx(in.uv.x) * 8.0, 0.2, 1);\n"
    "}\n";

typedef struct { float pos[2]; float col[4]; } Vert;
enum { W = 48, H = 40 };

static id<MTLDevice> dev;
static id<MTLLibrary> lib;
static id<MTLCommandQueue> queue;
static int differ;

static id<MTLRenderPipelineState> pipeline(NSString *fs, MTLPixelFormat depth, BOOL blend, BOOL instanced)
{
    MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
    vd.attributes[0].format = MTLVertexFormatFloat2;
    vd.attributes[0].bufferIndex = 0;
    vd.attributes[1].format = instanced ? MTLVertexFormatUChar4Normalized : MTLVertexFormatFloat4;
    vd.attributes[1].offset = instanced ? 0 : 8;
    vd.attributes[1].bufferIndex = instanced ? 2 : 0;
    vd.layouts[0].stride = sizeof(Vert);
    if (instanced) {
        vd.layouts[2].stride = 4;
        vd.layouts[2].stepFunction = MTLVertexStepFunctionPerInstance;
        vd.layouts[2].stepRate = 1;
    }
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = [lib newFunctionWithName:@"vs_main"];
    pd.fragmentFunction = [lib newFunctionWithName:fs];
    pd.vertexDescriptor = vd;
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    if (blend) {
        pd.colorAttachments[0].blendingEnabled = YES;
        pd.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        pd.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pd.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        pd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        pd.colorAttachments[0].writeMask = MTLColorWriteMaskRed | MTLColorWriteMaskGreen | MTLColorWriteMaskAlpha;
    }
    pd.depthAttachmentPixelFormat = depth;
    NSError *err = nil;
    id<MTLRenderPipelineState> p = [dev newRenderPipelineStateWithDescriptor:pd error:&err];
    if (!p) printf("pipeline %s: %s\n", fs.UTF8String, err.localizedDescription.UTF8String);
    return p;
}

static id<MTLBuffer> verts(const Vert *v, int n)
{
    return [dev newBufferWithBytes:v length:sizeof(Vert) * n options:MTLResourceStorageModeShared];
}

/* a texture of w x h RGBA8 with levels, each level a pattern of its own */
static id<MTLTexture> pattern(int w, int h, BOOL mips, MTLPixelFormat f)
{
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:w height:h
                                                                              mipmapped:mips];
    id<MTLTexture> t = [dev newTextureWithDescriptor:td];
    int bpp = f == MTLPixelFormatA8Unorm ? 1 : 4;
    for (NSUInteger l = 0; l < t.mipmapLevelCount; l++) {
        int lw = w >> l ? w >> l : 1, lh = h >> l ? h >> l : 1;
        unsigned char *p = malloc((size_t)lw * lh * bpp);
        for (int y = 0; y < lh; y++)
            for (int x = 0; x < lw; x++)
                for (int c = 0; c < bpp; c++)
                    p[(y * lw + x) * bpp + c] = (unsigned char)(((x * 37 + y * 91 + c * 53 + (int)l * 80) * 7) & 255);
        [t replaceRegion:MTLRegionMake2D(0, 0, lw, lh) mipmapLevel:l withBytes:p bytesPerRow:(NSUInteger)lw * bpp];
        free(p);
    }
    return t;
}

typedef void (^scene_fn)(id<MTLRenderCommandEncoder> e);

/* draw a scene into a fresh BGRA8 texture (and depth) and read it back */
static NSData *draw(BOOL gpu, BOOL depth, scene_fn body)
{
    if (gpu) setenv("FERRY_METAL_GPU", "any", 1);
    else unsetenv("FERRY_METAL_GPU");
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                  width:W height:H mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> color = [dev newTextureWithDescriptor:td];
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = color;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0.1, 0.2, 0.3, 0.5);
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    if (depth) {
        MTLTextureDescriptor *dd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
                                                                                      width:W height:H mipmapped:NO];
        dd.usage = MTLTextureUsageRenderTarget;
        dd.storageMode = MTLStorageModePrivate;
        rp.depthAttachment.texture = [dev newTextureWithDescriptor:dd];
        rp.depthAttachment.loadAction = MTLLoadActionClear;
        rp.depthAttachment.clearDepth = 1.0;
    }
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:rp];
    body(e);
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    NSMutableData *px = [NSMutableData dataWithLength:W * H * 4];
    [color getBytes:px.mutableBytes bytesPerRow:W * 4 fromRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0];
    unsetenv("FERRY_METAL_GPU");
    return px;
}

/* both ways, compared: the same within one step of 255 everywhere */
static void scene(const char *name, BOOL depth, scene_fn body)
{
    NSData *cpu = draw(NO, depth, body), *gpu = draw(YES, depth, body);
    const unsigned char *a = cpu.bytes, *b = gpu.bytes;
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

int main(void)
{
    @autoreleasepool {
        dev = MTLCreateSystemDefaultDevice();
        NSError *err = nil;
        lib = [dev newLibraryWithSource:source options:nil error:&err];
        if (!lib) {
            printf("library: %s\n", err.localizedDescription.UTF8String);
            return 1;
        }
        queue = [dev newCommandQueue];
        static const float ident[4] = {1, 1, 0, 0};

        /* smooth colors, blended, with a scissor, and an indexed strip */
        id<MTLRenderPipelineState> col = pipeline(@"fs_col", MTLPixelFormatInvalid, YES, NO);
        static const Vert tri[3] = {{{-0.83f, -0.71f}, {1, 0, 0, 0.8f}},
                                    {{0.77f, -0.52f}, {0, 1, 0, 0.5f}},
                                    {{-0.12f, 0.88f}, {0, 0, 1, 1}}};
        static const Vert quad[4] = {{{-0.61f, -0.33f}, {1, 1, 0, 0.6f}}, {{0.53f, -0.41f}, {0, 1, 1, 0.6f}},
                                     {{-0.47f, 0.57f}, {1, 0, 1, 0.6f}}, {{0.66f, 0.49f}, {1, 1, 1, 0.6f}}};
        static const uint16_t strip[5] = {0, 1, 2, 0xffff, 3};
        id<MTLBuffer> tb = verts(tri, 3), qb = verts(quad, 4);
        id<MTLBuffer> ib = [dev newBufferWithBytes:strip length:sizeof strip options:MTLResourceStorageModeShared];
        scene("blended triangle", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:col];
          [e setVertexBuffer:tb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        });
        scene("scissored strip with a restart", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:col];
          [e setVertexBuffer:tb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
          [e setScissorRect:(MTLScissorRect){5, 7, 30, 25}];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e drawIndexedPrimitives:MTLPrimitiveTypeTriangleStrip indexCount:5 indexType:MTLIndexTypeUInt16
                       indexBuffer:ib indexBufferOffset:0];
        });

        /* a depth test across instances, which step down in depth */
        id<MTLRenderPipelineState> inst = pipeline(@"fs_flat", MTLPixelFormatDepth32Float, NO, YES);
        MTLDepthStencilDescriptor *dsd = [MTLDepthStencilDescriptor new];
        dsd.depthCompareFunction = MTLCompareFunctionGreater;
        dsd.depthWriteEnabled = YES;
        id<MTLDepthStencilState> ds = [dev newDepthStencilStateWithDescriptor:dsd];
        static const unsigned char icol[3][4] = {{255, 0, 0, 255}, {0, 255, 0, 255}, {0, 0, 255, 255}};
        id<MTLBuffer> icb = [dev newBufferWithBytes:icol length:sizeof icol options:MTLResourceStorageModeShared];
        static const float shift[4] = {0.9f, 0.9f, 0.13f, 0.07f};
        scene("instances, flat values and a depth test", YES, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:inst];
          [e setDepthStencilState:ds];
          [e setVertexBuffer:tb offset:0 atIndex:0];
          [e setVertexBuffer:icb offset:0 atIndex:2];
          [e setVertexBytes:shift length:16 atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3 instanceCount:3];
        });

        /* culling: the clockwise triangle stays, the other goes */
        static const Vert two[6] = {{{-0.9f, -0.2f}, {1, 0, 0, 1}}, {{-0.5f, 0.7f}, {1, 0, 0, 1}},
                                    {{-0.1f, -0.2f}, {1, 0, 0, 1}}, {{0.1f, -0.2f}, {0, 1, 0, 1}},
                                    {{0.9f, -0.2f}, {0, 1, 0, 1}},  {{0.5f, 0.7f}, {0, 1, 0, 1}}};
        id<MTLBuffer> twob = verts(two, 6);
        scene("culling by winding", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:col];
          [e setVertexBuffer:twob offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e setFrontFacingWinding:MTLWindingClockwise];
          [e setCullMode:MTLCullModeBack];
          [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
        });

        /* textures: linear filtering with repeat, mipmaps by derivatives, an
         * A8 texture with border addressing, read() */
        id<MTLRenderPipelineState> tex = pipeline(@"fs_tex", MTLPixelFormatInvalid, NO, NO);
        id<MTLRenderPipelineState> lod = pipeline(@"fs_lod", MTLPixelFormatInvalid, NO, NO);
        id<MTLRenderPipelineState> a8 = pipeline(@"fs_a8", MTLPixelFormatInvalid, YES, NO);
        id<MTLTexture> small = pattern(8, 6, NO, MTLPixelFormatRGBA8Unorm);
        id<MTLTexture> mips = pattern(64, 32, YES, MTLPixelFormatRGBA8Unorm);
        id<MTLTexture> glyph = pattern(5, 7, NO, MTLPixelFormatA8Unorm);
        MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new];
        sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear;
        sd.sAddressMode = MTLSamplerAddressModeRepeat;
        sd.tAddressMode = MTLSamplerAddressModeMirrorRepeat;
        id<MTLSamplerState> smp = [dev newSamplerStateWithDescriptor:sd];
        scene("a texture, filtered and repeated", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:tex];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e setFragmentTexture:small atIndex:0];
          [e setFragmentSamplerState:smp atIndex:0];
          [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        });
        scene("mipmaps picked by derivatives", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:lod];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e setFragmentTexture:mips atIndex:2];
          [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        });
        scene("an A8 texture with a border", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:a8];
          [e setVertexBuffer:tb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e setFragmentTexture:glyph atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        });

        /* derivatives in the shader itself, and discard */
        id<MTLRenderPipelineState> ring = pipeline(@"fs_ring", MTLPixelFormatInvalid, NO, NO);
        scene("fwidth and discard", NO, ^(id<MTLRenderCommandEncoder> e) {
          [e setRenderPipelineState:ring];
          [e setVertexBuffer:qb offset:0 atIndex:0];
          [e setVertexBytes:ident length:16 atIndex:1];
          [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        });
        printf("%s\n", differ ? "the card and the processor differ" : "the card draws as the processor does");
    }
    return 0;
}
