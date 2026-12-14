/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's NSGridView (freemac 1.225, Ferry 0.49.0), written for Ferry from
 * Apple's public API documentation; what it does is in NSGridView.h.
 * A nib's grid (ferry-ibtool's) holds its rows, columns and cells, each
 * cell naming its row, column, content view and the cell it was merged
 * into, if any. */
#import "AInternal.h"
#include <objc/runtime.h>
#import <AppKit/NSGridView.h>

const CGFloat NSGridViewSizeForContent = 1.0e6;

@interface NSGridCell () {
@public
    NSView *_content;
    NSGridRow *_row;       /* not retained: the grid holds both */
    NSGridColumn *_column;
    NSGridCell *_head;     /* the cell this one was merged into, not retained */
    NSGridCellPlacement _x, _y;
    NSGridRowAlignment _align;
    NSArray *_custom;
}
@end

@interface NSGridRow () {
@public
    NSGridView *_grid;     /* not retained */
    NSMutableArray *_cells; /* one for each column */
    NSGridCellPlacement _y;
    NSGridRowAlignment _align;
    CGFloat _height, _top, _bottom;
    BOOL _hidden;
}
@end

@interface NSGridColumn () {
@public
    NSGridView *_grid;
    NSGridCellPlacement _x;
    CGFloat _width, _leading, _trailing;
    BOOL _hidden;
}
@end

@interface NSGridView () {
    NSMutableArray<NSGridRow *> *_rows;
    NSMutableArray<NSGridColumn *> *_columns;
    NSGridCellPlacement _x, _y;
    NSGridRowAlignment _align;
    CGFloat _rowSpacing, _columnSpacing;
    BOOL _laying;
}
- (void)_relayout;
@end

/* ---- reading nibs ---------------------------------------------------------------------- */

/* Interface Builder's nibs name a grid's parts with keys of their own
 * ("NSGrid_rows", "NSGrid_content", ...), which Ferry reads beside the
 * keys it writes itself (freemac 1.306: MonitorControl's Settings). */
static id grid_object(NSCoder *c, NSString *ours, NSString *ib)
{
    return [c containsValueForKey:ours] ? [c decodeObjectForKey:ours] : [c decodeObjectForKey:ib];
}
static NSInteger grid_integer(NSCoder *c, NSString *ours, NSString *ib)
{
    return [c containsValueForKey:ours] ? [c decodeIntegerForKey:ours] : [c decodeIntegerForKey:ib];
}
static BOOL grid_has(NSCoder *c, NSString *ours, NSString *ib)
{
    return [c containsValueForKey:ours] || [c containsValueForKey:ib];
}
static double grid_double(NSCoder *c, NSString *ours, NSString *ib)
{
    return [c containsValueForKey:ours] ? [c decodeDoubleForKey:ours] : [c decodeDoubleForKey:ib];
}
static BOOL grid_bool(NSCoder *c, NSString *ours, NSString *ib)
{
    return [c containsValueForKey:ours] ? [c decodeBoolForKey:ours] : [c decodeBoolForKey:ib];
}
/* A row's height or a column's width: a nib writes "size for content" as
 * the smallest float there is. */
static CGFloat grid_size(NSCoder *c, NSString *ours, NSString *ib)
{
    double v = grid_double(c, ours, ib);
    return v > 0 && v < 1e-30 ? NSGridViewSizeForContent : v;
}

/* ---- cells ----------------------------------------------------------------------------- */

