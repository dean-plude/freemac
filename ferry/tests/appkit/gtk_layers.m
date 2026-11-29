/* SPDX-License-Identifier: GPL-3.0-or-later
 * A window's contents drawn the way GTK 4's macOS backend draws them (Pinta,
 * freemac 1.276), without a display: a flipped view hosts its own layer,
 * which is geometry-flipped and holds tiles, each showing part of one
 * IOSurface by its contentsRect. Cairo's surfaces are top row first and
 * their tiles plain; OpenGL's are bottom row first, and their tiles are
 * turned over with a transform and pick their part from the bottom. Either
 * way the picture is upright. And the other calls GTK makes as it starts. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include <IOSurface/IOSurface.h>

static const char *yes(BOOL b) { return b ? "yes" : "no"; }

static const char *colour_at(NSBitmapImageRep *rep, int x, int y)
{
    CGFloat r, g, b, a;
    [[rep colorAtX:x y:y] getRed:&r green:&g blue:&b alpha:&a];
    if (a < 0.05)
        return "clear";
    struct { const char *name; double r, g, b; } named[] = {
        {"red", 1, 0, 0}, {"green", 0, 1, 0}, {"blue", 0, 0, 1}, {"white", 1, 1, 1}, {"black", 0, 0, 0},
    };
    for (unsigned i = 0; i < sizeof named / sizeof *named; i++)
        if (fabs(r - named[i].r) < 0.1 && fabs(g - named[i].g) < 0.1 && fabs(b - named[i].b) < 0.1)
            return named[i].name;
    return "other";
}

/* 40 x 20 pixels: the picture's top half blue, its bottom half red; stored
 * top row first, or bottom row first as OpenGL leaves it. */
static IOSurfaceRef surface(BOOL bottom_first)
{
    int w = 40, h = 20;
    NSDictionary *p = @{
        (id)kIOSurfaceWidth : @(w), (id)kIOSurfaceHeight : @(h), (id)kIOSurfaceBytesPerElement : @4,
        (id)kIOSurfacePixelFormat : @((unsigned)'BGRA'),
    };
    IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef)p);
    IOSurfaceLock(s, 0, NULL);
    uint8_t *base = IOSurfaceGetBaseAddress(s);
    size_t row = IOSurfaceGetBytesPerRow(s);
    for (int y = 0; y < h; y++) {
        int picture_row = bottom_first ? h - 1 - y : y;
        for (int x = 0; x < w; x++) {
            uint8_t *px = base + y * row + x * 4; /* B G R A */
            BOOL top = picture_row < h / 2;
            px[0] = top ? 255 : 0, px[1] = 0, px[2] = top ? 0 : 255, px[3] = 255;
        }
    }
    IOSurfaceUnlock(s, 0, NULL);
    return s;
}

/* GTK's own layer class (GdkMacosLayer) */
@interface TileHost : CALayer
@end
@implementation TileHost
@end

@interface ContentView : NSView
@end
@implementation ContentView
- (BOOL)isFlipped { return YES; }
@end

/* the window's contents as GTK lays them out: two tiles, top and bottom */
static NSBitmapImageRep *draw(BOOL gl)
{
    ContentView *v = [[ContentView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    CALayer *root = [TileHost layer];
    root.geometryFlipped = YES;
    [v setLayer:root];
    v.wantsLayer = YES;
    root.frame = CGRectMake(0, 0, 40, 20);
    IOSurfaceRef s = surface(gl);
    for (int i = 0; i < 2; i++) {
        CALayer *tile = [CALayer layer];
        tile.affineTransform = gl ? CGAffineTransformMakeScale(1, -1) : CGAffineTransformIdentity;
        tile.frame = CGRectMake(0, i * 10, 40, 10);
        tile.contents = (__bridge id)s;
        /* GTK's sums: for OpenGL, the part counted from the bottom */
        double y = gl ? (20 - i * 10 - 10) / 20.0 : i * 10 / 20.0;
        tile.contentsRect = CGRectMake(0, y, 1, 0.5);
        [root addSublayer:tile];
    }
    CFRelease(s);
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:[v bounds]];
    [v cacheDisplayInRect:[v bounds] toBitmapImageRep:rep];
    return rep;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSBitmapImageRep *rep = draw(NO);
        printf("Cairo's tiles: top %s, bottom %s\n", colour_at(rep, 20, 2), colour_at(rep, 20, 17));
        rep = draw(YES);
        printf("OpenGL's tiles: top %s, bottom %s\n", colour_at(rep, 20, 2), colour_at(rep, 20, 17));

        CALayer *l = [CALayer layer];
        printf("contentsOpaque at first: %s\n", yes(l.contentsOpaque));
        l.contentsOpaque = YES;
        printf("contentsOpaque kept: %s\n", yes(l.contentsOpaque));

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        printf("a window keeps its contents while resized: %s\n", yes(w.preservesContentDuringLiveResize));
        w.preservesContentDuringLiveResize = NO;
        NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        printf("set to no: %s; a view at first: %s\n", yes(!w.preservesContentDuringLiveResize),
               yes(view.preservesContentDuringLiveResize));
        [NSApp preventWindowOrdering];
        printf("preventWindowOrdering answers: yes\n");

        NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
        [pb clearContents];
        [[NSColor redColor] writeToPasteboard:pb];
        NSColor *c = [[NSColor colorFromPasteboard:pb] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        printf("a colour through the pasteboard: %s\n", c && c.redComponent > 0.9 && c.greenComponent < 0.1 ? "red" : "lost");

        __block int freed = 0;
        void *bytes = malloc(16);
        memset(bytes, 7, 16);
        @autoreleasepool {
            NSData *d = [[NSData alloc] initWithBytesNoCopy:bytes length:16 deallocator:^(void *b, NSUInteger n) {
                freed = (b == bytes && n == 16);
                free(b);
            }];
            printf("data on the bytes given: %s\n", yes(d.bytes == bytes && ((const char *)d.bytes)[15] == 7));
        }
        printf("deallocator called with them when the data goes: %s\n", yes(freed));
    }
    return 0;
}
