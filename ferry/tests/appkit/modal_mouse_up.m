/* SPDX-License-Identifier: GPL-3.0-or-later
 * A modal session lets through the release of a mouse button pressed in
 * another window before the modal window came up, so that window's view
 * sees the press end, and keeps that window's other events from it
 * (freemac 1.332, Ferry 0.150.0: Scribus opens its Get Image dialog on a
 * double-click's second press; Qt, never told the button went up, took the
 * next right click for a drag and showed no menu). */
#import <Cocoa/Cocoa.h>

@interface Seen : NSWindow
@property (strong) NSMutableArray *got;
@end
@implementation Seen
- (void)sendEvent:(NSEvent *)e
{
    switch ([e type]) {
    case NSEventTypeLeftMouseDown: [self.got addObject:@"left down"]; break;
    case NSEventTypeLeftMouseUp: [self.got addObject:@"left up"]; break;
    case NSEventTypeRightMouseDown: [self.got addObject:@"right down"]; break;
    case NSEventTypeRightMouseUp: [self.got addObject:@"right up"]; break;
    case NSEventTypeKeyDown: [self.got addObject:@"key down"]; break;
    default: break;
    }
}
@end

static NSEvent *mouse(NSEventType t, NSWindow *w)
{
    return [NSEvent mouseEventWithType:t location:NSMakePoint(10, 10) modifierFlags:0 timestamp:0
                          windowNumber:[w windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Seen *main = [[Seen alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                               backing:NSBackingStoreBuffered defer:NO];
        main.got = [NSMutableArray array];
        Seen *panel = [[Seen alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
        panel.got = [NSMutableArray array];
        NSModalSession session = [NSApp beginModalSessionForWindow:panel];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDown, main) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, main) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeRightMouseDown, main) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeRightMouseUp, main) atStart:NO];
        [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                      windowNumber:[main windowNumber] context:nil characters:@"a"
                     charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0] atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDown, panel) atStart:NO];
        for (int i = 0; i < 10; i++)
            [NSApp runModalSession:session];
        [NSApp endModalSession:session];
        printf("the other window got: %s\n", [[main.got componentsJoinedByString:@", "] UTF8String]);
        printf("the modal window got: %s\n", [[panel.got componentsJoinedByString:@", "] UTF8String]);
    }
    return 0;
}
