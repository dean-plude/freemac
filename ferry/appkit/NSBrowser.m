/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's NSBrowser and NSBrowserCell (freemac 1.400, Ferry 0.216.0),
 * written for Ferry from Apple's public API documentation; what they do is
 * in NSBrowser.h.
 *
 * The browser holds a horizontal scroll view whose document view lays the
 * columns side by side, each column its own scroll view with a one-column
 * table in it (cell-based, no header). A column object is the table's data
 * source and delegate and asks the browser's delegate for what to show.
 * Choosing one branch in a column lists its children in the next column,
 * and the columns after that go. */
#import "AInternal.h"
#import <AppKit/NSBrowser.h>

NSNotificationName const NSBrowserColumnConfigurationDidChangeNotification = @"NSBrowserColumnConfigurationDidChange";

@interface NSCell (FerryBrowserDrawing)
- (NSColor *)_drawingTextColor;
@end

/* ---- the cell ------------------------------------------------------------------------- */

@implementation NSBrowserCell {
    BOOL _leaf, _loaded;
    NSImage *_icon, *_alternate;   /* the icon shown before the title, which stays text */
}

+ (NSImage *)branchImage { return nil; }
+ (NSImage *)highlightedBranchImage { return nil; }

- (instancetype)init { return [self initTextCell:@""]; }
- (instancetype)initTextCell:(NSString *)string
{
    if ((self = [super initTextCell:string]))
        [self setLineBreakMode:NSLineBreakByTruncatingTail];
    return self;
}
- (void)dealloc
{
    [_icon release];
    [_alternate release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSBrowserCell *c = [super copyWithZone:zone];
    c->_leaf = _leaf;
    c->_loaded = _loaded;
    c->_icon = [_icon retain];
    c->_alternate = [_alternate retain];
    return c;
}
- (NSImage *)image { return _icon; }
- (void)setImage:(NSImage *)image
{
    [image retain];
    [_icon release];
    _icon = image;
}

- (BOOL)isLeaf { return _leaf; }
- (void)setLeaf:(BOOL)leaf { _leaf = leaf; }
- (BOOL)isLoaded { return _loaded; }
- (void)setLoaded:(BOOL)loaded { _loaded = loaded; }
- (NSImage *)alternateImage { return _alternate; }
- (void)setAlternateImage:(NSImage *)image
{
    [image retain];
    [_alternate release];
    _alternate = image;
}
- (void)reset { [self setState:NSControlStateValueOff]; }
- (void)set { [self setState:NSControlStateValueOn]; }
- (NSColor *)highlightColorInView:(NSView *)controlView { return [NSColor selectedContentBackgroundColor]; }
- (BOOL)isOpaque { return NO; }

- (NSSize)cellSize
{
    NSSize s = [super cellSize];
    if (!_leaf)
        s.width += 16;
    NSImage *image = [self image];
    if (image)
        s.width += [image size].width + 4;
    return s;
}

/* the title (and an image before it), and a chevron at the right of a branch */
- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    NSRect text = frame;
    NSImage *image = [self backgroundStyle] == NSBackgroundStyleEmphasized && _alternate ? _alternate : [self image];
    if (image && [image size].width > 0) {
        NSSize s = [image size];
        CGFloat h = fmin(s.height, frame.size.height - 2), w = s.height > 0 ? s.width * h / s.height : s.width;
        NSRect r = NSMakeRect(frame.origin.x + 4, round(NSMidY(frame) - h / 2), w, h);
        [image drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES
                    hints:nil];
        text.origin.x += w + 6;
        text.size.width -= w + 6;
    }
    if (!_leaf)
        text.size.width -= 14;
    id value = [self objectValue];
    NSString *string = [value isKindOfClass:[NSAttributedString class]] ? [value string] : [self stringValue];
    NSFont *font = [self font] ?: ADefaultFont();
    ATableDrawTextLine(AAttributed(string ?: @"", font, [self _drawingTextColor]), NSInsetRect(text, 5, 0),
                       NSTextAlignmentLeft, [view isFlipped]);
    if (_leaf)
        return;
    BOOL flipped = [view isFlipped];
    CGFloat cx = NSMaxX(frame) - 9, cy = NSMidY(frame), s = 3.5;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(cx - s / 2, cy + (flipped ? -s : s))];
    [p lineToPoint:NSMakePoint(cx + s / 2, cy)];
    [p lineToPoint:NSMakePoint(cx - s / 2, cy - (flipped ? -s : s))];
    [p setLineWidth:1.5];
    [p setLineCapStyle:NSLineCapStyleRound];
    [p setLineJoinStyle:NSLineJoinStyleRound];
    [([self backgroundStyle] == NSBackgroundStyleEmphasized ? [NSColor alternateSelectedControlTextColor]
                                                            : [NSColor secondaryLabelColor]) setStroke];
    [p stroke];
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view { [self drawInteriorWithFrame:frame inView:view]; }
@end

/* ---- a column -------------------------------------------------------------------------- */

@class FerryBrowserColumn;

@interface NSBrowser ()
- (void)_selectionChangedInColumn:(FerryBrowserColumn *)column;
- (void)_clickedColumn:(FerryBrowserColumn *)column;
- (void)_doubleClickedColumn:(FerryBrowserColumn *)column;
- (BOOL)_keyDown:(NSEvent *)e inColumn:(FerryBrowserColumn *)column;
- (void)_arrowMovedInColumn:(FerryBrowserColumn *)column;
- (void)_noteClickAtRow:(NSInteger)row column:(NSInteger)column;
- (id)_delegate;
- (NSCell *)_newCell;
- (int)_kind;
@end

enum { BY_ITEMS = 1, BY_ROWS = 2, BY_MATRIX = 3 };

@interface FerryBrowserTable : NSTableView {
@public
    FerryBrowserColumn *_owner;   /* not retained */
}
@end

@interface FerryBrowserColumn : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSBrowser *_browser;          /* not retained */
    NSInteger _index;
    NSScrollView *_scroll;
    FerryBrowserTable *_table;
    NSMutableArray *_items;       /* by items: the children, NSNull where not yet asked for */
    NSMutableArray *_cells;       /* by rows or a matrix: one cell for each row */
    NSMatrix *_matrix;
    id _parent;
    NSInteger _count, _branchRow;
    NSString *_title;
    CGFloat _width;
    NSCell *_drawCell;            /* by items: shown for each row in turn */
}
- (void)load;
- (id)itemAtRow:(NSInteger)row;
- (NSCell *)cellAtRow:(NSInteger)row;
- (BOOL)isLeafRow:(NSInteger)row;
- (NSString *)stringAtRow:(NSInteger)row;
@end

