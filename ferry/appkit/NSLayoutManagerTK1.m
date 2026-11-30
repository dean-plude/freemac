/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: more of TextKit 1's layout manager (freemac 1.288,
 * CotEditor), written from Apple's public documentation. Ferry lays a
 * text out a line at a time with one glyph for each character, so these
 * answer from the lines the layout manager already has: its delegate, the
 * line fragments walked in order, the empty line after a final line break
 * (the extra line fragment), glyph properties, longest runs of a temporary
 * attribute, and invalidation, which redraws the text views showing the
 * text. Layout is never lazy, so the calls that ask for layout ahead of
 * time have nothing to do. Built without ARC. */
#import "AInternal.h"
#import <objc/runtime.h>

static char kDelegate, kExtraLine, kFlags, kTypesetterBehavior;

/* what the other parts of Ferry's layout manager give */
@interface NSLayoutManager (FerryTK1Uses)
- (NSMutableArray *)_ferryTemporaryAttributes;
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range;
- (NSUInteger)getGlyphs:(CGGlyph *)glyphs range:(NSRange)range;
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)i;
- (NSUInteger)glyphIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c;
- (CGGlyph)CGGlyphAtIndex:(NSUInteger)i isValidIndex:(BOOL *)valid;
- (NSRect)boundingRectForGlyphRange:(NSRange)range inTextContainer:(NSTextContainer *)c;
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range;
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range;
- (NSRectArray)rectArrayForGlyphRange:(NSRange)range withinSelectedGlyphRange:(NSRange)selected
                      inTextContainer:(NSTextContainer *)c rectCount:(NSUInteger *)count;
@end

/* the extra line fragment set by a typesetter or a subclass */
@interface FerryExtraLine : NSObject {
@public
    NSRect rect, used;
    NSTextContainer *container; /* not retained */
}
@end
@implementation FerryExtraLine
@end

@implementation NSLayoutManager (FerryTextKit1)

- (id)delegate { return objc_getAssociatedObject(self, &kDelegate); }
- (void)setDelegate:(id)delegate
{
    /* weak, as the delegate of a layout manager is */
    objc_setAssociatedObject(self, &kDelegate, delegate, OBJC_ASSOCIATION_ASSIGN);
}

/* ---- what a layout manager is set to, kept for those who ask */

