/* SPDX-License-Identifier: GPL-3.0-or-later
 * A texture made on an IOSurface is the surface's memory, as Flutter draws
 * into one and shows the surface as a layer's contents (freemac 1.277,
 * LocalSend): what a blit writes into the texture is in the surface, and
 * what is in the surface the texture reads. */
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>

int main(void)
{
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef) @{
            (id)kIOSurfaceWidth : @8,
            (id)kIOSurfaceHeight : @4,
            (id)kIOSurfaceBytesPerElement : @4,
            (id)kIOSurfacePixelFormat : @((uint32_t)'BGRA'),
        });
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                     width:8
                                                                                    height:4
                                                                                 mipmapped:NO];
        d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        id<MTLTexture> t = [device newTextureWithDescriptor:d iosurface:s plane:0];
        printf("texture on the surface: %d, its surface: %d\n", t != nil, t.iosurface == s);

        id<MTLBuffer> red = [device newBufferWithLength:8 * 4 * 4 options:MTLResourceStorageModeShared];
        uint32_t *px = red.contents;
        for (int i = 0; i < 32; i++)
            px[i] = 0xffff0000; /* BGRA in memory: 00 00 ff ff */
        id<MTLCommandQueue> q = [device newCommandQueue];
        id<MTLCommandBuffer> b = [q commandBuffer];
        id<MTLBlitCommandEncoder> blit = [b blitCommandEncoder];
        [blit copyFromBuffer:red sourceOffset:0 sourceBytesPerRow:32 sourceBytesPerImage:128
                  sourceSize:MTLSizeMake(8, 4, 1) toTexture:t destinationSlice:0 destinationLevel:0
           destinationOrigin:MTLOriginMake(0, 0, 0)];
        [blit endEncoding];
        [b commit];
        [b waitUntilCompleted];

        IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
        const uint8_t *base = IOSurfaceGetBaseAddress(s);
        size_t row = IOSurfaceGetBytesPerRow(s);
        const uint8_t *last = base + 3 * row + 7 * 4;
        printf("the surface has what was drawn: %02x%02x%02x%02x\n", last[0], last[1], last[2], last[3]);
        IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);

        IOSurfaceLock(s, 0, NULL);
        ((uint32_t *)IOSurfaceGetBaseAddress(s))[0] = 0xff00ff00;
        IOSurfaceUnlock(s, 0, NULL);
        uint32_t back = 0;
        [t getBytes:&back bytesPerRow:32 fromRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0];
        printf("the texture reads what is in the surface: %08x\n", back);
        t = nil;
        CFRelease(s);
    }
    return 0;
}
