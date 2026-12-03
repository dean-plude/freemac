/* SPDX-License-Identifier: GPL-3.0-or-later
 * A grid view as Interface Builder archives it (freemac 1.306): its rows,
 * columns and cells under "NSGrid_" keys, each row holding its own cells, a
 * row's "size for content" as the smallest float, and a merged cell whose
 * head names itself. MonitorControl's Settings panes are such grids. */
#import <Cocoa/Cocoa.h>
#include <float.h>

@interface IBCell : NSObject <NSCoding>
@property (assign) id row, column, head;
@property (retain) NSView *content;
@property NSInteger x, y;
@end
@implementation IBCell
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeConditionalObject:_row forKey:@"NSGrid_owningRow"];
    [c encodeConditionalObject:_column forKey:@"NSGrid_owningColumn"];
    [c encodeObject:_head forKey:@"NSGrid_mergeHead"];
    [c encodeInteger:_x forKey:@"NSGrid_xPlacement"];
    [c encodeInteger:_y forKey:@"NSGrid_yPlacement"];
    [c encodeInteger:0 forKey:@"NSGrid_alignment"];
    [c encodeObject:_content forKey:@"NSGrid_content"];
}
- (id)initWithCoder:(NSCoder *)c { return nil; }
@end

@interface IBRow : NSObject <NSCoding>
@property (retain) NSMutableArray *cells;
@property double height, bottom;
@property BOOL hidden;
@end
@implementation IBRow
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeInteger:0 forKey:@"NSGrid_yPlacement"];
    [c encodeDouble:_height forKey:@"NSGrid_height"];
    [c encodeDouble:0 forKey:@"NSGrid_topPadding"];
    [c encodeDouble:_bottom forKey:@"NSGrid_bottomPadding"];
    [c encodeBool:_hidden forKey:@"NSGrid_hidden"];
    [c encodeObject:_cells forKey:@"NSGrid_cells"];
}
- (id)initWithCoder:(NSCoder *)c { return nil; }
@end

@interface IBColumn : NSObject <NSCoding>
@property double width, leading;
@property NSInteger x;
@end
@implementation IBColumn
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeInteger:_x forKey:@"NSGrid_xPlacement"];
    [c encodeDouble:_width forKey:@"NSGrid_width"];
    [c encodeDouble:_leading forKey:@"NSGrid_leadingPadding"];
    [c encodeDouble:0 forKey:@"NSGrid_trailingPadding"];
    [c encodeBool:NO forKey:@"NSGrid_hidden"];
}
- (id)initWithCoder:(NSCoder *)c { return nil; }
@end

@interface IBGrid : NSObject <NSCoding>
@property (retain) NSArray *rows, *columns, *subviews;
@end
@implementation IBGrid
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeObject:_subviews forKey:@"NSSubviews"];
    [c encodeDouble:20 forKey:@"NSGrid_rowSpacing"];
    [c encodeDouble:6 forKey:@"NSGrid_columnSpacing"];
    [c encodeInteger:NSGridCellPlacementLeading forKey:@"NSGrid_xPlacement"];
    [c encodeInteger:NSGridCellPlacementCenter forKey:@"NSGrid_yPlacement"];
    [c encodeInteger:NSGridRowAlignmentNone forKey:@"NSGrid_alignment"];
    [c encodeObject:_rows forKey:@"NSGrid_rows"];
    [c encodeObject:_columns forKey:@"NSGrid_columns"];
}
- (id)initWithCoder:(NSCoder *)c { return nil; }
@end

