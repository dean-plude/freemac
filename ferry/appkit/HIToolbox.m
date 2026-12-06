/* SPDX-License-Identifier: GPL-3.0-or-later
 * The parts of HIToolbox (Carbon) that wxWidgets' Cocoa port still calls,
 * for Audacity (freemac 1.263, Ferry 0.86.0), served from AppKit's file as
 * the rest of Carbon is. Written from Apple's public documentation of each
 * call (HIShape, HITheme, Appearance Manager metrics, Event Loop).
 *
 * - HIShape: an area made of rectangles, which wxWidgets uses for every
 *   region (clipping, repainting, window shapes). A shape keeps a list of
 *   rectangles that don't overlap; union, intersection, difference and
 *   exclusive-or work on that list, and the shape can be walked rectangle by
 *   rectangle or added to a drawing context as a path.
 * - HITheme drawing: buttons, check boxes, radio buttons, disclosure
 *   triangles, list headers, frames, focus rings, pane splitters and tracks,
 *   drawn with Core Graphics in freemac's own light look rather than Aqua's
 *   artwork, which only a Mac has.
 * - GetThemeMetric: the sizes Aqua's controls have, as documented.
 * - GetCurrentEventLoop and GetCFRunLoopFromEventLoop: the main run loop.
 * - SetSystemUIMode: accepted (the menu bar and Dock stay as they are). */
#import "AInternal.h"
#include <math.h>

typedef int32_t HIOSStatus;
enum { kHINoErr = 0, kHIParamErr = -50 };

/* ---- HIShape ------------------------------------------------------------------- */

@interface FerryHIShape : NSObject <NSCopying> {
@public
    CGRect *rects;
    size_t count, cap;
    BOOL mutableShape;
}
@end

@implementation FerryHIShape
- (void)dealloc
{
    free(rects);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    FerryHIShape *c = [[FerryHIShape alloc] init];
    if (count) {
        c->rects = malloc(count * sizeof *rects);
        memcpy(c->rects, rects, count * sizeof *rects);
        c->count = c->cap = count;
    }
    return c;
}
- (NSString *)description { return [NSString stringWithFormat:@"<HIShape: %zu rectangles>", count]; }
@end

static FerryHIShape *SH(const void *s) { return (FerryHIShape *)s; }

static void push(FerryHIShape *s, CGRect r)
{
    if (r.size.width <= 0 || r.size.height <= 0)
        return;
    if (s->count == s->cap) {
        s->cap = s->cap ? s->cap * 2 : 8;
        s->rects = realloc(s->rects, s->cap * sizeof *s->rects);
    }
    s->rects[s->count++] = r;
}

static void clear(FerryHIShape *s) { s->count = 0; }

static CGRect normal(CGRect r) { return CGRectStandardize(r); }

/* a minus b, as up to four rectangles, added to out */
static void subtract_rect(CGRect a, CGRect b, FerryHIShape *out)
{
    CGRect i = CGRectIntersection(a, b);
    if (CGRectIsNull(i) || i.size.width <= 0 || i.size.height <= 0) {
        push(out, a);
        return;
    }
    CGFloat ax0 = CGRectGetMinX(a), ax1 = CGRectGetMaxX(a), ay0 = CGRectGetMinY(a), ay1 = CGRectGetMaxY(a);
    CGFloat ix0 = CGRectGetMinX(i), ix1 = CGRectGetMaxX(i), iy0 = CGRectGetMinY(i), iy1 = CGRectGetMaxY(i);
    push(out, CGRectMake(ax0, ay0, ax1 - ax0, iy0 - ay0));          /* the band before */
    push(out, CGRectMake(ax0, iy1, ax1 - ax0, ay1 - iy1));          /* the band after */
    push(out, CGRectMake(ax0, iy0, ix0 - ax0, iy1 - iy0));          /* left of it */
    push(out, CGRectMake(ix1, iy0, ax1 - ix1, iy1 - iy0));          /* right of it */
}

/* rectangles of a not in b */
static void difference_into(const FerryHIShape *a, const FerryHIShape *b, FerryHIShape *out)
{
    FerryHIShape *cur = [a copy];
    for (size_t j = 0; j < b->count; j++) {
        FerryHIShape *next = [[FerryHIShape alloc] init];
        for (size_t k = 0; k < cur->count; k++)
            subtract_rect(cur->rects[k], b->rects[j], next);
        [cur release];
        cur = next;
    }
    clear(out);
    for (size_t k = 0; k < cur->count; k++)
        push(out, cur->rects[k]);
    [cur release];
}

static void intersection_into(const FerryHIShape *a, const FerryHIShape *b, FerryHIShape *out)
{
    FerryHIShape *tmp = [[FerryHIShape alloc] init];
    for (size_t i = 0; i < a->count; i++)
        for (size_t j = 0; j < b->count; j++)
            push(tmp, CGRectIntersection(a->rects[i], b->rects[j]));
    clear(out);
    for (size_t k = 0; k < tmp->count; k++)
        push(out, tmp->rects[k]);
    [tmp release];
}

/* Joins rectangles that share a whole edge, so shapes built a piece at a
 * time stay small. */
static void coalesce(FerryHIShape *s)
{
    BOOL merged = YES;
    while (merged && s->count > 1) {
        merged = NO;
        for (size_t i = 0; i < s->count && !merged; i++)
            for (size_t j = i + 1; j < s->count && !merged; j++) {
                CGRect a = s->rects[i], b = s->rects[j], m = CGRectNull;
                if (a.origin.y == b.origin.y && a.size.height == b.size.height &&
                    (CGRectGetMaxX(a) == b.origin.x || CGRectGetMaxX(b) == a.origin.x))
                    m = CGRectUnion(a, b);
                else if (a.origin.x == b.origin.x && a.size.width == b.size.width &&
                         (CGRectGetMaxY(a) == b.origin.y || CGRectGetMaxY(b) == a.origin.y))
                    m = CGRectUnion(a, b);
                if (!CGRectIsNull(m)) {
                    s->rects[i] = m;
                    s->rects[j] = s->rects[--s->count];
                    merged = YES;
                }
            }
    }
}

static void union_into(const FerryHIShape *a, const FerryHIShape *b, FerryHIShape *out)
{
    FerryHIShape *extra = [[FerryHIShape alloc] init];
    difference_into(b, a, extra);
    FerryHIShape *tmp = [a copy];
    for (size_t k = 0; k < extra->count; k++)
        push(tmp, extra->rects[k]);
    coalesce(tmp);
    clear(out);
    for (size_t k = 0; k < tmp->count; k++)
        push(out, tmp->rects[k]);
    [tmp release];
    [extra release];
}

static void xor_into(const FerryHIShape *a, const FerryHIShape *b, FerryHIShape *out)
{
    FerryHIShape *ab = [[FerryHIShape alloc] init], *ba = [[FerryHIShape alloc] init];
    difference_into(a, b, ab);
    difference_into(b, a, ba);
    for (size_t k = 0; k < ba->count; k++)
        push(ab, ba->rects[k]);
    coalesce(ab);
    clear(out);
    for (size_t k = 0; k < ab->count; k++)
        push(out, ab->rects[k]);
    [ab release];
    [ba release];
}

static FerryHIShape *empty_shape(BOOL isMutable)
{
    FerryHIShape *s = [[FerryHIShape alloc] init];
    s->mutableShape = isMutable;
    return s;
}

CFTypeID HIShapeGetTypeID(void) { return (CFTypeID)(uintptr_t)[FerryHIShape class]; }
const void *HIShapeCreateEmpty(void) { return empty_shape(NO); }
void *HIShapeCreateMutable(void) { return empty_shape(YES); }

const void *HIShapeCreateWithRect(const CGRect *r)
{
    FerryHIShape *s = empty_shape(NO);
    if (r)
        push(s, normal(*r));
    return s;
}

void *HIShapeCreateMutableWithRect(const CGRect *r)
{
    FerryHIShape *s = (FerryHIShape *)HIShapeCreateWithRect(r);
    s->mutableShape = YES;
    return s;
}

const void *HIShapeCreateCopy(const void *shape)
{
    FerryHIShape *s = shape ? [SH(shape) copy] : empty_shape(NO);
    s->mutableShape = NO;
    return s;
}

void *HIShapeCreateMutableCopy(const void *shape)
{
    FerryHIShape *s = shape ? [SH(shape) copy] : empty_shape(YES);
    s->mutableShape = YES;
    return s;
}

static const FerryHIShape *or_empty(const void *s)
{
    static FerryHIShape *none;
    if (!none)
        none = empty_shape(NO);
    return s ? SH(s) : none;
}

const void *HIShapeCreateIntersection(const void *a, const void *b)
{
    FerryHIShape *s = empty_shape(NO);
    intersection_into(or_empty(a), or_empty(b), s);
    return s;
}
const void *HIShapeCreateDifference(const void *a, const void *b)
{
    FerryHIShape *s = empty_shape(NO);
    difference_into(or_empty(a), or_empty(b), s);
    return s;
}
const void *HIShapeCreateUnion(const void *a, const void *b)
{
    FerryHIShape *s = empty_shape(NO);
    union_into(or_empty(a), or_empty(b), s);
    return s;
}
const void *HIShapeCreateXor(const void *a, const void *b)
{
    FerryHIShape *s = empty_shape(NO);
    xor_into(or_empty(a), or_empty(b), s);
    return s;
}

