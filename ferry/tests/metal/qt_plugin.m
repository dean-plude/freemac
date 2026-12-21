/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Qt 6.8 in Kdenlive 26.12 asks (freemac 1.446, Ferry 0.261.0).
 *
 * Kdenlive links OpenGL, for its monitors, and Metal, without MetalKit; a
 * program like that draws with OpenGL where this system has it and is told
 * there is no Metal device (see both.m). But its welcome window is Qt
 * Quick drawn with Metal, and Qt's Cocoa plugin asks for the device only
 * as it makes that window's layer: without one Qt ended the program,
 * "Failed to initialize graphics backend for Metal". So the device is
 * given when the plugin (libqcocoa) is the one asking, and from then on
 * to the program too.
 *
 * Qt also sets the touch types of its gesture recognizers and asks the
 * device about rasterization rate maps. */
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#include <OpenGL/OpenGL.h>
#include <dlfcn.h>
#include <libgen.h>
#include <mach-o/dyld.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        (void)CGLReleasePixelFormat;    /* uses OpenGL, so the link stays */
        int (*gl)(void) = (int (*)(void))dlsym(RTLD_DEFAULT, "FerryGLAvailable");
        int has_gl = gl ? gl() : 0;
        id<MTLDevice> first = MTLCreateSystemDefaultDevice();
        printf("the program itself gets a device exactly when there is no OpenGL: %d\n", (first != nil) == !has_gl);

        char path[4096], lib[4200];
        uint32_t size = sizeof path;
        _NSGetExecutablePath(path, &size);
        snprintf(lib, sizeof lib, "%s/qt_plugin_lib/libqcocoa.dylib", dirname(path));
        void *plugin = dlopen(lib, RTLD_NOW);
        int (*has)(void) = plugin ? (int (*)(void))dlsym(plugin, "plugin_has_device") : NULL;
        printf("Qt's Cocoa plugin gets a device: %d\n", has ? has() : -1);
        id<MTLDevice> d = MTLCreateSystemDefaultDevice();
        printf("and the program after it: %d\n", d != nil);
        printf("rasterization rate maps: %s\n",
               [d respondsToSelector:@selector(supportsRasterizationRateMapWithLayerCount:)]
                   ? ([d supportsRasterizationRateMapWithLayerCount:1] ? "yes" : "no") : "not answered");

        NSPanGestureRecognizer *pan = [[NSPanGestureRecognizer alloc] initWithTarget:nil action:NULL];
        printf("touch types at first: %lu\n", (unsigned long)pan.allowedTouchTypes);
        pan.allowedTouchTypes = 1 | 2;      /* direct and indirect */
        printf("touch types set: %lu\n", (unsigned long)pan.allowedTouchTypes);
    }
    return 0;
}