@implementation FerryBrowserTable
- (BOOL)acceptsFirstResponder { return YES; }
- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    [_owner->_browser _noteClickAtRow:[self rowAtPoint:p] column:_owner->_index];
    [super mouseDown:e];
}
- (void)keyDown:(NSEvent *)e
{
    if ([_owner->_browser _keyDown:e inColumn:_owner])
        return;
    NSIndexSet *before = [[[self selectedRowIndexes] copy] autorelease];
    [super keyDown:e];
    if (_owner && ![before isEqualToIndexSet:[self selectedRowIndexes]])
        [_owner->_browser _arrowMovedInColumn:_owner];
}
@end

@implementation FerryBrowserColumn

- (instancetype)initWithBrowser:(NSBrowser *)browser index:(NSInteger)index parent:(id)parent
{
    if (!(self = [super init]))
        return nil;
    _browser = browser;
    _index = index;
    _parent = [parent retain];
    _branchRow = -1;
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [_scroll setHasVerticalScroller:YES];
    [_scroll setHasHorizontalScroller:NO];
    [_scroll setAutohidesScrollers:YES];
    [_scroll setBorderType:NSNoBorder];
    [_scroll setDrawsBackground:NO];
    _table = [[FerryBrowserTable alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    _table->_owner = self;
    NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:@"FerryBrowserColumn"];
    [c setDataCell:[[browser _newCell] autorelease]];
    [c setResizingMask:NSTableColumnAutoresizingMask];
    [c setEditable:NO];
    [_table addTableColumn:c];
    [c release];
    [_table setHeaderView:nil];
    [_table setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
    [_table setAllowsMultipleSelection:[browser allowsMultipleSelection]];
    [_table setAllowsEmptySelection:YES];
    [_table setAllowsTypeSelect:[browser allowsTypeSelect]];
    [_table setRowHeight:[browser rowHeight]];
    [_table setIntercellSpacing:NSMakeSize(0, 2)];
    [_table setBackgroundColor:[NSColor clearColor]];
    [_table setTarget:self];
    [_table setAction:@selector(_clicked:)];
    [_table setDoubleAction:@selector(_doubleClicked:)];
    [_scroll setDocumentView:_table];
    _drawCell = [browser _newCell];
    [self load];
    [_table setDataSource:self];
    [_table setDelegate:self];
    return self;
}

- (void)dealloc
{
    [_table setDelegate:nil];
    [_table setDataSource:nil];
    [_table setTarget:nil];
    _table->_owner = nil;
    [_table release];
    [_scroll removeFromSuperview];
    [_scroll release];
    [_items release];
    [_cells release];
    [_matrix release];
    [_parent release];
    [_title release];
    [_drawCell release];
    [super dealloc];
}

/* asks the delegate for what this column lists */
- (void)load
{
    id d = [_browser _delegate];
    [_items release];
    _items = nil;
    [_cells release];
    _cells = nil;
    [_matrix release];
    _matrix = nil;
    _count = 0;
    switch ([_browser _kind]) {
    case BY_ITEMS:
        _count = [d browser:_browser numberOfChildrenOfItem:_parent];
        if (_count < 0)
            _count = 0;
        _items = [[NSMutableArray alloc] initWithCapacity:(NSUInteger)_count];
        for (NSInteger i = 0; i < _count; i++)
            [_items addObject:[NSNull null]];
        break;
    case BY_ROWS:
        _count = [d browser:_browser numberOfRowsInColumn:_index];
        if (_count < 0)
            _count = 0;
        _cells = [[NSMutableArray alloc] initWithCapacity:(NSUInteger)_count];
        for (NSInteger i = 0; i < _count; i++) {
            NSCell *c = [_browser _newCell];
            [_cells addObject:c];
            [c release];
        }
        break;
    case BY_MATRIX: {
        NSCell *proto = [_browser cellPrototype];
        _matrix = [[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) mode:NSListModeMatrix
                                         prototype:proto numberOfRows:0 numberOfColumns:1];
        [d browser:_browser createRowsForColumn:_index inMatrix:_matrix];
        _cells = [[NSMutableArray alloc] init];
        for (NSInteger r = 0; r < [_matrix numberOfRows]; r++) {
            NSCell *c = [_matrix cellAtRow:r column:0];
            if (c)
                [_cells addObject:c];
        }
        _count = (NSInteger)[_cells count];
        break;
    }
    }
}

- (id)itemAtRow:(NSInteger)row
{
    if (!_items || row < 0 || row >= _count)
        return nil;
    id item = [_items objectAtIndex:(NSUInteger)row];
    if (item == [NSNull null]) {
        item = [[_browser _delegate] browser:_browser child:row ofItem:_parent];
        [_items replaceObjectAtIndex:(NSUInteger)row withObject:item ?: [NSNull null]];
    }
    return item == [NSNull null] ? nil : item;
}

/* the row's cell, with what the delegate puts in it */
- (NSCell *)cellAtRow:(NSInteger)row
{
    if (row < 0 || row >= _count)
        return nil;
    if (_cells) {
        NSCell *c = [_cells objectAtIndex:(NSUInteger)row];
        if ([_browser _kind] == BY_ROWS && [c isKindOfClass:[NSBrowserCell class]] && ![(NSBrowserCell *)c isLoaded]) {
            id d = [_browser _delegate];
            if ([d respondsToSelector:@selector(browser:willDisplayCell:atRow:column:)])
                [d browser:_browser willDisplayCell:c atRow:row column:_index];
            [(NSBrowserCell *)c setLoaded:YES];
        }
        return c;
    }
    id d = [_browser _delegate];
    id item = [self itemAtRow:row];
    id value = [d respondsToSelector:@selector(browser:objectValueForItem:)] ? [d browser:_browser objectValueForItem:item]
                                                                             : [item description];
    [_drawCell setObjectValue:value];
    if ([_drawCell isKindOfClass:[NSBrowserCell class]]) {
        [(NSBrowserCell *)_drawCell setLeaf:[_browser isLeafItem:item]];
        [(NSBrowserCell *)_drawCell setLoaded:YES];
    }
    if ([d respondsToSelector:@selector(browser:willDisplayCell:atRow:column:)])
        [d browser:_browser willDisplayCell:_drawCell atRow:row column:_index];
    return _drawCell;
}

- (BOOL)isLeafRow:(NSInteger)row
{
    if (_items)
        return [_browser isLeafItem:[self itemAtRow:row]];
    NSCell *c = [self cellAtRow:row];
    return [c isKindOfClass:[NSBrowserCell class]] ? [(NSBrowserCell *)c isLeaf] : YES;
}

- (NSString *)stringAtRow:(NSInteger)row
{
    NSCell *c = [self cellAtRow:row];
    id v = [c objectValue];
    return [v isKindOfClass:[NSAttributedString class]] ? [v string] : [c stringValue];
}

/* the table's data source and delegate */
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return _count; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return [[self cellAtRow:row] objectValue];
}
- (NSCell *)tableView:(NSTableView *)t dataCellForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return c ? [self cellAtRow:row] : nil;
}
- (BOOL)tableView:(NSTableView *)t shouldEditTableColumn:(NSTableColumn *)c row:(NSInteger)row { return NO; }
- (CGFloat)tableView:(NSTableView *)t heightOfRow:(NSInteger)row
{
    id d = [_browser _delegate];
    if ([d respondsToSelector:@selector(browser:heightOfRow:inColumn:)])
        return [d browser:_browser heightOfRow:row inColumn:_index];
    return [_browser rowHeight];
}
- (NSIndexSet *)tableView:(NSTableView *)t selectionIndexesForProposedSelection:(NSIndexSet *)proposed
{
    id d = [_browser _delegate];
    if ([d respondsToSelector:@selector(browser:selectionIndexesForProposedSelection:inColumn:)])
        return [d browser:_browser selectionIndexesForProposedSelection:proposed inColumn:_index];
    if ([proposed count] == 1 && [d respondsToSelector:@selector(browser:selectRow:inColumn:)] &&
        ![d browser:_browser selectRow:(NSInteger)[proposed firstIndex] inColumn:_index])
        return [t selectedRowIndexes];
    return proposed;
}
- (void)tableViewSelectionDidChange:(NSNotification *)n { [_browser _selectionChangedInColumn:self]; }
- (void)_clicked:(id)sender { [_browser _clickedColumn:self]; }
- (void)_doubleClicked:(id)sender { [_browser _doubleClickedColumn:self]; }
@end