HIOSStatus HIShapeIntersect(const void *a, const void *b, void *out)
{
    if (!out)
        return kHIParamErr;
    intersection_into(or_empty(a), or_empty(b), SH(out));
    return kHINoErr;
}
HIOSStatus HIShapeDifference(const void *a, const void *b, void *out)
{
    if (!out)
        return kHIParamErr;
    difference_into(or_empty(a), or_empty(b), SH(out));
    return kHINoErr;
}
HIOSStatus HIShapeUnion(const void *a, const void *b, void *out)
{
    if (!out)
        return kHIParamErr;
    union_into(or_empty(a), or_empty(b), SH(out));
    return kHINoErr;
}
HIOSStatus HIShapeXor(const void *a, const void *b, void *out)
{
    if (!out)
        return kHIParamErr;
    xor_into(or_empty(a), or_empty(b), SH(out));
    return kHINoErr;
}

HIOSStatus HIShapeUnionWithRect(void *shape, const CGRect *r)
{
    if (!shape || !r)
        return kHIParamErr;
    FerryHIShape *one = (FerryHIShape *)HIShapeCreateWithRect(r);
    union_into(SH(shape), one, SH(shape));
    [one release];
    return kHINoErr;
}

HIOSStatus HIShapeSetEmpty(void *shape)
{
    if (!shape)
        return kHIParamErr;
    clear(SH(shape));
    return kHINoErr;
}

HIOSStatus HIShapeSetWithShape(void *dst, const void *src)
{
    if (!dst)
        return kHIParamErr;
    if (dst == src)
        return kHINoErr;
    clear(SH(dst));
    const FerryHIShape *s = or_empty(src);
    for (size_t k = 0; k < s->count; k++)
        push(SH(dst), s->rects[k]);
    return kHINoErr;
}

HIOSStatus HIShapeOffset(void *shape, CGFloat dx, CGFloat dy)
{
    if (!shape)
        return kHIParamErr;
    for (size_t k = 0; k < SH(shape)->count; k++)
        SH(shape)->rects[k] = CGRectOffset(SH(shape)->rects[k], dx, dy);
    return kHINoErr;
}

HIOSStatus HIShapeInset(void *shape, CGFloat dx, CGFloat dy)
{
    if (!shape)
        return kHIParamErr;
    /* each rectangle inset; right for the rectangles wxWidgets insets */
    FerryHIShape *s = SH(shape);
    size_t n = s->count;
    CGRect *old = malloc(n * sizeof *old);
    memcpy(old, s->rects, n * sizeof *old);
    clear(s);
    for (size_t k = 0; k < n; k++)
        push(s, CGRectInset(old[k], dx, dy));
    free(old);
    return kHINoErr;
}

Boolean HIShapeIsEmpty(const void *shape) { return !shape || SH(shape)->count == 0; }

Boolean HIShapeIsRectangular(const void *shape)
{
    if (!shape)
        return true;
    FerryHIShape *s = SH(shape);
    coalesce(s);
    return s->count <= 1;
}

CGRect *HIShapeGetBounds(const void *shape, CGRect *out)
{
    if (!out)
        return NULL;
    CGRect b = CGRectNull;
    if (shape)
        for (size_t k = 0; k < SH(shape)->count; k++)
            b = CGRectUnion(b, SH(shape)->rects[k]);
    *out = CGRectIsNull(b) ? CGRectZero : b;
    return out;
}

Boolean HIShapeContainsPoint(const void *shape, const CGPoint *p)
{
    if (!shape || !p)
        return false;
    for (size_t k = 0; k < SH(shape)->count; k++)
        if (CGRectContainsPoint(SH(shape)->rects[k], *p))
            return true;
    return false;
}

Boolean HIShapeIntersectsRect(const void *shape, const CGRect *r)
{
    if (!shape || !r)
        return false;
    for (size_t k = 0; k < SH(shape)->count; k++)
        if (CGRectIntersectsRect(SH(shape)->rects[k], *r))
            return true;
    return false;
}

HIOSStatus HIShapeReplacePathInCGContext(const void *shape, CGContextRef ctx)
{
    if (!ctx)
        return kHIParamErr;
    CGContextBeginPath(ctx);
    if (shape && SH(shape)->count)
        CGContextAddRects(ctx, SH(shape)->rects, SH(shape)->count);
    return kHINoErr;
}

/* the walk's messages and orders */
enum { kHIShapeEnumerateInit = 1, kHIShapeEnumerateRect = 2, kHIShapeEnumerateTerminate = 3 };
enum { kHIShapeParseFromTop = 0, kHIShapeParseFromBottom = 1 << 0, kHIShapeParseFromLeft = 0,
       kHIShapeParseFromRight = 1 << 1 };
typedef HIOSStatus (*HIShapeEnumerateProc)(int message, const void *shape, const CGRect *rect, void *refcon);

static OptionBits walk_order;
static int by_order(const void *pa, const void *pb)
{
    const CGRect *a = pa, *b = pb;
    CGFloat dy = a->origin.y - b->origin.y, dx = a->origin.x - b->origin.x;
    if (walk_order & kHIShapeParseFromBottom)
        dy = -dy;
    if (walk_order & kHIShapeParseFromRight)
        dx = -dx;
    if (dy)
        return dy < 0 ? -1 : 1;
    return dx < 0 ? -1 : dx > 0;
}

HIOSStatus HIShapeEnumerate(const void *shape, OptionBits options, HIShapeEnumerateProc proc, void *refcon)
{
    if (!proc)
        return kHIParamErr;
    const FerryHIShape *s = or_empty(shape);
    size_t n = s->count;
    CGRect *sorted = malloc((n ? n : 1) * sizeof *sorted);
    if (n)
        memcpy(sorted, s->rects, n * sizeof *sorted);
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    walk_order = options;
    qsort(sorted, n, sizeof *sorted, by_order);
    pthread_mutex_unlock(&lock);
    HIOSStatus rc = proc(kHIShapeEnumerateInit, shape, NULL, refcon);
    for (size_t k = 0; k < n && rc == kHINoErr; k++)
        rc = proc(kHIShapeEnumerateRect, shape, &sorted[k], refcon);
    proc(kHIShapeEnumerateTerminate, shape, NULL, refcon);
    free(sorted);
    return rc;
}

/* ---- HITheme drawing ------------------------------------------------------------- */

enum { kThemeStateInactive = 0, kThemeStateActive = 1, kThemeStatePressed = 2, kThemeStateUnavailable = 7,
       kThemeStateUnavailableInactive = 8 };
enum { kThemeButtonOff = 0, kThemeButtonOn = 1, kThemeButtonMixed = 2 };
enum {
    kThemePushButton = 0, kThemeCheckBox = 1, kThemeRadioButton = 2, kThemeBevelButton = 3, kThemeArrowButton = 4,
    kThemePopupButton = 5, kThemeDisclosureButton = 6, kThemeIncDecButton = 7, kThemeSmallBevelButton = 8,
    kThemeLargeBevelButton = 9, kThemeListHeaderButton = 10, kThemeRoundButton = 11, kThemeLargeRoundButton = 12,
    kThemeSmallCheckBox = 13, kThemeSmallRadioButton = 14, kThemeRoundedBevelButton = 15, kThemeComboBox = 16,
    kThemeComboBoxSmall = 17, kThemeComboBoxMini = 18, kThemeMiniCheckBox = 19, kThemeMiniRadioButton = 20,
    kThemeIncDecButtonSmall = 21, kThemeIncDecButtonMini = 22, kThemeArrowButtonSmall = 23,
    kThemeArrowButtonMini = 24, kThemePushButtonNormal = 25, kThemePushButtonSmall = 26, kThemePushButtonMini = 27,
    kThemePopupButtonNormal = 28, kThemePopupButtonSmall = 29, kThemePopupButtonMini = 30,
    kThemeBevelButtonInset = 31, kThemeRoundButtonHelp = 32,
};
enum { kThemeDisclosureRight = 0, kThemeDisclosureDown = 1, kThemeDisclosureLeft = 2 };
enum { kThemeAdornmentFocus = 1 << 2, kThemeAdornmentDefault = 1 << 0, kThemeAdornmentHeaderButtonSortUp = 1 << 5,
       kThemeAdornmentArrowDownArrow = 1 << 7, kThemeAdornmentArrowUpArrow = 1 << 6 };

/* The button's description, laid out as HITheme documents it. */
typedef struct {
    uint32_t version;
    uint32_t state;
    uint16_t kind;
    uint16_t value;
    uint16_t adornment;
    /* the animation's start and current time follow; not used here */
} FerryThemeButtonDrawInfo;