static NSView *box(CGFloat w, CGFloat h)
{
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
    return v;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        IBColumn *c0 = [IBColumn new], *c1 = [IBColumn new];
        c0.width = 210;
        c0.x = NSGridCellPlacementTrailing;
        c1.width = FLT_MIN; /* size for content */
        c1.leading = 4;
        NSView *a = box(60, 16), *b = box(300, 18), *c = box(80, 16), *d = box(120, 20), *wide = box(400, 5);
        NSMutableArray *rows = [NSMutableArray array];
        NSArray *contents = @[ @[ a, b ], @[ c, d ], @[ wide, [NSNull null] ] ];
        for (NSArray *pair in contents) {
            IBRow *r = [IBRow new];
            r.height = FLT_MIN;
            r.cells = [NSMutableArray array];
            IBCell *first = nil;
            for (NSUInteger i = 0; i < 2; i++) {
                IBCell *cell = [IBCell new];
                cell.row = r;
                cell.column = i ? c1 : c0;
                cell.content = pair[i] == [NSNull null] ? nil : pair[i];
                cell.y = NSGridCellPlacementCenter;
                if (pair == contents.lastObject) /* the last row is one merged cell */
                    cell.head = first ?: cell;
                if (!first)
                    first = cell;
                [r.cells addObject:cell];
            }
            [rows addObject:r];
        }
        ((IBRow *)rows[1]).bottom = -10;
        IBGrid *g = [IBGrid new];
        g.rows = rows;
        g.columns = @[ c0, c1 ];
        g.subviews = @[ a, b, c, d, wide ];

        NSKeyedArchiver *ar = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
        [ar setClassName:@"NSGridView" forClass:[IBGrid class]];
        [ar setClassName:@"NSGridRow" forClass:[IBRow class]];
        [ar setClassName:@"NSGridColumn" forClass:[IBColumn class]];
        [ar setClassName:@"NSGridCell" forClass:[IBCell class]];
        [ar encodeObject:g forKey:@"root"];
        [ar finishEncoding];
        NSKeyedUnarchiver *un = [[NSKeyedUnarchiver alloc] initForReadingFromData:[ar encodedData] error:NULL];
        un.requiresSecureCoding = NO;
        NSGridView *grid = [un decodeObjectForKey:@"root"];
        printf("class %s, %ld rows, %ld columns\n", object_getClassName(grid), (long)grid.numberOfRows,
               (long)grid.numberOfColumns);
        printf("spacing %g %g, column 0 width %g, column 1 sizes to content %d, leading %g\n", grid.rowSpacing,
               grid.columnSpacing, [grid columnAtIndex:0].width, [grid columnAtIndex:1].width == NSGridViewSizeForContent,
               [grid columnAtIndex:1].leadingPadding);
        for (NSInteger r = 0; r < grid.numberOfRows; r++)
            printf("row %ld: hidden %d, bottom %g, contents %d %d\n", (long)r, [grid rowAtIndex:r].isHidden,
                   [grid rowAtIndex:r].bottomPadding, [grid cellAtColumnIndex:0 rowIndex:r].contentView != nil,
                   [grid cellAtColumnIndex:1 rowIndex:r].contentView != nil);
        printf("the cells know their row and column: %d\n",
               [grid cellAtColumnIndex:1 rowIndex:1].row == [grid rowAtIndex:1]
                   && [grid cellAtColumnIndex:1 rowIndex:1].column == [grid columnAtIndex:1]);
        NSSize fit = grid.fittingSize;
        printf("fitting %gx%g\n", fit.width, fit.height);
        [grid setFrameSize:fit];
        [grid layoutSubtreeIfNeeded];
        NSView *ga = [grid cellAtColumnIndex:0 rowIndex:0].contentView, *gb = [grid cellAtColumnIndex:1 rowIndex:0].contentView;
        NSView *gwide = [grid cellAtColumnIndex:0 rowIndex:2].contentView;
        printf("views are the grid's subviews: %d\n", ga.superview == grid && gwide.superview == grid);
        printf("first label %s, its row's other view at x %g\n", [NSStringFromRect(ga.frame) UTF8String], gb.frame.origin.x);
        printf("merged view %s\n", [NSStringFromRect(gwide.frame) UTF8String]);
    }
    return 0;
}
