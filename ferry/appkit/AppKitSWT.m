/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls that Eclipse's SWT toolkit makes, as DBeaver does, and Ferry
 * had no answer for (freemac 1.NEXT). Most are old names that still work on
 * a Mac. Written from Apple's public documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>

static char kFileWrapperIcon, kTemporaryAttributes, kImageInterpolation, kPatternPhase, kDocumentCursor, kUsesScreenFonts;

/* ---- images --------------------------------------------------------------------------- */

@implementation NSImage (FerrySWT)
/* the representation for a device described as NSScreen's deviceDescription
 * does; nil means the main screen */
- (NSImageRep *)bestRepresentationForDevice:(NSDictionary *)device
{
    return [self bestRepresentationForRect:NSZeroRect context:nil hints:nil];
}
@end

/* ---- data ----------------------------------------------------------------------------- */

@implementation NSData (FerrySWT)
/* all the bytes, as the older call without a length copied them */
- (void)getBytes:(void *)buffer
{
    [self getBytes:buffer length:[self length]];
}
@end

/* ---- views ---------------------------------------------------------------------------- */

@implementation NSView (FerrySWT)
- (BOOL)mouseDownCanMoveWindow { return [self isOpaque] ? NO : YES; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (BOOL)shouldDelayWindowOrderingForEvent:(NSEvent *)event { return NO; }
- (void)setAcceptsTouchEvents:(BOOL)flag {}
- (BOOL)acceptsTouchEvents { return NO; }
/* The rectangle's contents moved by delta: here the whole view is drawn
 * again, which gives the same picture. */
- (void)scrollRect:(NSRect)rect by:(NSSize)delta
{
    [self setNeedsDisplayInRect:rect];
    [self setNeedsDisplayInRect:NSOffsetRect(rect, delta.width, delta.height)];
}
- (void)scrollClipView:(NSClipView *)clip toPoint:(NSPoint)point
{
    [clip scrollToPoint:point];
}
/* Ferry's views aren't rotated: a rotation of 0 is kept, any other is noted */
- (void)setBoundsRotation:(CGFloat)angle
{
    if (angle != 0)
        AWarnOnce("-[NSView setBoundsRotation:] (views aren't rotated)");
}
- (CGFloat)boundsRotation { return 0; }
- (void)displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context
{
    if (!context) {
        [self setNeedsDisplayInRect:rect];
        [self displayIfNeeded];
        return;
    }
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:context];
    [self drawRect:rect];
    [NSGraphicsContext restoreGraphicsState];
}
@end

@implementation NSClipView (FerrySWT)
- (NSCursor *)documentCursor { return objc_getAssociatedObject(self, &kDocumentCursor); }
- (void)setDocumentCursor:(NSCursor *)cursor
{
    objc_setAssociatedObject(self, &kDocumentCursor, cursor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSControl (FerrySWT)
- (NSWritingDirection)baseWritingDirection { return NSWritingDirectionNatural; }
- (void)setBaseWritingDirection:(NSWritingDirection)direction {}
@end

/* ---- windows -------------------------------------------------------------------------- */

@implementation NSWindow (FerrySWT)
/* the narrowest frame that still shows the title and the window's buttons */
+ (CGFloat)minFrameWidthWithTitle:(NSString *)title styleMask:(NSWindowStyleMask)style
{
    CGFloat w = [title length] ? [title sizeWithAttributes:@{NSFontAttributeName : [NSFont titleBarFontOfSize:0]}].width : 0;
    return ceil(w + 80);
}
- (void)setShowsToolbarButton:(BOOL)flag {}
- (BOOL)showsToolbarButton { return NO; }
@end

@implementation NSBox (FerrySWT)
/* the title's cell, made from the title each time */
- (id)titleCell
{
    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell:[self title] ?: @""] autorelease];
    [cell setFont:[self titleFont]];
    return cell;
}
@end

@implementation NSCell (FerrySWT)
/* cells here are never cut short, so none needs an expansion frame */
- (NSRect)expansionFrameWithFrame:(NSRect)frame inView:(NSView *)view { return NSZeroRect; }
- (void)drawWithExpansionFrame:(NSRect)frame inView:(NSView *)view { [self drawWithFrame:frame inView:view]; }
@end

/* ---- drawing -------------------------------------------------------------------------- */