typedef struct {
    uint32_t version;
    uint32_t state;
    uint16_t kind; /* kHIThemeFrameTextFieldSquare 0, ListBox 1 */
    uint8_t isFocused;
} FerryThemeFrameDrawInfo;

typedef struct {
    uint32_t version;
    uint32_t state;
    uint32_t kind; /* ThemeBackgroundKind */
} FerryThemeBackgroundDrawInfo;

static CGColorRef rgb(CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
    return [[NSColor colorWithSRGBRed:r green:g blue:b alpha:a] CGColor];
}

static BOOL dark_look(void)
{
    NSString *name = [[NSApp effectiveAppearance] bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAqua, NSAppearanceNameDarkAqua
    ]];
    return [name isEqualToString:NSAppearanceNameDarkAqua];
}

static CGColorRef accent(void) { return [[NSColor controlAccentColor] CGColor]; }
static CGColorRef face(BOOL pressed)
{
    if (dark_look())
        return pressed ? rgb(0.42, 0.42, 0.44, 1) : rgb(0.36, 0.36, 0.38, 1);
    return pressed ? rgb(0.86, 0.86, 0.87, 1) : rgb(1, 1, 1, 1);
}
static CGColorRef edge(void) { return dark_look() ? rgb(0.5, 0.5, 0.52, 1) : rgb(0.70, 0.70, 0.72, 1); }
static CGColorRef ink(BOOL enabled)
{
    if (dark_look())
        return enabled ? rgb(0.92, 0.92, 0.92, 1) : rgb(0.55, 0.55, 0.55, 1);
    return enabled ? rgb(0.15, 0.15, 0.16, 1) : rgb(0.6, 0.6, 0.6, 1);
}

static void round_rect(CGContextRef c, CGRect r, CGFloat radius)
{
    CGPathRef p = CGPathCreateWithRoundedRect(r, MIN(radius, r.size.width / 2), MIN(radius, r.size.height / 2),
                                              NULL);
    CGContextAddPath(c, p);
    CGPathRelease(p);
}

static void filled_box(CGContextRef c, CGRect r, CGFloat radius, CGColorRef fill, CGColorRef stroke)
{
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, fill);
    round_rect(c, r, radius);
    CGContextFillPath(c);
    if (stroke) {
        CGContextSetStrokeColorWithColor(c, stroke);
        CGContextSetLineWidth(c, 1);
        round_rect(c, CGRectInset(r, 0.5, 0.5), radius);
        CGContextStrokePath(c);
    }
    CGContextRestoreGState(c);
}

/* a triangle pointing right (0), down (1), left (2) or up (3), filling r */
static void triangle(CGContextRef c, CGRect r, int way, CGColorRef color)
{
    CGFloat s = MIN(r.size.width, r.size.height) * 0.5;
    CGFloat cx = CGRectGetMidX(r), cy = CGRectGetMidY(r);
    CGPoint p[3];
    switch (way) {
    case 0: p[0] = CGPointMake(cx - s / 2, cy - s / 2); p[1] = CGPointMake(cx + s / 2, cy); p[2] = CGPointMake(cx - s / 2, cy + s / 2); break;
    case 2: p[0] = CGPointMake(cx + s / 2, cy - s / 2); p[1] = CGPointMake(cx - s / 2, cy); p[2] = CGPointMake(cx + s / 2, cy + s / 2); break;
    case 1: p[0] = CGPointMake(cx - s / 2, cy - s / 3); p[1] = CGPointMake(cx + s / 2, cy - s / 3); p[2] = CGPointMake(cx, cy + s / 2); break;
    default: p[0] = CGPointMake(cx - s / 2, cy + s / 3); p[1] = CGPointMake(cx + s / 2, cy + s / 3); p[2] = CGPointMake(cx, cy - s / 2); break;
    }
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, color);
    CGContextAddLines(c, p, 3);
    CGContextClosePath(c);
    CGContextFillPath(c);
    CGContextRestoreGState(c);
}

static BOOL flipped(CGContextRef c)
{
    /* HITheme draws into a context whose y axis runs down (an HIView's);
     * a disclosure triangle pointing down needs to know */
    CGAffineTransform t = CGContextGetCTM(c);
    return t.d < 0;
}

HIOSStatus HIThemeDrawButton(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation,
                             CGRect *labelRect)
{
    if (!bounds || !info || !c)
        return kHIParamErr;
    const FerryThemeButtonDrawInfo *d = info;
    CGRect r = CGRectStandardize(*bounds);
    BOOL pressed = d->state == kThemeStatePressed;
    BOOL enabled = d->state != kThemeStateUnavailable && d->state != kThemeStateUnavailableInactive &&
                   d->state != kThemeStateInactive;
    if (labelRect)
        *labelRect = CGRectInset(r, 4, 2);
    switch (d->kind) {
    case kThemeCheckBox:
    case kThemeSmallCheckBox:
    case kThemeMiniCheckBox: {
        CGFloat s = MIN(MIN(r.size.width, r.size.height), d->kind == kThemeCheckBox ? 14 : 12);
        CGRect box = CGRectMake(CGRectGetMinX(r) + 1, CGRectGetMidY(r) - s / 2, s, s);
        BOOL on = d->value != kThemeButtonOff;
        filled_box(c, box, 3, on ? accent() : face(pressed), on ? NULL : edge());
        if (on) {
            CGContextSaveGState(c);
            CGContextSetStrokeColorWithColor(c, rgb(1, 1, 1, 1));
            CGContextSetLineWidth(c, 1.8);
            CGContextSetLineCap(c, kCGLineCapRound);
            BOOL up = flipped(c);
            CGFloat x = box.origin.x, y = box.origin.y;
            if (d->value == kThemeButtonMixed) {
                CGContextMoveToPoint(c, x + s * 0.25, y + s / 2);
                CGContextAddLineToPoint(c, x + s * 0.75, y + s / 2);
            } else {
                CGFloat y1 = up ? 0.52 : 0.48, y2 = up ? 0.75 : 0.25, y3 = up ? 0.28 : 0.72;
                CGContextMoveToPoint(c, x + s * 0.24, y + s * y1);
                CGContextAddLineToPoint(c, x + s * 0.42, y + s * y2);
                CGContextAddLineToPoint(c, x + s * 0.78, y + s * y3);
            }
            CGContextStrokePath(c);
            CGContextRestoreGState(c);
        }
        if (labelRect)
            *labelRect = CGRectMake(CGRectGetMaxX(box) + 4, r.origin.y, MAX(0, CGRectGetMaxX(r) - CGRectGetMaxX(box) - 4),
                                    r.size.height);
        break;
    }
    case kThemeRadioButton:
    case kThemeSmallRadioButton:
    case kThemeMiniRadioButton: {
        CGFloat s = MIN(MIN(r.size.width, r.size.height), d->kind == kThemeRadioButton ? 14 : 12);
        CGRect dot = CGRectMake(CGRectGetMinX(r) + 1, CGRectGetMidY(r) - s / 2, s, s);
        BOOL on = d->value != kThemeButtonOff;
        filled_box(c, dot, s / 2, on ? accent() : face(pressed), on ? NULL : edge());
        if (on)
            filled_box(c, CGRectInset(dot, s * 0.32, s * 0.32), s, rgb(1, 1, 1, 1), NULL);
        break;
    }
    case kThemeDisclosureButton: {
        int way = d->value == kThemeDisclosureDown ? (flipped(c) ? 1 : 3)
                  : d->value == kThemeDisclosureLeft ? 2 : 0;
        triangle(c, r, way, ink(enabled));
        break;
    }
    case kThemeArrowButton:
    case kThemeArrowButtonSmall:
    case kThemeArrowButtonMini: {
        filled_box(c, r, 4, face(pressed), edge());
        BOOL down = !(d->adornment & kThemeAdornmentArrowUpArrow);
        triangle(c, CGRectInset(r, r.size.width * 0.2, r.size.height * 0.2), down == flipped(c) ? 1 : 3, ink(enabled));
        break;
    }
    case kThemeListHeaderButton: {
        CGContextSaveGState(c);
        CGContextSetFillColorWithColor(c, face(pressed));
        CGContextFillRect(c, r);
        CGContextSetStrokeColorWithColor(c, edge());
        CGContextSetLineWidth(c, 1);
        CGContextMoveToPoint(c, CGRectGetMaxX(r) - 0.5, CGRectGetMinY(r) + 3);
        CGContextAddLineToPoint(c, CGRectGetMaxX(r) - 0.5, CGRectGetMaxY(r) - 3);
        CGFloat bottom = flipped(c) ? CGRectGetMaxY(r) - 0.5 : CGRectGetMinY(r) + 0.5;
        CGContextMoveToPoint(c, CGRectGetMinX(r), bottom);
        CGContextAddLineToPoint(c, CGRectGetMaxX(r), bottom);
        CGContextStrokePath(c);
        CGContextRestoreGState(c);
        if (d->value == kThemeButtonOn) {
            CGRect a = CGRectMake(CGRectGetMaxX(r) - 16, CGRectGetMidY(r) - 4, 8, 8);
            BOOL up = (d->adornment & kThemeAdornmentHeaderButtonSortUp) != 0;
            triangle(c, a, up == flipped(c) ? 3 : 1, ink(enabled));
        }
        break;
    }
    case kThemeComboBox:
    case kThemeComboBoxSmall:
    case kThemeComboBoxMini:
    case kThemePopupButton:
    case kThemePopupButtonNormal:
    case kThemePopupButtonSmall:
    case kThemePopupButtonMini: {
        filled_box(c, CGRectInset(r, 0.5, 1), 5, face(pressed), edge());
        CGFloat w = MIN(18, r.size.width / 3);
        CGRect arrow = CGRectMake(CGRectGetMaxX(r) - w - 1, r.origin.y + 2, w, r.size.height - 4);
        filled_box(c, arrow, 4, accent(), NULL);
        triangle(c, CGRectInset(arrow, w * 0.25, arrow.size.height * 0.25), flipped(c) ? 1 : 3, rgb(1, 1, 1, 1));
        if (labelRect)
            *labelRect = CGRectMake(r.origin.x + 8, r.origin.y, MAX(0, r.size.width - w - 12), r.size.height);
        break;
    }
    default: { /* push, bevel and round buttons */
        BOOL isDefault = (d->adornment & kThemeAdornmentDefault) != 0;
        CGRect b = CGRectInset(r, 0.5, 1);
        CGFloat radius = d->kind == kThemeRoundButton || d->kind == kThemeLargeRoundButton ? b.size.height / 2 : 5;
        if (isDefault && enabled)
            filled_box(c, b, radius, accent(), NULL);
        else
            filled_box(c, b, radius, face(pressed), edge());
        break;
    }
    }
    if (d->adornment & kThemeAdornmentFocus) {
        CGContextSaveGState(c);
        CGContextSetStrokeColorWithColor(c, CGColorCreateCopyWithAlpha(accent(), 0.5));
        CGContextSetLineWidth(c, 2.5);
        round_rect(c, CGRectInset(r, -1, -1), 6);
        CGContextStrokePath(c);
        CGContextRestoreGState(c);
    }
    return kHINoErr;
}

