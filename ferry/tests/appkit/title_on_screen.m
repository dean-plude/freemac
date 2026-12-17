/* SPDX-License-Identifier: GPL-3.0-or-later
 * A window with a title bar, on screen, moved up past the top of the screen
 * (freemac 1.440, Ferry 0.256.0: Qt centres a dialog on its window again
 * after showing it, and Wireshark's Save dialog went up out of reach). As on
 * a Mac its title bar stays on the screen; a window with no title bar goes
 * where it is put, and so does one that isn't showing yet. A sheet too big
 * for its window, a window of its own here, is put on the screen too. */
#import <Cocoa/Cocoa.h>

static NSWindow *window(NSWindowStyleMask style, NSRect r)
{
    return [[NSWindow alloc] initWithContentRect:r styleMask:style backing:NSBackingStoreBuffered defer:NO];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect vis = [[NSScreen mainScreen] visibleFrame];
        CGFloat top = NSMaxY(vis);

        NSWindow *w = window(NSWindowStyleMaskTitled, NSMakeRect(100, top - 500, 300, 200));
        [w orderFront:nil];
        [w setFrame:NSMakeRect(100, top - 150, 300, 200) display:NO];
        printf("titled, moved 50 above the top: its top is %+.0f from the screen's\n", NSMaxY(w.frame) - top);
        printf("and it kept its size: %s\n", NSEqualSizes(w.frame.size, NSMakeSize(300, 200)) ? "yes" : "no");
        [w setFrame:NSMakeRect(120, top - 400, 300, 200) display:NO];
        printf("moved down again: its top is %+.0f\n", NSMaxY(w.frame) - top);

        NSWindow *b = window(NSWindowStyleMaskBorderless, NSMakeRect(100, top - 500, 300, 200));
        [b orderFront:nil];
        [b setFrame:NSMakeRect(100, top - 150, 300, 200) display:NO];
        printf("no title bar, moved 50 above the top: its top is %+.0f\n", NSMaxY(b.frame) - top);

        NSWindow *h = window(NSWindowStyleMaskTitled, NSMakeRect(100, top - 500, 300, 200));
        [h setFrame:NSMakeRect(100, top - 150, 300, 200) display:NO];
        printf("titled but not showing: its top is %+.0f\n", NSMaxY(h.frame) - top);

        /* a sheet bigger than its window, left by the program centred on it */
        NSWindow *parent = window(NSWindowStyleMaskTitled, NSMakeRect(NSMinX(vis) + 10, top - 310, 300, 200));
        [parent orderFront:nil];
        NSWindow *sheet = window(NSWindowStyleMaskTitled, NSMakeRect(NSMinX(vis) - 140, top - 460, 600, 500));
        [parent beginSheet:sheet completionHandler:nil];
        NSRect s = sheet.frame;
        printf("a big sheet: on the screen across %s, top %s the screen's\n",
               NSMinX(s) >= NSMinX(vis) && NSMaxX(s) <= NSMaxX(vis) ? "yes" : "no",
               NSMaxY(s) <= top ? "not above" : "above");
        [parent endSheet:sheet];
    }
    return 0;
}