@implementation NSGridCell
+ (NSView *)emptyContentView
{
    static NSView *empty;
    if (!empty)
        empty = [[NSView alloc] initWithFrame:NSZeroRect];
    return empty;
}
- (instancetype)initWithCoder:(NSCoder *)c
{
    if (!(self = [super init]))
        return nil;
    id v = grid_object(c, @"NSGridCellContentView", @"NSGrid_content");
    _content = [v isKindOfClass:[NSView class]] ? [v retain] : nil;
    id r = grid_object(c, @"NSGridCellRow", @"NSGrid_owningRow");
    id col = grid_object(c, @"NSGridCellColumn", @"NSGrid_owningColumn");
    _row = [r isKindOfClass:[NSGridRow class]] ? r : nil;
    _column = [col isKindOfClass:[NSGridColumn class]] ? col : nil;
    id h = grid_object(c, @"NSGridCellHead", @"NSGrid_mergeHead");
    _head = [h isKindOfClass:[NSGridCell class]] && h != self ? h : nil;
    _x = grid_integer(c, @"NSGridCellXPlacement", @"NSGrid_xPlacement");
    _y = grid_integer(c, @"NSGridCellYPlacement", @"NSGrid_yPlacement");
    _align = grid_integer(c, @"NSGridCellRowAlignment", @"NSGrid_alignment");
    return self;
}
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeObject:_content forKey:@"NSGridCellContentView"];
    [c encodeInteger:_x forKey:@"NSGridCellXPlacement"];
    [c encodeInteger:_y forKey:@"NSGridCellYPlacement"];
    [c encodeInteger:_align forKey:@"NSGridCellRowAlignment"];
}
- (void)dealloc
{
    [_content release];
    [_custom release];
    [super dealloc];
}
- (NSGridView *)_grid { return _row ? _row->_grid : nil; }
- (NSView *)contentView { return _content; }
- (void)setContentView:(NSView *)view
{
    if (view == _content)
        return;
    NSGridView *g = [self _grid];
    if ([_content superview] == g)
        [_content removeFromSuperview];
    id wasContent = _content;
    _content = [view retain];
    [wasContent release];
    if (g && view && view != [NSGridCell emptyContentView])
        [g addSubview:view];
    [g _relayout];
}
- (NSGridRow *)row { return _row; }
- (NSGridColumn *)column { return _column; }
- (NSGridCellPlacement)xPlacement { return _x; }
- (void)setXPlacement:(NSGridCellPlacement)p
{
    _x = p;
    [[self _grid] _relayout];
}
- (NSGridCellPlacement)yPlacement { return _y; }
- (void)setYPlacement:(NSGridCellPlacement)p
{
    _y = p;
    [[self _grid] _relayout];
}
- (NSGridRowAlignment)rowAlignment { return _align; }
- (void)setRowAlignment:(NSGridRowAlignment)a { _align = a; }
- (NSArray *)customPlacementConstraints { return _custom ?: @[]; }
- (void)setCustomPlacementConstraints:(NSArray *)constraints
{
    id wasCustom = _custom;
    _custom = [constraints copy];
    [wasCustom release];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<NSGridCell %p row %ld column %ld %@>", self,
                                      (long)[[self _grid] indexOfRow:_row],
                                      (long)[[self _grid] indexOfColumn:_column], _content];
}
@end

/* ---- rows and columns ------------------------------------------------------------------ */

@implementation NSGridRow
- (instancetype)init
{
    if ((self = [super init])) {
        _cells = [[NSMutableArray alloc] init];
        _height = NSGridViewSizeForContent;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c
{
    if (!(self = [self init]))
        return nil;
    _y = grid_integer(c, @"NSGridRowYPlacement", @"NSGrid_yPlacement");
    _align = grid_integer(c, @"NSGridRowAlignment", @"NSGrid_alignment");
    if (grid_has(c, @"NSGridRowHeight", @"NSGrid_height"))
        _height = grid_size(c, @"NSGridRowHeight", @"NSGrid_height");
    _top = grid_double(c, @"NSGridRowTopPadding", @"NSGrid_topPadding");
    _bottom = grid_double(c, @"NSGridRowBottomPadding", @"NSGrid_bottomPadding");
    _hidden = grid_bool(c, @"NSGridRowHidden", @"NSGrid_hidden");
    /* a nib from Interface Builder keeps each row's cells with the row */
    for (id cell in [c decodeObjectForKey:@"NSGrid_cells"])
        if ([cell isKindOfClass:[NSGridCell class]])
            [_cells addObject:cell];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeInteger:_y forKey:@"NSGridRowYPlacement"];
    [c encodeDouble:_height forKey:@"NSGridRowHeight"];
    [c encodeBool:_hidden forKey:@"NSGridRowHidden"];
}
- (void)dealloc
{
    [_cells release];
    [super dealloc];
}
- (NSGridView *)gridView { return _grid; }
- (NSInteger)numberOfCells { return (NSInteger)[_cells count]; }
- (NSGridCell *)cellAtIndex:(NSInteger)i { return _cells[(NSUInteger)i]; }
- (NSGridCellPlacement)yPlacement { return _y; }
- (void)setYPlacement:(NSGridCellPlacement)p
{
    _y = p;
    [_grid _relayout];
}
- (NSGridRowAlignment)rowAlignment { return _align; }
- (void)setRowAlignment:(NSGridRowAlignment)a { _align = a; }
- (CGFloat)height { return _height; }
- (void)setHeight:(CGFloat)h
{
    _height = h;
    [_grid _relayout];
}
- (CGFloat)topPadding { return _top; }
- (void)setTopPadding:(CGFloat)p
{
    _top = p;
    [_grid _relayout];
}
- (CGFloat)bottomPadding { return _bottom; }
- (void)setBottomPadding:(CGFloat)p
{
    _bottom = p;
    [_grid _relayout];
}
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)flag
{
    _hidden = flag;
    [_grid _relayout];
}
- (void)mergeCellsInRange:(NSRange)range
{
    NSInteger index = [_grid indexOfRow:self];
    if (index >= 0)
        [_grid mergeCellsInHorizontalRange:range verticalRange:NSMakeRange((NSUInteger)index, 1)];
}
@end