HIOSStatus HIThemeDrawFrame(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    const FerryThemeFrameDrawInfo *d = info;
    CGRect r = CGRectInset(CGRectStandardize(*bounds), 0.5, 0.5);
    CGContextSaveGState(c);
    CGContextSetStrokeColorWithColor(c, d && d->isFocused ? accent() : edge());
    CGContextSetLineWidth(c, 1);
    CGContextStrokeRect(c, r);
    CGContextRestoreGState(c);
    return kHINoErr;
}

HIOSStatus HIThemeDrawFocusRect(const CGRect *bounds, Boolean hasFocus, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    if (!hasFocus)
        return kHINoErr;
    CGContextSaveGState(c);
    CGContextSetStrokeColorWithColor(c, CGColorCreateCopyWithAlpha(accent(), 0.55));
    CGContextSetLineWidth(c, 3);
    round_rect(c, CGRectInset(CGRectStandardize(*bounds), -1.5, -1.5), 4);
    CGContextStrokePath(c);
    CGContextRestoreGState(c);
    return kHINoErr;
}

HIOSStatus HIThemeBeginFocus(CGContextRef c, uint32_t kind, OptionBits flags) { return kHINoErr; }
HIOSStatus HIThemeEndFocus(CGContextRef c) { return kHINoErr; }

HIOSStatus HIThemeDrawBackground(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, [[NSColor windowBackgroundColor] CGColor]);
    CGContextFillRect(c, CGRectStandardize(*bounds));
    CGContextRestoreGState(c);
    return kHINoErr;
}

/* a menu's background, under the items Qt draws itself (Qt 5's Mac style
 * asks for it on every menu it shows; OpenShot, freemac 1.336) */
HIOSStatus HIThemeDrawMenuBackground(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, [[NSColor windowBackgroundColor] CGColor]);
    CGContextFillRect(c, CGRectStandardize(*bounds));
    CGContextRestoreGState(c);
    return kHINoErr;
}

/* a splitter between panes: a hairline, or a small grip in a thick one */
HIOSStatus HIThemeDrawPaneSplitter(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    CGRect r = CGRectStandardize(*bounds);
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, [[NSColor windowBackgroundColor] CGColor]);
    CGContextFillRect(c, r);
    CGContextSetFillColorWithColor(c, edge());
    if (r.size.width > r.size.height)
        CGContextFillRect(c, CGRectMake(r.origin.x, CGRectGetMidY(r) - 0.5, r.size.width, 1));
    else
        CGContextFillRect(c, CGRectMake(CGRectGetMidX(r) - 0.5, r.origin.y, 1, r.size.height));
    CGContextRestoreGState(c);
    return kHINoErr;
}

/* A track (slider, progress bar or scroll bar), described as HITheme
 * documents it: its kind, bounds, range and value come first. HITheme's
 * structures are packed to two bytes, as Carbon's are, so the bounds
 * start at 6 (Qt 4's sliders and scroll bars: Natron, freemac 1.361). */
#pragma pack(push, 2)
typedef struct {
    uint32_t version;
    uint16_t kind; /* ThemeTrackKind: kThemeMediumScrollBar 0, SmallScrollBar 1, MediumSlider 2,
                    * MediumProgressBar 3, MediumIndeterminateBar 4, Relevance 5, SmallSlider 6,
                    * LargeProgressBar 7, LargeIndeterminateBar 8, MiniScrollBar 9, MiniSlider 10,
                    * MiniProgressBar 11, MiniIndeterminateBar 12 */
    CGRect bounds;
    int32_t min, max, value;
    uint32_t reserved;
    uint16_t attributes; /* kThemeTrackHorizontal 1 */
    uint8_t enableState;
    uint8_t filler1;
    union {
        struct { uint8_t thumbDir, pressState; } slider;
        struct { int32_t viewsize; uint8_t pressState; } scrollbar;
    } trackInfo;
} FerryThemeTrackDrawInfo;
#pragma pack(pop)

enum { kPartNone = 0, kPartPageUp = 22, kPartPageDown = 23, kPartIndicator = 129 };

static BOOL track_is_scroll_bar(const FerryThemeTrackDrawInfo *d) { return d->kind == 0 || d->kind == 1 || d->kind == 9; }
static BOOL track_is_slider(const FerryThemeTrackDrawInfo *d) { return d->kind == 2 || d->kind == 6 || d->kind == 10; }

/* where the value sits, from 0 to 1 */
static double track_fraction(const FerryThemeTrackDrawInfo *d)
{
    double span = (double)d->max - d->min, frac = span > 0 ? ((double)d->value - d->min) / span : 0;
    return frac < 0 ? 0 : frac > 1 ? 1 : frac;
}

/* A slider's knob or a scroll bar's thumb, in the track's own coordinates
 * (y running down, as HITheme's callers draw); a scroll bar's thumb is as
 * long as the part of the content in view. */
static CGRect track_thumb(const FerryThemeTrackDrawInfo *d)
{
    CGRect r = CGRectStandardize(d->bounds);
    BOOL horizontal = (d->attributes & 1) != 0;
    double frac = track_fraction(d);
    CGFloat length = horizontal ? r.size.width : r.size.height;
    if (track_is_slider(d)) {
        CGFloat k = 14;
        return horizontal ? CGRectMake(r.origin.x + frac * (r.size.width - k), CGRectGetMidY(r) - k / 2, k, k)
                          : CGRectMake(CGRectGetMidX(r) - k / 2, r.origin.y + frac * (r.size.height - k), k, k);
    }
    double span = (double)d->max - d->min, view = d->trackInfo.scrollbar.viewsize;
    CGFloat len = span + view > 0 && view > 0 ? length * view / (span + view) : length * 0.25;
    len = MIN(MAX(len, 18), length);
    CGFloat pos = frac * (length - len);
    return horizontal ? CGRectMake(r.origin.x + pos, r.origin.y, len, r.size.height)
                      : CGRectMake(r.origin.x, r.origin.y + pos, r.size.width, len);
}

