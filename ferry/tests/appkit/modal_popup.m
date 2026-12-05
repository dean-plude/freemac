/* SPDX-License-Identifier: GPL-3.0-or-later
 * A pop-up shown while a window runs modal (freemac 1.338, Ferry 0.156.0:
 * the device menus in Mumble's audio wizard, Qt pop-ups in windows of
 * their own). A window at a higher level than the modal window, like a
 * menu, shows above it, where a window at its level or below goes under
 * it; and a window that says it works when modal gets its clicks and,
 * when it is the key window, its keys, which the modal session keeps
 * from the app's other windows (a key typed before it is the key window
 * goes to the wizard, the key window then). */
#import <Cocoa/Cocoa.h>

@interface Seen : NSWindow
@property (strong) NSMutableArray *got;
@property BOOL works;
@end
@implementation Seen
- (void)sendEvent:(NSEvent *)e
{
    switch ([e type]) {
    case NSEventTypeLeftMouseDown: [self.got addObject:@"left down"]; break;
    case NSEventTypeLeftMouseUp: [self.got addObject:@"left up"]; break;
    case NSEventTypeKeyDown: [self.got addObject:@"key down"]; break;
    default: break;
    }
}
- (BOOL)worksWhenModal { return self.works; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static Seen *window(NSString *title, NSWindowStyleMask style)
{
    Seen *w = [[Seen alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100) styleMask:style
                                        backing:NSBackingStoreBuffered defer:NO];
    w.title = title;
    w.got = [NSMutableArray array];
    return w;
}

static NSEvent *mouse(NSEventType t, NSWindow *w)
{
    return [NSEvent mouseEventWithType:t location:NSMakePoint(10, 10) modifierFlags:0 timestamp:0
                          windowNumber:[w windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1];
}

static NSEvent *key(NSWindow *w)
{
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                        windowNumber:[w windowNumber] context:nil characters:@"a" charactersIgnoringModifiers:@"a"
                           isARepeat:NO keyCode:0];
}

static void order(const char *when, NSArray *mine)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSWindow *w in [NSApp orderedWindows])
        if ([mine containsObject:w])
            [names addObject:w.title];
    printf("%s, front to back: %s\n", when, [[names componentsJoinedByString:@", "] UTF8String]);
}

static void run(NSModalSession session)
{
    for (int i = 0; i < 10; i++)
        [NSApp runModalSession:session];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Seen *main = window(@"main", NSWindowStyleMaskTitled);
        Seen *panel = window(@"wizard", NSWindowStyleMaskTitled);
        Seen *menu = window(@"menu", NSWindowStyleMaskBorderless);
        menu.level = NSPopUpMenuWindowLevel;
        menu.works = YES;
        Seen *later = window(@"window opened later", NSWindowStyleMaskTitled);
        NSArray *mine = @[ main, panel, menu, later ];
        [main makeKeyAndOrderFront:nil];
        NSModalSession session = [NSApp beginModalSessionForWindow:panel];
        run(session);
        [menu orderFront:nil];
        [later orderFront:nil];
        run(session);
        order("with a menu over the wizard", mine);

        [NSApp postEvent:mouse(NSEventTypeLeftMouseDown, menu) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, menu) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDown, later) atStart:NO];
        [NSApp postEvent:key(menu) atStart:NO];
        run(session);
        [menu makeKeyWindow];
        run(session);
        [NSApp postEvent:key(menu) atStart:NO];
        [NSApp postEvent:key(later) atStart:NO];
        run(session);
        [NSApp endModalSession:session];
        printf("the menu got: %s\n", [[menu.got componentsJoinedByString:@", "] UTF8String]);
        printf("the window opened later got: %s\n",
               later.got.count ? [[later.got componentsJoinedByString:@", "] UTF8String] : "nothing");
        printf("the wizard got: %s\n",
               panel.got.count ? [[panel.got componentsJoinedByString:@", "] UTF8String] : "nothing");
    }
    return 0;
}