@implementation NSGridColumn
- (instancetype)init
{
    if ((self = [super init]))
        _width = NSGridViewSizeForContent;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c
{
    if (!(self = [self init]))
        return nil;
    _x = grid_integer(c, @"NSGridColumnXPlacement", @"NSGrid_xPlacement");
    if (grid_has(c, @"NSGridColumnWidth", @"NSGrid_width"))
        _width = grid_size(c, @"NSGridColumnWidth", @"NSGrid_width");
    _leading = grid_double(c, @"NSGridColumnLeadingPadding", @"NSGrid_leadingPadding");
    _trailing = grid_double(c, @"NSGridColumnTrailingPadding", @"NSGrid_trailingPadding");
    _hidden = grid_bool(c, @"NSGridColumnHidden", @"NSGrid_hidden");
    return self;
}
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeInteger:_x forKey:@"NSGridColumnXPlacement"];
    [c encodeDouble:_width forKey:@"NSGridColumnWidth"];
    [c encodeBool:_hidden forKey:@"NSGridColumnHidden"];
}
- (NSGridView *)gridView { return _grid; }
- (NSInteger)numberOfCells { return [_grid numberOfRows]; }
- (NSGridCell *)cellAtIndex:(NSInteger)i
{
    return [_grid cellAtColumnIndex:[_grid indexOfColumn:self] rowIndex:i];
}
- (NSGridCellPlacement)xPlacement { return _x; }
- (void)setXPlacement:(NSGridCellPlacement)p
{
    _x = p;
    [_grid _relayout];
}
- (CGFloat)width { return _width; }
- (void)setWidth:(CGFloat)w
{
    _width = w;
    [_grid _relayout];
}
- (CGFloat)leadingPadding { return _leading; }
- (void)setLeadingPadding:(CGFloat)p
{
    _leading = p;
    [_grid _relayout];
}
- (CGFloat)trailingPadding { return _trailing; }
- (void)setTrailingPadding:(CGFloat)p
{
    _trailing = p;
    [_grid _relayout];
}
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)flag
{
    _hidden = flag;
    [_grid _relayout];
}
- (void)mergeCellsInRange:(NSRange)range
{
    NSInteger index = [_grid indexOfColumn:self];
    if (index >= 0)
        [_grid mergeCellsInHorizontalRange:NSMakeRange((NSUInteger)index, 1) verticalRange:range];
}
@end

/* ---- the grid -------------------------------------------------------------------------- */

static NSGridCell *new_cell(NSGridRow *row, NSGridColumn *column, NSView *view)
{
    NSGridCell *cell = [[[NSGridCell alloc] init] autorelease];
    cell->_row = row;
    cell->_column = column;
    if (view && view != [NSGridCell emptyContentView])
        cell->_content = [view retain];
    return cell;
}

/* a view's size as the grid sees it */
/* The width a view's constraints hold it to, when it has none of its own:
 * its own (a width of 360), or another view's that its width is tied to
 * (TextMate's three pattern fields in its Projects settings, one held at
 * 360 points and the others as wide as it, were placed at their 96-point
 * frames, freemac 1.404); -1 when nothing holds it. */