HIOSStatus HIThemeDrawTrack(const void *info, const CGRect *ghost, CGContextRef c, uint32_t orientation)
{
    if (!info || !c)
        return kHIParamErr;
    const FerryThemeTrackDrawInfo *d = info;
    CGRect r = CGRectStandardize(d->bounds);
    BOOL horizontal = (d->attributes & 1) != 0;
    double frac = track_fraction(d);
    BOOL slider = track_is_slider(d);
    CGContextSaveGState(c);
    if (!track_is_scroll_bar(d)) {
        CGFloat thick = slider ? 4 : MIN(horizontal ? r.size.height : r.size.width, 6);
        CGRect groove = horizontal ? CGRectMake(r.origin.x, CGRectGetMidY(r) - thick / 2, r.size.width, thick)
                                   : CGRectMake(CGRectGetMidX(r) - thick / 2, r.origin.y, thick, r.size.height);
        filled_box(c, groove, thick / 2, dark_look() ? rgb(0.3, 0.3, 0.32, 1) : rgb(0.85, 0.85, 0.86, 1), NULL);
        CGRect done = groove;
        if (horizontal)
            done.size.width *= frac;
        else {
            done.size.height *= frac;
            if (!flipped(c))
                done.origin.y = CGRectGetMaxY(groove) - done.size.height;
        }
        filled_box(c, done, thick / 2, accent(), NULL);
        if (slider)
            filled_box(c, track_thumb(d), 7, face(d->trackInfo.slider.pressState != 0), edge());
    } else {
        CGContextSetFillColorWithColor(c, dark_look() ? rgb(0.2, 0.2, 0.2, 1) : rgb(0.97, 0.97, 0.97, 1));
        CGContextFillRect(c, r);
        CGRect knob = CGRectInset(track_thumb(d), horizontal ? 0 : 3, horizontal ? 3 : 0);
        filled_box(c, knob, 3, rgb(0.5, 0.5, 0.5, 0.6), NULL);
    }
    CGContextRestoreGState(c);
    return kHINoErr;
}

/* ticks under (or beside) a slider, evenly spaced along it */
HIOSStatus HIThemeDrawTrackTickMarks(const void *info, unsigned long count, CGContextRef c, uint32_t orientation)
{
    if (!info || !c)
        return kHIParamErr;
    const FerryThemeTrackDrawInfo *d = info;
    CGRect r = CGRectStandardize(d->bounds);
    BOOL horizontal = (d->attributes & 1) != 0;
    if (count < 2)
        return kHINoErr;
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, edge());
    for (unsigned long i = 0; i < count; i++) {
        CGFloat t = (CGFloat)i / (CGFloat)(count - 1);
        if (horizontal)
            CGContextFillRect(c, CGRectMake(r.origin.x + 7 + t * (r.size.width - 14) - 0.5, CGRectGetMaxY(r) - 5, 1, 4));
        else
            CGContextFillRect(c, CGRectMake(CGRectGetMaxX(r) - 5, r.origin.y + 7 + t * (r.size.height - 14) - 0.5, 4, 1));
    }
    CGContextRestoreGState(c);
    return kHINoErr;
}

/* The bounds of a part: the thumb, the page areas on either side of it,
 * or (any other part) the whole track. */
static CGRect track_part(const FerryThemeTrackDrawInfo *d, int16_t part)
{
    CGRect r = CGRectStandardize(d->bounds), t = track_thumb(d);
    BOOL horizontal = (d->attributes & 1) != 0;
    switch (part) {
    case kPartIndicator: return t;
    case kPartPageUp:
        return horizontal ? CGRectMake(r.origin.x, r.origin.y, t.origin.x - r.origin.x, r.size.height)
                          : CGRectMake(r.origin.x, r.origin.y, r.size.width, t.origin.y - r.origin.y);
    case kPartPageDown:
        return horizontal ? CGRectMake(CGRectGetMaxX(t), r.origin.y, CGRectGetMaxX(r) - CGRectGetMaxX(t), r.size.height)
                          : CGRectMake(r.origin.x, CGRectGetMaxY(t), r.size.width, CGRectGetMaxY(r) - CGRectGetMaxY(t));
    default: return r;
    }
}

HIOSStatus HIThemeGetTrackBounds(const void *info, int16_t part, CGRect *out)
{
    if (!info || !out)
        return kHIParamErr;
    *out = CGRectStandardize(((const FerryThemeTrackDrawInfo *)info)->bounds);
    return kHINoErr;
}

HIOSStatus HIThemeGetTrackPartBounds(const void *info, int16_t part, CGRect *out)
{
    if (!info || !out)
        return kHIParamErr;
    *out = track_part(info, part);
    return kHINoErr;
}

/* the span the thumb's centre can be dragged along */
HIOSStatus HIThemeGetTrackDragRect(const void *info, CGRect *out)
{
    if (!info || !out)
        return kHIParamErr;
    const FerryThemeTrackDrawInfo *d = info;
    CGRect r = CGRectStandardize(d->bounds), t = track_thumb(d);
    BOOL horizontal = (d->attributes & 1) != 0;
    *out = horizontal ? CGRectInset(r, t.size.width / 2, 0) : CGRectInset(r, 0, t.size.height / 2);
    return kHINoErr;
}

HIOSStatus HIThemeGetTrackThumbShape(const void *info, const void **out)
{
    if (!info || !out)
        return kHIParamErr;
    CGRect t = track_thumb(info);
    *out = HIShapeCreateWithRect(&t);
    return kHINoErr;
}

/* which part a point is over: the thumb, a page area, or none */
Boolean HIThemeHitTestTrack(const void *info, const CGPoint *point, int16_t *part)
{
    if (!info || !point)
        return false;
    int16_t hit = kPartNone;
    const int16_t parts[] = {kPartIndicator, kPartPageUp, kPartPageDown};
    for (int i = 0; i < 3 && hit == kPartNone; i++)
        if (CGRectContainsPoint(track_part(info, parts[i]), *point))
            hit = parts[i];
    if (part)
        *part = hit;
    return hit != kPartNone;
}

/* scroll bars here have no arrows: the whole bar is track */
Boolean HIThemeHitTestScrollBarArrows(const CGRect *bounds, const void *trackInfo, Boolean horizontal,
                                      const CGPoint *point, CGRect *trackBounds, int16_t *part)
{
    if (trackBounds && bounds)
        *trackBounds = CGRectStandardize(*bounds);
    if (part)
        *part = kPartNone;
    return false;
}

/* ThemeBrush colors: the documented brushes that wxWidgets asks for */
HIOSStatus HIThemeBrushCreateCGColor(int16_t brush, CGColorRef *out)
{
    if (!out)
        return kHIParamErr;
    NSColor *color;
    switch (brush) {
    case 1: /* kThemeBrushDialogBackgroundActive */
    case 2:
    case 15: /* kThemeBrushDocumentWindowBackground */
    case 52: /* kThemeBrushModelessDialogBackgroundActive */
    case 53:
        color = [NSColor windowBackgroundColor];
        break;
    case 3: /* kThemeBrushAlertBackgroundActive */
    case 4:
        color = [NSColor windowBackgroundColor];
        break;
    case 5: /* kThemeBrushFocusHighlight */
    case -3: /* kThemeBrushPrimaryHighlightColor */
    case -4: /* kThemeBrushSecondaryHighlightColor */
        color = [NSColor selectedContentBackgroundColor];
        break;
    case 6: /* kThemeBrushButtonFrameActive */
    case 7:
        color = [NSColor gridColor];
        break;
    case 8: /* kThemeBrushButtonFaceActive */
    case 9:
    case 10:
        color = [NSColor controlColor];
        break;
    case -1: /* kThemeBrushBlack */
        color = [NSColor blackColor];
        break;
    case -2: /* kThemeBrushWhite */
        color = [NSColor whiteColor];
        break;
    default:
        color = [NSColor windowBackgroundColor];
        break;
    }
    *out = CGColorRetain([color CGColor]);
    return kHINoErr;
}

/* ---- more of HITheme, for Tk (freemac 1.NEXT) ---------------------------------------
 * Tk's Aqua port draws its widgets with these and sizes its text with the
 * theme's fonts. The look is freemac's own, drawn as the calls above draw. */

/* The Core Text UI font that stands for a theme font, by the ThemeFontID
 * numbers Appearance.h documents; kCTFontUIFontNone (-1) for any other. */
int32_t HIThemeGetUIFontType(uint16_t themeFont)
{
    switch (themeFont) {
    case 0: return 2;     /* kThemeSystemFont: kCTFontUIFontSystem */
    case 1: return 4;     /* SmallSystem */
    case 2: return 5;     /* SmallEmphasizedSystem */
    case 3: return 8;     /* Views */
    case 4: return 3;     /* EmphasizedSystem */
    case 5: return 9;     /* Application */
    case 6: return 10;    /* Label */
    case 7: return 19;    /* SystemDetail */
    case 8: return 20;    /* SystemDetailEmphasized */
    case 100: return 11;  /* MenuTitle */
    case 101: return 12;  /* MenuItem */
    case 102: return 13;  /* MenuItemMark */
    case 103: return 14;  /* MenuItemCmdKey */
    case 104: return 15;  /* WindowTitle */
    case 105: return 16;  /* PushButton */
    case 106: return 17;  /* UtilityWindowTitle */
    case 107: return 18;  /* AlertHeader */
    case 108: return 21;  /* Toolbar */
    case 109: return 6;   /* MiniSystem */
    default: return -1;
    }
}

HIOSStatus HIThemeSetFill(int16_t brush, void *info, CGContextRef c, uint32_t orientation)
{
    if (!c)
        return kHIParamErr;
    CGColorRef color = NULL;
    HIThemeBrushCreateCGColor(brush, &color);
    CGContextSetFillColorWithColor(c, color);
    CGColorRelease(color);
    return kHINoErr;
}

