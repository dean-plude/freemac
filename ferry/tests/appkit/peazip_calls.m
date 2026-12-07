/* What PeaZip asks of the system (freemac 1.384), through Lazarus's Cocoa
 * widgets: the app bundle's principal class when Info.plist names none
 * (Nil, so Lazarus uses its own application class), a window whose content
 * is a scroll view with a document that grows with it, a double click on a
 * name in a selected table row (it goes to the table, which opens the row),
 * and a collection view that is sent -initWithFrame: a second time after
 * its item class was registered. */
#import <Cocoa/Cocoa.h>

@interface NSResponder (FirstResponderCheck)
- (BOOL)validateProposedFirstResponder:(NSResponder *)responder forEvent:(NSEvent *)event;
@end

@interface Helper : NSObject
@end
@implementation Helper
@end

@interface List : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end
@implementation List
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 2; }
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 17)];
    [f setStringValue:row ? @"sub" : @"src"];
    [f setBezeled:NO];
    return f;
}
@end

static NSEvent *click(NSWindow *w, NSInteger count)
{
    return [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(10, 10) modifierFlags:0
                             timestamp:0 windowNumber:[w windowNumber] context:nil eventNumber:0
                            clickCount:count pressure:1];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        printf("principal class without NSPrincipalClass: %s\n",
               [[NSBundle mainBundle] principalClass] ? "a class" : "Nil");

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 161)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSScrollView *content = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 560, 161)];
        NSView *doc = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 560, 161)];
        [doc setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable | NSViewMaxXMargin | NSViewMinYMargin];
        [content setDocumentView:doc];
        [w setContentView:content];
        [w setContentSize:NSMakeSize(640, 161)];
        printf("window content grown to 640: document %g x %g\n", [doc frame].size.width, [doc frame].size.height);

        NSScrollView *panel = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        NSView *inner = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        [inner setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [panel setDocumentView:inner];
        [doc addSubview:panel];
        [panel setFrameSize:NSMakeSize(150, 80)];
        printf("a scrolling panel inside it: its document stays %g x %g\n", [inner frame].size.width,
               [inner frame].size.height);

        List *list = [List new];
        NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        NSTableView *t = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        [t addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"name"]];
        [t setDataSource:list];
        [t setDelegate:list];
        [sv setDocumentView:t];
        [doc addSubview:sv];
        [t reloadData];
        [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        NSView *name = [t viewAtColumn:0 row:0 makeIfNecessary:YES];
        printf("one click on the selected row's name: it %s\n",
               [t validateProposedFirstResponder:name forEvent:click(w, 1)] ? "takes it" : "goes to the table");
        printf("a double click on it: it %s\n",
               [t validateProposedFirstResponder:name forEvent:click(w, 2)] ? "takes it" : "goes to the table");

        NSCollectionView *cv = [NSCollectionView new];
        [cv registerClass:[NSCollectionViewItem class] forItemWithIdentifier:@"Cell"];
        cv = [cv initWithFrame:NSMakeRect(0, 0, 300, 200)];
        NSCollectionViewItem *item = [cv makeItemWithIdentifier:@"Cell"
                                                   forIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
        printf("an item after a second initWithFrame: %s\n", item ? "made" : "none");
    }
    return 0;
}
