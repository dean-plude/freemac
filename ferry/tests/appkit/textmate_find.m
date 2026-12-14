/* What TextMate's Find window asked of Ferry (freemac 1.403): attributed
 * alternate titles on its toggles, fields with no width of their own in a
 * grid, a status button whose title grows in a stack view, and Find All
 * results whose file is opened after its matches are added. */
#import <Cocoa/Cocoa.h>

@interface Result : NSObject
@property (copy) NSString *name;
@property (strong) NSMutableArray *kids;
@end
@implementation Result
@end

@interface Source : NSObject <NSOutlineViewDataSource>
@property (strong) NSMutableArray *files;
@end
@implementation Source
- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(Result *)item
{
    return item ? (NSInteger)[item.kids count] : (NSInteger)[self.files count];
}
- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)i ofItem:(Result *)item
{
    return item ? item.kids[(NSUInteger)i] : self.files[(NSUInteger)i];
}
- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(Result *)item { return [item.kids count] > 0; }
- (id)outlineView:(NSOutlineView *)ov objectValueForTableColumn:(NSTableColumn *)c byItem:(Result *)item
{
    return item.name;
}
@end

/* a field that sizes only its height, as TextMate's does */
@interface HeightOnly : NSTextField
@end
@implementation HeightOnly
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, 22); }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* a toggle's attributed alternate title, shown while it is on */
        NSButton *t = [NSButton buttonWithTitle:@"Off" target:nil action:nil];
        [t setButtonType:NSButtonTypeToggle];
        [t setAttributedAlternateTitle:[[NSAttributedString alloc] initWithString:@"On"]];
        printf("alternate title: %s, attributed: %s\n", [[t alternateTitle] UTF8String],
               [[[t attributedAlternateTitle] string] UTF8String]);
        [t setAlternateTitle:@"Lit"];
        printf("plain alternate title replaces it: %s\n", [[[t attributedAlternateTitle] string] UTF8String]);
        NSButtonCell *cell = [[NSButtonCell alloc] initTextCell:@"x"];
        [cell setAttributedAlternateTitle:[[NSAttributedString alloc] initWithString:@"y"]];
        printf("cell's alternate title: %s\n", [[cell alternateTitle] UTF8String]);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 300)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];

        /* a grid: label, a field with no width of its own, a button; a wide
         * view in the next row sets the field's column */
        NSTextField *label = [NSTextField labelWithString:@"Find:"];
        HeightOnly *field = [[HeightOnly alloc] initWithFrame:NSZeroRect];
        NSButton *b = [NSButton buttonWithTitle:@"Go" target:nil action:nil];
        NSView *wide = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
        NSGridView *g = [NSGridView gridViewWithViews:@[ @[ label, field, b ], @[ [NSGridCell emptyContentView], wide, [NSGridCell emptyContentView] ] ]];
        [[w contentView] addSubview:g];
        [g layoutSubtreeIfNeeded];
        [g layout];
        printf("field fills its column: %d (%g wide)\n", NSWidth([field frame]) == 300, NSWidth([field frame]));
        printf("field keeps its height: %g\n", NSHeight([field frame]));

        /* a button in a stack view: a longer title widens it */
        NSButton *status = [NSButton buttonWithTitle:@"" target:nil action:nil];
        [status setBordered:NO];
        NSStackView *sv = [NSStackView stackViewWithViews:@[ status ]];
        [sv setFrame:NSMakeRect(0, 200, 500, 20)];
        [[w contentView] addSubview:sv];
        [sv layout];
        CGFloat before = NSWidth([status frame]);
        [status setTitle:@"Found 3 results for \"count\"."];
        printf("status button widened with its title: %d\n", NSWidth([status frame]) > before + 100);

        /* Find All: the file goes in before its matches, then is opened */
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
        NSOutlineView *ov = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"c"];
        [ov addTableColumn:col];
        [ov setOutlineTableColumn:col];
        [scroll setDocumentView:ov];
        Source *src = [Source new];
        src.files = [NSMutableArray array];
        [ov setDataSource:src];
        [ov reloadData];
        Result *file = [Result new];
        file.name = @"demo.c";
        file.kids = [NSMutableArray array];
        [src.files addObject:file];
        [ov insertItemsAtIndexes:[NSIndexSet indexSetWithIndex:0] inParent:nil withAnimation:0];
        for (NSString *s in @[ @"3: int count = 0;", @"4: count += 2;", @"5: return count;" ]) {
            Result *m = [Result new];
            m.name = s;
            [file.kids addObject:m];
        }
        [ov expandItem:file];
        printf("rows after opening the file: %ld, expanded %d\n", (long)[ov numberOfRows], [ov isItemExpanded:file]);
        printf("second row: %s\n", [[[ov itemAtRow:1] name] UTF8String]);
    }
    return 0;
}