static CGFloat tied_width(NSView *v, NSView *grid, int depth)
{
    NSSize fit;
    if (AConstraintFittingSize(v, &fit) && fit.width > 0 &&
        !AConstraintStretches(v, NO, NSLayoutPriorityWindowSizeStayPut))
        return fit.width;
    if (depth > 3)
        return -1;
    for (NSView *a = v; a; a = a == grid ? nil : [a superview])
        for (NSLayoutConstraint *c in [a constraints]) {
            if (![c isActive] || [c relation] != NSLayoutRelationEqual || [c firstAttribute] != NSLayoutAttributeWidth ||
                [c secondAttribute] != NSLayoutAttributeWidth || [c multiplier] != 1 || [c constant] != 0 ||
                [c priority] < NSLayoutPriorityRequired)
                continue;
            id o = [c firstItem] == v ? [c secondItem] : [c secondItem] == v ? [c firstItem] : nil;
            if (![o isKindOfClass:[NSView class]] || o == v)
                continue;
            CGFloat w = tied_width(o, grid, depth + 1);
            if (w > 0)
                return w;
        }
    return -1;
}

static NSSize size_of(NSView *v)
{
    if ([v isKindOfClass:[NSGridView class]] || [v isKindOfClass:[NSStackView class]])
        return [v fittingSize];
    NSSize s = [v intrinsicContentSize], f = [v frame].size;
    if (s.width < 0) {
        NSView *grid = [v superview];
        while (grid && ![grid isKindOfClass:[NSGridView class]])
            grid = [grid superview];
        CGFloat w = tied_width(v, grid, 0);
        if (w > 0)
            f.width = w;
    }
    return NSMakeSize(s.width >= 0 ? s.width : f.width, s.height >= 0 ? s.height : f.height);
}

/* A view with no width of its own (no natural width, no constraint on its
 * width, and none set yet) takes its cell's width, where a Mac's
 * constraints would leave it to the solver: TextMate's Find and Replace
 * fields, which size only their height to their text, were placed 0 points
 * wide and could not be seen (freemac 1.403). */
static BOOL no_width(NSView *v)
{
    if ([v isKindOfClass:[NSGridView class]] || [v isKindOfClass:[NSStackView class]])
        return NO;
    if ([v intrinsicContentSize].width >= 0 || [v frame].size.width > 0)
        return NO;
    NSSize fit;
    return !AConstraintFittingSize(v, &fit) || fit.width <= 0;
}