/* the browser's document view: the columns side by side, with their titles above */
@interface FerryBrowserStrip : NSView {
@public
    NSBrowser *_browser;   /* not retained */
}
@end

@implementation FerryBrowserStrip
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty
{
    NSBrowser *b = _browser;
    NSColor *bg = [b backgroundColor];
    if (bg) {
        [bg setFill];
        NSRectFill(dirty);
    }
    NSInteger n = [b lastColumn] + 1, shown = MAX(n, [b numberOfVisibleColumns]);
    [[NSColor separatorColor] setFill];
    for (NSInteger i = 0; i < shown; i++) {
        NSRect f = [b frameOfColumn:i];
        if ([b isTitled])
            [b drawTitleOfColumn:i inRect:[b titleFrameOfColumn:i]];
        if ([b separatesColumns] || YES)
            NSRectFill(NSMakeRect(NSMaxX(f), 0, 1, [self bounds].size.height));
    }
}
@end

/* ---- the browser ----------------------------------------------------------------------- */

@implementation NSBrowser {
    id _delegate;          /* not retained */
    NSScrollView *_strip_scroll;
    FerryBrowserStrip *_strip;
    NSMutableArray *_columns;
    NSMutableDictionary *_titles;
    id _prototype;
    Class _cellClass;
    SEL _doubleAction;
    NSString *_separator;
    NSColor *_background;
    NSString *_autosaveName;
    CGFloat _minWidth, _rowHeight, _defaultWidth;
    NSInteger _maxVisible, _clickedRow, _clickedColumn;
    NSBrowserColumnResizingType _resizing;
    BOOL _multiple, _branchSelection, _empty, _titled, _hasScroller, _autohides, _separates, _reuses;
    BOOL _titleFromPrevious, _sendsOnArrows, _acceptsArrows, _typeSelect, _prefersAll, _inKey, _changing;
}

+ (Class)cellClass { return [NSBrowserCell class]; }
+ (void)removeSavedColumnsWithAutosaveName:(NSString *)name {}

- (void)_setUp
{
    _columns = [[NSMutableArray alloc] init];
    _titles = [[NSMutableDictionary alloc] init];
    _cellClass = [NSBrowserCell class];
    _separator = [@"/" copy];
    _minWidth = 100;
    _rowHeight = 17;
    _maxVisible = 3;
    _clickedRow = _clickedColumn = -1;
    _branchSelection = _empty = _hasScroller = _autohides = _separates = YES;
    _sendsOnArrows = _acceptsArrows = _typeSelect = YES;
    _titled = NO;
    _resizing = NSBrowserAutoColumnResizing;
    _background = [[NSColor controlBackgroundColor] retain];
    _strip_scroll = [[NSScrollView alloc] initWithFrame:[self bounds]];
    [_strip_scroll setHasVerticalScroller:NO];
    [_strip_scroll setHasHorizontalScroller:YES];
    [_strip_scroll setAutohidesScrollers:YES];
    [_strip_scroll setBorderType:NSNoBorder];
    [_strip_scroll setDrawsBackground:NO];
    [_strip_scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    _strip = [[FerryBrowserStrip alloc] initWithFrame:[self bounds]];
    _strip->_browser = self;
    [_strip_scroll setDocumentView:_strip];
    [self addSubview:_strip_scroll];
}

- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame]))
        [self _setUp];
    return self;
}

/* A nib's browser: the settings Interface Builder keeps for it. */
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if (!(self = [super initWithCoder:coder]))
        return nil;
    [self _setUp];
    if (![coder allowsKeyedCoding])
        return self;
    if ([coder containsValueForKey:@"NSMinColumnWidth"])
        _minWidth = [coder decodeDoubleForKey:@"NSMinColumnWidth"];
    if ([coder containsValueForKey:@"NSMaxNumberOfVisibleColumns"])
        _maxVisible = [coder decodeIntegerForKey:@"NSMaxNumberOfVisibleColumns"];
    if ([coder containsValueForKey:@"NSRowHeight"])
        _rowHeight = [coder decodeDoubleForKey:@"NSRowHeight"];
    if ([coder containsValueForKey:@"NSColumnResizingType"])
        _resizing = (NSBrowserColumnResizingType)[coder decodeIntegerForKey:@"NSColumnResizingType"];
    id v = [coder decodeObjectForKey:@"NSPathSeparator"];
    if ([v isKindOfClass:[NSString class]])
        [self setPathSeparator:v];
    v = [coder decodeObjectForKey:@"NSFirstColumnTitle"];
    if ([v isKindOfClass:[NSString class]])
        [_titles setObject:v forKey:@0];
    v = [coder decodeObjectForKey:@"NSCellPrototype"];
    if ([v isKindOfClass:[NSCell class]])
        [self setCellPrototype:v];
    if ([coder containsValueForKey:@"NSAllowsMultipleSelection"])
        _multiple = [coder decodeBoolForKey:@"NSAllowsMultipleSelection"];
    if ([coder containsValueForKey:@"NSTitled"])
        _titled = [coder decodeBoolForKey:@"NSTitled"];
    return self;
}

