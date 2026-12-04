// SPDX-License-Identifier: GPL-3.0-or-later
// Menu bar items (NSStatusBar): two items, one with a menu and one that is
// a button, read and clicked over D-Bus by statusbar.sh, as the desktop's
// menu bar would. The button's click shows a popover from it, in a window
// of the popover's own (freemac 1.230), and closes it. A right click on it
// sends the action too, as the app asked with sendActionOn:, with a right
// click as the current event, and the app opens a menu from it for that
// click, as Ice does, in a window under the item (freemac 1.286).
#import <Cocoa/Cocoa.h>
#include <stdio.h>

@interface Opened : NSObject <NSMenuDelegate>
@end
@implementation Opened
- (void)menuWillOpen:(NSMenu *)menu
{
    NSWindow *w = nil;
    for (NSWindow *x in [NSApp windows])
        if (x.isVisible && x.level == NSPopUpMenuWindowLevel)
            w = x;
    NSRect full = [[NSScreen mainScreen] frame];
    printf("menu opens in a window under the menu bar %d, as wide as the menu with its shortcut %d\n",
           w && NSMaxY(w.frame) == NSMaxY(full) - 24, w && w.frame.size.width >= menu.size.width);
    fflush(stdout);
    NSTimer *t = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *timer) { [menu cancelTracking]; }];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}
@end

@interface Helper : NSObject <NSMenuDelegate, NSApplicationDelegate>
@property (strong) NSStatusItem *weather, *timer;
@property (strong) NSStatusItem *divider;
@property (strong) NSMenuItem *notify;
@end

@implementation Helper
- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    printf("thickness %g, vertical %d\n", [bar thickness], [bar isVertical]);

    self.weather = [bar statusItemWithLength:NSVariableStatusItemLength];
    self.weather.button.title = @"21°";
    self.weather.button.toolTip = @"Weather";
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.delegate = self;
    [menu addItemWithTitle:@"Open_Forecast" action:@selector(open:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    self.notify = [menu addItemWithTitle:@"Notify Me" action:@selector(toggle:) keyEquivalent:@""];
    self.notify.state = NSControlStateValueOn;
    [menu addItemWithTitle:@"Not Now" action:@selector(nothing:) keyEquivalent:@""];
    NSMenu *units = [[NSMenu alloc] initWithTitle:@"Units"];
    [units addItemWithTitle:@"Celsius" action:@selector(open:) keyEquivalent:@""].state = NSControlStateValueOn;
    [units addItemWithTitle:@"Fahrenheit" action:@selector(open:) keyEquivalent:@""];
    [menu addItemWithTitle:@"Units" action:NULL keyEquivalent:@""].submenu = units;
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
    for (NSMenuItem *mi in menu.itemArray)
        if (mi.action != @selector(terminate:))
            mi.target = self;
    for (NSMenuItem *mi in units.itemArray)
        mi.target = self;
    self.weather.menu = menu;

    self.timer = [bar statusItemWithLength:NSSquareStatusItemLength];
    NSImage *dot = [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [[NSColor blackColor] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 2, 2)] fill];
        return YES;
    }];
    dot.template = YES;
    self.timer.button.image = dot;
    self.timer.button.target = self;
    self.timer.button.action = @selector(clicked:);
    [self.timer.button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
    /* a divider as Ice makes one (freemac 1.317): placed second from the
     * right, and wider than any screen, so it hides what is left of it */
    [[NSUserDefaults standardUserDefaults] setObject:@1 forKey:@"NSStatusItem Preferred Position Divider"];
    self.divider = [bar statusItemWithLength:10000];
    self.divider.autosaveName = @"Divider";

    printf("items made, menu %s, timer length %g\n", self.weather.menu ? "yes" : "no", self.timer.length);
    fflush(stdout);
}
- (BOOL)validateMenuItem:(NSMenuItem *)item { return item.action != @selector(nothing:); }
- (void)menuNeedsUpdate:(NSMenu *)menu { printf("menu needs update\n"); fflush(stdout); }
- (void)open:(id)sender { printf("open: %s\n", [[sender title] UTF8String]); fflush(stdout); }
- (void)nothing:(id)sender { printf("nothing: should not be sent\n"); }
- (void)toggle:(NSMenuItem *)sender
{
    sender.state = sender.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
    printf("toggle: now %ld\n", (long)sender.state);
    fflush(stdout);
}
- (void)clicked:(id)sender
{
    if (NSApp.currentEvent.type == NSEventTypeRightMouseUp) {
        printf("right click: the timer's button %d\n", sender == self.timer.button);
        fflush(stdout);
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
        NSMenuItem *settings = [menu addItemWithTitle:@"Settings" action:@selector(open:) keyEquivalent:@","];
        settings.target = self;
        Opened *opened = [Opened new];
        menu.delegate = opened;
        self.timer.menu = menu;
        [self.timer.button performClick:nil];
        self.timer.menu = nil;
        printf("menu closed, nothing chosen\n");
        fflush(stdout);
        return;
    }
    printf("clicked: %s, left %d\n", sender == self.timer.button ? "the timer's button" : "something else",
           NSApp.currentEvent.type == NSEventTypeLeftMouseUp);
    NSPopover *popover = [[NSPopover alloc] init];
    NSViewController *vc = [[NSViewController alloc] init];
    vc.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 120)];
    popover.contentViewController = vc;
    popover.contentSize = NSMakeSize(200, 120);
    popover.behavior = NSPopoverBehaviorTransient;
    NSStatusBarButton *button = self.timer.button;
    [popover showRelativeToRect:button.bounds ofView:button preferredEdge:NSRectEdgeMinY];
    NSWindow *w = vc.view.window;
    NSRect screen = [[NSScreen mainScreen] visibleFrame], full = [[NSScreen mainScreen] frame];
    /* its top at the foot of the menu bar (24 points), which the work area
     * may not leave out (freemac 1.231) */
    printf("popover shown %d, in a window %d (%gx%g, visible %d, under the menu bar %d, centred under the click %d)\n",
           popover.shown, w != nil, w.frame.size.width, w.frame.size.height, w.isVisible,
           NSMaxY(w.frame) == fmin(NSMaxY(screen), NSMaxY(full) - 24), NSMidX(w.frame) == NSMinX(full) + 300);
    [popover performClose:nil];
    printf("popover closed %d, window visible %d\n", !popover.shown, w.isVisible);
    self.timer.visible = NO;
    fflush(stdout);
}
- (void)applicationWillTerminate:(NSNotification *)n
{
    [[NSStatusBar systemStatusBar] removeStatusItem:self.weather];
    printf("quitting\n");
    fflush(stdout);
}
@end

int main(void)
{
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        Helper *helper = [Helper new];
        app.delegate = helper;
        [app run];
    }
    return 0;
}