HIOSStatus HIThemeSetStroke(int16_t brush, void *info, CGContextRef c, uint32_t orientation)
{
    if (!c)
        return kHIParamErr;
    CGColorRef color = NULL;
    HIThemeBrushCreateCGColor(brush, &color);
    CGContextSetStrokeColorWithColor(c, color);
    CGColorRelease(color);
    return kHINoErr;
}

/* ThemeTextColor: black (-1) and white (-2), the inactive ones dimmed, and
 * the label color for the rest */
HIOSStatus HIThemeSetTextFill(int16_t textColor, void *info, CGContextRef c, uint32_t orientation)
{
    if (!c)
        return kHIParamErr;
    NSColor *color;
    switch (textColor) {
    case -1: color = [NSColor blackColor]; break;
    case -2: color = [NSColor whiteColor]; break;
    case 2: case 4: case 6: case 8: case 10: case 13: case 16:
        color = [NSColor disabledControlTextColor];
        break;
    default: color = [NSColor labelColor]; break;
    }
    CGContextSetFillColorWithColor(c, [color CGColor]);
    return kHINoErr;
}

HIOSStatus HIThemeApplyBackground(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!c)
        return kHIParamErr;
    CGContextSetFillColorWithColor(c, [[NSColor windowBackgroundColor] CGColor]);
    return kHINoErr;
}

/* a separator: a hairline along the longer side */
HIOSStatus HIThemeDrawSeparator(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    CGRect r = CGRectStandardize(*bounds);
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, edge());
    if (r.size.width >= r.size.height)
        CGContextFillRect(c, CGRectMake(r.origin.x, CGRectGetMidY(r) - 0.5, r.size.width, 1));
    else
        CGContextFillRect(c, CGRectMake(CGRectGetMidX(r) - 0.5, r.origin.y, 1, r.size.height));
    CGContextRestoreGState(c);
    return kHINoErr;
}

static CGColorRef well(void) { return dark_look() ? rgb(1, 1, 1, 0.05) : rgb(0, 0, 0, 0.04); }

/* a group box: a softly shaded rounded panel */
HIOSStatus HIThemeDrawGroupBox(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !c)
        return kHIParamErr;
    filled_box(c, CGRectStandardize(*bounds), 6, well(), dark_look() ? rgb(1, 1, 1, 0.12) : rgb(0, 0, 0, 0.1));
    return kHINoErr;
}

/* the panel under a row of tabs */
HIOSStatus HIThemeDrawTabPane(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    return HIThemeDrawGroupBox(bounds, info, c, orientation);
}

/* One tab, as HITheme lays out its description: after the version, the
 * ThemeTabStyle (front tabs are 3, 4 and 6) and the direction. */
typedef struct {
    uint32_t version;
    uint16_t style;
    uint16_t direction;
} FerryThemeTabDrawInfo;

HIOSStatus HIThemeDrawTab(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation,
                          CGRect *labelRect)
{
    if (!bounds || !c)
        return kHIParamErr;
    const FerryThemeTabDrawInfo *d = info;
    CGRect r = CGRectInset(CGRectStandardize(*bounds), 0.5, 1);
    uint16_t style = d ? d->style : 0;
    BOOL front = style == 3 || style == 4 || style == 6;
    BOOL pressed = style == 1;
    if (front)
        filled_box(c, r, 5, face(NO), edge());
    else if (pressed)
        filled_box(c, r, 5, face(YES), NULL);
    if (labelRect)
        *labelRect = CGRectInset(CGRectStandardize(*bounds), 8, 2);
    return kHINoErr;
}

static CGFloat grow_size(const void *info) { return 15; }

HIOSStatus HIThemeGetGrowBoxBounds(const CGPoint *origin, const void *info, CGRect *out)
{
    if (!origin || !out)
        return kHIParamErr;
    CGFloat s = grow_size(info);
    *out = CGRectMake(origin->x, origin->y, s, s);
    return kHINoErr;
}

/* a window's grow box: three short diagonal strokes in its corner */
HIOSStatus HIThemeDrawGrowBox(const CGPoint *origin, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!origin || !c)
        return kHIParamErr;
    CGFloat s = grow_size(info);
    CGContextSaveGState(c);
    CGContextSetStrokeColorWithColor(c, edge());
    CGContextSetLineWidth(c, 1);
    for (int i = 1; i <= 3; i++) {
        CGFloat k = s * i / 4;
        CGContextMoveToPoint(c, origin->x + s - k, origin->y + s - 1);
        CGContextAddLineToPoint(c, origin->x + s - 1, origin->y + s - k);
    }
    CGContextStrokePath(c);
    CGContextRestoreGState(c);
    return kHINoErr;
}

/* Where a button's label goes, and the rectangle it draws in: the same
 * places HIThemeDrawButton uses. */
HIOSStatus HIThemeGetButtonContentBounds(const CGRect *bounds, const void *info, CGRect *out)
{
    if (!bounds || !info || !out)
        return kHIParamErr;
    const FerryThemeButtonDrawInfo *d = info;
    CGRect r = CGRectStandardize(*bounds);
    switch (d->kind) {
    case kThemeCheckBox:
    case kThemeSmallCheckBox:
    case kThemeMiniCheckBox:
    case kThemeRadioButton:
    case kThemeSmallRadioButton:
    case kThemeMiniRadioButton: {
        CGFloat s = MIN(MIN(r.size.width, r.size.height), d->kind == kThemeCheckBox || d->kind == kThemeRadioButton ? 14 : 12);
        CGFloat x = r.origin.x + 1 + s + 4;
        *out = CGRectMake(x, r.origin.y, MAX(0, CGRectGetMaxX(r) - x), r.size.height);
        break;
    }
    case kThemeComboBox:
    case kThemeComboBoxSmall:
    case kThemeComboBoxMini:
    case kThemePopupButton:
    case kThemePopupButtonNormal:
    case kThemePopupButtonSmall:
    case kThemePopupButtonMini: {
        CGFloat w = MIN(18, r.size.width / 3);
        *out = CGRectMake(r.origin.x + 8, r.origin.y, MAX(0, r.size.width - w - 12), r.size.height);
        break;
    }
    default:
        *out = CGRectInset(r, MIN(8, r.size.width / 4), MIN(2, r.size.height / 4));
        break;
    }
    return kHINoErr;
}

HIOSStatus HIThemeGetButtonBackgroundBounds(const CGRect *bounds, const void *info, CGRect *out)
{
    if (!bounds || !out)
        return kHIParamErr;
    *out = CGRectStandardize(*bounds);
    return kHINoErr;
}

/* the room a menu item takes beyond its text, and a separator's height */
HIOSStatus GetThemeMenuItemExtra(uint16_t itemType, int16_t *height, int16_t *width)
{
    if (height)
        *height = 4;
    if (width)
        *width = 0;
    return kHINoErr;
}

HIOSStatus GetThemeMenuSeparatorHeight(int16_t *height)
{
    if (!height)
        return kHIParamErr;
    *height = 11;
    return kHINoErr;
}

/* ---- the Appearance Manager's metrics --------------------------------------------- */

/* Indexed by ThemeMetric, in the order Appearance.h documents them. */
static const int16_t theme_metrics[] = {
    15, /* ScrollBarWidth */          11, /* SmallScrollBarWidth */    14, /* CheckBoxHeight */
    16, /* RadioButtonHeight */       1,  /* EditTextWhitespace */     1,  /* EditTextFrameOutset */
    1,  /* ListBoxFrameOutset */      3,  /* FocusRectOutset */        3,  /* ImageWellThickness */
    0,  /* ScrollBarOverlap */        24, /* LargeTabHeight */         10, /* LargeTabCapsWidth */
    2,  /* TabFrameOverlap */         0,  /* TabIndentOrStyle */       0,  /* TabOverlap */
    19, /* SmallTabHeight */          8,  /* SmallTabCapsWidth */      20, /* DisclosureButtonHeight */
    20, /* RoundButtonSize */         20, /* PushButtonHeight */       17, /* ListHeaderHeight */
    12, /* SmallCheckBoxHeight */     21, /* DisclosureButtonWidth */  14, /* SmallDisclosureButtonHeight */
    14, /* SmallDisclosureButtonWidth */ 12, /* DisclosureTriangleHeight */ 12, /* DisclosureTriangleWidth */
    22, /* LittleArrowsHeight */      13, /* LittleArrowsWidth */      9,  /* PaneSplitterHeight */
    20, /* PopupButtonHeight */       17, /* SmallPopupButtonHeight */ 16, /* LargeProgressBarThickness */
    20, /* PullDownHeight */          17, /* SmallPullDownHeight */    17, /* SmallPushButtonHeight */
    12, /* SmallRadioButtonHeight */  13, /* RelevanceIndicatorHeight */ 15, /* ResizeControlHeight */
    13, /* SmallResizeControlHeight */ 25, /* LargeRoundButtonSize */  21, /* HSliderHeight */
    6,  /* HSliderTickHeight */       16, /* SmallHSliderHeight */     4,  /* SmallHSliderTickHeight */
    21, /* VSliderWidth */            6,  /* VSliderTickWidth */       16, /* SmallVSliderWidth */
    4,  /* SmallVSliderTickWidth */   22, /* TitleBarControlsHeight */ 14, /* CheckBoxWidth */
    12, /* SmallCheckBoxWidth */      16, /* RadioButtonWidth */       12, /* SmallRadioButtonWidth */
    11, /* SmallHSliderMinThumbWidth */ 11, /* SmallVSliderMinThumbHeight */ 0, /* SmallHSliderTickOffset */
    0,  /* SmallVSliderTickOffset */  6,  /* NormalProgressBarThickness */ 1, /* ProgressBarShadowOutset */
    1,  /* SmallProgressBarShadowOutset */ 16, /* PrimaryGroupBoxContentInset */
    12, /* SecondaryGroupBoxContentInset */ 20, /* MenuMarkColumnWidth */ 22, /* MenuExcludedMarkColumnWidth */
    4,  /* MenuMarkIndent */          8,  /* MenuTextLeadingEdgeMargin */ 18, /* MenuTextTrailingEdgeMargin */
    14, /* MenuIndentWidth */         6,  /* MenuIconTrailingEdgeMargin */
};

