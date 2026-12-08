/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSBrowser, the column browser (freemac 1.400), with no display: a
 * delegate that gives items (a small folder tree) and one that gives rows
 * and fills NSBrowserCells; loading column zero, choosing a folder opening
 * its children in the next column and choosing something else closing it;
 * the path and setPath:, index paths, the chosen cell and its leaf flag;
 * clicks with the action and double action and the clicked row; left and
 * right arrows moving between columns; reloading a column; titles; and
 * drawing the browser into a picture. */
#import <Cocoa/Cocoa.h>

static NSEvent *mouse(NSEventType type, NSWindow *w, NSView *v, NSPoint p, NSInteger clicks)
{
    return [NSEvent mouseEventWithType:type location:[v convertPoint:p toView:nil] modifierFlags:0 timestamp:0
                          windowNumber:[w windowNumber] context:nil eventNumber:0 clickCount:clicks pressure:1];
}
static void click(NSWindow *w, NSView *v, NSPoint p, NSInteger clicks)
{
    [w sendEvent:mouse(NSEventTypeLeftMouseDown, w, v, p, clicks)];
    [w sendEvent:mouse(NSEventTypeLeftMouseUp, w, v, p, clicks)];
}
static void key(NSWindow *w, unichar c)
{
    NSString *s = [NSString stringWithFormat:@"%C", c];
    [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                              windowNumber:[w windowNumber] context:nil characters:s charactersIgnoringModifiers:s
                                 isARepeat:NO keyCode:0]];
}
static NSPoint mid(NSRect r) { return NSMakePoint(NSMidX(r), NSMidY(r)); }

/* ---- a folder tree given by items ---- */

@interface Node : NSObject
@property (copy) NSString *name;
@property (retain) NSArray *children;   /* nil: a file */
@end
@implementation Node
+ (Node *)name:(NSString *)n children:(NSArray *)c
{
    Node *x = [[[Node alloc] init] autorelease];
    x.name = n;
    x.children = c;
    return x;
}
@end

@interface Tree : NSObject <NSBrowserDelegate>
@property (retain) Node *root;
@property int lastChanges, actions, doubles;
@end
@implementation Tree
- (id)rootItemForBrowser:(NSBrowser *)b { return self.root; }
- (NSInteger)browser:(NSBrowser *)b numberOfChildrenOfItem:(id)item { return [[item children] count]; }
- (id)browser:(NSBrowser *)b child:(NSInteger)i ofItem:(id)item { return [[item children] objectAtIndex:i]; }
- (BOOL)browser:(NSBrowser *)b isLeafItem:(id)item { return [item children] == nil; }
- (id)browser:(NSBrowser *)b objectValueForItem:(id)item { return [item name]; }
- (void)browser:(NSBrowser *)b didChangeLastColumn:(NSInteger)old toColumn:(NSInteger)col { self.lastChanges++; }
- (void)act:(id)sender { self.actions++; }
- (void)twice:(id)sender { self.doubles++; }
@end

/* ---- rows filled into cells: each column lists "<column>-<row>", rows 0 and 1 are folders ---- */

@interface Rows : NSObject <NSBrowserDelegate>
@property int fills;
@end
@implementation Rows
- (NSInteger)browser:(NSBrowser *)b numberOfRowsInColumn:(NSInteger)col { return col < 2 ? 3 : 2; }
- (void)browser:(NSBrowser *)b willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)col
{
    self.fills++;
    [cell setStringValue:[NSString stringWithFormat:@"%ld-%ld", (long)col, (long)row]];
    [cell setLeaf:col >= 2 || row == 2];
}
- (NSString *)browser:(NSBrowser *)b titleOfColumn:(NSInteger)col
{
    return [NSString stringWithFormat:@"Column %ld", (long)col];
}
@end

