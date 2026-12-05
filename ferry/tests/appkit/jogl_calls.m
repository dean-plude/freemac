/* SPDX-License-Identifier: GPL-3.0-or-later
 * The older calls JOGL's Mac libraries make, for Processing's 3D sketches
 * (freemac 1.347, Ferry 0.165.0): a display's mode as a dictionary, which
 * JOGL reads the refresh rate from; NSAddImage and the symbol lookups it
 * finds its OpenGL calls with; and the notification OpenGL views get when
 * they move. No display: the one a Mac always has is described. */
#import <Cocoa/Cocoa.h>
#include <mach-o/dyld.h>
#include <stdio.h>

static void check(const char *what, BOOL ok) { printf("%s: %s\n", what, ok ? "yes" : "NO"); }

int main(void)
{
    @autoreleasepool {
        CGDirectDisplayID d = CGMainDisplayID();
        NSDictionary *mode = (__bridge NSDictionary *)CGDisplayCurrentMode(d);
        check("the main display has a current mode", mode != nil);
        check("its width and height", [mode[@"Width"] longValue] > 0 && [mode[@"Height"] longValue] > 0);
        check("its width is the display's", [mode[@"Width"] unsignedLongValue] == CGDisplayPixelsWide(d) ||
                                                [mode[@"Width"] unsignedLongValue] * 2 == CGDisplayPixelsWide(d));
        long hz = 0;
        CFNumberRef rate = CFDictionaryGetValue((__bridge CFDictionaryRef)mode, kCGDisplayRefreshRate);
        check("a refresh rate read as a whole number",
              rate && CFNumberGetValue(rate, kCFNumberLongType, &hz) && hz > 0);
        check("32 bits a pixel", [mode[@"BitsPerPixel"] intValue] == 32);
        check("the same dictionary when asked again", (__bridge void *)mode == (void *)CGDisplayCurrentMode(d));
        NSArray *modes = (__bridge NSArray *)CGDisplayAvailableModes(d);
        check("one mode available, the current one", modes.count == 1 && [modes[0] isEqual:mode]);
        boolean_t exact = 0;
        CFDictionaryRef best = CGDisplayBestModeForParameters(d, 32, [mode[@"Width"] unsignedLongValue],
                                                              [mode[@"Height"] unsignedLongValue], &exact);
        check("the best mode for its own size is it, exactly", best && exact);
        check("switching to it works", CGDisplaySwitchToMode(d, (__bridge CFDictionaryRef)mode) == kCGErrorSuccess);
        check("switching to another size doesn't",
              CGDisplaySwitchToMode(d, (__bridge CFDictionaryRef) @{@"Width" : @1, @"Height" : @1}) != kCGErrorSuccess);

        const struct mach_header *gl =
            NSAddImage("/System/Library/Frameworks/OpenGL.framework/Versions/Current/OpenGL",
                       NSADDIMAGE_OPTION_RETURN_ON_ERROR);
        check("NSAddImage loads OpenGL", gl != NULL);
        check("glGetString is in it", NSIsSymbolNameDefinedInImage(gl, "_glGetString"));
        NSSymbol sym = NSLookupSymbolInImage(gl, "_glGetString", NSLOOKUPSYMBOLINIMAGE_OPTION_BIND);
        check("and looked up there", sym && NSAddressOfSymbol(sym) != NULL);
        check("a name it hasn't isn't", !NSIsSymbolNameDefinedInImage(gl, "_glNoSuchCall"));
        check("a library that isn't there gives none",
              NSAddImage("/no/such/Library.dylib", NSADDIMAGE_OPTION_RETURN_ON_ERROR) == NULL);

        __block int moved = 0;
        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        id token = [[NSNotificationCenter defaultCenter] addObserverForName:NSViewGlobalFrameDidChangeNotification
                                                                     object:v
                                                                      queue:nil
                                                                 usingBlock:^(NSNotification *n) { moved++; }];
        [v setFrame:NSMakeRect(5, 5, 20, 20)];
        check("a view that moves says so to OpenGL", moved == 1);
        [[NSNotificationCenter defaultCenter] removeObserver:token];
    }
    return 0;
}