HIOSStatus GetThemeMetric(uint32_t metric, int32_t *out)
{
    if (!out)
        return kHIParamErr;
    if (metric >= sizeof theme_metrics / sizeof theme_metrics[0]) {
        *out = 0;
        return kHIParamErr;
    }
    *out = theme_metrics[metric];
    return kHINoErr;
}

/* ---- the event loop and the system's look ------------------------------------------- */

void *GetCurrentEventLoop(void) { return (void *)CFRunLoopGetCurrent(); }
void *GetMainEventLoop(void) { return (void *)CFRunLoopGetMain(); }
CFRunLoopRef GetCFRunLoopFromEventLoop(void *loop) { return loop ? (CFRunLoopRef)loop : CFRunLoopGetCurrent(); }

HIOSStatus SetSystemUIMode(uint32_t mode, OptionBits options) { return kHINoErr; }
HIOSStatus GetSystemUIMode(uint32_t *mode, OptionBits *options)
{
    if (mode)
        *mode = 0;
    if (options)
        *options = 0;
    return kHINoErr;
}

/* the pasteboard's paste location (for promised files): kept, never used */
HIOSStatus PasteboardSetPasteLocation(void *pasteboard, CFURLRef location) { return kHINoErr; }
HIOSStatus PasteboardCopyPasteLocation(void *pasteboard, CFURLRef *location)
{
    if (location)
        *location = NULL;
    return kHINoErr;
}

/* ---- menus, arrows, text and window frames, as Qt 4's Mac style draws them -------- */
/* (Natron, freemac 1.361.) HITheme's structures are packed to two bytes. */

#pragma pack(push, 2)
typedef struct {
    uint32_t version;
    uint16_t itemType; /* ThemeMenuItemType */
    uint16_t state;    /* ThemeMenuState: kThemeMenuActive 0, Selected 1, Disabled 3 */
} FerryThemeMenuItemDrawInfo;

typedef struct {
    uint32_t version;
    uint32_t state;       /* ThemeDrawState: inactive 0, active 1, pressed 2 */
    uint16_t orientation; /* ThemeArrowOrientation: up 0, down 1, left 2, right 3 */
    uint16_t size;
} FerryThemePopupArrowDrawInfo;

typedef struct {
    uint32_t version;
    uint32_t state;
    uint16_t fontID;
    uint32_t horizontalFlushness; /* left 0, centre 1, right 2, default 3 */
    uint32_t verticalFlushness;   /* top 0, centre 1, bottom 2, default 3 */
    uint32_t options;
    uint32_t truncationPosition; /* none 0, start 1, middle 2, end 3, default 4 */
    uint32_t truncationMaxLines;
    uint8_t truncationHappened;
    uint8_t filler1;
    CTFontRef font; /* version 1 */
} FerryThemeTextInfo;

typedef struct {
    uint32_t version;
    uint32_t state;
    uint16_t windowType;
    uint32_t attributes;
    CGFloat titleHeight;
    CGFloat titleWidth;
} FerryThemeWindowDrawInfo;

typedef struct {
    uint32_t version;
    uint32_t widgetState;
    uint16_t widgetType; /* close 0, collapse 1, zoom 2, toolbar 3 */
    uint32_t windowState;
    uint16_t windowType;
    uint32_t attributes;
    CGFloat titleHeight;
    CGFloat titleWidth;
} FerryThemeWindowWidgetDrawInfo;
#pragma pack(pop)

HIOSStatus HIThemeGetMenuBackgroundShape(const CGRect *bounds, const void *info, const void **out)
{
    if (!bounds || !out)
        return kHIParamErr;
    *out = HIShapeCreateWithRect(bounds);
    return kHINoErr;
}

HIOSStatus HIThemeDrawMenuBarBackground(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    return HIThemeDrawMenuBackground(bounds, info, c, orientation);
}

/* an item's background: the accent colour when it is the chosen one; the
 * item's text and icon are the caller's, inside the content rect */
HIOSStatus HIThemeDrawMenuItem(const CGRect *menuBounds, const CGRect *itemBounds, const void *info, CGContextRef c,
                               uint32_t orientation, CGRect *content)
{
    if (!itemBounds || !c)
        return kHIParamErr;
    const FerryThemeMenuItemDrawInfo *d = info;
    CGRect r = CGRectStandardize(*itemBounds);
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, [[NSColor windowBackgroundColor] CGColor]);
    CGContextFillRect(c, r);
    if (d && d->state == 1)
        filled_box(c, CGRectInset(r, 4, 0), 4, accent(), NULL);
    CGContextRestoreGState(c);
    if (content)
        *content = r;
    return kHINoErr;
}

HIOSStatus HIThemeDrawMenuSeparator(const CGRect *menuBounds, const CGRect *itemBounds, const void *info,
                                    CGContextRef c, uint32_t orientation)
{
    if (!itemBounds || !c)
        return kHIParamErr;
    CGRect r = CGRectStandardize(*itemBounds);
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, [[NSColor windowBackgroundColor] CGColor]);
    CGContextFillRect(c, r);
    CGContextSetFillColorWithColor(c, edge());
    CGContextFillRect(c, CGRectMake(r.origin.x + 10, floor(CGRectGetMidY(r)), MAX(r.size.width - 20, 0), 1));
    CGContextRestoreGState(c);
    return kHINoErr;
}

HIOSStatus HIThemeDrawPopupArrow(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation)
{
    if (!bounds || !info || !c)
        return kHIParamErr;
    const FerryThemePopupArrowDrawInfo *d = info;
    static const int way[] = {3, 1, 2, 0}; /* up, down, left, right as triangle() takes them */
    int w = way[d->orientation & 3];
    if (flipped(c) && (w == 1 || w == 3))
        w = w == 1 ? 3 : 1;
    triangle(c, CGRectStandardize(*bounds), w, ink(d->state != 0));
    return kHINoErr;
}

/* the font a text box is set in: its own (version 1) or the theme font's */
static CTFontRef text_font(const FerryThemeTextInfo *d)
{
    if (d->version >= 1 && d->font)
        return (CTFontRef)CFRetain(d->font);
    int32_t type = HIThemeGetUIFontType(d->fontID);
    return CTFontCreateUIFontForLanguage(type >= 0 ? type : 2, 0, NULL);
}

static CFAttributedStringRef text_string(CFTypeRef string, CTFontRef font)
{
    if (!string)
        return NULL;
    if (CFGetTypeID(string) == CFAttributedStringGetTypeID())
        return CFRetain(string);
    NSDictionary *attrs = @{(id)kCTFontAttributeName : (id)font, (id)kCTForegroundColorFromContextAttributeName : @YES};
    return (CFAttributedStringRef)[[NSAttributedString alloc] initWithString:(NSString *)string attributes:attrs];
}

/* The lines a text box holds at a width (0 for no limit), up to max (0 for
 * any number); the last kept line is cut short with an ellipsis when
 * truncation was asked for and the text runs on. */
