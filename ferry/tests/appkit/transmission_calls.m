/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Transmission 4's windows ask of AppKit and Foundation (freemac 1.275,
 * Ferry 0.98.0): the symbols its toolbar, status bar and inspector draw,
 * the standard image names it uses (share, Quick Look), a toolbar item's
 * image given to its button, a notification queue that coalesces, a table
 * of full-width cells whose buttons are tracked, the secure coding of
 * colours and fonts, Time Machine's exclusions and getmntinfo; and menus
 * taller than their window, which scroll, with submenus. */
#import <Cocoa/Cocoa.h>
#import <CoreServices/CoreServices.h>
#include <sys/mount.h>

@interface NSWindow (FerryPeek)
- (NSView *)_overlayView;
@end
@interface NSView (FerryMenuPeek)
- (NSMenu *)menu;
- (NSInteger)highlightedIndex;
- (NSRect)menuRect;
- (NSRect)rectOfItemAtIndex:(NSInteger)index;
@end

static NSPoint mid(NSRect r) { return NSMakePoint(NSMidX(r), NSMidY(r)); }
static NSEvent *mouse(NSEventType type, NSWindow *w, NSPoint p)
{
    return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:0 windowNumber:[w windowNumber]
                               context:nil eventNumber:0 clickCount:1 pressure:1];
}
static void key(NSWindow *w, unichar c)
{
    NSString *s = [NSString stringWithFormat:@"%C", c];
    [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                              windowNumber:[w windowNumber] context:nil characters:s charactersIgnoringModifiers:s
                                 isARepeat:NO keyCode:0]];
}

@interface Log : NSObject
@property (strong) NSMutableArray *lines;
@end
@implementation Log
- (instancetype)init
{
    if ((self = [super init]))
        _lines = [NSMutableArray array];
    return self;
}
- (void)chose:(NSMenuItem *)item { [_lines addObject:[@"chose " stringByAppendingString:item.title]]; }
- (void)note:(NSNotification *)n { [_lines addObject:n.name]; }
- (void)dump:(const char *)what
{
    printf("%s: %s\n", what, [[_lines componentsJoinedByString:@", "] UTF8String]);
    [_lines removeAllObjects];
}
@end

/* a cell like Transmission's torrent cell: a button inside it is tracked */
@interface RowCell : NSCell
@property (weak) Log *log;
@end
@implementation RowCell
+ (BOOL)prefersTrackingUntilMouseUp { return YES; }
- (NSCellHitResult)hitTestForEvent:(NSEvent *)e inRect:(NSRect)r ofView:(NSView *)v
{
    return NSCellHitContentArea | NSCellHitTrackableArea;
}
- (BOOL)trackMouse:(NSEvent *)e inRect:(NSRect)r ofView:(NSView *)v untilMouseUp:(BOOL)flag
{
    [self.log.lines addObject:[NSString stringWithFormat:@"tracked %@ in %.0fx%.0f until up %d", self.objectValue,
                                                         r.size.width, r.size.height, flag]];
    return YES;
}
@end