@implementation NSGridView
- (void)_setup
{
    _rows = [[NSMutableArray alloc] init];
    _columns = [[NSMutableArray alloc] init];
    _x = NSGridCellPlacementLeading;
    _y = NSGridCellPlacementBottom;
    _align = NSGridRowAlignmentNone;
    _rowSpacing = 6;
    _columnSpacing = 6;
}
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame]))
        [self _setup];
    return self;
}
+ (instancetype)gridViewWithNumberOfColumns:(NSInteger)columns rows:(NSInteger)rows
{
    NSGridView *g = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    for (NSInteger c = 0; c < columns; c++)
        [g addColumnWithViews:@[]];
    for (NSInteger r = 0; r < rows; r++)
        [g addRowWithViews:@[]];
    return g;
}
+ (instancetype)gridViewWithViews:(NSArray<NSArray<NSView *> *> *)rows
{
    NSGridView *g = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    for (NSArray *row in rows)
        [g addRowWithViews:row];
    [g setFrameSize:[g fittingSize]];
    return g;
}
- (instancetype)initWithCoder:(NSCoder *)c
{
    if (!(self = [super initWithCoder:c]))
        return nil;
    [self _setup];
    if (grid_has(c, @"NSGridViewXPlacement", @"NSGrid_xPlacement"))
        _x = grid_integer(c, @"NSGridViewXPlacement", @"NSGrid_xPlacement");
    if (grid_has(c, @"NSGridViewYPlacement", @"NSGrid_yPlacement"))
        _y = grid_integer(c, @"NSGridViewYPlacement", @"NSGrid_yPlacement");
    if (grid_has(c, @"NSGridViewRowAlignment", @"NSGrid_alignment"))
        _align = grid_integer(c, @"NSGridViewRowAlignment", @"NSGrid_alignment");
    if (grid_has(c, @"NSGridViewRowSpacing", @"NSGrid_rowSpacing"))
        _rowSpacing = grid_double(c, @"NSGridViewRowSpacing", @"NSGrid_rowSpacing");
    if (grid_has(c, @"NSGridViewColumnSpacing", @"NSGrid_columnSpacing"))
        _columnSpacing = grid_double(c, @"NSGridViewColumnSpacing", @"NSGrid_columnSpacing");
    for (id r in grid_object(c, @"NSGridViewRows", @"NSGrid_rows"))
        if ([r isKindOfClass:[NSGridRow class]]) {
            ((NSGridRow *)r)->_grid = self;
            [_rows addObject:r];
        }
    for (id col in grid_object(c, @"NSGridViewColumns", @"NSGrid_columns"))
        if ([col isKindOfClass:[NSGridColumn class]]) {
            ((NSGridColumn *)col)->_grid = self;
            [_columns addObject:col];
        }
    /* Interface Builder's rows bring their cells: put each in its column's
     * place, and fill any gap with an empty cell */
    NSMutableArray *loose = [NSMutableArray array];
    for (NSGridRow *r in _rows) {
        if (![r->_cells count])
            continue;
        NSMutableArray *placed = [NSMutableArray array];
        for (NSGridColumn *col in _columns)
            [placed addObject:new_cell(r, col, nil)];
        for (NSGridCell *gc in r->_cells) {
            if (!gc->_row)
                gc->_row = r;
            NSUInteger ci = gc->_column ? [_columns indexOfObjectIdenticalTo:gc->_column] : NSNotFound;
            if (ci == NSNotFound && [r->_cells indexOfObjectIdenticalTo:gc] < [_columns count])
                ci = [r->_cells indexOfObjectIdenticalTo:gc];
            if (ci == NSNotFound)
                continue;
            gc->_column = _columns[ci];
            [placed replaceObjectAtIndex:ci withObject:gc];
            [loose addObject:gc];
        }
        [r->_cells setArray:placed];
    }
    for (NSGridCell *gc in loose)
        if (gc->_content && [gc->_content superview] != self)
            [super addSubview:gc->_content];
    /* every row has a cell for every column; the nib's cells go in their places */
    for (NSGridRow *r in _rows)
        if (![r->_cells count])
            for (NSGridColumn *col in _columns)
                [r->_cells addObject:new_cell(r, col, nil)];
    for (id cell in [c decodeObjectForKey:@"NSGridViewCells"]) {
        if (![cell isKindOfClass:[NSGridCell class]])
            continue;
        NSGridCell *gc = cell;
        NSUInteger ri = [_rows indexOfObjectIdenticalTo:gc->_row], ci = [_columns indexOfObjectIdenticalTo:gc->_column];
        if (ri == NSNotFound || ci == NSNotFound)
            continue;
        [_rows[ri]->_cells replaceObjectAtIndex:ci withObject:gc];
        if (gc->_content && [gc->_content superview] != self)
            [super addSubview:gc->_content];
    }
    [self _relayout];
    return self;
}
- (void)dealloc
{
    for (NSGridRow *r in _rows)
        r->_grid = nil;
    for (NSGridColumn *c in _columns)
        c->_grid = nil;
    [_rows release];
    [_columns release];
    [super dealloc];
}
- (BOOL)isFlipped { return YES; }

- (NSInteger)numberOfRows { return (NSInteger)[_rows count]; }
- (NSInteger)numberOfColumns { return (NSInteger)[_columns count]; }
- (NSGridRow *)rowAtIndex:(NSInteger)i { return _rows[(NSUInteger)i]; }
- (NSInteger)indexOfRow:(NSGridRow *)row
{
    NSUInteger i = [_rows indexOfObjectIdenticalTo:row];
    return i == NSNotFound ? -1 : (NSInteger)i;
}
- (NSGridColumn *)columnAtIndex:(NSInteger)i { return _columns[(NSUInteger)i]; }
- (NSInteger)indexOfColumn:(NSGridColumn *)column
{
    NSUInteger i = [_columns indexOfObjectIdenticalTo:column];
    return i == NSNotFound ? -1 : (NSInteger)i;
}
- (NSGridCell *)cellAtColumnIndex:(NSInteger)c rowIndex:(NSInteger)r
{
    return [_rows[(NSUInteger)r] cellAtIndex:c];
}
- (NSGridCell *)cellForView:(NSView *)view
{
    for (NSView *v = view; v && v != self; v = [v superview])
        for (NSGridRow *r in _rows)
            for (NSGridCell *cell in r->_cells)
                if (cell->_content == v)
                    return cell;
    return nil;
}

