/* SPDX-License-Identifier: GPL-3.0-or-later
 * Zooming a window that draws its own frame (freemac 1.376, Ferry 0.192.0).
 * GTK 3 on a Mac gives a window with its own header bar a borderless,
 * miniaturizable style, makes the window its own delegate, and maximizes
 * it with zoom:, choosing the frame in windowWillUseStandardFrame: (the
 * visible screen, or the frame it had before) and noting the change in
 * windowShouldZoom:toFrame:. Meld's maximize button did nothing. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

@interface OwnFrameWindow : NSWindow <NSWindowDelegate>
@property BOOL maximized;
@property NSRect before;
@property int asked;
@end

@implementation OwnFrameWindow
- (NSRect)windowWillUseStandardFrame:(NSWindow *)w defaultFrame:(NSRect)frame
{
    return self.maximized ? self.before : [[self screen] visibleFrame];
}
- (BOOL)windowShouldZoom:(NSWindow *)w toFrame:(NSRect)frame
{
    self.asked++;
    if (!self.maximized)
        self.before = [w frame];
    self.maximized = !self.maximized;
    return YES;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect start = NSMakeRect(40, 300, 760, 360);
        OwnFrameWindow *w = [[OwnFrameWindow alloc] initWithContentRect:start
                                                              styleMask:NSWindowStyleMaskBorderless |
                                                                        NSWindowStyleMaskMiniaturizable
                                                                backing:NSBackingStoreBuffered defer:NO];
        w.delegate = w;
        [w orderFront:nil];
        NSRect screen = [[w screen] visibleFrame];
        [w zoom:nil];
        printf("the window is asked: %s\n", w.asked == 1 ? "yes" : "no");
        printf("zoomed to the visible screen: %s\n", NSEqualRects(w.frame, screen) ? "yes" : "no");
        [w zoom:nil];
        printf("asked again: %s\n", w.asked == 2 ? "yes" : "no");
        printf("and back where it was: %s\n", NSEqualRects(w.frame, start) ? "yes" : "no");

        /* a titled window that can't be resized still doesn't zoom */
        NSWindow *fixed = [[NSWindow alloc] initWithContentRect:start
                                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                        backing:NSBackingStoreBuffered defer:NO];
        NSRect f = fixed.frame;
        [fixed zoom:nil];
        printf("a fixed-size titled window stays: %s\n", NSEqualRects(fixed.frame, f) ? "yes" : "no");
        [w close];
        [fixed close];
    }
    return 0;
}
