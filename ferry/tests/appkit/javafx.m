/* SPDX-License-Identifier: GPL-3.0-or-later
 * What JavaFX's Glass toolkit calls on windows and views (freemac 1.NEXT,
 * JabRef): whether views may draw on threads of their own, remembered
 * per window, and the old calls for a view's own graphics state, which do
 * nothing. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 80, 60) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSWindow *other = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 80, 60)
                                                        styleMask:NSWindowStyleMaskTitled
                                                          backing:NSBackingStoreBuffered defer:NO];
        printf("concurrent drawing at first: %d\n", w.allowsConcurrentViewDrawing);
        w.allowsConcurrentViewDrawing = NO;
        printf("set off: %d, the other window: %d\n", w.allowsConcurrentViewDrawing, other.allowsConcurrentViewDrawing);
        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)];
        [v allocateGState];
        [v releaseGState];
        [[w contentView] addSubview:v];
        [w display];
        printf("graphics state calls: ok\n");
    }
    return 0;
}
