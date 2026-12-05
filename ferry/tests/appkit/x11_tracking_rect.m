/* SPDX-License-Identifier: GPL-3.0-or-later
 * Tracking rectangles seen by a program that reads its events from the
 * queue itself (freemac 1.342, Ferry 0.160.0). GTK's Mac backend, in
 * FontForge, takes every event from nextEventMatchingMask: and never
 * passes a mouse move on to sendEvent:; it learns which of its windows has
 * the pointer only from the entered and exited events of the tracking
 * rectangle each of its views adds. Ferry made those only inside
 * sendEvent:, so they never reached GTK, and a click on a drop-down list
 * over a dialog went to the dialog. Now they are queued ahead of the move
 * that crossed the rectangle, with its tag and user data, and sent on
 * they still reach the rectangle's owner. run.sh moves the pointer and
 * tells the program by files. */
#import <Cocoa/Cocoa.h>
#include <unistd.h>

static NSMutableString *owner_trail;
static NSTrackingRectTag tag;
static int datum = 7;

@interface Watched : NSView
@end
@implementation Watched
- (void)mouseEntered:(NSEvent *)e
{
    [owner_trail appendFormat:@"entered, %@; ", [e trackingNumber] == tag ? @"its tag" : @"another tag"];
}
- (void)mouseExited:(NSEvent *)e
{
    [owner_trail appendFormat:@"exited, %@; ", [e trackingNumber] == tag ? @"its tag" : @"another tag"];
}
@end

@interface Panel : NSWindow
@end
@implementation Panel
- (BOOL)canBecomeKeyWindow { return YES; }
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
        [NSThread sleepForTimeInterval:0.05];
    }
    return NO;
}

/* Reads the queue as GTK does, never calling sendEvent: for a move, then
 * hands the entered and exited events on, as GTK does with those it
 * doesn't take itself. */
static void drain(const char *what)
{
    NSMutableString *seen = [NSMutableString string];
    NSMutableArray *crossings = [NSMutableArray array];
    BOOL moved = NO, before_move = YES;
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:1];
    NSEvent *e;
    while ((e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES])) {
        NSEventType t = [e type];
        if (t == NSEventTypeMouseMoved)
            moved = YES;
        if (t != NSEventTypeMouseEntered && t != NSEventTypeMouseExited)
            continue;
        if ([e trackingNumber] != tag)
            continue;   /* the window's own exit */
        if (moved)
            before_move = NO;
        [seen appendFormat:@"%s, user data %s; ", t == NSEventTypeMouseEntered ? "entered" : "exited",
                           [e userData] == &datum ? "kept" : "lost"];
        [crossings addObject:e];
    }
    printf("%s: %s", what, [seen length] ? [seen UTF8String] : "nothing; ");
    if ([seen length] && moved)
        printf("ahead of the move: %s", before_move ? "yes" : "no");
    printf("\n");
    [owner_trail setString:@""];
    for (NSEvent *c in crossings)
        [NSApp sendEvent:c];
    printf("  sent on, the owner got: %s\n", [owner_trail length] ? [owner_trail UTF8String] : "nothing");
    fflush(stdout);
}

int main(void)
{
    @autoreleasepool {
        owner_trail = [NSMutableString string];
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp activateIgnoringOtherApps:YES];
        [NSApp finishLaunching];
        NSRect screen = [[NSScreen mainScreen] frame];
        /* its top left at 100,100 from the screen's top left, 400 by 300 */
        Panel *w = [[Panel alloc] initWithContentRect:NSMakeRect(100, NSMaxY(screen) - 400, 400, 300)
                                            styleMask:NSWindowStyleMaskBorderless
                                              backing:NSBackingStoreBuffered defer:NO];
        w.backgroundColor = [NSColor whiteColor];
        /* the rectangle: 150,250 to 250,350 on the screen */
        Watched *v = [[Watched alloc] initWithFrame:NSMakeRect(50, 50, 100, 100)];
        [[w contentView] addSubview:v];
        [w makeKeyAndOrderFront:nil];
        tag = [v addTrackingRect:[v bounds] owner:v userData:&datum assumeInside:NO];
        spin(1);
        printf("shown\n");
        fflush(stdout);
        if (!wait_for(@"in_rect"))
            printf("the pointer never went into the rectangle\n");
        drain("into the rectangle");
        if (!wait_for(@"beside_rect"))
            printf("the pointer never left the rectangle\n");
        drain("out of it, still in the window");
        if (!wait_for(@"back_in"))
            printf("the pointer never went back\n");
        drain("back in");
        if (!wait_for(@"on_desktop"))
            printf("the pointer never went to the desktop\n");
        drain("out of the window from inside it");
        if (!wait_for(@"in_again"))
            printf("the pointer never came back\n");
        [v removeTrackingRect:tag];
        drain("in again, the rectangle removed");
    }
    return 0;
}