- (void)dealloc
{
    [_columns release];
    [_titles release];
    [_prototype release];
    [_separator release];
    [_background release];
    [_autosaveName release];
    _strip->_browser = nil;
    [_strip release];
    [_strip_scroll release];
    [super dealloc];
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }

/* ---- settings ---- */

- (id)delegate { return _delegate; }
- (id)_delegate { return _delegate; }
- (void)setDelegate:(id)delegate
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_delegate)
        [nc removeObserver:_delegate name:NSBrowserColumnConfigurationDidChangeNotification object:self];
    _delegate = delegate;
    if ([delegate respondsToSelector:@selector(browserColumnConfigurationDidChange:)])
        [nc addObserver:delegate selector:@selector(browserColumnConfigurationDidChange:)
                   name:NSBrowserColumnConfigurationDidChangeNotification object:self];
}
- (int)_kind
{
    id d = _delegate;
    if ([d respondsToSelector:@selector(browser:numberOfChildrenOfItem:)] &&
        [d respondsToSelector:@selector(browser:child:ofItem:)])
        return BY_ITEMS;
    if ([d respondsToSelector:@selector(browser:numberOfRowsInColumn:)])
        return BY_ROWS;
    if ([d respondsToSelector:@selector(browser:createRowsForColumn:inMatrix:)])
        return BY_MATRIX;
    return 0;
}

- (SEL)doubleAction { return _doubleAction; }
- (void)setDoubleAction:(SEL)a { _doubleAction = a; }
- (void)setCellClass:(Class)c
{
    _cellClass = c ?: [NSBrowserCell class];
    [_prototype release];
    _prototype = nil;
}
- (id)cellPrototype
{
    if (!_prototype)
        _prototype = [[_cellClass alloc] initTextCell:@""];
    return _prototype;
}
- (void)setCellPrototype:(id)cell
{
    [cell retain];
    [_prototype release];
    _prototype = cell;
    if (cell)
        _cellClass = [cell class];
}
- (NSCell *)_newCell
{
    NSCell *c = [[self cellPrototype] copy];
    if (!c)
        c = [[NSBrowserCell alloc] initTextCell:@""];
    if ([self font] && ![c font])
        [c setFont:[self font]];
    return c;
}
- (BOOL)reusesColumns { return _reuses; }
- (void)setReusesColumns:(BOOL)b { _reuses = b; }
- (BOOL)hasHorizontalScroller { return _hasScroller; }
- (void)setHasHorizontalScroller:(BOOL)b
{
    _hasScroller = b;
    [_strip_scroll setHasHorizontalScroller:b];
    [self tile];
}
- (BOOL)autohidesScroller { return _autohides; }
- (void)setAutohidesScroller:(BOOL)b
{
    _autohides = b;
    [_strip_scroll setAutohidesScrollers:b];
}
- (BOOL)separatesColumns { return _separates; }
- (void)setSeparatesColumns:(BOOL)b { _separates = b; [_strip setNeedsDisplay:YES]; }
- (BOOL)isTitled { return _titled; }
- (void)setTitled:(BOOL)b
{
    _titled = b;
    [self tile];
}
- (CGFloat)minColumnWidth { return _minWidth; }
- (void)setMinColumnWidth:(CGFloat)w
{
    _minWidth = w;
    [self tile];
}
- (NSInteger)maxVisibleColumns { return _maxVisible; }
- (void)setMaxVisibleColumns:(NSInteger)n
{
    _maxVisible = n;
    [self tile];
}
- (BOOL)allowsMultipleSelection { return _multiple; }
- (void)setAllowsMultipleSelection:(BOOL)b
{
    _multiple = b;
    for (FerryBrowserColumn *c in _columns)
        [c->_table setAllowsMultipleSelection:b];
}
- (BOOL)allowsBranchSelection { return _branchSelection; }
- (void)setAllowsBranchSelection:(BOOL)b { _branchSelection = b; }
- (BOOL)allowsEmptySelection { return _empty; }
- (void)setAllowsEmptySelection:(BOOL)b { _empty = b; }
- (BOOL)takesTitleFromPreviousColumn { return _titleFromPrevious; }
- (void)setTakesTitleFromPreviousColumn:(BOOL)b { _titleFromPrevious = b; }
- (BOOL)sendsActionOnArrowKeys { return _sendsOnArrows; }
- (void)setSendsActionOnArrowKeys:(BOOL)b { _sendsOnArrows = b; }
- (BOOL)acceptsArrowKeys { return _acceptsArrows; }
- (void)setAcceptsArrowKeys:(BOOL)b { _acceptsArrows = b; }
- (BOOL)allowsTypeSelect { return _typeSelect; }
- (void)setAllowsTypeSelect:(BOOL)b
{
    _typeSelect = b;
    for (FerryBrowserColumn *c in _columns)
        [c->_table setAllowsTypeSelect:b];
}
- (NSColor *)backgroundColor { return _background; }
- (void)setBackgroundColor:(NSColor *)c
{
    [_background release];
    _background = [c copy];
    [_strip setNeedsDisplay:YES];
}
- (CGFloat)rowHeight { return _rowHeight; }
- (void)setRowHeight:(CGFloat)h
{
    _rowHeight = h > 0 ? h : 17;
    for (FerryBrowserColumn *c in _columns)
        [c->_table setRowHeight:_rowHeight];
}
- (NSBrowserColumnResizingType)columnResizingType { return _resizing; }
- (void)setColumnResizingType:(NSBrowserColumnResizingType)t
{
    _resizing = t;
    [self tile];
}
- (BOOL)prefersAllColumnUserResizing { return _prefersAll; }
- (void)setPrefersAllColumnUserResizing:(BOOL)b { _prefersAll = b; }
- (NSString *)columnsAutosaveName { return _autosaveName; }
- (void)setColumnsAutosaveName:(NSString *)n
{
    [_autosaveName release];
    _autosaveName = [n copy];
}
- (NSString *)pathSeparator { return _separator; }
- (void)setPathSeparator:(NSString *)s
{
    [_separator release];
    _separator = [s length] ? [s copy] : [@"/" copy];
}
- (CGFloat)defaultColumnWidth { return _defaultWidth; }
- (void)setDefaultColumnWidth:(CGFloat)w
{
    _defaultWidth = w;
    [self tile];
}
- (void)setDraggingSourceOperationMask:(NSDragOperation)mask forLocal:(BOOL)isLocal {}
- (NSInteger)clickedRow { return _clickedRow; }
- (NSInteger)clickedColumn { return _clickedColumn; }
- (void)_noteClickAtRow:(NSInteger)row column:(NSInteger)column
{
    _clickedRow = row;
    _clickedColumn = column;
}
- (CGFloat)titleHeight { return _titled ? 21 : 0; }