@implementation NSGraphicsContext (FerrySWT)
+ (NSGraphicsContext *)graphicsContextWithWindow:(NSWindow *)window
{
    [[window contentView] lockFocus];
    NSGraphicsContext *gc = [[[NSGraphicsContext currentContext] retain] autorelease];
    [[window contentView] unlockFocus];
    return gc;
}
- (NSImageInterpolation)imageInterpolation
{
    NSNumber *n = objc_getAssociatedObject(self, &kImageInterpolation);
    return n ? (NSImageInterpolation)[n integerValue] : NSImageInterpolationDefault;
}
- (void)setImageInterpolation:(NSImageInterpolation)value
{
    objc_setAssociatedObject(self, &kImageInterpolation, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    /* the values are Core Graphics' own qualities */
    CGContextRef cg = [self CGContext];
    if (cg && value <= 4)
        CGContextSetInterpolationQuality(cg, (CGInterpolationQuality)value);
}
- (NSPoint)patternPhase
{
    NSValue *v = objc_getAssociatedObject(self, &kPatternPhase);
    return v ? [v pointValue] : NSZeroPoint;
}
- (void)setPatternPhase:(NSPoint)phase
{
    objc_setAssociatedObject(self, &kPatternPhase, [NSValue valueWithPoint:phase], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

static CGFloat default_flatness = 0.6;

@implementation NSBezierPath (FerrySWT)
+ (CGFloat)defaultFlatness { return default_flatness; }
+ (void)setDefaultFlatness:(CGFloat)flatness { default_flatness = flatness; }
/* the path with its curves as runs of short lines */
- (NSBezierPath *)bezierPathByFlatteningPath
{
    NSBezierPath *flat = [NSBezierPath bezierPath];
    [flat setWindingRule:[self windingRule]];
    NSPoint cur = NSZeroPoint, start = NSZeroPoint;
    for (NSInteger i = 0; i < [self elementCount]; i++) {
        NSPoint p[3];
        switch ([self elementAtIndex:i associatedPoints:p]) {
        case NSBezierPathElementMoveTo:
            [flat moveToPoint:p[0]];
            cur = start = p[0];
            break;
        case NSBezierPathElementLineTo:
            [flat lineToPoint:p[0]];
            cur = p[0];
            break;
        case NSBezierPathElementCurveTo: {
            CGFloat len = hypot(p[0].x - cur.x, p[0].y - cur.y) + hypot(p[1].x - p[0].x, p[1].y - p[0].y) +
                          hypot(p[2].x - p[1].x, p[2].y - p[1].y);
            int n = (int)fmin(fmax(ceil(len / fmax(default_flatness * 4, 0.5)), 2), 200);
            for (int k = 1; k <= n; k++) {
                CGFloat t = (CGFloat)k / n, u = 1 - t;
                CGFloat a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
                [flat lineToPoint:NSMakePoint(a * cur.x + b * p[0].x + c * p[1].x + d * p[2].x,
                                              a * cur.y + b * p[0].y + c * p[1].y + d * p[2].y)];
            }
            cur = p[2];
            break;
        }
        case NSBezierPathElementClosePath:
            [flat closePath];
            cur = start;
            break;
        default:
            break;
        }
    }
    return flat;
}
@end

/* ---- text ----------------------------------------------------------------------------- */

@implementation NSAttributedString (FerrySWT)
/* the start of the next word after index, or of the word before it */
- (NSUInteger)nextWordFromIndex:(NSUInteger)index forward:(BOOL)forward
{
    NSString *s = [self string];
    NSUInteger n = [s length];
    NSCharacterSet *word = [NSCharacterSet alphanumericCharacterSet];
    if (forward) {
        NSUInteger i = MIN(index, n);
        while (i < n && [word characterIsMember:[s characterAtIndex:i]])
            i++;
        while (i < n && ![word characterIsMember:[s characterAtIndex:i]])
            i++;
        return i;
    }
    NSUInteger i = MIN(index, n);
    while (i > 0 && ![word characterIsMember:[s characterAtIndex:i - 1]])
        i--;
    while (i > 0 && [word characterIsMember:[s characterAtIndex:i - 1]])
        i--;
    return i;
}
@end

@implementation NSTextView (FerrySWT)
- (BOOL)shouldDrawInsertionPoint { return [self isEditable] && [[self window] firstResponder] == self; }
- (void)drawViewBackgroundInRect:(NSRect)rect
{
    if ([self drawsBackground]) {
        [[self backgroundColor] setFill];
        NSRectFill(rect);
    }
}
@end

@interface FerryTypesetter : NSObject
@end
@implementation FerryTypesetter
/* how far the baseline is above the bottom of the glyph's line fragment */
- (CGFloat)baselineOffsetInLayoutManager:(NSLayoutManager *)lm glyphIndex:(NSUInteger)i
{
    NSRect frag = [lm lineFragmentRectForGlyphAtIndex:i effectiveRange:NULL];
    NSTextStorage *ts = [lm textStorage];
    NSFont *f = i < [ts length] ? [ts attribute:NSFontAttributeName atIndex:i effectiveRange:NULL] : nil;
    return fmax(NSHeight(frag) - ceil([f ?: ADefaultFont() ascender]), 0);
}
@end

@implementation NSLayoutManager (FerrySWT)
/* the same answers whether or not more layout is allowed: Ferry lays the
 * whole text out at once */
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range withoutAdditionalLayout:(BOOL)flag
{
    return [self lineFragmentRectForGlyphAtIndex:i effectiveRange:range];
}
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range withoutAdditionalLayout:(BOOL)flag
{
    return [self lineFragmentUsedRectForGlyphAtIndex:i effectiveRange:range];
}
/* the glyph under a point, and how far across it the point is (0 to 1) */
- (NSUInteger)glyphIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c fractionOfDistanceThroughGlyph:(CGFloat *)fraction
{
    NSUInteger i = [self glyphIndexForPoint:p inTextContainer:c], n = [self numberOfGlyphs];
    if (fraction) {
        *fraction = 0;
        if (i < n) {
            NSRect g = [self boundingRectForGlyphRange:NSMakeRange(i, 1) inTextContainer:c];
            if (NSWidth(g) > 0)
                *fraction = fmin(fmax((p.x - NSMinX(g)) / NSWidth(g), 0), 1);
        }
    }
    return i;
}
- (BOOL)usesScreenFonts { return [objc_getAssociatedObject(self, &kUsesScreenFonts) boolValue]; }
- (void)setUsesScreenFonts:(BOOL)flag
{
    objc_setAssociatedObject(self, &kUsesScreenFonts, @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* The typesetter (freemac 1.NEXT, DBeaver): the layout manager lays out by
 * itself, so this small object only answers where a line's baseline sits. */
- (id)typesetter
{
    static id shared;
    if (!shared)
        shared = [FerryTypesetter new];
    return shared;
}
- (CGFloat)defaultBaselineOffsetForFont:(NSFont *)font { return ceil([font ascender]); }

/* Temporary attributes, such as a misspelling's underline, kept beside the
 * text storage; Ferry stores them but draws only the storage's own. */
- (NSMutableArray *)_ferryTemporaryAttributes
{
    NSMutableArray *a = objc_getAssociatedObject(self, &kTemporaryAttributes);
    if (!a) {
        a = [NSMutableArray array];
        objc_setAssociatedObject(self, &kTemporaryAttributes, a, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return a;
}
- (void)addTemporaryAttribute:(NSAttributedStringKey)name value:(id)value forCharacterRange:(NSRange)range
{
    if (name && value)
        [[self _ferryTemporaryAttributes] addObject:@[ name, value, [NSValue valueWithRange:range] ]];
}
- (void)addTemporaryAttributes:(NSDictionary *)attrs forCharacterRange:(NSRange)range
{
    for (NSAttributedStringKey k in attrs)
        [self addTemporaryAttribute:k value:attrs[k] forCharacterRange:range];
}
- (void)setTemporaryAttributes:(NSDictionary *)attrs forCharacterRange:(NSRange)range
{
    for (NSArray *e in [[[self _ferryTemporaryAttributes] copy] autorelease])
        if (NSIntersectionRange([e[2] rangeValue], range).length)
            [[self _ferryTemporaryAttributes] removeObject:e];
    [self addTemporaryAttributes:attrs forCharacterRange:range];
}
- (void)removeTemporaryAttribute:(NSAttributedStringKey)name forCharacterRange:(NSRange)range
{
    NSMutableArray *a = [self _ferryTemporaryAttributes];
    for (NSArray *e in [[a copy] autorelease])
        if ([e[0] isEqualToString:name] &&
            (NSIntersectionRange([e[2] rangeValue], range).length || !range.length))
            [a removeObject:e];
}
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSArray *e in [self _ferryTemporaryAttributes])
        if (NSLocationInRange(index, [e[2] rangeValue]))
            d[e[0]] = e[1];
    if (range)
        *range = NSMakeRange(index, 1);
    return d;
}

/* The glyphs: one for each character, the font's own glyph for it. */
- (NSUInteger)getGlyphs:(CGGlyph *)glyphs range:(NSRange)range
{
    NSTextStorage *ts = [self textStorage];
    NSString *s = [ts string];
    NSUInteger n = [s length];
    if (range.location >= n)
        return 0;
    range.length = MIN(range.length, n - range.location);
    for (NSUInteger i = 0; i < range.length; i++) {
        unichar c = [s characterAtIndex:range.location + i];
        NSFont *f = [ts attribute:NSFontAttributeName atIndex:range.location + i effectiveRange:NULL] ?: ADefaultFont();
        CGGlyph g = 0;
        CTFontGetGlyphsForCharacters((CTFontRef)f, &c, &g, 1);
        if (glyphs)
            glyphs[i] = g;
    }
    return range.length;
}
- (NSUInteger)getGlyphsInRange:(NSRange)range glyphs:(CGGlyph *)glyphs characterIndexes:(NSUInteger *)chars
             glyphInscriptions:(NSGlyphInscription *)inscriptions elasticBits:(BOOL *)elastic bidiLevels:(unsigned char *)bidi
{
    NSUInteger n = [self getGlyphs:glyphs range:range];
    for (NSUInteger i = 0; i < n; i++) {
        if (chars)
            chars[i] = range.location + i;
        if (inscriptions)
            inscriptions[i] = NSGlyphInscribeBase;
        if (elastic)
            elastic[i] = NO;
        if (bidi)
            bidi[i] = 0;
    }
    return n;
}
/* where the glyph sits in its line fragment: x from the fragment's left,
 * y the baseline from its top */
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)i
{
    NSRange line;
    NSRect frag = [self lineFragmentRectForGlyphAtIndex:i effectiveRange:&line];
    NSTextContainer *c = [[self textContainers] firstObject];
    NSRect g = [self boundingRectForGlyphRange:NSMakeRange(i, 0) inTextContainer:c];
    NSTextStorage *ts = [self textStorage];
    NSFont *f = i < [ts length] ? [ts attribute:NSFontAttributeName atIndex:i effectiveRange:NULL] : nil;
    return NSMakePoint(NSMinX(g) - NSMinX(frag), ceil([f ?: ADefaultFont() ascender]));
}

/* The rectangles a range covers, one for each line, in an array the layout
 * manager keeps until the next call, as on a Mac. */
static NSRect *rect_array(NSLayoutManager *lm, NSRange range, NSTextContainer *c, NSUInteger *count)
{
    static NSRect *rects;
    static NSUInteger capacity;
    NSUInteger n = 0, end = NSMaxRange(range), glyphs = [lm numberOfGlyphs];
    NSUInteger i = range.location;
    do {
        NSRange line = {0, 0};
        [lm lineFragmentRectForGlyphAtIndex:MIN(i, glyphs ? glyphs - 1 : 0) effectiveRange:&line];
        NSUInteger s = MAX(i, line.location), e = MIN(end, NSMaxRange(line));
        if (!line.length)
            e = end;
        NSRect r = [lm boundingRectForGlyphRange:NSMakeRange(s, e > s ? e - s : 0) inTextContainer:c];
        if (n == capacity) {
            capacity = capacity ? capacity * 2 : 16;
            rects = realloc(rects, capacity * sizeof *rects);
        }
        rects[n++] = r;
        if (!line.length || NSMaxRange(line) <= i)
            break;
        i = NSMaxRange(line);
    } while (i < end);
    *count = n;
    return rects;
}
- (NSRectArray)rectArrayForGlyphRange:(NSRange)range withinSelectedGlyphRange:(NSRange)selected
                      inTextContainer:(NSTextContainer *)c rectCount:(NSUInteger *)count
{
    NSUInteger n = 0;
    NSRect *r = rect_array(self, range, c, &n);
    if (count)
        *count = n;
    return r;
}
- (NSRectArray)rectArrayForCharacterRange:(NSRange)range withinSelectedCharacterRange:(NSRange)selected
                          inTextContainer:(NSTextContainer *)c rectCount:(NSUInteger *)count
{
    return [self rectArrayForGlyphRange:range withinSelectedGlyphRange:selected inTextContainer:c rectCount:count];
}
@end

@implementation NSText (FerrySWT)
- (NSWritingDirection)baseWritingDirection { return NSWritingDirectionNatural; }
- (void)setBaseWritingDirection:(NSWritingDirection)direction {}
- (void)setBaseWritingDirection:(NSWritingDirection)direction range:(NSRange)range {}
@end

@implementation NSTextView (FerrySWTDrag)
/* dragging the selection out isn't started here: the mouse selects instead */
- (BOOL)dragSelectionWithEvent:(NSEvent *)event offset:(NSSize)offset slideBack:(BOOL)slide { return NO; }
@end

@implementation NSTextStorage (FerrySWT)
/* the text's paragraphs, each to and with its line break */
- (NSArray *)paragraphs
{
    NSMutableArray *a = [NSMutableArray array];
    NSString *s = [self string];
    NSUInteger n = [s length], i = 0;
    while (i < n) {
        NSUInteger start, end;
        [s getParagraphStart:&start end:&end contentsEnd:NULL forRange:NSMakeRange(i, 0)];
        [a addObject:[self attributedSubstringFromRange:NSMakeRange(start, end - start)]];
        i = end > i ? end : i + 1;
    }
    return a;
}
@end

/* ---- glyphs as paths ------------------------------------------------------------------ */

static void add_element(void *info, const CGPathElement *e)
{
    NSBezierPath *path = info;
    switch (e->type) {
    case kCGPathElementMoveToPoint: [path moveToPoint:e->points[0]]; break;
    case kCGPathElementAddLineToPoint: [path lineToPoint:e->points[0]]; break;
    case kCGPathElementAddQuadCurveToPoint: {
        NSPoint p0 = [path currentPoint], c = e->points[0], p = e->points[1];
        [path curveToPoint:p
             controlPoint1:NSMakePoint(p0.x + 2.0 / 3 * (c.x - p0.x), p0.y + 2.0 / 3 * (c.y - p0.y))
             controlPoint2:NSMakePoint(p.x + 2.0 / 3 * (c.x - p.x), p.y + 2.0 / 3 * (c.y - p.y))];
        break;
    }
    case kCGPathElementAddCurveToPoint:
        [path curveToPoint:e->points[2] controlPoint1:e->points[0] controlPoint2:e->points[1]];
        break;
    case kCGPathElementCloseSubpath: [path closePath]; break;
    }
}

@implementation NSBezierPath (FerrySWTGlyphs)
/* the glyphs' outlines from the current point, one after another along the
 * line by their advances */
- (void)appendBezierPathWithGlyphs:(const NSGlyph *)glyphs count:(NSInteger)count inFont:(NSFont *)font
{
    NSPoint at = [self isEmpty] ? NSZeroPoint : [self currentPoint];
    for (NSInteger i = 0; i < count; i++) {
        CGGlyph g = (CGGlyph)glyphs[i];
        CGAffineTransform m = CGAffineTransformMakeTranslation(at.x, at.y);
        CGPathRef outline = CTFontCreatePathForGlyph((CTFontRef)font, g, &m);
        if (outline) {
            CGPathApply(outline, self, add_element);
            CGPathRelease(outline);
        }
        CGSize adv = {0, 0};
        CTFontGetAdvancesForGlyphs((CTFontRef)font, kCTFontOrientationHorizontal, &g, &adv, 1);
        at.x += adv.width;
        at.y += adv.height;
    }
    [self moveToPoint:at];
}
@end

/* ---- panels, icons and files ---------------------------------------------------------- */

@implementation NSColorPanel (FerrySWT)
/* the panel shows its own colours; a list given here is kept by its owner */
- (void)attachColorList:(NSColorList *)list {}
- (void)detachColorList:(NSColorList *)list {}
@end

@implementation NSImage (FerrySWTIcon)
/* an icon from Icon Services, which Ferry doesn't have: the app's icon in its place */
- (instancetype)initWithIconRef:(void *)iconRef
{
    NSImage *icon = [NSImage imageNamed:NSImageNameApplicationIcon];
    [self release];
    return icon ? [icon copy] : [[NSImage alloc] initWithSize:NSMakeSize(32, 32)];
}
@end

@implementation NSFileWrapper (FerrySWT)
- (NSImage *)icon { return objc_getAssociatedObject(self, &kFileWrapperIcon); }
- (void)setIcon:(NSImage *)icon
{
    objc_setAssociatedObject(self, &kFileWrapperIcon, icon, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- the app and the workspace -------------------------------------------------------- */

@implementation NSApplication (FerrySWT)
- (void)replyToOpenOrPrint:(NSApplicationDelegateReply)reply {}
@end

@implementation NSWorkspace (FerrySWT)
- (NSURL *)URLForApplicationToOpenContentType:(id)type { return nil; }
@end

@implementation NSPrintInfo (FerrySWT)
/* the Core Printing session and settings behind the print info: there are
 * none here */
- (void *)PMPrintSession { return NULL; }
- (void *)PMPrintSettings { return NULL; }
- (void *)PMPageFormat { return NULL; }
@end
