/* SPDX-License-Identifier: GPL-3.0-or-later
 * A pop-up that opens under the pointer, where the keyboard focus follows
 * the pointer: an X display with no window manager (freemac 1.339, Ferry
 * 0.157.0: Qt's combo box lists in Avidemux closed the moment they opened,
 * since the list's window took the focus from the window under it, which
 * then lost key, and Qt closes its pop-ups when that happens). A window
 * that can't become key and holds the pointer leaves the key window key.
 * Since freemac 1.383 such a window is never focused, so the X focus stays
 * where the window that was presented put it, and the pointer going to the
 * desktop leaves the window key: before, the list had taken the focus and
 * given it back to no window, which then followed the pointer.
 * run.sh moves the pointer and tells the program by files. */
#import <Cocoa/Cocoa.h>
#include <unistd.h>

@interface Keyless : NSWindow
@end
@implementation Keyless
- (BOOL)canBecomeKeyWindow { return NO; }
@end

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static BOOL wait_for(NSString *name)
{
    NSString *path = [[[[NSProcessInfo processInfo] environment] objectForKey:@"FERRY_TEST_DATA"]
        stringByAppendingPathComponent:name];
    for (int i = 0; i < 200; i++) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:path])
            return YES;
        spin(0.05);
    }
    return NO;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp activateIgnoringOtherApps:YES];
        NSRect screen = [[NSScreen mainScreen] frame];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, NSMaxY(screen) - 400, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        w.title = @"Main";
        [w makeKeyAndOrderFront:nil];
        if (!wait_for(@"in_window"))
            printf("the pointer never went into the window\n");
        spin(1);
        printf("pointer in the window: window key %d\n", w.isKeyWindow);
        /* a list that opens over the window, under the pointer, as Qt's
         * combo box opens one under the click: its top left at 250,200
         * from the screen's top left */
        Keyless *list = [[Keyless alloc] initWithContentRect:NSMakeRect(250, NSMaxY(screen) - 350, 160, 150)
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered defer:NO];
        list.level = NSPopUpMenuWindowLevel;
        list.backgroundColor = [NSColor whiteColor];
        [list orderFront:nil];
        spin(1);
        printf("list open under the pointer: window key %d, list shown %d, list key %d\n", w.isKeyWindow,
               list.isVisible, list.isKeyWindow);
        [list orderOut:nil];
        spin(1);
        printf("list closed: window key %d\n", w.isKeyWindow);
        fflush(stdout);
        if (!wait_for(@"on_desktop"))
            printf("the pointer never went to the desktop\n");
        spin(1);
        printf("pointer on the desktop: window key %d\n", w.isKeyWindow);
    }
    return 0;
}