/* ---- the columns ---- */

- (BOOL)isLoaded { return [_columns count] > 0; }
- (FerryBrowserColumn *)_column:(NSInteger)i
{
    return i >= 0 && i < (NSInteger)[_columns count] ? [_columns objectAtIndex:(NSUInteger)i] : nil;
}
- (NSInteger)lastColumn { return (NSInteger)[_columns count] - 1; }

- (void)_dropColumnsAfter:(NSInteger)last
{
    NSInteger old = [self lastColumn];
    while ((NSInteger)[_columns count] > last + 1 && [_columns count]) {
        FerryBrowserColumn *c = [_columns lastObject];
        if ([[self window] firstResponder] == c->_table)
            [[self window] makeFirstResponder:last >= 0 ? [self _column:last]->_table : self];
        [c->_scroll removeFromSuperview];
        [_columns removeLastObject];
    }
    if (last >= 0 && last < (NSInteger)[_columns count])
        [self _column:last]->_branchRow = -1;
    if (old != [self lastColumn])
        [self _lastColumnChangedFrom:old];
}

- (void)_lastColumnChangedFrom:(NSInteger)old
{
    if ([_delegate respondsToSelector:@selector(browser:didChangeLastColumn:toColumn:)])
        [_delegate browser:self didChangeLastColumn:old toColumn:[self lastColumn]];
    [self tile];
}

- (FerryBrowserColumn *)_addColumnWithParent:(id)parent
{
    NSInteger old = [self lastColumn];
    FerryBrowserColumn *c = [[FerryBrowserColumn alloc] initWithBrowser:self index:(NSInteger)[_columns count]
                                                                 parent:parent];
    [_columns addObject:c];
    [c release];
    [_strip addSubview:c->_scroll];
    [self _lastColumnChangedFrom:old];
    return c;
}

- (id)_rootItem
{
    return [_delegate respondsToSelector:@selector(rootItemForBrowser:)] ? [_delegate rootItemForBrowser:self] : nil;
}

- (void)loadColumnZero
{
    [self _dropColumnsAfter:-1];
    if (![self _kind])
        return;
    [self _addColumnWithParent:[self _kind] == BY_ITEMS ? [self _rootItem] : nil];
    [self scrollColumnToVisible:0];
}

- (void)addColumn
{
    if (![self isLoaded]) {
        [self loadColumnZero];
        return;
    }
    FerryBrowserColumn *last = [_columns lastObject];
    NSInteger row = [last->_table selectedRow];
    id parent = [self _kind] == BY_ITEMS ? [last itemAtRow:row] : nil;
    last->_branchRow = row;
    [self _addColumnWithParent:parent];
}

- (void)setLastColumn:(NSInteger)column
{
    if (column < 0) {
        [self _dropColumnsAfter:-1];
        return;
    }
    [self _dropColumnsAfter:column];
}

- (void)reloadColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (!c)
        return;
    NSIndexSet *keep = [[[c->_table selectedRowIndexes] copy] autorelease];
    NSMutableArray *keptItems = nil;   /* by items: the choice follows its items, wherever they move */
    if (c->_items) {
        keptItems = [NSMutableArray array];
        [keep enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
          id item = [c itemAtRow:(NSInteger)i];
          if (item)
              [keptItems addObject:item];
        }];
    }
    id branchItem = c->_items ? [[[c itemAtRow:c->_branchRow] retain] autorelease] : nil;
    if ([self _kind] == BY_ITEMS && column > 0) {
        FerryBrowserColumn *prev = [self _column:column - 1];
        id parent = [prev itemAtRow:prev->_branchRow];
        [parent retain];
        [c->_parent release];
        c->_parent = parent;
    } else if ([self _kind] == BY_ITEMS) {
        id root = [[self _rootItem] retain];
        [c->_parent release];
        c->_parent = root;
    }
    [c load];
    _changing = YES;
    [c->_table reloadData];
    NSMutableIndexSet *sel = [NSMutableIndexSet indexSet];
    NSInteger branch = c->_branchRow;
    if (keptItems) {
        branch = -1;
        for (NSInteger r = 0; r < c->_count; r++) {
            id item = [c itemAtRow:r];
            if ([keptItems indexOfObjectIdenticalTo:item] != NSNotFound)
                [sel addIndex:(NSUInteger)r];
            if (item && item == branchItem)
                branch = r;
        }
    } else
        [keep enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
          if ((NSInteger)i < c->_count)
              [sel addIndex:i];
        }];
    [c->_table selectRowIndexes:sel byExtendingSelection:NO];
    _changing = NO;
    c->_branchRow = -1;
    if ([sel count] == 1 && (NSInteger)[sel firstIndex] == branch && ![c isLeafRow:branch] &&
        (NSInteger)[_columns count] > column + 1) {
        /* the same branch stays chosen: the column after it is kept */
        c->_branchRow = branch;
        return;
    }
    [self _selectionChangedInColumn:c];
}

- (void)reloadDataForRowIndexes:(NSIndexSet *)rows inColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (!c)
        return;
    [rows enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
      if ((NSInteger)i < c->_count && c->_items)
          [c->_items replaceObjectAtIndex:i withObject:[NSNull null]];
      if ((NSInteger)i < c->_count && c->_cells && [[c->_cells objectAtIndex:i] isKindOfClass:[NSBrowserCell class]] &&
          [self _kind] == BY_ROWS)
          [(NSBrowserCell *)[c->_cells objectAtIndex:i] setLoaded:NO];
    }];
    [c->_table setNeedsDisplay:YES];
}

- (void)validateVisibleColumns
{
    if (![_delegate respondsToSelector:@selector(browser:isColumnValid:)])
        return;
    for (NSInteger i = 0; i < (NSInteger)[_columns count]; i++)
        if (![_delegate browser:self isColumnValid:i]) {
            [self reloadColumn:i];
            return;
        }
}

/* A column's choice changed: a single branch shows its children in the
 * next column; anything else leaves no column after it. */
