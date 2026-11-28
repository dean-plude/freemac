/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls that JavaFX's Glass toolkit makes, as JabRef does, and Ferry
 * had no answer for (freemac 1.NEXT). Written from Apple's public
 * documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>

static char kConcurrentDrawing;

/* ---- windows ------------------------------------------------------------------------ */

@implementation NSWindow (FerryJavaFX)
/* Whether views may draw on threads of their own. Ferry draws each window
 * on the main thread whatever this says, so it is only remembered. */
- (BOOL)allowsConcurrentViewDrawing
{
    NSNumber *n = objc_getAssociatedObject(self, &kConcurrentDrawing);
    return n ? [n boolValue] : YES;
}
- (void)setAllowsConcurrentViewDrawing:(BOOL)flag
{
    objc_setAssociatedObject(self, &kConcurrentDrawing, @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- views -------------------------------------------------------------------------- */

@implementation NSView (FerryJavaFX)
/* A view's own graphics state, kept between draws on older Macs; since
 * Mac OS X 10.10 these do nothing, and in Ferry they do nothing too. */
- (void)allocateGState
{
}
- (void)releaseGState
{
}
@end
