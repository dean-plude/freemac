/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls that GTK 4's macOS backend makes, as Pinta does, and Ferry
 * had no answer for (freemac 1.276). Written from Apple's public
 * documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string.h>

static char kPreservesContent;

/* ---- live resizing -------------------------------------------------------------------- */

/* Whether a window or view keeps what it drew while the user drags its edge,
 * redrawing only what is new. Ferry redraws a resized window whole, so it is
 * only remembered. */
@implementation NSWindow (FerryGTK)
- (BOOL)preservesContentDuringLiveResize
{
    NSNumber *n = objc_getAssociatedObject(self, &kPreservesContent);
    return n ? [n boolValue] : YES;
}
- (void)setPreservesContentDuringLiveResize:(BOOL)flag
{
    objc_setAssociatedObject(self, &kPreservesContent, @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSView (FerryGTK)
- (BOOL)preservesContentDuringLiveResize
{
    NSNumber *n = objc_getAssociatedObject(self, &kPreservesContent);
    return n ? [n boolValue] : NO;
}
- (void)setPreservesContentDuringLiveResize:(BOOL)flag
{
    objc_setAssociatedObject(self, &kPreservesContent, @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- drawing tiles ---------------------------------------------------------------------- */

/* GTK 4 shows a window's drawing as a grid of tiles, sublayers that each show
 * a part of the surface it last drew, and after a frame it hands the new
 * surface only to the tiles the frame changed: the surface is whole, but the
 * other tiles still show the one before, which has the same picture there.
 * When the window's opaque part changes, GTK lays the tiles out again, and
 * when it then needs more tiles of one kind than it had, it makes all those
 * after them new and empty, though the frame that follows may change only a
 * corner: Gaphor's window went blank but for its "Model has been saved"
 * note, when the note went away (freemac 1.330). So after a frame whose tiles
 * were laid out again, the new surface goes to every tile: it holds the whole
 * picture, so each tile shows its part of the window as it is. */
typedef void (*swap_fn)(id, SEL, void *, const void *);
static swap_fn gtk_swap;
typedef struct {
    int x, y, width, height;
} cairo_rect;
static void *(*region_create_rectangle)(const cairo_rect *);
static void (*region_destroy)(void *);

static NSArray *tile_layout(CALayer *layer)
{
    NSMutableArray *out = [NSMutableArray array];
    for (CALayer *tile in [layer sublayers])
        [out addObject:@[ [NSValue valueWithPointer:tile], [NSValue valueWithRect:NSRectFromCGRect([tile frame])] ]];
    return out;
}
static void ferry_gtk_swap(id self, SEL _cmd, void *buffer, const void *damage)
{
    NSArray *before = tile_layout(self);
    gtk_swap(self, _cmd, buffer, damage);
    if ([tile_layout(self) isEqual:before])
        return;
    cairo_rect all = {0, 0, 1 << 24, 1 << 24};
    void *whole = region_create_rectangle(&all);
    if (whole) {
        gtk_swap(self, _cmd, buffer, whole);
        region_destroy(whole);
    }
}

void AGTKWindowMade(id window)
{
    static BOOL done;
    if (done || strncmp(object_getClassName(window), "GdkMacos", 8))
        return;
    done = YES;
    Class layer = objc_getClass("GdkMacosLayer");
    Method m = layer ? class_getInstanceMethod(layer, @selector(swapBuffer:withDamage:)) : NULL;
    region_create_rectangle = dlsym(RTLD_DEFAULT, "cairo_region_create_rectangle");
    region_destroy = dlsym(RTLD_DEFAULT, "cairo_region_destroy");
    if (!m || !region_create_rectangle || !region_destroy)
        return;
    gtk_swap = (swap_fn)method_setImplementation(m, (IMP)ferry_gtk_swap);
}

/* ---- the application -------------------------------------------------------------------- */

@implementation NSApplication (FerryGTK)
/* Asked during a mouse-down that may start a drag, so that the click doesn't
 * bring the window forward. Ferry raises a window only when it is clicked
 * and released, so there is nothing to hold back. */
- (void)preventWindowOrdering
{
}
@end

/* ---- colors on the pasteboard --------------------------------------------------------------- */

@implementation NSColor (FerryGTK)
/* The color a pasteboard holds, as an archived NSColor (NSPasteboardTypeColor),
 * or nil. */
+ (NSColor *)colorFromPasteboard:(NSPasteboard *)pasteBoard
{
    NSData *d = [pasteBoard dataForType:NSPasteboardTypeColor];
    if (!d)
        return nil;
    id c = nil;
    @try {
        c = [NSKeyedUnarchiver unarchiveObjectWithData:d];
    } @catch (id e) {
        c = nil;
    }
    return [c isKindOfClass:[NSColor class]] ? c : nil;
}
/* and the other way: the color archived, as the pasteboard's color */
- (void)writeToPasteboard:(NSPasteboard *)pasteBoard
{
    NSData *d = [NSKeyedArchiver archivedDataWithRootObject:self];
    if (d && [pasteBoard addTypes:@[ NSPasteboardTypeColor ] owner:nil] >= 0)
        [pasteBoard setData:d forType:NSPasteboardTypeColor];
}
@end