- (void)_selectionChangedInColumn:(FerryBrowserColumn *)c
{
    if (_changing)
        return;
    NSInteger i = c->_index;
    NSIndexSet *sel = [c->_table selectedRowIndexes];
    if ([sel count] == 1 && ![c isLeafRow:(NSInteger)[sel firstIndex]]) {
        NSInteger row = (NSInteger)[sel firstIndex];
        if (c->_branchRow == row && (NSInteger)[_columns count] > i + 1)
            return;
        [self _dropColumnsAfter:i];
        c->_branchRow = row;
        [self _addColumnWithParent:[self _kind] == BY_ITEMS ? [c itemAtRow:row] : nil];
        [self scrollColumnToVisible:i + 1];
    } else {
        [self _dropColumnsAfter:i];
    }
    [_strip setNeedsDisplay:YES];
}

- (void)_clickedColumn:(FerryBrowserColumn *)c
{
    [self sendAction:[self action] to:[self target]];
}
- (void)_doubleClickedColumn:(FerryBrowserColumn *)c
{
    if (_doubleAction)
        [self sendAction:_doubleAction to:[self target]];
}
- (BOOL)sendAction { return [self sendAction:[self action] to:[self target]]; }
- (void)doClick:(id)sender { [self sendAction]; }
- (void)doDoubleClick:(id)sender
{
    if (_doubleAction)
        [self sendAction:_doubleAction to:[self target]];
}

/* Left and right move between columns; up and down are the column's own,
 * with the action sent when the choice moves. */
- (BOOL)_keyDown:(NSEvent *)e inColumn:(FerryBrowserColumn *)c
{
    NSString *k = [e charactersIgnoringModifiers];
    unichar ch = [k length] ? [k characterAtIndex:0] : 0;
    NSInteger i = c->_index;
    if (_acceptsArrows && ch == NSLeftArrowFunctionKey) {
        if (i == 0)
            return YES;
        _changing = YES;
        [c->_table deselectAll:nil];
        _changing = NO;
        [self _dropColumnsAfter:i];   /* this column, the parent's children, stays */
        FerryBrowserColumn *prev = [self _column:i - 1];
        prev->_branchRow = [prev->_table selectedRow];
        [[self window] makeFirstResponder:prev->_table];
        [self scrollColumnToVisible:i - 1];
        if (_sendsOnArrows)
            [self sendAction];
        return YES;
    }
    if (_acceptsArrows && ch == NSRightArrowFunctionKey) {
        FerryBrowserColumn *next = [self _column:i + 1];
        if (next && next->_count > 0) {
            [next->_table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [[self window] makeFirstResponder:next->_table];
            [self scrollColumnToVisible:i + 1];
            if (_sendsOnArrows)
                [self sendAction];
        }
        return YES;
    }
    return NO;   /* up, down and typing are the table's own */
}
- (void)_arrowMovedInColumn:(FerryBrowserColumn *)c
{
    if (_sendsOnArrows)
        [self sendAction];
}

/* ---- choosing ---- */

- (NSInteger)selectedColumn
{
    for (NSInteger i = (NSInteger)[_columns count] - 1; i >= 0; i--)
        if ([[[self _column:i]->_table selectedRowIndexes] count])
            return i;
    return -1;
}
- (NSInteger)selectedRowInColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    return c ? [c->_table selectedRow] : -1;
}
- (NSIndexSet *)selectedRowIndexesInColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    return c ? [[[c->_table selectedRowIndexes] copy] autorelease] : nil;
}
- (void)selectRowIndexes:(NSIndexSet *)indexes inColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (!c)
        return;
    [c->_table selectRowIndexes:indexes ?: [NSIndexSet indexSet] byExtendingSelection:NO];
    [self _selectionChangedInColumn:c];
}
- (void)selectRow:(NSInteger)row inColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (!c || row < 0 || row >= c->_count)
        return;
    [self selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] inColumn:column];
    [c->_table scrollRowToVisible:row];
}

- (id)_cellCopy:(FerryBrowserColumn *)c row:(NSInteger)row
{
    NSCell *cell = [c cellAtRow:row];
    if (c->_cells)
        return cell;
    return [[cell copy] autorelease];   /* by items: one cell is shown for every row */
}
- (id)loadedCellAtRow:(NSInteger)row column:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    return c && row >= 0 && row < c->_count ? [self _cellCopy:c row:row] : nil;
}
- (id)selectedCellInColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    NSInteger row = c ? [c->_table selectedRow] : -1;
    return row >= 0 ? [self _cellCopy:c row:row] : nil;
}
- (id)selectedCell { return [self selectedCellInColumn:[self selectedColumn]]; }
- (NSArray *)selectedCells
{
    NSInteger col = [self selectedColumn];
    FerryBrowserColumn *c = [self _column:col];
    NSMutableArray *a = [NSMutableArray array];
    [[c->_table selectedRowIndexes] enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
      id cell = [self _cellCopy:c row:(NSInteger)i];
      if (cell)
          [a addObject:cell];
    }];
    return a;
}

- (NSMatrix *)matrixInColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (!c)
        return nil;
    if (!c->_matrix) {
        c->_matrix = [[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) mode:NSListModeMatrix
                                           prototype:[self cellPrototype] numberOfRows:c->_count numberOfColumns:1];
        for (NSInteger r = 0; r < c->_count; r++)
            [c->_matrix putCell:[self _cellCopy:c row:r] atRow:r column:0];
    }
    NSInteger sel = [c->_table selectedRow];
    if (sel >= 0)
        [c->_matrix selectCellAtRow:sel column:0];
    return c->_matrix;
}
- (NSInteger)columnOfMatrix:(NSMatrix *)matrix
{
    for (FerryBrowserColumn *c in _columns)
        if (c->_matrix == matrix)
            return c->_index;
    return -1;
}

/* ---- items ---- */