- (NSGridRow *)addRowWithViews:(NSArray<NSView *> *)views
{
    return [self insertRowAtIndex:[self numberOfRows] withViews:views];
}
- (NSGridRow *)insertRowAtIndex:(NSInteger)index withViews:(NSArray<NSView *> *)views
{
    while ([_columns count] < [views count])
        [self _appendColumn];
    NSGridRow *row = [[[NSGridRow alloc] init] autorelease];
    row->_grid = self;
    for (NSUInteger c = 0; c < [_columns count]; c++) {
        NSView *v = c < [views count] ? views[c] : nil;
        [row->_cells addObject:new_cell(row, _columns[c], v)];
        if (v && v != [NSGridCell emptyContentView])
            [super addSubview:v];
    }
    [_rows insertObject:row atIndex:(NSUInteger)MAX(0, MIN(index, [self numberOfRows]))];
    [self _relayout];
    return row;
}
- (void)_appendColumn
{
    NSGridColumn *col = [[[NSGridColumn alloc] init] autorelease];
    col->_grid = self;
    [_columns addObject:col];
    for (NSGridRow *r in _rows)
        [r->_cells addObject:new_cell(r, col, nil)];
}
- (void)moveRowAtIndex:(NSInteger)from toIndex:(NSInteger)to
{
    NSGridRow *r = [[_rows[(NSUInteger)from] retain] autorelease];
    [_rows removeObjectAtIndex:(NSUInteger)from];
    [_rows insertObject:r atIndex:(NSUInteger)to];
    [self _relayout];
}
- (void)removeRowAtIndex:(NSInteger)index
{
    NSGridRow *r = _rows[(NSUInteger)index];
    for (NSGridCell *cell in r->_cells)
        if ([cell->_content superview] == self)
            [cell->_content removeFromSuperview];
    r->_grid = nil;
    [_rows removeObjectAtIndex:(NSUInteger)index];
    [self _relayout];
}
- (NSGridColumn *)addColumnWithViews:(NSArray<NSView *> *)views
{
    return [self insertColumnAtIndex:[self numberOfColumns] withViews:views];
}
- (NSGridColumn *)insertColumnAtIndex:(NSInteger)index withViews:(NSArray<NSView *> *)views
{
    while ([_rows count] < [views count]) {
        NSGridRow *row = [[[NSGridRow alloc] init] autorelease];
        row->_grid = self;
        for (NSGridColumn *c in _columns)
            [row->_cells addObject:new_cell(row, c, nil)];
        [_rows addObject:row];
    }
    NSUInteger at = (NSUInteger)MAX(0, MIN(index, [self numberOfColumns]));
    NSGridColumn *col = [[[NSGridColumn alloc] init] autorelease];
    col->_grid = self;
    [_columns insertObject:col atIndex:at];
    for (NSUInteger r = 0; r < [_rows count]; r++) {
        NSView *v = r < [views count] ? views[r] : nil;
        [_rows[r]->_cells insertObject:new_cell(_rows[r], col, v) atIndex:at];
        if (v && v != [NSGridCell emptyContentView])
            [super addSubview:v];
    }
    [self _relayout];
    return col;
}
- (void)moveColumnAtIndex:(NSInteger)from toIndex:(NSInteger)to
{
    NSGridColumn *c = [[_columns[(NSUInteger)from] retain] autorelease];
    [_columns removeObjectAtIndex:(NSUInteger)from];
    [_columns insertObject:c atIndex:(NSUInteger)to];
    for (NSGridRow *r in _rows) {
        NSGridCell *cell = [[r->_cells[(NSUInteger)from] retain] autorelease];
        [r->_cells removeObjectAtIndex:(NSUInteger)from];
        [r->_cells insertObject:cell atIndex:(NSUInteger)to];
    }
    [self _relayout];
}
- (void)removeColumnAtIndex:(NSInteger)index
{
    for (NSGridRow *r in _rows) {
        NSGridCell *cell = r->_cells[(NSUInteger)index];
        if ([cell->_content superview] == self)
            [cell->_content removeFromSuperview];
        [r->_cells removeObjectAtIndex:(NSUInteger)index];
    }
    ((NSGridColumn *)_columns[(NSUInteger)index])->_grid = nil;
    [_columns removeObjectAtIndex:(NSUInteger)index];
    [self _relayout];
}
- (void)mergeCellsInHorizontalRange:(NSRange)h verticalRange:(NSRange)v
{
    if (!h.length || !v.length || NSMaxRange(h) > [_columns count] || NSMaxRange(v) > [_rows count])
        return;
    NSGridCell *head = _rows[v.location]->_cells[h.location];
    head->_head = nil;
    for (NSUInteger r = v.location; r < NSMaxRange(v); r++)
        for (NSUInteger c = h.location; c < NSMaxRange(h); c++) {
            NSGridCell *cell = _rows[r]->_cells[c];
            if (cell == head)
                continue;
            cell->_head = head;
            if (!head->_content && cell->_content)
                head->_content = [cell->_content retain];
        }
    [self _relayout];
}

