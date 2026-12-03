/* SPDX-License-Identifier: GPL-3.0-or-later
 * MetalKit's MTKView as UTM's VM window uses it (freemac 1.310): made with
 * the default device, its delegate told the drawable size and asked to draw
 * when the view needs display, the render pass clearing to the view's clear
 * colour and presented into its CAMetalLayer, and a texture made from a
 * picture by MTKTextureLoader. */
#import <Cocoa/Cocoa.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>
#include <stdlib.h>

static int check(const char *what, int ok)
{
    printf("%s: %s\n", what, ok ? "yes" : "NO");
    return ok;
}

@interface Renderer : NSObject <MTKViewDelegate>
@property id<MTLCommandQueue> queue;
@property int draws;
@property CGSize size;
@end
@implementation Renderer
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size { (void)view; self.size = size; }
- (void)drawInMTKView:(MTKView *)view
{
    MTLRenderPassDescriptor *rp = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> d = view.currentDrawable;
    if (!rp || !d) return;
    id<MTLCommandBuffer> cb = [self.queue commandBuffer];
    [[cb renderCommandEncoderWithDescriptor:rp] endEncoding];
    [cb presentDrawable:d];
    [cb commit];
    [cb waitUntilCompleted];
    self.draws++;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        MTKView *v = [[MTKView alloc] initWithFrame:CGRectMake(0, 0, 64, 48) device:dev];
        check("view has the device", v.device == dev);
        check("its layer is a CAMetalLayer", [v.layer isKindOfClass:[CAMetalLayer class]]);
        Renderer *r = [Renderer new];
        r.queue = [dev newCommandQueue];
        v.delegate = r;
        v.paused = YES;
        v.enableSetNeedsDisplay = NO;
        v.clearColor = MTLClearColorMake(0, 0.5, 1, 1);
        v.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
        [v setFrameSize:NSMakeSize(80, 60)];
        check("delegate told the new drawable size", r.size.width >= 80 && r.size.height >= 60);
        MTLRenderPassDescriptor *rp = v.currentRenderPassDescriptor;
        check("render pass clears to the clear colour",
              rp.colorAttachments[0].loadAction == MTLLoadActionClear && rp.colorAttachments[0].clearColor.blue == 1);
        [v draw];
        check("draw asked the delegate once", r.draws == 1);

        MTKTextureLoader *loader = [[MTKTextureLoader alloc] initWithDevice:dev];
        unsigned char px[4 * 4 * 4];
        for (int i = 0; i < 16; i++) { px[i * 4] = 255; px[i * 4 + 1] = 0; px[i * 4 + 2] = 0; px[i * 4 + 3] = 255; }
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef cg = CGBitmapContextCreate(px, 4, 4, 8, 16, cs, kCGImageAlphaPremultipliedLast);
        CGImageRef img = CGBitmapContextCreateImage(cg);
        NSError *err = nil;
        id<MTLTexture> t = [loader newTextureWithCGImage:img options:nil error:&err];
        check("texture made from a picture", t && t.width == 4 && t.height == 4);
        CGImageRelease(img);
        CGContextRelease(cg);
        CGColorSpaceRelease(cs);
    }
    return 0;
}