- (BOOL)isLeafItem:(id)item
{
    if ([_delegate respondsToSelector:@selector(browser:isLeafItem:)])
        return [_delegate browser:self isLeafItem:item];
    return [_delegate browser:self numberOfChildrenOfItem:item] == 0;
}
- (id)parentForItemsInColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (c)
        return c->_parent;
    return column == 0 ? [self _rootItem] : nil;
}
- (id)itemAtRow:(NSInteger)row inColumn:(NSInteger)column { return [[self _column:column] itemAtRow:row]; }
- (id)itemAtIndexPath:(NSIndexPath *)path
{
    id item = [self _rootItem];
    for (NSUInteger i = 0; i < [path length]; i++) {
        NSInteger n = [_delegate browser:self numberOfChildrenOfItem:item];
        NSInteger at = (NSInteger)[path indexAtPosition:i];
        if (at < 0 || at >= n)
            return nil;
        item = [_delegate browser:self child:at ofItem:item];
    }
    return item;
}
- (NSIndexPath *)indexPathForColumn:(NSInteger)column
{
    NSIndexPath *p = [[[NSIndexPath alloc] init] autorelease];
    for (NSInteger i = 0; i < column && i < (NSInteger)[_columns count]; i++) {
        NSInteger r = [[self _column:i]->_table selectedRow];
        if (r < 0)
            break;
        p = [p indexPathByAddingIndex:(NSUInteger)r];
    }
    return p;
}
- (NSIndexPath *)selectionIndexPath
{
    NSInteger col = [self selectedColumn];
    return col < 0 ? nil : [self indexPathForColumn:col + 1];
}
- (void)setSelectionIndexPath:(NSIndexPath *)path
{
    if (![self isLoaded])
        [self loadColumnZero];
    if (![path length]) {
        [self selectRowIndexes:[NSIndexSet indexSet] inColumn:0];
        return;
    }
    for (NSUInteger i = 0; i < [path length]; i++)
        [self selectRow:(NSInteger)[path indexAtPosition:i] inColumn:(NSInteger)i];
    [self _dropColumnsAfter:(NSInteger)[path length] - 1 + ([self _column:(NSInteger)[path length] - 1] &&
                                                            [self _column:(NSInteger)[path length] - 1]->_branchRow >= 0)];
}
- (NSArray *)selectionIndexPaths
{
    NSInteger col = [self selectedColumn];
    if (col < 0)
        return @[];
    NSIndexPath *base = [self indexPathForColumn:col];
    NSMutableArray *a = [NSMutableArray array];
    [[[self _column:col]->_table selectedRowIndexes] enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
      [a addObject:[base indexPathByAddingIndex:i]];
    }];
    return a;
}
- (void)setSelectionIndexPaths:(NSArray *)paths
{
    if (![paths count]) {
        [self setSelectionIndexPath:nil];
        return;
    }
    NSIndexPath *first = [paths objectAtIndex:0];
    [self setSelectionIndexPath:[first indexPathByRemovingLastIndex]];
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (NSIndexPath *p in paths)
        [rows addIndex:[p indexAtPosition:[p length] - 1]];
    NSInteger col = (NSInteger)[first length] - 1;
    if (![self _column:col])
        [self addColumn];
    [self selectRowIndexes:rows inColumn:col];
}

/* ---- paths and titles ---- */

- (NSString *)pathToColumn:(NSInteger)column
{
    NSMutableString *s = [NSMutableString stringWithString:_separator];
    for (NSInteger i = 0; i < column && i < (NSInteger)[_columns count]; i++) {
        FerryBrowserColumn *c = [self _column:i];
        NSInteger r = [c->_table selectedRow];
        if (r < 0)
            break;
        if (i > 0)
            [s appendString:_separator];
        [s appendString:[c stringAtRow:r] ?: @""];
    }
    return s;
}
- (NSString *)path { return [self pathToColumn:[self selectedColumn] + 1]; }
- (BOOL)setPath:(NSString *)path
{
    if (![self isLoaded])
        [self loadColumnZero];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *p in [path componentsSeparatedByString:_separator])
        if ([p length])
            [parts addObject:p];
    if (![parts count]) {
        [self selectRowIndexes:[NSIndexSet indexSet] inColumn:0];
        return YES;
    }
    for (NSUInteger i = 0; i < [parts count]; i++) {
        FerryBrowserColumn *c = [self _column:(NSInteger)i];
        if (!c)
            return NO;
        NSInteger found = -1;
        if ([_delegate respondsToSelector:@selector(browser:selectCellWithString:inColumn:)]) {
            if (![_delegate browser:self selectCellWithString:[parts objectAtIndex:i] inColumn:(NSInteger)i])
                return NO;
            found = [c->_table selectedRow];
        } else {
            for (NSInteger r = 0; r < c->_count && found < 0; r++)
                if ([[c stringAtRow:r] isEqualToString:[parts objectAtIndex:i]])
                    found = r;
        }
        if (found < 0)
            return NO;
        [self selectRow:found inColumn:(NSInteger)i];
    }
    return YES;
}
- (void)setTitle:(NSString *)title ofColumn:(NSInteger)column
{
    if (title)
        [_titles setObject:[[title copy] autorelease] forKey:@(column)];
    else
        [_titles removeObjectForKey:@(column)];
    [_strip setNeedsDisplay:YES];
}
- (NSString *)titleOfColumn:(NSInteger)column
{
    if ([_delegate respondsToSelector:@selector(browser:titleOfColumn:)])
        return [_delegate browser:self titleOfColumn:column];
    NSString *t = [_titles objectForKey:@(column)];
    if (t || !_titleFromPrevious || column <= 0)
        return t ?: @"";
    FerryBrowserColumn *prev = [self _column:column - 1];
    NSInteger r = prev ? [prev->_table selectedRow] : -1;
    return r >= 0 ? [prev stringAtRow:r] : @"";
}

/* ---- geometry ---- */

- (CGFloat)_widthOfColumn:(NSInteger)i
{
    FerryBrowserColumn *c = [self _column:i];
    if (c && c->_width > 0)
        return c->_width;
    if (_defaultWidth > 0 && _resizing != NSBrowserAutoColumnResizing)
        return _defaultWidth;
    NSInteger n = _maxVisible > 0 ? _maxVisible : 3;
    CGFloat w = floor(([self bounds].size.width - (n - 1)) / n);
    if (_resizing == NSBrowserAutoColumnResizing) {
        /* as many as fit at the least width, sharing the width */
        while (n > 1 && w < _minWidth) {
            n--;
            w = floor(([self bounds].size.width - (n - 1)) / n);
        }
    }
    return fmax(w, fmin(_minWidth, [self bounds].size.width));
}
- (CGFloat)widthOfColumn:(NSInteger)column { return [self _widthOfColumn:column]; }
- (void)setWidth:(CGFloat)w ofColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (c)
        c->_width = w;
    else if (column >= (NSInteger)[_columns count])
        _defaultWidth = w;
    [self tile];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBrowserColumnConfigurationDidChangeNotification
                                                        object:self];
}
- (CGFloat)columnContentWidthForColumnWidth:(CGFloat)w { return w - 2; }
- (CGFloat)columnWidthForColumnContentWidth:(CGFloat)w { return w + 2; }

- (CGFloat)_stripHeight { return [[_strip_scroll contentView] bounds].size.height; }