- (NSGridCellPlacement)xPlacement { return _x; }
- (void)setXPlacement:(NSGridCellPlacement)p
{
    _x = p;
    [self _relayout];
}
- (NSGridCellPlacement)yPlacement { return _y; }
- (void)setYPlacement:(NSGridCellPlacement)p
{
    _y = p;
    [self _relayout];
}
- (NSGridRowAlignment)rowAlignment { return _align; }
- (void)setRowAlignment:(NSGridRowAlignment)a { _align = a; }
- (CGFloat)rowSpacing { return _rowSpacing; }
- (void)setRowSpacing:(CGFloat)s
{
    _rowSpacing = s;
    [self _relayout];
}
- (CGFloat)columnSpacing { return _columnSpacing; }
- (void)setColumnSpacing:(CGFloat)s
{
    _columnSpacing = s;
    [self _relayout];
}

/* ---- layout ---------------------------------------------------------------------------- */

/* The widths of the columns and heights of the rows their content asks for
 * (0 for a hidden one), and the size of the whole grid. */
- (NSSize)_sizesWidths:(CGFloat *)widths heights:(CGFloat *)heights
{
    NSUInteger nr = [_rows count], nc = [_columns count];
    for (NSUInteger c = 0; c < nc; c++)
        widths[c] = 0;
    for (NSUInteger r = 0; r < nr; r++)
        heights[r] = 0;
    for (NSUInteger r = 0; r < nr; r++) {
        NSGridRow *row = _rows[r];
        if (row->_hidden)
            continue;
        for (NSUInteger c = 0; c < nc; c++) {
            NSGridCell *cell = row->_cells[c];
            NSGridColumn *col = _columns[c];
            if (col->_hidden || cell->_head || !cell->_content)
                continue;
            /* a merged cell's size is spread over its range by the ones beside it */
            BOOL merged = NO;
            if (c + 1 < nc && ((NSGridCell *)row->_cells[c + 1])->_head == cell)
                merged = YES;
            if (r + 1 < nr && ((NSGridCell *)_rows[r + 1]->_cells[c])->_head == cell)
                merged = YES;
            NSSize s = size_of(cell->_content);
            if (!merged)
                widths[c] = MAX(widths[c], s.width);
            heights[r] = MAX(heights[r], s.height);
        }
    }
    NSSize total = NSZeroSize;
    int shownColumns = 0, shownRows = 0;
    for (NSUInteger c = 0; c < nc; c++) {
        NSGridColumn *col = _columns[c];
        if (col->_hidden) {
            widths[c] = 0;
            continue;
        }
        if (col->_width < NSGridViewSizeForContent)
            widths[c] = col->_width;
        widths[c] += col->_leading + col->_trailing;
        total.width += widths[c];
        shownColumns++;
    }
    for (NSUInteger r = 0; r < nr; r++) {
        NSGridRow *row = _rows[r];
        if (row->_hidden) {
            heights[r] = 0;
            continue;
        }
        if (row->_height < NSGridViewSizeForContent)
            heights[r] = row->_height;
        heights[r] += row->_top + row->_bottom;
        total.height += heights[r];
        shownRows++;
    }
    if (shownColumns > 1)
        total.width += _columnSpacing * (shownColumns - 1);
    if (shownRows > 1)
        total.height += _rowSpacing * (shownRows - 1);
    return total;
}
- (NSSize)fittingSize
{
    NSUInteger nr = [_rows count], nc = [_columns count];
    CGFloat widths[nc ?: 1], heights[nr ?: 1];
    return [self _sizesWidths:widths heights:heights];
}
- (NSSize)intrinsicContentSize { return [self fittingSize]; }

static NSGridCellPlacement resolved(NSGridCellPlacement a, NSGridCellPlacement b, NSGridCellPlacement c)
{
    return a != NSGridCellPlacementInherited ? a : b != NSGridCellPlacementInherited ? b : c;
}
static char grid_hid_key;   /* a view the grid hid for its hidden row or column */