@interface Rows : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property (strong) RowCell *cell;
@property (strong) NSMutableArray *shown;
@end
@implementation Rows
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 3; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return [NSString stringWithFormat:@"torrent %ld", (long)row];
}
- (NSCell *)tableView:(NSTableView *)t dataCellForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return c ? nil : self.cell;
}
- (void)tableView:(NSTableView *)t willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    if (!c)
        [self.shown addObject:[cell objectValue]];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Log *log = [Log new];

        /* ---- symbols and standard images ---- */
        const char *names[] = {"pause.circle.fill", "arrow.clockwise.circle.fill", "arrow.up.arrow.down", "doc.badge.plus",
                               "doc.on.doc", "globe", "network", "lock", "lock.fill", "person.2", "speedometer",
                               "antenna.radiowaves.left.and.right", "tag", "nosign", "key", "display", "cloud",
                               "square.grid.3x3.fill.square", "no.such.symbol"};
        int drawn = 0;
        for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
            NSImage *im = [NSImage imageWithSystemSymbolName:@(names[i]) accessibilityDescription:nil];
            if (im && im.size.width > 0 && im.isTemplate)
                drawn++;
        }
        printf("symbols drawn: %d of %zu (an unknown name gets a stand-in)\n", drawn, sizeof names / sizeof *names);
        NSString *standard[] = {NSImageNameShareTemplate, NSImageNameQuickLookTemplate, NSImageNameMultipleDocuments,
                                NSImageNameTrashFull, NSImageNameHomeTemplate};
        for (int i = 0; i < 5; i++)
            printf("%s: %s\n", [standard[i] UTF8String], [NSImage imageNamed:standard[i]] ? "an image" : "none");

        /* ---- a toolbar item's image goes to its button ---- */
        NSImage *share = [NSImage imageNamed:NSImageNameShareTemplate];
        NSToolbarItem *ti = [[NSToolbarItem alloc] initWithItemIdentifier:@"share"];
        NSButton *b = [NSButton buttonWithTitle:@"Button" target:nil action:NULL];
        ti.view = b;
        ti.image = share;
        printf("image set after the view: the button's %s, title shown %d\n", b.image == share ? "is it" : "isn't",
               b.imagePosition != NSImageOnly);
        NSToolbarItem *ti2 = [[NSToolbarItem alloc] initWithItemIdentifier:@"look"];
        NSButton *b2 = [NSButton buttonWithTitle:@"Button" target:nil action:NULL];
        ti2.image = share;
        ti2.view = b2;
        printf("view set after the image: the button's %s\n", b2.image == share ? "is it" : "isn't");

        /* ---- a notification queue ---- */
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:log selector:@selector(note:) name:@"UpdateQueue" object:nil];
        [nc addObserver:log selector:@selector(note:) name:@"Now" object:nil];
        NSNotificationQueue *q = [NSNotificationQueue defaultQueue];
        printf("default queue: the same each time %d\n", q == [NSNotificationQueue defaultQueue]);
        for (int i = 0; i < 3; i++)
            [q enqueueNotification:[NSNotification notificationWithName:@"UpdateQueue" object:nil]
                      postingStyle:NSPostASAP];
        [q enqueueNotification:[NSNotification notificationWithName:@"Now" object:nil] postingStyle:NSPostNow];
        [log dump:"before the run loop"];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        [log dump:"after it (three coalesced into one)"];
        [q enqueueNotification:[NSNotification notificationWithName:@"UpdateQueue" object:nil]
                  postingStyle:NSPostWhenIdle];
        [q dequeueNotificationsMatching:[NSNotification notificationWithName:@"UpdateQueue" object:nil]
                           coalesceMask:NSNotificationCoalescingOnName];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        [log dump:"dequeued before posting"];

        /* ---- full-width cells ---- */
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 150)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 150)];
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"name"];
        col.width = 280;
        [table addTableColumn:col];
        table.rowHeight = 40;
        Rows *rows = [Rows new];
        rows.cell = [RowCell new];
        rows.cell.log = log;
        rows.shown = [NSMutableArray array];
        table.dataSource = rows;
        table.delegate = rows;
        [w.contentView addSubview:table];
        [table reloadData];
        NSCell *c = [table preparedCellAtColumn:-1 row:1];
        NSRect f = [table frameOfCellAtColumn:-1 row:1];
        printf("full-width cell: %s, \"%s\", frame %.0f wide, rows' height %.0f\n",
               c == rows.cell ? "the delegate's" : "another", [[c objectValue] UTF8String], f.size.width,
               [table rectOfRow:1].size.height);
        [table displayRectIgnoringOpacity:table.bounds inContext:[NSGraphicsContext currentContext]];
        [table display];
        printf("drawn: %s\n", [[rows.shown componentsJoinedByString:@", "] UTF8String]);
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        NSPoint inRow = [table convertPoint:mid([table rectOfRow:2]) toView:nil];
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, inRow)];
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, inRow)];
        [log dump:"a click in row 2"];
        printf("selection after it: %ld (unchanged)\n", (long)table.selectedRow);

        /* ---- secure coding ---- */
        printf("secure coding: colour %d, font %d, image %d, shadow %d, paragraph style %d\n",
               [NSColor supportsSecureCoding], [NSFont supportsSecureCoding], [NSImage supportsSecureCoding],
               [NSShadow supportsSecureCoding], [NSParagraphStyle supportsSecureCoding]);
        NSData *d = [NSKeyedArchiver archivedDataWithRootObject:[NSColor colorWithRed:1 green:0.5 blue:0 alpha:1]
                                          requiringSecureCoding:YES
                                                          error:nil];
        NSColor *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class] fromData:d error:nil];
        printf("a colour back from a secure archive: %s\n", back ? "yes" : "no");

        /* ---- Time Machine and the mounted volumes ---- */
        CFURLRef url = (__bridge CFURLRef)[NSURL fileURLWithPath:@"/tmp"];
        Boolean byPath = 1;
        printf("excluded from backups: set %d, is %d\n", (int)CSBackupSetItemExcluded(url, true, false),
               (int)CSBackupIsItemExcluded(url, &byPath));
        struct statfs *mounts = NULL;
        int n = getmntinfo(&mounts, MNT_NOWAIT);
        int root = 0;
        for (int i = 0; i < n; i++)
            if (!strcmp(mounts[i].f_mntonname, "/"))
                root = 1;
        printf("getmntinfo: some volumes %d, the root among them %d\n", n > 0, root);

        /* ---- a menu taller than its window scrolls; submenus ---- */
        NSWindow *small = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 200)
                                                      styleMask:NSWindowStyleMaskTitled
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
        NSPopUpButton *pull = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(10, 160, 120, 25) pullsDown:YES];
        [pull addItemWithTitle:@"Actions"];
        NSMenu *group = [[NSMenu alloc] initWithTitle:@"Group"];
        for (NSString *t in @[ @"None", @"Red", @"Green" ])
            [[group addItemWithTitle:t action:@selector(chose:) keyEquivalent:@""] setTarget:log];
        NSMenuItem *groupItem = [[NSMenuItem alloc] initWithTitle:@"Group" action:NULL keyEquivalent:@""];
        groupItem.submenu = group;
        [pull.menu addItem:groupItem];
        for (int i = 1; i <= 20; i++)
            [[pull.menu addItemWithTitle:[NSString stringWithFormat:@"Item %d", i] action:@selector(chose:)
                           keyEquivalent:@""] setTarget:log];
        [small.contentView addSubview:pull];
        [pull performClick:nil];
        NSView *ov = [small _overlayView];
        NSRect mr = [ov menuRect];
        printf("open: %s, as tall as the window %d\n", [NSStringFromClass([ov class]) UTF8String],
               mr.size.height == [ov bounds].size.height);
        printf("last item shown %d\n", NSIntersectsRect([ov rectOfItemAtIndex:21], mr));
        for (int i = 0; i < 21; i++)
            key(small, NSDownArrowFunctionKey);
        NSRect last = [ov rectOfItemAtIndex:21];
        printf("down to %ld: its row inside the menu %d\n", (long)[ov highlightedIndex],
               NSContainsRect(mr, last));
        for (int i = 0; i < 21; i++)
            key(small, NSUpArrowFunctionKey);
        printf("back up to %ld, the submenu's item\n", (long)[ov highlightedIndex]);
        key(small, NSRightArrowFunctionKey);
        NSView *sub = [[ov subviews] firstObject];
        printf("right arrow: a submenu open %d, its menu \"%s\", highlighted %ld\n", sub != nil,
               [[[sub menu] title] UTF8String], (long)[sub highlightedIndex]);
        key(small, NSDownArrowFunctionKey);
        key(small, NSLeftArrowFunctionKey);
        printf("left arrow: submenu open %d, still on %ld\n", [[ov subviews] count] > 0, (long)[ov highlightedIndex]);
        /* the mouse: resting on Group opens its submenu, and a click there chooses */
        [small sendEvent:mouse(NSEventTypeMouseMoved, small, mid([ov rectOfItemAtIndex:1]))];
        sub = [[ov subviews] firstObject];
        NSRect red = [sub rectOfItemAtIndex:1];
        printf("mouse on Group: submenu open %d, beside the menu %d\n", sub != nil,
               NSMinX([sub menuRect]) >= NSMaxX(mr) - 10 || NSMaxX([sub menuRect]) <= NSMinX(mr) + 10);
        [small sendEvent:mouse(NSEventTypeMouseMoved, small, mid(red))];
        [small sendEvent:mouse(NSEventTypeLeftMouseDown, small, mid(red))];
        [small sendEvent:mouse(NSEventTypeLeftMouseUp, small, mid(red))];
        printf("after a click on Red: open %d\n", [small _overlayView] != nil);
        [log dump:"sent"];
    }
    return 0;
}
