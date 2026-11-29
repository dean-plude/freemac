/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls that TextMate makes and Ferry had no answer for (freemac
 * 1.NEXT). Written from Apple's public documentation; no Apple code was
 * read. */
#import "AInternal.h"
#import <objc/runtime.h>

/* Since Mac OS X 10.11 the "no intrinsic size" value is a constant in
 * AppKit, not a number built into the program, so programs read it from
 * here; Ferry's own header keeps it a number (-1). */
#undef NSViewNoIntrinsicMetric
const CGFloat NSViewNoIntrinsicMetric = -1;

/* ---- scroll views ------------------------------------------------------------------- */

@implementation NSScrollView (FerryKnobStyle)
- (NSScrollerKnobStyle)scrollerKnobStyle
{
    return (NSScrollerKnobStyle)[[self verticalScroller] knobStyle];
}
- (void)setScrollerKnobStyle:(NSScrollerKnobStyle)style
{
    [[self verticalScroller] setKnobStyle:style];
    [[self horizontalScroller] setKnobStyle:style];
}
@end

/* ---- text blocks, tables and lists ---------------------------------------------------- */

/* Kept as values: Ferry lays text in a table cell out as plain paragraphs,
 * so the sizes, borders and alignment are remembered for whoever asks. */
@implementation NSTextBlock {
  @public
    CGFloat _dim[8];
    NSTextBlockValueType _dimType[8];
    CGFloat _width[3][4];
    NSTextBlockValueType _widthType[3][4];
    NSColor *_border[4];
}
@synthesize verticalAlignment = _verticalAlignment, backgroundColor = _backgroundColor;
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)init { return [super init]; }
- (void)dealloc
{
    [_backgroundColor release];
    for (int i = 0; i < 4; i++)
        [_border[i] release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSTextBlock *b = [[[self class] allocWithZone:zone] init];
    memcpy(b->_dim, _dim, sizeof _dim);
    memcpy(b->_dimType, _dimType, sizeof _dimType);
    memcpy(b->_width, _width, sizeof _width);
    memcpy(b->_widthType, _widthType, sizeof _widthType);
    for (int i = 0; i < 4; i++)
        b->_border[i] = [_border[i] retain];
    b->_verticalAlignment = _verticalAlignment;
    b->_backgroundColor = [_backgroundColor copy];
    return b;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (void)setValue:(CGFloat)val type:(NSTextBlockValueType)type forDimension:(NSTextBlockDimension)d
{
    if (d < 8) {
        _dim[d] = val;
        _dimType[d] = type;
    }
}
- (CGFloat)valueForDimension:(NSTextBlockDimension)d { return d < 8 ? _dim[d] : 0; }
- (NSTextBlockValueType)valueTypeForDimension:(NSTextBlockDimension)d { return d < 8 ? _dimType[d] : 0; }
- (void)setContentWidth:(CGFloat)val type:(NSTextBlockValueType)type
{
    [self setValue:val type:type forDimension:NSTextBlockWidth];
}
- (CGFloat)contentWidth { return _dim[NSTextBlockWidth]; }
- (NSTextBlockValueType)contentWidthValueType { return _dimType[NSTextBlockWidth]; }
static int layer_index(NSTextBlockLayer l) { return l < 0 ? 0 : l == 0 ? 1 : 2; }
- (void)setWidth:(CGFloat)val type:(NSTextBlockValueType)type forLayer:(NSTextBlockLayer)layer edge:(NSRectEdge)edge
{
    if ((NSUInteger)edge < 4) {
        _width[layer_index(layer)][edge] = val;
        _widthType[layer_index(layer)][edge] = type;
    }
}
- (void)setWidth:(CGFloat)val type:(NSTextBlockValueType)type forLayer:(NSTextBlockLayer)layer
{
    for (int e = 0; e < 4; e++)
        [self setWidth:val type:type forLayer:layer edge:(NSRectEdge)e];
}
- (CGFloat)widthForLayer:(NSTextBlockLayer)layer edge:(NSRectEdge)edge
{
    return (NSUInteger)edge < 4 ? _width[layer_index(layer)][edge] : 0;
}
- (NSTextBlockValueType)widthValueTypeForLayer:(NSTextBlockLayer)layer edge:(NSRectEdge)edge
{
    return (NSUInteger)edge < 4 ? _widthType[layer_index(layer)][edge] : 0;
}
- (void)setBorderColor:(NSColor *)color forEdge:(NSRectEdge)edge
{
    if ((NSUInteger)edge < 4) {
        [_border[edge] release];
        _border[edge] = [color retain];
    }
}
- (void)setBorderColor:(NSColor *)color
{
    for (int e = 0; e < 4; e++)
        [self setBorderColor:color forEdge:(NSRectEdge)e];
}
- (NSColor *)borderColorForEdge:(NSRectEdge)edge { return (NSUInteger)edge < 4 ? _border[edge] : nil; }
@end

@implementation NSTextTable
@synthesize numberOfColumns = _numberOfColumns, layoutAlgorithm = _layoutAlgorithm,
            collapsesBorders = _collapsesBorders, hidesEmptyCells = _hidesEmptyCells;
- (id)copyWithZone:(NSZone *)zone
{
    NSTextTable *t = [super copyWithZone:zone];
    t->_numberOfColumns = _numberOfColumns;
    t->_layoutAlgorithm = _layoutAlgorithm;
    t->_collapsesBorders = _collapsesBorders;
    t->_hidesEmptyCells = _hidesEmptyCells;
    return t;
}
@end

@implementation NSTextTableBlock
@synthesize table = _table, startingRow = _row, rowSpan = _rowSpan, startingColumn = _col, columnSpan = _colSpan;
- (instancetype)initWithTable:(NSTextTable *)table startingRow:(NSInteger)row rowSpan:(NSInteger)rowSpan
               startingColumn:(NSInteger)col columnSpan:(NSInteger)colSpan
{
    if ((self = [super init])) {
        _table = [table retain];
        _row = row;
        _rowSpan = rowSpan;
        _col = col;
        _colSpan = colSpan;
    }
    return self;
}
- (void)dealloc
{
    [_table release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSTextTableBlock *b = [super copyWithZone:zone];
    b->_table = [_table retain];
    b->_row = _row;
    b->_rowSpan = _rowSpan;
    b->_col = _col;
    b->_colSpan = _colSpan;
    return b;
}
@end

/* the marker formats, as the NSTextList reference names them: a CSS list
 * style name in braces */
NSTextListMarkerFormat const NSTextListMarkerBox = @"{box}", NSTextListMarkerCheck = @"{check}",
    NSTextListMarkerCircle = @"{circle}", NSTextListMarkerDiamond = @"{diamond}", NSTextListMarkerDisc = @"{disc}",
    NSTextListMarkerHyphen = @"{hyphen}", NSTextListMarkerSquare = @"{square}",
    NSTextListMarkerLowercaseHexadecimal = @"{lower-hexadecimal}",
    NSTextListMarkerUppercaseHexadecimal = @"{upper-hexadecimal}", NSTextListMarkerOctal = @"{octal}",
    NSTextListMarkerLowercaseAlpha = @"{lower-alpha}", NSTextListMarkerUppercaseAlpha = @"{upper-alpha}",
    NSTextListMarkerLowercaseLatin = @"{lower-latin}", NSTextListMarkerUppercaseLatin = @"{upper-latin}",
    NSTextListMarkerLowercaseRoman = @"{lower-roman}", NSTextListMarkerUppercaseRoman = @"{upper-roman}",
    NSTextListMarkerDecimal = @"{decimal}";

@implementation NSTextList
@synthesize markerFormat = _format, listOptions = _options, startingItemNumber = _start;
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithMarkerFormat:(NSTextListMarkerFormat)format options:(NSUInteger)mask
{
    if ((self = [super init])) {
        _format = [format copy];
        _options = mask;
        _start = 1;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithMarkerFormat:@"{disc}" options:0]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (void)dealloc
{
    [_format release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSTextList *l = [[NSTextList allocWithZone:zone] initWithMarkerFormat:_format options:_options];
    l->_start = _start;
    return l;
}
static NSString *alpha_marker(NSInteger n, BOOL upper)
{
    NSMutableString *s = [NSMutableString string];
    for (n = n < 1 ? 1 : n; n > 0; n = (n - 1) / 26)
        [s insertString:[NSString stringWithFormat:@"%c", (char)((upper ? 'A' : 'a') + (n - 1) % 26)] atIndex:0];
    return s;
}
static NSString *roman_marker(NSInteger n, BOOL upper)
{
    static const int v[] = {1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1};
    static const char *r[] = {"m", "cm", "d", "cd", "c", "xc", "l", "xl", "x", "ix", "v", "iv", "i"};
    NSMutableString *s = [NSMutableString string];
    for (int i = 0; i < 13 && n > 0; i++)
        while (n >= v[i]) {
            [s appendString:@(r[i])];
            n -= v[i];
        }
    return upper ? [s uppercaseString] : s;
}
/* The format names the marker between braces, with anything around it
 * kept: {disc}, {circle}, {square}, {decimal}, {lower-alpha} and so on. */
- (NSString *)markerForItemNumber:(NSInteger)n
{
    NSRange open = [_format rangeOfString:@"{"], close = [_format rangeOfString:@"}"];
    if (open.location == NSNotFound || close.location == NSNotFound || close.location < open.location)
        return _format;
    NSString *kind = [_format substringWithRange:NSMakeRange(open.location + 1, close.location - open.location - 1)];
    NSString *m;
    if ([kind isEqualToString:@"disc"])
        m = @"•";
    else if ([kind isEqualToString:@"circle"])
        m = @"◦";
    else if ([kind isEqualToString:@"square"])
        m = @"▪";
    else if ([kind isEqualToString:@"hyphen"])
        m = @"⁃";
    else if ([kind isEqualToString:@"check"])
        m = @"✓";
    else if ([kind isEqualToString:@"diamond"])
        m = @"◆";
    else if ([kind isEqualToString:@"box"])
        m = @"▫";
    else if ([kind isEqualToString:@"lower-alpha"] || [kind isEqualToString:@"lower-latin"])
        m = alpha_marker(n, NO);
    else if ([kind isEqualToString:@"upper-alpha"] || [kind isEqualToString:@"upper-latin"])
        m = alpha_marker(n, YES);
    else if ([kind isEqualToString:@"lower-roman"])
        m = roman_marker(n, NO);
    else if ([kind isEqualToString:@"upper-roman"])
        m = roman_marker(n, YES);
    else if ([kind isEqualToString:@"octal"])
        m = [NSString stringWithFormat:@"%lo", (long)n];
    else if ([kind isEqualToString:@"lower-hexadecimal"])
        m = [NSString stringWithFormat:@"%lx", (long)n];
    else if ([kind isEqualToString:@"upper-hexadecimal"])
        m = [NSString stringWithFormat:@"%lX", (long)n];
    else
        m = [NSString stringWithFormat:@"%ld", (long)n];
    return [NSString stringWithFormat:@"%@%@%@", [_format substringToIndex:open.location], m,
                                      [_format substringFromIndex:close.location + 1]];
}
@end