- (NSRect)frameOfColumn:(NSInteger)column
{
    CGFloat x = 0;
    for (NSInteger i = 0; i < column; i++)
        x += [self _widthOfColumn:i] + 1;
    return NSMakeRect(x, 0, [self _widthOfColumn:column], [self _stripHeight]);
}
- (NSRect)frameOfInsideOfColumn:(NSInteger)column
{
    NSRect f = [self frameOfColumn:column];
    CGFloat t = [self titleHeight];
    return NSMakeRect(f.origin.x, f.origin.y + t, f.size.width, f.size.height - t);
}
- (NSRect)titleFrameOfColumn:(NSInteger)column
{
    NSRect f = [self frameOfColumn:column];
    return NSMakeRect(f.origin.x, 0, f.size.width, [self titleHeight]);
}
- (void)drawTitleOfColumn:(NSInteger)column inRect:(NSRect)rect
{
    if (NSIsEmptyRect(rect))
        return;
    NSString *t = [self titleOfColumn:column];
    ATableDrawTextLine(AAttributed(t ?: @"", [NSFont systemFontOfSize:11], [NSColor secondaryLabelColor]),
                       NSInsetRect(rect, 6, 0), NSTextAlignmentCenter, YES);
    [[NSColor separatorColor] setFill];
    NSRectFill(NSMakeRect(rect.origin.x, NSMaxY(rect) - 1, rect.size.width, 1));
}
- (NSRect)frameOfRow:(NSInteger)row inColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (!c)
        return NSZeroRect;
    NSRect r = [c->_table rectOfRow:row];
    return [self convertRect:r fromView:c->_table];
}
- (BOOL)getRow:(NSInteger *)row column:(NSInteger *)column forPoint:(NSPoint)point
{
    for (FerryBrowserColumn *c in _columns) {
        NSPoint p = [c->_table convertPoint:point fromView:self];
        NSRect visible = [c->_scroll convertRect:[c->_scroll bounds] toView:self];
        if (!NSPointInRect(point, visible))
            continue;
        NSInteger r = [c->_table rowAtPoint:p];
        if (row)
            *row = r;
        if (column)
            *column = c->_index;
        return r >= 0;
    }
    return NO;
}

- (NSInteger)numberOfVisibleColumns
{
    CGFloat w = [self bounds].size.width;
    NSInteger n = 0;
    for (CGFloat x = 0; x + 1 < w && n < 1000; n++)
        x += [self _widthOfColumn:n] + 1;
    return MAX(n, 1);
}
- (NSInteger)firstVisibleColumn
{
    CGFloat x = [[_strip_scroll contentView] bounds].origin.x;
    NSInteger i = 0;
    while (i < [self lastColumn] && NSMaxX([self frameOfColumn:i]) <= x + 1)
        i++;
    return [self isLoaded] ? i : -1;
}
- (NSInteger)lastVisibleColumn
{
    if (![self isLoaded])
        return -1;
    NSRect visible = [[_strip_scroll contentView] bounds];
    NSInteger i = [self firstVisibleColumn];
    while (i < [self lastColumn] && NSMaxX([self frameOfColumn:i + 1]) <= NSMaxX(visible) + 1)
        i++;
    return i;
}

- (void)scrollColumnToVisible:(NSInteger)column
{
    if (column < 0)
        return;
    [self tile];
    NSRect f = [self frameOfColumn:column];
    NSClipView *clip = [_strip_scroll contentView];
    NSRect visible = [clip bounds];
    CGFloat x = visible.origin.x;
    if (NSMaxX(f) > NSMaxX(visible))
        x = NSMaxX(f) - visible.size.width + 1;
    if (f.origin.x < x)
        x = f.origin.x;
    x = fmax(0, fmin(x, [_strip frame].size.width - visible.size.width));
    if (x != visible.origin.x) {
        if ([_delegate respondsToSelector:@selector(browserWillScroll:)])
            [_delegate browserWillScroll:self];
        [clip scrollToPoint:NSMakePoint(x, 0)];
        [_strip_scroll reflectScrolledClipView:clip];
        if ([_delegate respondsToSelector:@selector(browserDidScroll:)])
            [_delegate browserDidScroll:self];
    }
}
- (void)scrollColumnsLeftBy:(NSInteger)n { [self scrollColumnToVisible:MAX(0, [self firstVisibleColumn] - n)]; }
- (void)scrollColumnsRightBy:(NSInteger)n { [self scrollColumnToVisible:MIN([self lastColumn], [self lastVisibleColumn] + n)]; }
- (void)scrollRowToVisible:(NSInteger)row inColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (c)
        [c->_table scrollRowToVisible:row];
}
- (void)noteHeightOfRowsWithIndexesChanged:(NSIndexSet *)rows inColumn:(NSInteger)column
{
    FerryBrowserColumn *c = [self _column:column];
    if (c)
        [c->_table noteHeightOfRowsWithIndexesChanged:rows];
}
- (void)editItemAtIndexPath:(NSIndexPath *)path withEvent:(NSEvent *)event select:(BOOL)select {}

/* lays the columns out side by side in the strip, the strip as wide as they are */
- (void)tile
{
    [_strip_scroll setFrame:[self bounds]];
    CGFloat h = [self _stripHeight];
    NSInteger shown = MAX((NSInteger)[_columns count], [self numberOfVisibleColumns]);
    NSRect last = [self frameOfColumn:shown - 1];
    CGFloat width = fmax(NSMaxX(last), [[_strip_scroll contentView] bounds].size.width);
    [_strip setFrame:NSMakeRect(0, 0, width, h)];
    for (FerryBrowserColumn *c in _columns) {
        NSRect f = [self frameOfInsideOfColumn:c->_index];
        [c->_scroll setFrame:f];
        NSTableColumn *tc = [[c->_table tableColumns] firstObject];
        [tc setWidth:fmax(10, f.size.width - 2)];
    }
    [_strip setNeedsDisplay:YES];
}
- (void)resizeSubviewsWithOldSize:(NSSize)old
{
    [super resizeSubviewsWithOldSize:old];
    [self tile];
}
- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self tile];
}
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if ([self window] && ![self isLoaded] && [self _kind])
        [self loadColumnZero];
}

- (BOOL)acceptsFirstResponder { return YES; }
/* keys sent to the browser itself go to the column with the choice */
- (void)keyDown:(NSEvent *)e
{
    FerryBrowserColumn *c = [self _column:MAX(0, [self selectedColumn])];
    if (!c) {
        [super keyDown:e];
        return;
    }
    [[self window] makeFirstResponder:c->_table];
    [c->_table keyDown:e];
}
@end
