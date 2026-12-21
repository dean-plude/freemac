/* SPDX-License-Identifier: GPL-3.0-or-later
 * The user (or the compositor) resizes a window (freemac 1.443, Ferry
 * 0.258.0, Inkscape). As on a Mac the window's top left corner stays where
 * it is, so the frame's origin moves by what the height changed, and the
 * program gets an event after its windowDidResize:, so a loop waiting for
 * the next event goes round: GTK's Mac windows lay themselves out again
 * only then. Ferry's window hears of such a resize from GTK in
 * _allocated:, which is called here as GTK would. A frame the program sets
 * itself posts no such event. */
#import <Cocoa/Cocoa.h>
#import <objc/message.h>

@interface Watcher : NSObject <NSWindowDelegate>
@property int resized, moved;
@end
@implementation Watcher
- (void)windowDidResize:(NSNotification *)n { self.resized++; }
- (void)windowDidMove:(NSNotification *)n { self.moved++; }
@end

static int window_events(NSWindow *w)
{
    int found = 0;
    for (;;) {
        NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]
                                           inMode:NSDefaultRunLoopMode dequeue:YES];
        if (!e)
            break;
        if (e.type == NSEventTypeAppKitDefined && e.subtype == NSEventSubtypeWindowMoved && e.window == w)
            found++;
        [NSApp sendEvent:e];
    }
    return found;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect vis = [[NSScreen mainScreen] visibleFrame];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(NSMinX(vis) + 40, NSMaxY(vis) - 300, 400, 250)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        Watcher *d = [Watcher new];
        w.delegate = d;
        SEL allocated = sel_registerName("_allocated:");
        if (![w respondsToSelector:allocated]) {
            printf("no _allocated: here\n");
            return 1;
        }
        CGFloat top = NSMaxY(w.frame), left = NSMinX(w.frame);

        /* taller and wider, as dragged by its bottom right corner */
        ((void (*)(id, SEL, NSSize))objc_msgSend)(w, allocated, NSMakeSize(640, 480));
        printf("resized by the user: %.0f x %.0f\n", w.frame.size.width, w.frame.size.height);
        printf("its top left stayed: %s\n", NSMaxY(w.frame) == top && NSMinX(w.frame) == left ? "yes" : "no");
        printf("windowDidResize: %d, windowDidMove: %d\n", d.resized, d.moved);
        printf("an event for the window follows: %s\n", window_events(w) ? "yes" : "no");

        /* smaller again */
        d.resized = 0;
        ((void (*)(id, SEL, NSSize))objc_msgSend)(w, allocated, NSMakeSize(300, 200));
        printf("made smaller: %.0f x %.0f, top left stayed: %s, windowDidResize: %d, an event: %s\n", w.frame.size.width,
               w.frame.size.height, NSMaxY(w.frame) == top && NSMinX(w.frame) == left ? "yes" : "no", d.resized,
               window_events(w) ? "yes" : "no");

        /* the same size told again changes nothing */
        d.resized = 0;
        ((void (*)(id, SEL, NSSize))objc_msgSend)(w, allocated, NSMakeSize(300, 200));
        printf("the same size again: windowDidResize: %d, an event: %s\n", d.resized, window_events(w) ? "yes" : "no");

        /* a frame the program sets: its origin is the one it gave */
        d.resized = 0;
        [w setFrame:NSMakeRect(left + 10, top - 400, 500, 350) display:NO];
        printf("set by the program: %.0f x %.0f at %+.0f,%+.0f, windowDidResize: %d\n", w.frame.size.width,
               w.frame.size.height, NSMinX(w.frame) - left, NSMinY(w.frame) - top, d.resized);
    }
    return 0;
}
