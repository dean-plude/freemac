/* SPDX-License-Identifier: GPL-3.0-or-later
 * ONLYOFFICE's window, in the parts Ferry was missing (freemac 1.380): tab
 * view items made in code come with a view to add editors to; its document
 * tabs act on the mouse going down and, drawn by a cell of their own, are
 * on once clicked; and its home button and tabs sit in the title bar, beside
 * the window's own buttons, where they are drawn and take clicks. */
#import <Cocoa/Cocoa.h>

@interface TabCell : NSButtonCell
@end
@implementation TabCell
@end

@interface Tab : NSButton
@property int fired;
@end
@implementation Tab
@end

@interface Target : NSObject
@property int hits;
- (void)hit:(id)sender;
@end
@implementation Target
- (void)hit:(id)sender { self.hits++; }
@end

@interface Strip : NSView
@property int drawn, clicked;
@end
@implementation Strip
- (void)drawRect:(NSRect)r { self.drawn++; [[NSColor redColor] set]; NSRectFill(r); }
- (void)mouseDown:(NSEvent *)e { self.clicked++; }
@end

static NSEvent *mouse(NSEventType type, NSWindow *w, NSPoint p)
{
    return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:0
                          windowNumber:[w windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:@"doc"];
        printf("item made in code has a view: %s\n", [item view] ? "yes" : "no");
        NSTabView *tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        [[item view] addSubview:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)]];
        [tabs addTabViewItem:item];
        printf("editor kept in it: %lu\n", (unsigned long)[[[item view] subviews] count]);

        Target *t = [Target new];
        NSButton *plain = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)];
        [plain setTarget:t];
        [plain setAction:@selector(hit:)];
        [plain performClick:nil];
        printf("plain push button after a click: state %ld, %d action\n", (long)[plain state], t.hits);

        NSButton *close = [[NSButton alloc] initWithFrame:NSZeroRect];
        printf("a button made in code: \"%s\"\n", [[close title] UTF8String]);
        [close setCell:[[TabCell alloc] initTextCell:@""]];
        printf("given a cell with no title: \"%s\"\n", [[close title] UTF8String]);

        Tab *tab = [[Tab alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)];
        [tab setCell:[[TabCell alloc] initTextCell:@"Document"]];
        printf("its cell's title: %s\n", [[tab title] UTF8String]);
        [tab setTarget:t];
        [tab setAction:@selector(hit:)];
        [tab performClick:nil];
        printf("tab with its own cell after a click: state %ld\n", (long)[tab state]);
        [tab performClick:nil];
        printf("after another: state %ld, %d actions\n", (long)[tab state], t.hits);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                            NSWindowStyleMaskResizable |
                                                            NSWindowStyleMaskFullSizeContentView
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        NSInteger old = [tab sendActionOn:NSEventMaskLeftMouseDown];
        printf("mask was mouse-up: %s\n", old == NSEventMaskLeftMouseUp ? "yes" : "no");
        [[w contentView] addSubview:tab];
        [tab setFrameOrigin:NSMakePoint(10, 10)];
        t.hits = 0;
        [tab mouseDown:mouse(NSEventTypeLeftMouseDown, w, NSMakePoint(20, 20))];
        printf("mouse-down tab: %d action on the press, state %ld\n", t.hits, (long)[tab state]);

        NSView *bar = [[w standardWindowButton:NSWindowCloseButton] superview];
        Strip *strip = [[Strip alloc] initWithFrame:NSMakeRect(100, 0, 200, [bar frame].size.height)];
        [bar addSubview:strip];
        [w orderFront:nil];
        [w display];
        printf("title-bar view drawn: %s, in the window: %s\n", strip.drawn ? "yes" : "no",
               [strip window] == w ? "yes" : "no");
        NSPoint top = NSMakePoint(200, [[w contentView] frame].size.height - 10);
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, top)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, top)];
        printf("title-bar view clicked: %d\n", strip.clicked);
        NSPoint below = NSMakePoint(200, 100);
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, below)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, below)];
        printf("a click below it isn't: %d\n", strip.clicked);
    }
    return 0;
}
