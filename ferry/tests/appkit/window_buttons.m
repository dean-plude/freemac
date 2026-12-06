/* SPDX-License-Identifier: GPL-3.0-or-later
 * A window's close, minimise and zoom buttons (freemac 1.360). freemac's
 * window manager draws them, but AppFlowy, a Flutter app, asks for all
 * three as its window opens, moves them with layout constraints in their
 * title bar, and stopped when there were none. */
#import <Cocoa/Cocoa.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                            NSWindowStyleMaskMiniaturizable
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        NSButton *close = [w standardWindowButton:NSWindowCloseButton];
        NSButton *mini = [w standardWindowButton:NSWindowMiniaturizeButton];
        NSButton *zoom = [w standardWindowButton:NSWindowZoomButton];
        printf("three buttons: %s\n", close && mini && zoom ? "yes" : "no");
        printf("the same each time: %s\n", close == [w standardWindowButton:NSWindowCloseButton] ? "yes" : "no");
        printf("in one title bar: %s\n", close.superview && close.superview == zoom.superview ? "yes" : "no");
        printf("which is in another view: %s\n", close.superview.superview ? "yes" : "no");
        printf("left to right: %s\n", close.frame.origin.x < mini.frame.origin.x &&
                                              mini.frame.origin.x < zoom.frame.origin.x ? "yes" : "no");
        printf("close sends performClose: to the window: %s\n",
               close.target == w && close.action == @selector(performClose:) ? "yes" : "no");
        printf("zoom off for a window that can't resize: %s\n", zoom.enabled ? "no" : "yes");
        printf("no toolbar button: %s\n", [w standardWindowButton:NSWindowToolbarButton] == nil ? "yes" : "no");

        /* AppFlowy pins each to its title bar */
        NSView *bar = close.superview;
        close.translatesAutoresizingMaskIntoConstraints = NO;
        [bar addConstraint:[NSLayoutConstraint constraintWithItem:close attribute:NSLayoutAttributeTop
                                                        relatedBy:NSLayoutRelationEqual toItem:bar
                                                        attribute:NSLayoutAttributeTop multiplier:1 constant:14]];
        printf("constraint kept: %lu\n", (unsigned long)bar.constraints.count);
        NSTitlebarAccessoryViewController *acc = [[NSTitlebarAccessoryViewController alloc] init];
        acc.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 0, 40)];
        [w addTitlebarAccessoryViewController:acc];
        printf("accessories: %lu\n", (unsigned long)w.titlebarAccessoryViewControllers.count);

        NSWindow *plain = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered
                                                          defer:YES];
        printf("borderless has none: %s\n", [plain standardWindowButton:NSWindowCloseButton] == nil ? "yes" : "no");
        NSButton *loose = [NSWindow standardWindowButton:NSWindowZoomButton forStyleMask:NSWindowStyleMaskResizable];
        printf("one for a style: %s, enabled %s\n", loose ? "yes" : "no", loose.enabled ? "yes" : "no");
    }
    return 0;
}