- (NSAttributedString *)attributedString { return [self textStorage]; }
- (NSMutableDictionary *)_ferryFlags
{
    NSMutableDictionary *d = objc_getAssociatedObject(self, &kFlags);
    if (!d) {
        d = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &kFlags, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return d;
}
- (BOOL)limitsLayoutForSuspiciousContents { return [[self _ferryFlags][@"suspicious"] boolValue]; }
- (void)setLimitsLayoutForSuspiciousContents:(BOOL)f { [self _ferryFlags][@"suspicious"] = @(f); }
- (BOOL)usesDefaultHyphenation { return [[self _ferryFlags][@"hyphenation"] boolValue]; }
- (void)setUsesDefaultHyphenation:(BOOL)f { [self _ferryFlags][@"hyphenation"] = @(f); }
- (CGFloat)hyphenationFactor { return [[self _ferryFlags][@"hyphenationFactor"] doubleValue]; }
- (void)setHyphenationFactor:(CGFloat)f { [self _ferryFlags][@"hyphenationFactor"] = @(f); }
- (NSInteger)typesetterBehavior
{
    NSNumber *n = objc_getAssociatedObject(self, &kTypesetterBehavior);
    return n ? [n integerValue] : 3; /* the newest behavior */
}
- (void)setTypesetterBehavior:(NSInteger)b
{
    objc_setAssociatedObject(self, &kTypesetterBehavior, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSInteger)defaultAttachmentScaling { return [[self _ferryFlags][@"scaling"] integerValue]; }
- (void)setDefaultAttachmentScaling:(NSInteger)s { [self _ferryFlags][@"scaling"] = @(s); }
- (NSUInteger)layoutOptions { return 0; }
- (NSTextView *)textViewForBeginningOfSelection { return [self firstTextView]; }
- (NSUInteger)glyphAtIndex:(NSUInteger)i
{
    return [self CGGlyphAtIndex:i isValidIndex:NULL];
}
- (NSUInteger)glyphAtIndex:(NSUInteger)i isValidIndex:(BOOL *)valid
{
    return [self CGGlyphAtIndex:i isValidIndex:valid];
}
- (NSRange)truncatedGlyphRangeInLineFragmentForGlyphAtIndex:(NSUInteger)i { return NSMakeRange(NSNotFound, 0); }
- (NSUInteger)characterIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c
    fractionOfDistanceBetweenInsertionPoints:(CGFloat *)fraction
{
    NSUInteger i = [self glyphIndexForPoint:p inTextContainer:c];
    if (fraction)
        *fraction = 0;
    return i;
}
- (void)insertTextContainer:(NSTextContainer *)c atIndex:(NSUInteger)index
{
    /* Ferry's text runs in one container, so a second one waits at the end */
    [self addTextContainer:c];
}
/* the line fragments a typesetter would set: Ferry's own layout keeps them */
- (void)setLineFragmentRect:(NSRect)r forGlyphRange:(NSRange)range usedRect:(NSRect)used {}
- (void)setTextContainer:(NSTextContainer *)c forGlyphRange:(NSRange)range {}
- (void)setLocation:(NSPoint)p forStartOfGlyphRange:(NSRange)range {}
- (void)setNotShownAttribute:(BOOL)f forGlyphAtIndex:(NSUInteger)i {}
- (void)setDrawsOutsideLineFragment:(BOOL)f forGlyphAtIndex:(NSUInteger)i {}
- (void)setAttachmentSize:(NSSize)size forGlyphRange:(NSRange)range {}

/* ---- layout on request: Ferry lays the whole text out when it is shown */

- (void)ensureGlyphsForCharacterRange:(NSRange)range {}
- (void)ensureGlyphsForGlyphRange:(NSRange)range {}
- (void)ensureLayoutForCharacterRange:(NSRange)range
{
    for (NSTextContainer *c in [self textContainers])
        [self ensureLayoutForTextContainer:c];
}
- (void)ensureLayoutForGlyphRange:(NSRange)range { [self ensureLayoutForCharacterRange:range]; }
- (void)ensureLayoutForBoundingRect:(NSRect)rect inTextContainer:(NSTextContainer *)c
{
    [self ensureLayoutForTextContainer:c];
}
- (NSUInteger)firstUnlaidCharacterIndex { return [[self textStorage] length]; }
- (NSUInteger)firstUnlaidGlyphIndex { return [self numberOfGlyphs]; }
- (void)getFirstUnlaidCharacterIndex:(NSUInteger *)c glyphIndex:(NSUInteger *)g
{
    if (c)
        *c = [[self textStorage] length];
    if (g)
        *g = [self numberOfGlyphs];
}
- (BOOL)hasNonContiguousLayout { return NO; }

/* ---- invalidation: the text views showing the text are drawn again */

- (void)_ferryRedraw
{
    for (NSTextContainer *c in [self textContainers])
        [[c textView] setNeedsDisplay:YES];
}
- (void)invalidateDisplayForCharacterRange:(NSRange)range { [self _ferryRedraw]; }
- (void)invalidateDisplayForGlyphRange:(NSRange)range { [self _ferryRedraw]; }
- (void)invalidateGlyphsForCharacterRange:(NSRange)range changeInLength:(NSInteger)delta
                      actualCharacterRange:(NSRangePointer)actual
{
    if (actual)
        *actual = range;
    [self _ferryRedraw];
}
- (void)invalidateLayoutForCharacterRange:(NSRange)range actualCharacterRange:(NSRangePointer)actual
{
    if (actual)
        *actual = range;
    [self _ferryRedraw];
}
- (void)invalidateLayoutForCharacterRange:(NSRange)range isSoft:(BOOL)soft
                      actualCharacterRange:(NSRangePointer)actual
{
    [self invalidateLayoutForCharacterRange:range actualCharacterRange:actual];
}
- (void)textContainerChangedGeometry:(NSTextContainer *)c { [self _ferryRedraw]; }

/* ---- glyphs: one for each character */

- (BOOL)isValidGlyphIndex:(NSUInteger)i { return i < [self numberOfGlyphs]; }
- (NSGlyphProperty)propertyForGlyphAtIndex:(NSUInteger)i
{
    NSString *s = [[self textStorage] string];
    if (i >= [s length])
        return 0;
    unichar ch = [s characterAtIndex:i];
    if (ch == '\n' || ch == '\r' || ch == '\t' || ch == 0x2028 || ch == 0x2029)
        return NSGlyphPropertyControlCharacter;
    if (ch == ' ' || ch == 0xa0)
        return NSGlyphPropertyElastic;
    return 0;
}
- (NSUInteger)getGlyphsInRange:(NSRange)range glyphs:(CGGlyph *)glyphs properties:(NSGlyphProperty *)props
              characterIndexes:(NSUInteger *)chars bidiLevels:(unsigned char *)bidi
{
    NSUInteger n = [self numberOfGlyphs];
    if (range.location >= n)
        return 0;
    if (NSMaxRange(range) > n)
        range.length = n - range.location;
    if (glyphs)
        [self getGlyphs:glyphs range:range];
    for (NSUInteger k = 0; k < range.length; k++) {
        if (props)
            props[k] = [self propertyForGlyphAtIndex:range.location + k];
        if (chars)
            chars[k] = range.location + k;
        if (bidi)
            bidi[k] = 0;
    }
    return range.length;
}
/* Glyphs a delegate hands back while they are being made: Ferry makes its
 * own from the characters, so these are taken and not kept. */
- (void)setGlyphs:(const CGGlyph *)glyphs properties:(const NSGlyphProperty *)props
    characterIndexes:(const NSUInteger *)chars font:(NSFont *)font forGlyphRange:(NSRange)range
{
}
- (CGGlyph)CGGlyphAtIndex:(NSUInteger)i isValidIndex:(BOOL *)valid
{
    CGGlyph g = 0;
    BOOL ok = [self getGlyphs:&g range:NSMakeRange(i, 1)] == 1;
    if (valid)
        *valid = ok;
    return g;
}
- (CGGlyph)CGGlyphAtIndex:(NSUInteger)i { return [self CGGlyphAtIndex:i isValidIndex:NULL]; }
- (BOOL)notShownAttributeForGlyphAtIndex:(NSUInteger)i { return NO; }
- (BOOL)drawsOutsideLineFragmentForGlyphAtIndex:(NSUInteger)i { return NO; }

/* ---- line fragments, in the order they are laid out */

- (NSTextContainer *)textContainerForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range
{
    NSTextContainer *c = [[self textContainers] firstObject];
    if (range)
        *range = c ? [self glyphRangeForTextContainer:c] : NSMakeRange(0, 0);
    return c;
}
- (NSTextContainer *)textContainerForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range
                          withoutAdditionalLayout:(BOOL)flag
{
    return [self textContainerForGlyphAtIndex:i effectiveRange:range];
}
- (void)enumerateLineFragmentsForGlyphRange:(NSRange)range
                                 usingBlock:(void (^)(NSRect, NSRect, NSTextContainer *, NSRange, BOOL *))block
{
    NSUInteger n = [self numberOfGlyphs];
    NSTextContainer *c = [[self textContainers] firstObject];
    NSUInteger i = range.location;
    NSUInteger end = MIN(NSMaxRange(range), n);
    BOOL stop = NO;
    while (i < end && !stop) {
        NSRange line;
        NSRect r = [self lineFragmentRectForGlyphAtIndex:i effectiveRange:&line];
        NSRect used = [self lineFragmentUsedRectForGlyphAtIndex:i effectiveRange:NULL];
        if (!line.length)
            break;
        block(r, used, c, line, &stop);
        i = NSMaxRange(line);
    }
}
- (void)enumerateEnclosingRectsForGlyphRange:(NSRange)range withinSelectedGlyphRange:(NSRange)selected
                             inTextContainer:(NSTextContainer *)c
                                  usingBlock:(void (^)(NSRect, BOOL *))block
{
    NSUInteger count = 0;
    NSRectArray rects = [self rectArrayForGlyphRange:range withinSelectedGlyphRange:selected
                                     inTextContainer:c rectCount:&count];
    BOOL stop = NO;
    for (NSUInteger k = 0; k < count && !stop; k++)
        block(rects[k], &stop);
}
- (void)enumerateEnclosingRectsForCharacterRange:(NSRange)range
                                inTextContainer:(NSTextContainer *)c
                                     usingBlock:(void (^)(NSRect, BOOL *))block
{
    [self enumerateEnclosingRectsForGlyphRange:range withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0)
                               inTextContainer:c usingBlock:block];
}

/* The extra line fragment: the empty line after a text that ends with a
 * line break, or the only line of an empty text, where the insertion
 * point stands. Set by a subclass, or worked out from the last line. */
- (FerryExtraLine *)_ferryExtraLineSet { return objc_getAssociatedObject(self, &kExtraLine); }
- (void)setExtraLineFragmentRect:(NSRect)rect usedRect:(NSRect)used textContainer:(NSTextContainer *)c
{
    FerryExtraLine *e = [[FerryExtraLine new] autorelease];
    e->rect = rect;
    e->used = used;
    e->container = c;
    objc_setAssociatedObject(self, &kExtraLine, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)_ferryExtraLine:(NSRect *)rect used:(NSRect *)used
{
    FerryExtraLine *set = [self _ferryExtraLineSet];
    if (set) {
        *rect = set->rect;
        *used = set->used;
        return !NSIsEmptyRect(set->rect);
    }
    NSString *s = [[self textStorage] string];
    NSUInteger n = [s length];
    NSTextContainer *c = [[self textContainers] firstObject];
    if (!c)
        return NO;
    unichar last = n ? [s characterAtIndex:n - 1] : 0;
    if (n && last != '\n' && last != '\r' && last != 0x2029 && last != 0x2028)
        return NO;
    NSFont *f = n ? [[self textStorage] attribute:NSFontAttributeName atIndex:n - 1 effectiveRange:NULL] : nil;
    CGFloat h = [self defaultLineHeightForFont:f ?: ADefaultFont()];
    CGFloat y = 0;
    if (n)
        y = NSMaxY([self lineFragmentRectForGlyphAtIndex:n - 1 effectiveRange:NULL]);
    CGFloat w = [c size].width;
    if (w <= 0 || w > 1e6)
        w = NSWidth([[c textView] bounds]);
    *rect = NSMakeRect(0, y, w, h);
    CGFloat pad = [c lineFragmentPadding];
    *used = NSMakeRect(0, y, pad * 2 + 1, h);
    return YES;
}
- (NSRect)extraLineFragmentRect
{
    NSRect r = NSZeroRect, u = NSZeroRect;
    return [self _ferryExtraLine:&r used:&u] ? r : NSZeroRect;
}
- (NSRect)extraLineFragmentUsedRect
{
    NSRect r = NSZeroRect, u = NSZeroRect;
    return [self _ferryExtraLine:&r used:&u] ? u : NSZeroRect;
}
- (NSTextContainer *)extraLineFragmentTextContainer
{
    NSRect r, u;
    FerryExtraLine *set = [self _ferryExtraLineSet];
    if (set)
        return NSIsEmptyRect(set->rect) ? nil : set->container;
    return [self _ferryExtraLine:&r used:&u] ? [[self textContainers] firstObject] : nil;
}

/* where the insertion point can stand in the line of a character: before
 * each character of the line and after its last */
- (NSUInteger)getLineFragmentInsertionPointsForCharacterAtIndex:(NSUInteger)index
                                            alternatePositions:(BOOL)alternate
                                                inDisplayOrder:(BOOL)order
                                                     positions:(CGFloat *)positions
                                              characterIndexes:(NSUInteger *)chars
{
    NSRange line;
    NSRect r = [self lineFragmentRectForGlyphAtIndex:index effectiveRange:&line];
    if (!line.length && !NSHeight(r))
        return 0;
    NSUInteger count = 0;
    NSString *s = [[self textStorage] string];
    NSUInteger end = NSMaxRange(line);
    /* the line's own break isn't a place to stand after */
    if (end > line.location && end <= [s length]) {
        unichar ch = [s characterAtIndex:end - 1];
        if (ch == '\n' || ch == '\r' || ch == 0x2028 || ch == 0x2029)
            end--;
    }
    for (NSUInteger i = line.location; i <= end; i++) {
        CGFloat x;
        if (i < end || i == 0)
            x = [self locationForGlyphAtIndex:MIN(i, [s length] ? [s length] - 1 : 0)].x;
        else {
            NSRect g = [self boundingRectForGlyphRange:NSMakeRange(i - 1, 1)
                                       inTextContainer:[[self textContainers] firstObject]];
            x = NSMaxX(g);
        }
        if (i == [s length] && i > 0 && i == line.location)
            x = 0;
        if (positions)
            positions[count] = x;
        if (chars)
            chars[count] = i;
        count++;
    }
    return count;
}

/* ---- temporary attributes, the longest run asked for */

- (id)temporaryAttribute:(NSAttributedStringKey)name atCharacterIndex:(NSUInteger)i
          effectiveRange:(NSRangePointer)range
{
    id value = nil;
    NSRange r = NSMakeRange(i, 1);
    for (NSArray *e in [self _ferryTemporaryAttributes])
        if ([e[0] isEqualToString:name] && NSLocationInRange(i, [e[2] rangeValue])) {
            value = e[1];
            r = [e[2] rangeValue];
        }
    if (range)
        *range = r;
    return value;
}
- (id)temporaryAttribute:(NSAttributedStringKey)name atCharacterIndex:(NSUInteger)i
   longestEffectiveRange:(NSRangePointer)range inRange:(NSRange)limit
{
    NSRange r;
    id value = [self temporaryAttribute:name atCharacterIndex:i effectiveRange:&r];
    if (!value) {
        /* the run without the attribute reaches to the nearest one that has it */
        NSUInteger lo = limit.location, hi = NSMaxRange(limit);
        for (NSArray *e in [self _ferryTemporaryAttributes]) {
            if (![e[0] isEqualToString:name])
                continue;
            NSRange er = [e[2] rangeValue];
            if (NSMaxRange(er) <= i && NSMaxRange(er) > lo)
                lo = NSMaxRange(er);
            if (er.location > i && er.location < hi)
                hi = er.location;
        }
        r = NSMakeRange(lo, hi > lo ? hi - lo : 0);
    }
    if (range)
        *range = NSIntersectionRange(r, limit);
    return value;
}
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)i
                               longestEffectiveRange:(NSRangePointer)range inRange:(NSRange)limit
{
    NSDictionary *d = [self temporaryAttributesAtCharacterIndex:i effectiveRange:NULL];
    if (range)
        *range = NSIntersectionRange(NSMakeRange(i, 1), limit);
    return d;
}

/* ---- drawing a subclass may hand back to: Ferry draws underlines with the
 * text, so these draw nothing more */

- (void)drawUnderlineForGlyphRange:(NSRange)range underlineType:(NSUnderlineStyle)type
                    baselineOffset:(CGFloat)offset lineFragmentRect:(NSRect)rect
            lineFragmentGlyphRange:(NSRange)lineRange containerOrigin:(NSPoint)origin
{
}
- (void)underlineGlyphRange:(NSRange)range underlineType:(NSUnderlineStyle)type
           lineFragmentRect:(NSRect)rect lineFragmentGlyphRange:(NSRange)lineRange
            containerOrigin:(NSPoint)origin
{
}
- (void)drawStrikethroughForGlyphRange:(NSRange)range strikethroughType:(NSUnderlineStyle)type
                        baselineOffset:(CGFloat)offset lineFragmentRect:(NSRect)rect
                lineFragmentGlyphRange:(NSRange)lineRange containerOrigin:(NSPoint)origin
{
}
@end