static void show(NSBrowser *b)
{
    printf("  columns %ld, chosen column %ld, path %s\n", (long)([b lastColumn] + 1), (long)[b selectedColumn],
           [[b path] UTF8String]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 480, 240)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Tree *tree = [[Tree alloc] init];
        tree.root = [Node name:@"" children:@[
            [Node name:@"Apps" children:@[ [Node name:@"Mail" children:nil], [Node name:@"Notes" children:nil] ]],
            [Node name:@"Documents" children:@[
                [Node name:@"Work" children:@[ [Node name:@"plan.txt" children:nil] ]],
                [Node name:@"Empty" children:@[]], [Node name:@"todo.txt" children:nil]
            ]],
            [Node name:@"readme.txt" children:nil]
        ]];

        printf("items:\n");
        NSBrowser *b = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 480, 240)];
        printf("  a new browser: loaded %d, separator %s, cell %s, min width %.0f, max columns %ld\n", [b isLoaded],
               [[b pathSeparator] UTF8String], class_getName([[b cellPrototype] class]), [b minColumnWidth],
               (long)[b maxVisibleColumns]);
        [b setDelegate:tree];
        [b setTarget:tree];
        [b setAction:@selector(act:)];
        [b setDoubleAction:@selector(twice:)];
        [[w contentView] addSubview:b];
        printf("  put in a window: loaded %d\n", [b isLoaded]);
        show(b);
        printf("  column 0 width %.0f, column 1 at x %.0f\n", [b widthOfColumn:0], [b frameOfColumn:1].origin.x);

        [b selectRow:1 inColumn:0];
        printf("chose Documents:\n");
        show(b);
        printf("  parent of column 1 is %s, item at 1,0 %s\n", [[[b parentForItemsInColumn:1] name] UTF8String],
               [[[b itemAtRow:0 inColumn:1] name] UTF8String]);
        [b selectRow:0 inColumn:1];
        printf("chose Work:\n");
        show(b);
        NSBrowserCell *cell = [b selectedCell];
        printf("  chosen cell %s, leaf %d; cell at 2,0 %s leaf %d\n", [[cell stringValue] UTF8String], [cell isLeaf],
               [[[b loadedCellAtRow:0 column:2] stringValue] UTF8String], [[b loadedCellAtRow:0 column:2] isLeaf]);
        NSIndexPath *ip = [b selectionIndexPath];
        printf("  index path length %lu: %lu.%lu\n", (unsigned long)[ip length], (unsigned long)[ip indexAtPosition:0],
               (unsigned long)[ip indexAtPosition:1]);
        [b selectRow:2 inColumn:1];
        printf("chose todo.txt, a file:\n");
        show(b);
        [b selectRow:1 inColumn:1];
        printf("chose Empty, a folder with nothing in it:\n");
        show(b);
        [b selectRow:2 inColumn:0];
        printf("chose readme.txt at the top:\n");
        show(b);

        printf("set path /Documents/Work/plan.txt: %d\n", [b setPath:@"/Documents/Work/plan.txt"]);
        show(b);
        printf("set path /Nowhere: %d\n", [b setPath:@"/Nowhere"]);
        printf("set path /Apps: %d\n", [b setPath:@"/Apps"]);
        show(b);
        NSIndexPath *two = [[NSIndexPath indexPathWithIndex:1] indexPathByAddingIndex:0];
        [b setSelectionIndexPath:two];
        printf("index path 1.0 chosen:\n");
        show(b);
        printf("  item at index path 1.0.0: %s\n",
               [[[b itemAtIndexPath:[two indexPathByAddingIndex:0]] name] UTF8String]);
        printf("  last-column changes so far %d\n", tree.lastChanges);

        /* clicks */
        [b setPath:@"/"];
        show(b);
        click(w, b, mid([b frameOfRow:0 inColumn:0]), 1);
        printf("clicked Apps: action %d, double %d, clicked row %ld column %ld\n", tree.actions, tree.doubles,
               (long)[b clickedRow], (long)[b clickedColumn]);
        show(b);
        click(w, b, mid([b frameOfRow:1 inColumn:1]), 1);
        click(w, b, mid([b frameOfRow:1 inColumn:1]), 2);
        printf("double-clicked Notes: action %d, double %d\n", tree.actions, tree.doubles);
        show(b);

        /* arrows */
        [b setPath:@"/Documents"];
        [w makeFirstResponder:b];
        int before = tree.actions;
        key(w, NSRightArrowFunctionKey);
        printf("right arrow from Documents:\n");
        show(b);
        key(w, NSDownArrowFunctionKey);
        printf("down arrow:\n");
        show(b);
        key(w, NSLeftArrowFunctionKey);
        printf("left arrow:\n");
        show(b);
        key(w, NSUpArrowFunctionKey);
        printf("up arrow:\n");
        show(b);
        printf("  actions from arrows %d\n", tree.actions - before);

        /* a column reloaded after the tree changed under it */
        [b setPath:@"/Documents/Work"];
        Node *docs = [tree.root.children objectAtIndex:1];
        docs.children = [@[ [Node name:@"New" children:nil] ] arrayByAddingObjectsFromArray:docs.children];
        [b reloadColumn:1];
        printf("reloaded column 1 with New put first:\n");
        show(b);
        printf("  rows in column 1 now %ld\n", (long)[[b matrixInColumn:1] numberOfRows]);

        /* a picture of it */
        [b setPath:@"/Documents/Work"];
        NSBitmapImageRep *shot = [b bitmapImageRepForCachingDisplayInRect:[b bounds]];
        [b cacheDisplayInRect:[b bounds] toBitmapImageRep:shot];
        printf("drew it: %ld x %ld\n", (long)[shot pixelsWide], (long)[shot pixelsHigh]);
        [b removeFromSuperview];
        [b release];

        printf("rows:\n");
        Rows *rows = [[Rows alloc] init];
        NSBrowser *r = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 480, 240)];
        [r setTitled:YES];
        [r setDelegate:rows];
        [r loadColumnZero];
        show(r);
        printf("  title of column 0 %s, title height %.0f, inside of column 0 starts at y %.0f\n",
               [[r titleOfColumn:0] UTF8String], [r titleHeight], [r frameOfInsideOfColumn:0].origin.y);
        [r selectRow:0 inColumn:0];
        [r selectRow:1 inColumn:1];
        show(r);
        NSBrowserCell *c = [r loadedCellAtRow:2 column:0];
        printf("  cell 0,2 %s leaf %d, chosen cell %s leaf %d\n", [[c stringValue] UTF8String], [c isLeaf],
               [[[r selectedCell] stringValue] UTF8String], [[r selectedCell] isLeaf]);
        printf("  column 2's matrix has %ld rows, matrix column %ld\n", (long)[[r matrixInColumn:2] numberOfRows],
               (long)[r columnOfMatrix:[r matrixInColumn:2]]);
        int fills = rows.fills;
        [r loadedCellAtRow:0 column:0];
        printf("  cells are filled once: %d\n", rows.fills == fills);
        [r setPath:@"/0-1/1-0"];
        show(r);
        [r setLastColumn:0];
        printf("last column set to 0:\n");
        show(r);
        [r release];
        [rows release];
        [tree release];
    }
    return 0;
}
