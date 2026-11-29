/* SPDX-License-Identifier: GPL-3.0-or-later
 * A program that links both Metal and OpenGL, without MetalKit, as
 * SuperCollider's Qt 6 does (freemac 1.NEXT): it draws with OpenGL where
 * this system has OpenGL, and gets a Metal device, the Ferry Software
 * Renderer, where it has none, rather than no way to draw at all. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <OpenGL/OpenGL.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        CGLPixelFormatObj pf = NULL; /* uses OpenGL, so the link stays */
        (void)CGLReleasePixelFormat;
        (void)pf;
        int (*gl)(void) = (int (*)(void))dlsym(RTLD_DEFAULT, "FerryGLAvailable");
        int has_gl = gl ? gl() : 0;
        id<MTLDevice> d = MTLCreateSystemDefaultDevice();
        printf("a Metal device exactly when there is no OpenGL: %d\n", (d != nil) == !has_gl);
    }
    return 0;
}