static CFArrayRef text_lines(CFAttributedStringRef s, CGFloat width, uint32_t max, BOOL truncate, BOOL *cut)
{
    CFMutableArrayRef lines = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    CTTypesetterRef ts = CTTypesetterCreateWithAttributedString(s);
    CFIndex length = CFAttributedStringGetLength(s), at = 0;
    if (cut)
        *cut = NO;
    while (ts && at < length) {
        CFIndex n = width > 0 ? CTTypesetterSuggestLineBreak(ts, at, width) : length - at;
        if (n <= 0)
            n = length - at;
        CTLineRef line = CTTypesetterCreateLine(ts, CFRangeMake(at, n));
        at += n;
        if (max && (uint32_t)CFArrayGetCount(lines) + 1 == max && at < length) {
            CTLineRef rest = CTTypesetterCreateLine(ts, CFRangeMake(at - n, length - (at - n)));
            if (truncate && width > 0) {
                NSAttributedString *dots = [[[NSAttributedString alloc]
                    initWithString:@"…"
                        attributes:(NSDictionary *)CFAttributedStringGetAttributes(s, 0, NULL)] autorelease];
                CTLineRef ellipsis = CTLineCreateWithAttributedString((CFAttributedStringRef)dots);
                CTLineRef shorter = CTLineCreateTruncatedLine(rest, width, kCTLineTruncationEnd, ellipsis);
                if (ellipsis)
                    CFRelease(ellipsis);
                if (shorter) {
                    CFRelease(line);
                    line = shorter;
                }
            }
            CFRelease(rest);
            if (cut)
                *cut = YES;
            at = length;
        }
        CFArrayAppendValue(lines, line);
        CFRelease(line);
    }
    if (ts)
        CFRelease(ts);
    return lines;
}

static CGFloat line_height(CTLineRef line, CGFloat *ascent, CGFloat *descent)
{
    CGFloat a = 0, d = 0, l = 0;
    CTLineGetTypographicBounds(line, &a, &d, &l);
    if (ascent)
        *ascent = a;
    if (descent)
        *descent = d;
    return ceil(a + d + l);
}

HIOSStatus HIThemeGetTextDimensions(CFTypeRef string, CGFloat width, void *info, CGFloat *outWidth,
                                    CGFloat *outHeight, CGFloat *outBaseline)
{
    if (!string || !info)
        return kHIParamErr;
    FerryThemeTextInfo *d = info;
    CTFontRef font = text_font(d);
    CFAttributedStringRef s = text_string(string, font);
    BOOL cut = NO;
    CFArrayRef lines = text_lines(s, width, d->truncationMaxLines, d->truncationPosition != 0, &cut);
    CGFloat w = 0, h = 0, descent = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(lines); i++) {
        CTLineRef line = CFArrayGetValueAtIndex(lines, i);
        w = MAX(w, ceil(CTLineGetTypographicBounds(line, NULL, NULL, NULL) - CTLineGetTrailingWhitespaceWidth(line)));
        h += line_height(line, NULL, &descent);
    }
    if (!CFArrayGetCount(lines))
        h = ceil(CTFontGetAscent(font) + CTFontGetDescent(font));
    d->truncationHappened = cut;
    if (outWidth)
        *outWidth = w;
    if (outHeight)
        *outHeight = h;
    if (outBaseline)
        *outBaseline = -ceil(descent ? descent : CTFontGetDescent(font));
    CFRelease(lines);
    if (s)
        CFRelease(s);
    CFRelease(font);
    return kHINoErr;
}

/* Text set in a box, flush as asked, in the context's fill colour: the
 * caller's context runs down the page (an HIView's), so each line is
 * turned upright as it is drawn. */
HIOSStatus HIThemeDrawTextBox(CFTypeRef string, const CGRect *bounds, void *info, CGContextRef c,
                              uint32_t orientation)
{
    if (!string || !bounds || !info || !c)
        return kHIParamErr;
    FerryThemeTextInfo *d = info;
    CGRect r = CGRectStandardize(*bounds);
    CTFontRef font = text_font(d);
    CFAttributedStringRef s = text_string(string, font);
    BOOL cut = NO;
    CFArrayRef lines = text_lines(s, r.size.width, d->truncationMaxLines, d->truncationPosition != 0, &cut);
    d->truncationHappened = cut;
    CGFloat total = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(lines); i++)
        total += line_height(CFArrayGetValueAtIndex(lines, i), NULL, NULL);
    BOOL down = flipped(c);
    CGFloat top = d->verticalFlushness == 1 ? (r.size.height - total) / 2
                : d->verticalFlushness == 2 ? r.size.height - total : 0;
    CGContextSaveGState(c);
    CGContextSetTextMatrix(c, CGAffineTransformIdentity);
    CGFloat y = top;
    for (CFIndex i = 0; i < CFArrayGetCount(lines); i++) {
        CTLineRef line = CFArrayGetValueAtIndex(lines, i);
        CGFloat ascent, descent, lh = line_height(line, &ascent, &descent);
        CGFloat lw = CTLineGetTypographicBounds(line, NULL, NULL, NULL) - CTLineGetTrailingWhitespaceWidth(line);
        CGFloat x = d->horizontalFlushness == 1 ? (r.size.width - lw) / 2
                  : d->horizontalFlushness == 2 ? r.size.width - lw : 0;
        CGContextSaveGState(c);
        if (down) {
            CGContextTranslateCTM(c, r.origin.x + x, r.origin.y + y + ascent);
            CGContextScaleCTM(c, 1, -1);
        } else
            CGContextTranslateCTM(c, r.origin.x + x, CGRectGetMaxY(r) - y - ascent);
        CGContextSetTextPosition(c, 0, 0);
        CTLineDraw(line, c);
        CGContextRestoreGState(c);
        y += lh;
    }
    CGContextRestoreGState(c);
    CFRelease(lines);
    if (s)
        CFRelease(s);
    CFRelease(font);
    return kHINoErr;
}

HIOSStatus HIThemeGetButtonShape(const CGRect *bounds, const void *info, const void **out)
{
    if (!bounds || !out)
        return kHIParamErr;
    *out = HIShapeCreateWithRect(bounds);
    return kHINoErr;
}

/* A window frame around a content rect (an MDI child's, in Qt): a title
 * bar above it, with the three buttons at its left end. */
static const CGFloat title_height = 22;

static CGRect title_bar(CGRect content) { return CGRectMake(content.origin.x, content.origin.y - title_height, content.size.width, title_height); }

static CGRect title_button(CGRect content, int which)
{
    CGRect bar = title_bar(content);
    return CGRectMake(bar.origin.x + 8 + which * 20, CGRectGetMidY(bar) - 6, 12, 12);
}

HIOSStatus HIThemeGetWindowShape(const CGRect *contentBounds, const void *info, uint16_t region, const void **out)
{
    if (!contentBounds || !out)
        return kHIParamErr;
    CGRect content = CGRectStandardize(*contentBounds), r;
    switch (region) {
    case 0: /* kWindowTitleBarRgn */
    case 5: /* kWindowDragRgn */
        r = title_bar(content);
        break;
    case 1: r = CGRectInset(title_bar(content), 70, 0); break; /* kWindowTitleTextRgn */
    case 2: r = title_button(content, 0); break;               /* kWindowCloseBoxRgn */
    case 7: r = title_button(content, 1); break;               /* kWindowCollapseBoxRgn */
    case 3: r = title_button(content, 2); break;               /* kWindowZoomBoxRgn */
    case 33: r = content; break;                               /* kWindowContentRgn */
    case 32:                                                   /* kWindowStructureRgn */
    case 35:                                                   /* kWindowOpaqueRgn */
        r = CGRectUnion(title_bar(content), content);
        break;
    default: r = CGRectZero; break;
    }
    *out = HIShapeCreateWithRect(&r);
    return kHINoErr;
}

HIOSStatus HIThemeDrawWindowFrame(const CGRect *contentBounds, const void *info, CGContextRef c, uint32_t orientation,
                                  CGRect *titleRect)
{
    if (!contentBounds || !c)
        return kHIParamErr;
    CGRect content = CGRectStandardize(*contentBounds), bar = title_bar(content);
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, dark_look() ? rgb(0.24, 0.24, 0.25, 1) : rgb(0.91, 0.91, 0.92, 1));
    CGContextFillRect(c, bar);
    CGContextSetFillColorWithColor(c, edge());
    CGContextFillRect(c, CGRectMake(bar.origin.x, CGRectGetMaxY(bar) - 1, bar.size.width, 1));
    CGContextStrokeRectWithWidth(c, CGRectInset(CGRectUnion(bar, content), 0.5, 0.5), 1);
    CGContextRestoreGState(c);
    if (titleRect)
        *titleRect = CGRectInset(bar, 70, 0);
    return kHINoErr;
}

HIOSStatus HIThemeDrawTitleBarWidget(const CGRect *contentBounds, const void *info, CGContextRef c,
                                     uint32_t orientation)
{
    if (!contentBounds || !info || !c)
        return kHIParamErr;
    const FerryThemeWindowWidgetDrawInfo *d = info;
    static const int slot[] = {0, 1, 2};
    if (d->widgetType > 2)
        return kHINoErr;
    CGRect b = title_button(CGRectStandardize(*contentBounds), slot[d->widgetType]);
    BOOL active = d->windowState != 0;
    CGColorRef color = !active ? rgb(0.6, 0.6, 0.62, 1)
                     : d->widgetType == 0 ? rgb(0.93, 0.36, 0.33, 1)
                     : d->widgetType == 1 ? rgb(0.96, 0.75, 0.30, 1) : rgb(0.38, 0.77, 0.35, 1);
    filled_box(c, b, 6, color, NULL);
    if (d->widgetState == 2)
        filled_box(c, b, 6, rgb(0, 0, 0, 0.25), NULL);
    return kHINoErr;
}
