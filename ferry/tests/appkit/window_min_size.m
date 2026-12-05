/* SPDX-License-Identifier: GPL-3.0-or-later
 * A window's frame is never set smaller than its minimum size, without a
 * display. Qt sets a dialog's minimum size first and then a small frame
 * (MeshLab's dialogs, 100 by 30); the window's drawing area is held at the
 * minimum, so a frame taken as set left the content smaller than the
 * window, and only a corner of the controls showed (freemac 1.331). The
 * window grows down from the top edge asked for: its origin, at the
 * bottom, moves down by what it grew. A borderless window that cannot be
 * resized, a GTK pop-up list, takes the frame it is set to: its minimum is
 * all of its items, and it scrolls (GnuCash's currencies, freemac 1.337). */
#import <Cocoa/Cocoa.h>

static void show(const char *what, NSWindow *w)
{
    NSRect f = [w frame];
    printf("%s: %gx%g at %g,%g\n", what, f.size.width, f.size.height, f.origin.x, f.origin.y);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        [w setFrame:NSMakeRect(100, 100, 100, 30) display:NO];
        show("no minimum, set to 100x30", w);
        [w setContentMinSize:NSMakeSize(344, 202)];
        printf("minimum: %gx%g\n", [w minSize].width, [w minSize].height);
        [w setFrame:NSMakeRect(120, 140, 100, 30) display:NO];
        show("set to 100x30", w);
        [w setFrame:NSMakeRect(120, 140, 500, 30) display:NO];
        show("set to 500x30", w);
        [w setFrame:NSMakeRect(120, 140, 600, 400) display:NO];
        show("set to 600x400", w);
        [w setFrame:NSMakeRect(0, 0, 0, 0) display:NO];
        show("set to 0x0", w);
        NSWindow *popup = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 100, 200, 400)
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered
                                                          defer:YES];
        [popup setMinSize:NSMakeSize(200, 3000)];
        [popup setFrame:NSMakeRect(300, 100, 200, 400) display:NO];
        show("pop-up with a 200x3000 minimum, set to 200x400", popup);
        /* what SDL 2 sets on its windows (DOSBox Staging, freemac 1.341) */
        [popup setOneShot:YES];
        [popup setMouseConfinementRect:NSMakeRect(10, 20, 30, 40)];
        NSRect c = [popup mouseConfinementRect];
        printf("one shot: %d; pointer confined to %gx%g at %g,%g\n", [popup isOneShot], c.size.width, c.size.height,
               c.origin.x, c.origin.y);
    }
    return 0;
}