/* where a view of a length goes in a span */
static void place(NSGridCellPlacement p, CGFloat start, CGFloat span, CGFloat length, CGFloat *outStart,
                  CGFloat *outLength)
{
    if (p == NSGridCellPlacementFill || length > span)
        length = span;
    *outLength = length;
    switch (p) {
    case NSGridCellPlacementTrailing:
        *outStart = start + span - length;
        break;
    case NSGridCellPlacementCenter:
        *outStart = start + floor((span - length) / 2);
        break;
    default:
        *outStart = start;
        break;
    }
}

- (void)_relayout
{
    if (_laying || !_rows)
        return;
    _laying = YES;
    NSUInteger nr = [_rows count], nc = [_columns count];
    CGFloat widths[nc ?: 1], heights[nr ?: 1], xs[nc ?: 1], ys[nr ?: 1];
    NSSize total = [self _sizesWidths:widths heights:heights];
    NSSize bounds = [self bounds].size;
    /* the room left over goes to the last column and row that are shown */
    for (NSInteger c = (NSInteger)nc - 1; c >= 0; c--)
        if (!((NSGridColumn *)_columns[(NSUInteger)c])->_hidden) {
            if (bounds.width > total.width && ((NSGridColumn *)_columns[(NSUInteger)c])->_width >= NSGridViewSizeForContent)
                widths[c] += bounds.width - total.width;
            break;
        }
    for (NSInteger r = (NSInteger)nr - 1; r >= 0; r--)
        if (!_rows[(NSUInteger)r]->_hidden) {
            if (bounds.height > total.height && _rows[(NSUInteger)r]->_height >= NSGridViewSizeForContent)
                heights[r] += bounds.height - total.height;
            break;
        }
    CGFloat x = 0, y = 0;
    for (NSUInteger c = 0; c < nc; c++) {
        xs[c] = x;
        if (!((NSGridColumn *)_columns[c])->_hidden)
            x += widths[c] + _columnSpacing;
    }
    for (NSUInteger r = 0; r < nr; r++) {
        ys[r] = y;
        if (!_rows[r]->_hidden)
            y += heights[r] + _rowSpacing;
    }
    for (NSUInteger r = 0; r < nr; r++) {
        NSGridRow *row = _rows[r];
        for (NSUInteger c = 0; c < nc; c++) {
            NSGridCell *cell = row->_cells[c];
            NSGridColumn *col = _columns[c];
            NSView *v = cell->_content;
            if (!v || cell->_head)
                continue;
            /* a hidden row or column hides its views; one the app hid
             * itself stays hidden when its row shows again (freemac
             * 1.236: Itsycal's agenda hides its video button this way) */
            BOOL hidden = row->_hidden || col->_hidden;
            BOOL ours = objc_getAssociatedObject(v, &grid_hid_key) != nil;
            if (hidden && ![v isHidden]) {
                [v setHidden:YES];
                objc_setAssociatedObject(v, &grid_hid_key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } else if (!hidden && ours) {
                objc_setAssociatedObject(v, &grid_hid_key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [v setHidden:NO];
            }
            if (hidden)
                continue;
            /* the cells merged into this one widen and heighten it */
            NSUInteger c2 = c, r2 = r;
            while (c2 + 1 < nc && ((NSGridCell *)row->_cells[c2 + 1])->_head == cell)
                c2++;
            while (r2 + 1 < nr && ((NSGridCell *)_rows[r2 + 1]->_cells[c])->_head == cell)
                r2++;
            CGFloat cx = xs[c] + col->_leading, cy = ys[r] + row->_top;
            CGFloat cw = xs[c2] + widths[c2] - xs[c] - col->_leading - ((NSGridColumn *)_columns[c2])->_trailing;
            CGFloat ch = ys[r2] + heights[r2] - ys[r] - row->_top - _rows[r2]->_bottom;
            NSSize s = size_of(v);
            NSRect f;
            NSGridCellPlacement px = resolved(cell->_x, col->_x, _x);
            if (no_width(v))
                px = NSGridCellPlacementFill;
            place(px, cx, cw, s.width, &f.origin.x, &f.size.width);
            place(resolved(cell->_y, row->_y, _y), cy, ch, s.height, &f.origin.y, &f.size.height);
            if (!NSEqualRects([v frame], f))
                [v setFrame:f];
        }
    }
    [self setNeedsDisplay:YES];
    _laying = NO;
}
- (void)layout { [self _relayout]; }
- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self _relayout];
}
/* the views are placed by the grid, not by their autoresizing masks */
- (void)resizeSubviewsWithOldSize:(NSSize)old { [self _relayout]; }
@end
