/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls that GTK 4's macOS backend makes, as Pinta does, and Ferry
 * had no answer for (freemac 1.276). Written from Apple's public
 * documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>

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
