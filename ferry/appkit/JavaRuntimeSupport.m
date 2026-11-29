/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * JavaRuntimeSupport (freemac 1.NEXT): see JavaRuntimeSupport/
 * JavaRuntimeSupport.h. A Mac's Java runtime (the one an app bundles, as
 * Logisim-evolution does) draws Swing's Aqua look by asking this private
 * framework to draw each control (JRSUI) and sets how its text is drawn
 * with it (JRSFont). Apple documents neither; what is here follows how
 * OpenJDK's own sources call it, and draws each control in Ferry's own
 * look, as Ferry's AppKit draws its buttons, boxes and bars. No Apple code
 * or artwork was read or used. Built without ARC.
 *
 * Java paints a control by filling its state into a control record (a
 * widget, a state, a size and so on, and values by key) and asking for it
 * to be drawn into a Core Graphics context, mostly a bitmap of its own with
 * room around the control's bounds. The context is not flipped (y grows
 * upwards), unless the control was made flipped. Java asks too where a
 * point falls on a control, and, for a scroll bar, where its thumb is and
 * how far a drag moves it. */
#import "AInternal.h"
#import <JavaRuntimeSupport/JavaRuntimeSupport.h>
#include <math.h>
#include <pthread.h>
#include <objc/runtime.h>

/* ---- keys --------------------------------------------------------------------------------- */

#define JRS_KEYS 30
static CFStringRef jrs_keys[JRS_KEYS];
static pthread_once_t jrs_keys_once = PTHREAD_ONCE_INIT;

static void make_keys(void)
{
    static const char *const names[JRS_KEYS] = {
        NULL, "widget", "state", "size", "direction", "orientation", "verticalAlignment",
        "horizontalAlignment", "position", "pressedPart", "variant", "windowType", "focused",
        "indicatorOnly", "noIndicator", "nothingToScroll", "arrowsOnly", "frameOnly",
        "segmentTrailingSeparator", "maximumValue", "value", "animationStartTime", "animationTime",
        "animationFrame", "thumbProportion", "thumbStart", "windowFrameDrawClipped",
        "windowFrameDrawTitleSeparator", "windowTitleBarHeight", "segmentLeadingSeparator",
    };
    for (int i = 1; i < JRS_KEYS; i++)
        jrs_keys[i] = CFStringCreateWithCString(NULL, names[i], kCFStringEncodingUTF8);
}

/* One string per key, the same each time; none for a key it doesn't know. */
CFTypeRef JRSUIGetKey(int key)
{
    pthread_once(&jrs_keys_once, make_keys);
    return key > 0 && key < JRS_KEYS ? jrs_keys[key] : NULL;
}

/* ---- the renderer and the control ---------------------------------------------------------- */

struct __JRSUIRenderer {
    int unused;
};

struct __JRSUIControl {
    long widget, state, size, direction, orientation, valign, halign, position, part, variant, windowType;
    long showArrows;
    Boolean animating, flipped;
    CFTypeRef values[JRS_KEYS];   /* by key, retained */
};

JRSUIRendererRef JRSUIRendererCreate(void)
{
    return calloc(1, sizeof(struct __JRSUIRenderer));
}

void JRSUIRendererRelease(JRSUIRendererRef renderer) { free(renderer); }

JRSUIControlRef JRSUIControlCreate(Boolean flipped)
{
    JRSUIControlRef c = calloc(1, sizeof *c);
    c->flipped = flipped;
    c->state = kJRSUI_State_active;
    c->size = kJRSUI_Size_regular;
    c->orientation = kJRSUI_Orientation_horizontal;
    return c;
}

void JRSUIControlRelease(JRSUIControlRef c)
{
    if (!c)
        return;
    for (int i = 0; i < JRS_KEYS; i++)
        if (c->values[i])
            CFRelease(c->values[i]);
    free(c);
}

#define SETTER(name, field) \
    void JRSUIControlSet##name(JRSUIControlRef c, long value) { if (c) c->field = value; }
SETTER(Widget, widget)
SETTER(State, state)
SETTER(Size, size)
SETTER(Direction, direction)
SETTER(Orientation, orientation)
SETTER(AlignmentVertical, valign)
SETTER(AlignmentHorizontal, halign)
SETTER(SegmentPosition, position)
SETTER(ScrollBarPart, part)
SETTER(Variant, variant)
SETTER(WindowType, windowType)
SETTER(ShowArrows, showArrows)
#undef SETTER

void JRSUIControlSetAnimating(JRSUIControlRef c, Boolean animating)
{
    if (c)
        c->animating = animating;
}

static int key_index(CFTypeRef key)
{
    pthread_once(&jrs_keys_once, make_keys);
    for (int i = 1; i < JRS_KEYS; i++)
        if (key == jrs_keys[i] || (key && CFEqual(key, jrs_keys[i])))
            return i;
    return 0;
}

void JRSUIControlSetValueByKey(JRSUIControlRef c, CFTypeRef key, CFTypeRef value)
{
    int i = c ? key_index(key) : 0;
    if (!i)
        return;
    if (value)
        CFRetain(value);
    if (c->values[i])
        CFRelease(c->values[i]);
    c->values[i] = value;
}

/* A value as a number: a CFNumber's, a CFBoolean's 0 or 1, or the default. */
static double number(JRSUIControlRef c, int key, double otherwise)
{
    CFTypeRef v = c->values[key];
    if (!v)
        return otherwise;
    if (CFGetTypeID(v) == CFBooleanGetTypeID())
        return CFBooleanGetValue(v) ? 1 : 0;
    if (CFGetTypeID(v) == CFNumberGetTypeID()) {
        double d = otherwise;
        CFNumberGetValue(v, kCFNumberDoubleType, &d);
        return d;
    }
    return otherwise;
}
static BOOL flag(JRSUIControlRef c, int key) { return number(c, key, 0) != 0; }

/* ---- drawing helpers ----------------------------------------------------------------------- */

static void path_round(CGContextRef g, CGRect r, CGFloat radius)
{
    radius = fmin(radius, fmin(r.size.width, r.size.height) / 2);
    if (radius <= 0) {
        CGContextAddRect(g, r);
        return;
    }
    CGFloat x0 = CGRectGetMinX(r), x1 = CGRectGetMaxX(r), y0 = CGRectGetMinY(r), y1 = CGRectGetMaxY(r);
    CGContextMoveToPoint(g, x0 + radius, y0);
    CGContextAddArcToPoint(g, x1, y0, x1, y1, radius);
    CGContextAddArcToPoint(g, x1, y1, x0, y1, radius);
    CGContextAddArcToPoint(g, x0, y1, x0, y0, radius);
    CGContextAddArcToPoint(g, x0, y0, x1, y0, radius);
    CGContextClosePath(g);
}

static void set_fill(CGContextRef g, CGFloat r, CGFloat gr, CGFloat b, CGFloat a) { CGContextSetRGBFillColor(g, r, gr, b, a); }
static void set_stroke(CGContextRef g, CGFloat r, CGFloat gr, CGFloat b, CGFloat a)
{
    CGContextSetRGBStrokeColor(g, r, gr, b, a);
}

/* A rounded box: filled, then edged with a hairline inside it. */
static void round_box(CGContextRef g, CGRect r, CGFloat radius, const CGFloat fill[4], const CGFloat edge[4])
{
    if (fill) {
        set_fill(g, fill[0], fill[1], fill[2], fill[3]);
        path_round(g, r, radius);
        CGContextFillPath(g);
    }
    if (edge) {
        set_stroke(g, edge[0], edge[1], edge[2], edge[3]);
        CGContextSetLineWidth(g, 1);
        path_round(g, CGRectInset(r, 0.5, 0.5), radius - 0.5);
        CGContextStrokePath(g);
    }
}

static void accent_rgba(CGFloat rgba[4], CGFloat alpha)
{
    AColorRGBA([NSColor controlAccentColor], rgba);
    rgba[3] = alpha;
}

/* the look of a control in each state */
struct look {
    BOOL dark, disabled, pressed, pulsed, inactive, rollover;
    CGFloat dim;
};

static struct look look_of(JRSUIControlRef c)
{
    struct look l = {0};
    l.dark = ADrawsDark();
    l.disabled = c->state == kJRSUI_State_disabled;
    l.pressed = c->state == kJRSUI_State_pressed;
    l.pulsed = c->state == kJRSUI_State_pulsed;
    l.inactive = c->state == kJRSUI_State_inactive;
    l.rollover = c->state == kJRSUI_State_rollover;
    l.dim = l.disabled ? 0.45 : 1;
    return l;
}

/* A chevron (an open arrow head) in the middle of r, pointing at the
 * direction: 0 up, 1 down, 2 left, 3 right, in the context's own sense of
 * up (the caller flips for a flipped control). */
static void chevron(CGContextRef g, CGRect r, int towards, CGFloat size, CGFloat width)
{
    CGFloat cx = CGRectGetMidX(r), cy = CGRectGetMidY(r), h = size / 2, q = size / 4;
    CGContextBeginPath(g);
    switch (towards) {
    case 0: /* up */
        CGContextMoveToPoint(g, cx - h, cy - q);
        CGContextAddLineToPoint(g, cx, cy + q);
        CGContextAddLineToPoint(g, cx + h, cy - q);
        break;
    case 1: /* down */
        CGContextMoveToPoint(g, cx - h, cy + q);
        CGContextAddLineToPoint(g, cx, cy - q);
        CGContextAddLineToPoint(g, cx + h, cy + q);
        break;
    case 2: /* left */
        CGContextMoveToPoint(g, cx + q, cy + h);
        CGContextAddLineToPoint(g, cx - q, cy);
        CGContextAddLineToPoint(g, cx + q, cy - h);
        break;
    default: /* right */
        CGContextMoveToPoint(g, cx - q, cy + h);
        CGContextAddLineToPoint(g, cx + q, cy);
        CGContextAddLineToPoint(g, cx - q, cy - h);
        break;
    }
    CGContextSetLineWidth(g, width);
    CGContextSetLineCap(g, kCGLineCapRound);
    CGContextSetLineJoin(g, kCGLineJoinRound);
    CGContextStrokePath(g);
}

/* The height a fixed-height control takes at each size. */
static CGFloat bezel_height(JRSUIControlRef c)
{
    switch (c->size) {
    case kJRSUI_Size_mini: return 15;
    case kJRSUI_Size_small: return 18;
    case kJRSUI_Size_large: return 26;
    default: return 21;
    }
}

/* r reduced to h, kept in its vertical middle. */
static CGRect centred_height(CGRect r, CGFloat h)
{
    if (r.size.height <= h)
        return r;
    return CGRectMake(r.origin.x, floor(CGRectGetMidY(r) - h / 2), r.size.width, h);
}

/* the white (or, in the dark, grey) face of a button, with its edge */
static void button_face(CGContextRef g, CGRect r, CGFloat radius, struct look l, BOOL on)
{
    CGFloat fill[4], edge[4];
    if (on || l.pulsed) {
        accent_rgba(fill, l.dim);
        if (l.pressed)
            fill[0] *= 0.8, fill[1] *= 0.8, fill[2] *= 0.8;
        round_box(g, r, radius, fill, NULL);
        return;
    }
    CGFloat w = l.dark ? (l.pressed ? 0.45 : 0.36) : (l.pressed ? 0.85 : 1);
    fill[0] = fill[1] = fill[2] = w;
    fill[3] = l.dim;
    edge[0] = edge[1] = edge[2] = l.dark ? 1 : 0;
    edge[3] = (l.dark ? 0.12 : 0.22) * l.dim;
    /* a soft shadow under the face */
    CGContextSaveGState(g);
    CGContextSetShadowWithColor(g, CGSizeMake(0, -0.5), 1, NULL);
    round_box(g, r, radius, fill, NULL);
    CGContextRestoreGState(g);
    round_box(g, r, radius, NULL, edge);
}

static BOOL is_on(JRSUIControlRef c) { return number(c, kJRSUI_Key_value, 0) >= 0.5; }

/* ---- the widgets --------------------------------------------------------------------------- */

static void draw_check_or_radio(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l, BOOL radio)
{
    CGFloat size = c->size == kJRSUI_Size_mini ? 10 : c->size == kJRSUI_Size_small ? 12 : 14;
    size = fmin(size, fmin(r.size.width, r.size.height));
    CGRect box = CGRectMake(floor(CGRectGetMidX(r) - size / 2), floor(CGRectGetMidY(r) - size / 2), size, size);
    double value = number(c, kJRSUI_Key_value, 0);
    BOOL on = value >= 0.5, mixed = value >= 1.5;
    CGFloat radius = radio ? size / 2 : size * 0.25;
    button_face(g, box, radius, l, on);
    if (!on)
        return;
    set_stroke(g, 1, 1, 1, l.dim);
    set_fill(g, 1, 1, 1, l.dim);
    if (radio) {
        CGFloat d = size * 0.36;
        CGContextFillEllipseInRect(g, CGRectMake(CGRectGetMidX(box) - d / 2, CGRectGetMidY(box) - d / 2, d, d));
    } else if (mixed) {
        CGContextFillRect(g, CGRectMake(box.origin.x + size * 0.25, CGRectGetMidY(box) - 1, size * 0.5, 2));
    } else {
        /* a tick, drawn upright whichever way the context runs */
        CGFloat x = box.origin.x, y = box.origin.y, s = size / 14;
        #define TY(v) (c->flipped ? y + size - (v) : y + (v))
        CGContextBeginPath(g);
        CGContextMoveToPoint(g, x + 3.5 * s, TY(7.2 * s));
        CGContextAddLineToPoint(g, x + 6 * s, TY(4.5 * s));
        CGContextAddLineToPoint(g, x + 10.5 * s, TY(10 * s));
        #undef TY
        CGContextSetLineWidth(g, 2 * s);
        CGContextSetLineCap(g, kCGLineCapRound);
        CGContextSetLineJoin(g, kCGLineJoinRound);
        CGContextStrokePath(g);
    }
}

/* a pop-up or combo box: a face with the accent-coloured arrows at its end */
static void draw_popup(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l, BOOL pullsDown, BOOL square)
{
    CGRect face = square ? CGRectInset(r, 0.5, 0.5) : centred_height(CGRectInset(r, 1, 0), bezel_height(c));
    CGFloat radius = square ? 2 : 5;
    button_face(g, face, radius, l, NO);
    CGFloat side = face.size.height - 4;
    CGRect knob = CGRectMake(CGRectGetMaxX(face) - side - 2, face.origin.y + 2, side, side);
    if (!square) {
        CGFloat fill[4];
        accent_rgba(fill, l.dim * (l.inactive ? 0.4 : 1));
        round_box(g, knob, 4, fill, NULL);
        set_stroke(g, 1, 1, 1, l.dim);
    } else {
        set_stroke(g, l.dark ? 1 : 0, l.dark ? 1 : 0, l.dark ? 1 : 0, 0.6 * l.dim);
    }
    CGFloat a = fmin(7, side * 0.45);
    if (pullsDown) {
        chevron(g, knob, c->flipped ? 0 : 1, a, 1.5);
    } else {
        CGRect up = knob, down = knob;
        up.size.height = down.size.height = knob.size.height / 2;
        if (c->flipped)
            down.origin.y += knob.size.height / 2;
        else
            up.origin.y += knob.size.height / 2;
        up.origin.y -= c->flipped ? -1 : 1;
        down.origin.y += c->flipped ? -1 : 1;
        chevron(g, up, 0 ^ (c->flipped ? 1 : 0), a * 0.8, 1.4);
        chevron(g, down, 1 ^ (c->flipped ? 1 : 0), a * 0.8, 1.4);
    }
}

static void draw_segment(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGRect face = centred_height(r, bezel_height(c) + 1);
    long pos = c->position ? c->position : kJRSUI_SegmentPosition_only;
    BOOL on = is_on(c) || l.pressed;
    CGFloat radius = 5;
    CGContextSaveGState(g);
    /* round only the outer ends: the shape drawn wider, cut to the segment */
    CGRect shape = face;
    if (pos == kJRSUI_SegmentPosition_first || pos == kJRSUI_SegmentPosition_middle)
        shape.size.width += radius * 2;
    if (pos == kJRSUI_SegmentPosition_last || pos == kJRSUI_SegmentPosition_middle) {
        shape.origin.x -= radius * 2;
        shape.size.width += radius * 2;
    }
    CGContextClipToRect(g, face);
    struct look plain = l;
    plain.pressed = NO;
    if (on) {
        CGFloat fill[4];
        if (l.inactive || c->widget == kJRSUI_Widget_buttonSegmentedTextured || c->widget == kJRSUI_Widget_tab) {
            fill[0] = fill[1] = fill[2] = l.dark ? 0.55 : 0.78;
            fill[3] = l.dim;
        } else {
            accent_rgba(fill, l.dim);
        }
        CGContextSetShadowWithColor(g, CGSizeMake(0, -0.5), 1, NULL);
        round_box(g, shape, radius, fill, NULL);
    } else {
        button_face(g, shape, radius, plain, NO);
    }
    CGContextRestoreGState(g);
    /* the line between this segment and the next */
    if (!on && (pos == kJRSUI_SegmentPosition_first || pos == kJRSUI_SegmentPosition_middle ||
                flag(c, kJRSUI_Key_segmentTrailingSeparator))) {
        set_fill(g, l.dark ? 1 : 0, l.dark ? 1 : 0, l.dark ? 1 : 0, 0.15 * l.dim);
        CGContextFillRect(g, CGRectMake(CGRectGetMaxX(face) - 1, face.origin.y + 3, 1, face.size.height - 6));
    }
}

static void draw_disclosure(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    int towards;
    switch (c->direction) {
    case kJRSUI_Direction_up: case kJRSUI_Direction_north: towards = 0; break;
    case kJRSUI_Direction_down: case kJRSUI_Direction_south: towards = 1; break;
    case kJRSUI_Direction_left: case kJRSUI_Direction_west: towards = 2; break;
    default: towards = 3; break;
    }
    if (c->flipped && towards < 2)
        towards ^= 1;
    CGFloat grey = l.dark ? 0.75 : 0.45;
    set_stroke(g, grey, grey, grey, l.dim * (l.pressed ? 0.6 : 1));
    CGFloat side = fmin(9, fmin(r.size.width, r.size.height) * 0.7);
    chevron(g, r, towards, side, 1.6);
}

/* a scroll bar's track and thumb, in Java's own (top-down) sense of where
 * the thumb starts; the rectangles are in the context's sense */
static BOOL scroll_vertical(JRSUIControlRef c) { return c->orientation == kJRSUI_Orientation_vertical; }

static CGRect thumb_rect(JRSUIControlRef c, CGRect r)
{
    BOOL vertical = scroll_vertical(c);
    CGFloat track = vertical ? r.size.height : r.size.width;
    double proportion = fmax(0, fmin(1, number(c, kJRSUI_Key_thumbProportion, 1)));
    double start = fmax(0, fmin(1, number(c, kJRSUI_Key_thumbStart, 0)));
    CGFloat length = fmax(fmin(18, track), track * proportion);
    CGFloat offset = proportion < 1 ? (track - length) * fmin(1, start / (1 - proportion)) : 0;
    if (vertical) {
        /* from the top: in an upward context that is the far end */
        CGFloat y = c->flipped ? r.origin.y + offset : CGRectGetMaxY(r) - offset - length;
        return CGRectMake(r.origin.x, y, r.size.width, length);
    }
    return CGRectMake(r.origin.x + offset, r.origin.y, length, r.size.height);
}

static void draw_scroll_bar(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    BOOL vertical = scroll_vertical(c);
    CGFloat t = l.dark ? 0.18 : 0.98;
    set_fill(g, t, t, t, 1);
    CGContextFillRect(g, r);
    /* the hairline along its inner side */
    set_fill(g, l.dark ? 1 : 0, l.dark ? 1 : 0, l.dark ? 1 : 0, 0.1);
    if (vertical)
        CGContextFillRect(g, CGRectMake(r.origin.x, r.origin.y, 1, r.size.height));
    else
        CGContextFillRect(g, CGRectMake(r.origin.x, c->flipped ? r.origin.y : CGRectGetMaxY(r) - 1, r.size.width, 1));
    if (flag(c, kJRSUI_Key_nothingToScroll) || l.disabled)
        return;
    CGRect thumb = CGRectInset(thumb_rect(c, r), vertical ? 3 : 2, vertical ? 2 : 3);
    if (vertical)
        thumb.origin.x += 0.5;
    CGFloat grey = l.dark ? 1 : 0;
    set_fill(g, grey, grey, grey, l.pressed || c->part == kJRSUI_ScrollBarPart_thumb ? 0.5 : 0.32);
    path_round(g, thumb, fmin(thumb.size.width, thumb.size.height) / 2);
    CGContextFillPath(g);
}

static void draw_slider(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l, BOOL thumbOnly)
{
    BOOL vertical = c->orientation == kJRSUI_Orientation_vertical;
    CGFloat knob = c->size == kJRSUI_Size_small || c->size == kJRSUI_Size_mini ? 14 : 18;
    knob = fmin(knob, fmin(r.size.width, r.size.height));
    double v = number(c, kJRSUI_Key_value, 0), max = number(c, kJRSUI_Key_maximumValue, 1);
    double f = max > 0 ? fmax(0, fmin(1, v / max)) : 0;
    if (!thumbOnly) {
        CGRect track = vertical ? CGRectMake(CGRectGetMidX(r) - 2, r.origin.y + knob / 2, 4, r.size.height - knob)
                                : CGRectMake(r.origin.x + knob / 2, CGRectGetMidY(r) - 2, r.size.width - knob, 4);
        CGFloat t[4] = {0, 0, 0, 0.18 * l.dim};
        if (l.dark)
            t[0] = t[1] = t[2] = 1;
        round_box(g, track, 2, t, NULL);
        if (!flag(c, kJRSUI_Key_indicatorOnly) && !flag(c, kJRSUI_Key_noIndicator)) {
            CGFloat fill[4];
            accent_rgba(fill, l.dim);
            CGRect done = track;
            if (vertical) {
                done.size.height *= f;
                if (c->flipped)
                    done.origin.y = CGRectGetMaxY(track) - done.size.height;
            } else {
                done.size.width *= f;
            }
            round_box(g, done, 2, fill, NULL);
        }
        if (flag(c, kJRSUI_Key_noIndicator) || !flag(c, kJRSUI_Key_frameOnly))
            ; /* the knob, below, unless only the track was asked for */
        if (flag(c, kJRSUI_Key_frameOnly))
            return;
    }
    CGRect k;
    if (thumbOnly)
        k = CGRectMake(CGRectGetMidX(r) - knob / 2, CGRectGetMidY(r) - knob / 2, knob, knob);
    else if (vertical)
        k = CGRectMake(CGRectGetMidX(r) - knob / 2,
                       c->flipped ? CGRectGetMaxY(r) - knob - f * (r.size.height - knob) : r.origin.y + f * (r.size.height - knob),
                       knob, knob);
    else
        k = CGRectMake(r.origin.x + f * (r.size.width - knob), CGRectGetMidY(r) - knob / 2, knob, knob);
    button_face(g, CGRectInset(k, 1, 1), knob / 2, l, NO);
}

static void draw_progress(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l, BOOL indeterminate)
{
    BOOL vertical = c->orientation == kJRSUI_Orientation_vertical;
    CGFloat thick = c->size == kJRSUI_Size_small || c->size == kJRSUI_Size_mini ? 4 : 6;
    CGRect track = vertical ? CGRectMake(CGRectGetMidX(r) - thick / 2, r.origin.y, thick, r.size.height)
                            : CGRectMake(r.origin.x, CGRectGetMidY(r) - thick / 2, r.size.width, thick);
    CGFloat t[4] = {0, 0, 0, 0.12};
    if (l.dark)
        t[0] = t[1] = t[2] = 1;
    round_box(g, track, thick / 2, t, NULL);
    CGFloat fill[4];
    accent_rgba(fill, l.dim * (l.inactive ? 0.6 : 1));
    CGRect done = track;
    CGFloat length = vertical ? track.size.height : track.size.width;
    if (indeterminate) {
        /* a third of the bar, moving along it with the animation's frame */
        double frame = number(c, kJRSUI_Key_animationFrame, 0);
        CGFloat part = length / 3, at = fmod(frame * 4, length + part) - part;
        if (vertical) {
            done.origin.y += at;
            done.size.height = part;
        } else {
            done.origin.x += at;
            done.size.width = part;
        }
        CGContextSaveGState(g);
        CGContextClipToRect(g, track);
        round_box(g, done, thick / 2, fill, NULL);
        CGContextRestoreGState(g);
        return;
    }
    double v = number(c, kJRSUI_Key_value, 0), max = number(c, kJRSUI_Key_maximumValue, 1);
    double f = max > 0 ? fmax(0, fmin(1, v / max)) : fmax(0, fmin(1, v));
    if (vertical)
        done.size.height *= f;
    else
        done.size.width *= f;
    if (f > 0)
        round_box(g, done, thick / 2, fill, NULL);
}

static void draw_spinner(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGFloat side = fmin(r.size.width, r.size.height), cx = CGRectGetMidX(r), cy = CGRectGetMidY(r);
    int lead = (int)number(c, kJRSUI_Key_animationFrame, 0) % 12;
    CGContextSetLineWidth(g, fmax(1.5, side / 10));
    CGContextSetLineCap(g, kCGLineCapRound);
    for (int i = 0; i < 12; i++) {
        double a = M_PI / 2 - i * M_PI / 6;
        CGFloat grey = l.dark ? 1 : 0, alpha = 0.15 + 0.6 * (((i - lead + 12) % 12) / 11.0);
        set_stroke(g, grey, grey, grey, alpha * l.dim);
        CGContextBeginPath(g);
        CGContextMoveToPoint(g, cx + cos(a) * side * 0.25, cy + sin(a) * side * 0.25);
        CGContextAddLineToPoint(g, cx + cos(a) * side * 0.45, cy + sin(a) * side * 0.45);
        CGContextStrokePath(g);
    }
}

static void draw_frame(CGContextRef g, CGRect r, CGFloat radius, struct look l, CGFloat alpha, BOOL filled)
{
    CGFloat fill[4] = {1, 1, 1, l.dim}, edge[4] = {0, 0, 0, alpha * l.dim};
    if (l.dark) {
        fill[0] = fill[1] = fill[2] = 0.12;
        edge[0] = edge[1] = edge[2] = 1;
    }
    round_box(g, r, radius, filled ? fill : NULL, edge);
}

static void draw_little_arrows(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGFloat w = fmin(r.size.width, 13), h = fmin(r.size.height, 22);
    CGRect face = CGRectMake(floor(CGRectGetMidX(r) - w / 2), floor(CGRectGetMidY(r) - h / 2), w, h);
    struct look plain = l;
    plain.pressed = NO;
    button_face(g, face, 4, plain, NO);
    CGRect up = face, down = face;
    up.size.height = down.size.height = h / 2;
    if (c->flipped)
        down.origin.y += h / 2;
    else
        up.origin.y += h / 2;
    /* the half pressed, darker */
    if (l.pressed && (c->part == kJRSUI_ScrollBarPart_arrowMax || c->part == kJRSUI_ScrollBarPart_arrowMin)) {
        CGRect half = c->part == kJRSUI_ScrollBarPart_arrowMax ? up : down;
        set_fill(g, 0, 0, 0, 0.12);
        CGContextFillRect(g, CGRectInset(half, 1, 1));
    }
    CGFloat grey = l.dark ? 0.85 : 0.3;
    set_stroke(g, grey, grey, grey, l.dim);
    chevron(g, up, c->flipped ? 1 : 0, 5, 1.3);
    chevron(g, down, c->flipped ? 0 : 1, 5, 1.3);
}

static void draw_list_header(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGFloat w = l.dark ? 0.2 : (l.pressed ? 0.9 : 1);
    set_fill(g, w, w, w, 1);
    CGContextFillRect(g, r);
    CGFloat e = l.dark ? 1 : 0;
    set_fill(g, e, e, e, 0.1);
    CGContextFillRect(g, CGRectMake(r.origin.x, c->flipped ? CGRectGetMaxY(r) - 1 : r.origin.y, r.size.width, 1));
    CGContextFillRect(g, CGRectMake(CGRectGetMaxX(r) - 1, r.origin.y + 3, 1, r.size.height - 6));
    /* a sort arrow, when a direction is set */
    if (c->direction == kJRSUI_Direction_up || c->direction == kJRSUI_Direction_down) {
        CGRect a = CGRectMake(CGRectGetMaxX(r) - 16, r.origin.y, 12, r.size.height);
        set_stroke(g, 0.45, 0.45, 0.45, l.dim);
        int up = c->direction == kJRSUI_Direction_up;
        chevron(g, a, (up ? 0 : 1) ^ (c->flipped ? 1 : 0), 6, 1.4);
    }
}

static void draw_gradient(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGFloat w;
    switch (c->variant) {
    case kJRSUI_Variant_gradientListBackgroundOdd: w = l.dark ? 0.16 : 0.96; break;
    case kJRSUI_Variant_gradientSideBar: w = l.dark ? 0.2 : 0.92; break;
    case kJRSUI_Variant_gradientSideBarSelection:
    case kJRSUI_Variant_gradientSideBarFocusedSelection: {
        CGFloat fill[4];
        if (c->variant == kJRSUI_Variant_gradientSideBarFocusedSelection)
            accent_rgba(fill, 1);
        else
            fill[0] = fill[1] = fill[2] = l.dark ? 0.35 : 0.82, fill[3] = 1;
        set_fill(g, fill[0], fill[1], fill[2], fill[3]);
        CGContextFillRect(g, r);
        return;
    }
    default: w = l.dark ? 0.12 : 1; break;
    }
    set_fill(g, w, w, w, 1);
    CGContextFillRect(g, r);
}

static void draw_menu_part(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    switch (c->widget) {
    case kJRSUI_Widget_menu: {
        CGFloat fill[4] = {0.97, 0.97, 0.97, 1}, edge[4] = {0, 0, 0, 0.15};
        if (l.dark)
            fill[0] = fill[1] = fill[2] = 0.17, edge[0] = edge[1] = edge[2] = 1;
        round_box(g, r, 5, fill, edge);
        return;
    }
    case kJRSUI_Widget_menuBar: {
        CGFloat w = l.dark ? 0.15 : 0.96;
        set_fill(g, w, w, w, 1);
        CGContextFillRect(g, r);
        set_fill(g, 0, 0, 0, 0.12);
        CGContextFillRect(g, CGRectMake(r.origin.x, c->flipped ? CGRectGetMaxY(r) - 1 : r.origin.y, r.size.width, 1));
        return;
    }
    default: /* a menu item or title: the selection, when it is pressed */
        if (l.pressed || l.rollover) {
            CGFloat fill[4];
            accent_rgba(fill, 1);
            round_box(g, CGRectInset(r, c->widget == kJRSUI_Widget_menuItem ? 5 : 0, 0), 4, fill, NULL);
        }
        if (c->widget == kJRSUI_Widget_menuItem && c->variant == kJRSUI_Variant_menuHierarchical) {
            CGFloat grey = l.pressed || l.rollover ? 1 : (l.dark ? 0.8 : 0.3);
            set_stroke(g, grey, grey, grey, l.dim);
            chevron(g, CGRectMake(CGRectGetMaxX(r) - 18, r.origin.y, 10, r.size.height), 3, 7, 1.4);
        }
        return;
    }
}

/* the three window buttons: plain circles in red, yellow and green */
static void draw_title_button(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGFloat side = fmin(12, fmin(r.size.width, r.size.height));
    CGRect dot = CGRectMake(floor(CGRectGetMidX(r) - side / 2), floor(CGRectGetMidY(r) - side / 2), side, side);
    CGFloat rgb[3];
    if (l.inactive || l.disabled)
        rgb[0] = rgb[1] = rgb[2] = l.dark ? 0.4 : 0.82;
    else if (c->widget == kJRSUI_Widget_titleBarCloseBox)
        rgb[0] = 0.99, rgb[1] = 0.37, rgb[2] = 0.34;
    else if (c->widget == kJRSUI_Widget_titleBarCollapseBox)
        rgb[0] = 0.99, rgb[1] = 0.74, rgb[2] = 0.18;
    else
        rgb[0] = 0.16, rgb[1] = 0.79, rgb[2] = 0.25;
    CGFloat shade = l.pressed ? 0.8 : 1;
    set_fill(g, rgb[0] * shade, rgb[1] * shade, rgb[2] * shade, 1);
    CGContextFillEllipseInRect(g, dot);
    set_stroke(g, 0, 0, 0, 0.12);
    CGContextSetLineWidth(g, 0.5);
    CGContextStrokeEllipseInRect(g, CGRectInset(dot, 0.25, 0.25));
}

static void draw_window_frame(CGContextRef g, JRSUIControlRef c, CGRect r, struct look l)
{
    CGFloat bar = number(c, kJRSUI_Key_windowTitleBarHeight, c->windowType == kJRSUI_WindowType_utility ? 16 : 22);
    CGFloat body = l.dark ? 0.16 : 0.93, title = l.dark ? 0.22 : (l.inactive ? 0.96 : 0.9);
    BOOL clipped = flag(c, kJRSUI_Key_windowFrameDrawClipped);
    CGContextSaveGState(g);
    path_round(g, r, clipped ? 0 : 6);
    CGContextClip(g);
    set_fill(g, body, body, body, 1);
    CGContextFillRect(g, r);
    CGRect top = c->flipped ? CGRectMake(r.origin.x, r.origin.y, r.size.width, bar)
                            : CGRectMake(r.origin.x, CGRectGetMaxY(r) - bar, r.size.width, bar);
    set_fill(g, title, title, title, 1);
    CGContextFillRect(g, top);
    if (flag(c, kJRSUI_Key_windowFrameDrawTitleSeparator) || !c->values[kJRSUI_Key_windowFrameDrawTitleSeparator]) {
        set_fill(g, 0, 0, 0, 0.12);
        CGContextFillRect(g, CGRectMake(r.origin.x, c->flipped ? CGRectGetMaxY(top) - 1 : top.origin.y, r.size.width, 1));
    }
    CGContextRestoreGState(g);
    CGFloat edge[4] = {0, 0, 0, 0.25};
    round_box(g, r, clipped ? 0 : 6, NULL, edge);
}

void JRSUIControlDraw(JRSUIRendererRef renderer, JRSUIControlRef c, CGContextRef g, CGRect r)
{
    if (!c || !g || r.size.width <= 0 || r.size.height <= 0)
        return;
    @autoreleasepool {
        struct look l = look_of(c);
        CGContextSaveGState(g);
        CGContextSetShouldAntialias(g, true);
        switch (c->widget) {
        case kJRSUI_Widget_background: {
            CGFloat w = l.dark ? 0.16 : 0.93;
            set_fill(g, w, w, w, 1);
            CGContextFillRect(g, r);
            break;
        }
        case kJRSUI_Widget_buttonCheckBox:
            draw_check_or_radio(g, c, r, l, NO);
            break;
        case kJRSUI_Widget_buttonRadio:
            draw_check_or_radio(g, c, r, l, YES);
            break;
        case kJRSUI_Widget_buttonPush:
        case kJRSUI_Widget_buttonPushInset:
        case kJRSUI_Widget_buttonPushInset2:
        case kJRSUI_Widget_buttonPushScope:
        case kJRSUI_Widget_buttonPushScope2:
            button_face(g, centred_height(CGRectInset(r, 1, 0), bezel_height(c)), 5, l, NO);
            break;
        case kJRSUI_Widget_buttonPushTextured:
        case kJRSUI_Widget_buttonBevel:
        case kJRSUI_Widget_buttonBevelInset:
        case kJRSUI_Widget_buttonBevelRound:
        case kJRSUI_Widget_toolbarItemWell:
        case kJRSUI_Widget_titleBarToolbarButton:
            button_face(g, CGRectInset(r, 0.5, 0.5), c->widget == kJRSUI_Widget_buttonBevel ? 0 : 4, l,
                        is_on(c));
            break;
        case kJRSUI_Widget_buttonRound:
        case kJRSUI_Widget_buttonRoundInset:
        case kJRSUI_Widget_buttonRoundInset2:
        case kJRSUI_Widget_buttonRoundHelp: {
            CGFloat side = fmin(r.size.width, r.size.height) - 2;
            CGRect circle = CGRectMake(CGRectGetMidX(r) - side / 2, CGRectGetMidY(r) - side / 2, side, side);
            button_face(g, circle, side / 2, l, NO);
            if (c->widget == kJRSUI_Widget_buttonRoundHelp) {
                /* a question mark, drawn as a hook and a dot */
                CGFloat grey = l.dark ? 0.85 : 0.3, s = side / 20, cx = CGRectGetMidX(circle), cy = CGRectGetMidY(circle);
                CGFloat dir = c->flipped ? -1 : 1;
                set_stroke(g, grey, grey, grey, l.dim);
                CGContextSetLineWidth(g, 1.8 * s);
                CGContextSetLineCap(g, kCGLineCapRound);
                CGContextBeginPath(g);
                CGContextAddArc(g, cx, cy + dir * 2.5 * s, 3.5 * s, M_PI, -M_PI / 3, c->flipped ? 0 : 1);
                CGContextAddLineToPoint(g, cx, cy - dir * 2 * s);
                CGContextStrokePath(g);
                set_fill(g, grey, grey, grey, l.dim);
                CGContextFillEllipseInRect(g, CGRectMake(cx - 1.1 * s, cy - dir * 5.5 * s - 1.1 * s, 2.2 * s, 2.2 * s));
            }
            break;
        }
        case kJRSUI_Widget_buttonComboBox:
        case kJRSUI_Widget_buttonComboBoxInset:
        case kJRSUI_Widget_buttonPopUp:
        case kJRSUI_Widget_buttonPopUpInset:
            draw_popup(g, c, r, l, NO, NO);
            break;
        case kJRSUI_Widget_buttonPopDown:
        case kJRSUI_Widget_buttonPopDownInset:
            draw_popup(g, c, r, l, YES, NO);
            break;
        case kJRSUI_Widget_buttonPopUpSquare:
            draw_popup(g, c, r, l, NO, YES);
            break;
        case kJRSUI_Widget_buttonPopDownSquare:
            draw_popup(g, c, r, l, YES, YES);
            break;
        case kJRSUI_Widget_buttonSegmented:
        case kJRSUI_Widget_buttonSegmentedInset:
        case kJRSUI_Widget_buttonSegmentedInset2:
        case kJRSUI_Widget_buttonSegmentedSCurve:
        case kJRSUI_Widget_buttonSegmentedTextured:
        case kJRSUI_Widget_buttonSegmentedToolbar:
        case kJRSUI_Widget_tab:
            draw_segment(g, c, r, l);
            break;
        case kJRSUI_Widget_buttonDisclosure:
        case kJRSUI_Widget_disclosureTriangle:
            draw_disclosure(g, c, r, l);
            break;
        case kJRSUI_Widget_buttonListHeader:
            draw_list_header(g, c, r, l);
            break;
        case kJRSUI_Widget_buttonLittleArrows:
            draw_little_arrows(g, c, r, l);
            break;
        case kJRSUI_Widget_buttonSearchFieldCancel: {
            CGFloat side = fmin(14, fmin(r.size.width, r.size.height));
            CGRect dot = CGRectMake(CGRectGetMidX(r) - side / 2, CGRectGetMidY(r) - side / 2, side, side);
            set_fill(g, 0.5, 0.5, 0.5, (l.pressed ? 0.8 : 0.55) * l.dim);
            CGContextFillEllipseInRect(g, dot);
            set_stroke(g, 1, 1, 1, l.dim);
            CGContextSetLineWidth(g, 1.4);
            CGFloat q = side * 0.22;
            CGContextBeginPath(g);
            CGContextMoveToPoint(g, CGRectGetMidX(dot) - q, CGRectGetMidY(dot) - q);
            CGContextAddLineToPoint(g, CGRectGetMidX(dot) + q, CGRectGetMidY(dot) + q);
            CGContextMoveToPoint(g, CGRectGetMidX(dot) - q, CGRectGetMidY(dot) + q);
            CGContextAddLineToPoint(g, CGRectGetMidX(dot) + q, CGRectGetMidY(dot) - q);
            CGContextStrokePath(g);
            break;
        }
        case kJRSUI_Widget_buttonSearchFieldFind: {
            CGFloat side = fmin(13, fmin(r.size.width, r.size.height)), grey = l.dark ? 0.8 : 0.45;
            CGFloat cx = CGRectGetMidX(r) - side * 0.1, cy = CGRectGetMidY(r) + (c->flipped ? -1 : 1) * side * 0.1;
            set_stroke(g, grey, grey, grey, l.dim);
            CGContextSetLineWidth(g, 1.4);
            CGContextStrokeEllipseInRect(g, CGRectMake(cx - side * 0.3, cy - side * 0.3, side * 0.6, side * 0.6));
            CGContextBeginPath(g);
            CGFloat d = c->flipped ? 1 : -1;
            CGContextMoveToPoint(g, cx + side * 0.22, cy + d * side * 0.22);
            CGContextAddLineToPoint(g, cx + side * 0.45, cy + d * side * 0.45);
            CGContextStrokePath(g);
            break;
        }
        case kJRSUI_Widget_dial: {
            CGFloat side = fmin(r.size.width, r.size.height) - 2;
            button_face(g, CGRectMake(CGRectGetMidX(r) - side / 2, CGRectGetMidY(r) - side / 2, side, side), side / 2, l, NO);
            break;
        }
        case kJRSUI_Widget_dividerGrabber:
        case kJRSUI_Widget_dividerSplitter: {
            CGFloat e = l.dark ? 0 : 0.9;
            set_fill(g, e, e, e, 1);
            CGContextFillRect(g, r);
            set_fill(g, 0, 0, 0, 0.12);
            BOOL vertical = c->orientation == kJRSUI_Orientation_vertical;
            CGContextFillRect(g, vertical ? CGRectMake(CGRectGetMidX(r), r.origin.y, 1, r.size.height)
                                          : CGRectMake(r.origin.x, CGRectGetMidY(r), r.size.width, 1));
            break;
        }
        case kJRSUI_Widget_dividerSeparatorBar:
            set_fill(g, 0, 0, 0, 0.15);
            CGContextFillRect(g, r);
            break;
        case kJRSUI_Widget_focus: {
            CGFloat edge[4];
            accent_rgba(edge, 0.55);
            CGContextSetLineWidth(g, 3);
            set_stroke(g, edge[0], edge[1], edge[2], edge[3]);
            path_round(g, CGRectInset(r, -1.5, -1.5), 4);
            CGContextStrokePath(g);
            break;
        }
        case kJRSUI_Widget_frameGroupBox:
        case kJRSUI_Widget_frameGroupBoxSecondary: {
            CGFloat fill[4] = {0, 0, 0, 0.04}, edge[4] = {0, 0, 0, 0.1};
            if (l.dark)
                fill[0] = fill[1] = fill[2] = edge[0] = edge[1] = edge[2] = 1;
            round_box(g, r, 5, fill, edge);
            break;
        }
        case kJRSUI_Widget_frameListBox:
        case kJRSUI_Widget_framePlacard:
        case kJRSUI_Widget_frameWell:
            draw_frame(g, r, 0, l, 0.22, NO);
            break;
        case kJRSUI_Widget_frameTextField:
            draw_frame(g, r, 0, l, 0.25, NO);
            break;
        case kJRSUI_Widget_frameTextFieldRound:
            draw_frame(g, r, r.size.height / 2, l, 0.25, NO);
            break;
        case kJRSUI_Widget_growBox:
        case kJRSUI_Widget_growBoxTextured:
        case kJRSUI_Widget_scrollColumnSizer:
        case kJRSUI_Widget_synchronization:
            break;   /* nothing shows for these now */
        case kJRSUI_Widget_gradient:
            draw_gradient(g, c, r, l);
            break;
        case kJRSUI_Widget_menu:
        case kJRSUI_Widget_menuItem:
        case kJRSUI_Widget_menuBar:
        case kJRSUI_Widget_menuTitle:
            draw_menu_part(g, c, r, l);
            break;
        case kJRSUI_Widget_progressBar:
        case kJRSUI_Widget_progressRelevance:
            draw_progress(g, c, r, l, NO);
            break;
        case kJRSUI_Widget_progressIndeterminateBar:
            draw_progress(g, c, r, l, YES);
            break;
        case kJRSUI_Widget_progressSpinner:
            draw_spinner(g, c, r, l);
            break;
        case kJRSUI_Widget_scrollBar:
            draw_scroll_bar(g, c, r, l);
            break;
        case kJRSUI_Widget_slider:
            draw_slider(g, c, r, l, NO);
            break;
        case kJRSUI_Widget_sliderThumb:
            draw_slider(g, c, r, l, YES);
            break;
        case kJRSUI_Widget_titleBarCloseBox:
        case kJRSUI_Widget_titleBarCollapseBox:
        case kJRSUI_Widget_titleBarZoomBox:
            draw_title_button(g, c, r, l);
            break;
        case kJRSUI_Widget_windowFrame:
            draw_window_frame(g, c, r, l);
            break;
        default:
            break;
        }
        CGContextRestoreGState(g);
        if (flag(c, kJRSUI_Key_focused) && c->widget != kJRSUI_Widget_focus && !l.disabled) {
            /* the focus ring round the part that shows */
            CGRect ring = r;
            CGFloat radius = 4;
            switch (c->widget) {
            case kJRSUI_Widget_buttonPush:
            case kJRSUI_Widget_buttonComboBox:
            case kJRSUI_Widget_buttonPopUp:
            case kJRSUI_Widget_buttonPopDown:
                ring = centred_height(CGRectInset(r, 1, 0), bezel_height(c));
                radius = 5;
                break;
            case kJRSUI_Widget_buttonCheckBox:
            case kJRSUI_Widget_buttonRadio: {
                CGFloat size = c->size == kJRSUI_Size_mini ? 10 : c->size == kJRSUI_Size_small ? 12 : 14;
                ring = CGRectMake(floor(CGRectGetMidX(r) - size / 2), floor(CGRectGetMidY(r) - size / 2), size, size);
                radius = c->widget == kJRSUI_Widget_buttonRadio ? size / 2 : 3.5;
                break;
            }
            case kJRSUI_Widget_frameTextFieldRound:
                radius = r.size.height / 2;
                break;
            case kJRSUI_Widget_frameTextField:
            case kJRSUI_Widget_frameListBox:
                radius = 0;
                break;
            default:
                break;
            }
            CGFloat edge[4];
            accent_rgba(edge, 0.55);
            CGContextSaveGState(g);
            CGContextSetLineWidth(g, 3);
            set_stroke(g, edge[0], edge[1], edge[2], edge[3]);
            path_round(g, CGRectInset(ring, -1.5, -1.5), radius + 1.5);
            CGContextStrokePath(g);
            CGContextRestoreGState(g);
        }
    }
}

/* ---- hit testing and the scroll bar's parts ------------------------------------------------ */

int JRSUIControlGetHitPart(JRSUIRendererRef renderer, JRSUIControlRef c, CGRect bounds, CGPoint point)
{
    if (!c)
        return kJRSUI_Hit_unknown;
    if (!CGRectContainsPoint(bounds, point))
        return kJRSUI_Hit_none;
    if (c->widget != kJRSUI_Widget_scrollBar)
        return kJRSUI_Hit_hit;
    if (flag(c, kJRSUI_Key_nothingToScroll))
        return kJRSUI_Hit_none;
    CGRect thumb = thumb_rect(c, bounds);
    if (CGRectContainsPoint(thumb, point))
        return kJRSUI_ScrollBarHit_thumb;
    /* before the thumb (towards the start, which is the top or the left) or after it */
    if (scroll_vertical(c)) {
        BOOL above = c->flipped ? point.y < thumb.origin.y : point.y > CGRectGetMaxY(thumb);
        return above ? kJRSUI_ScrollBarHit_trackMin : kJRSUI_ScrollBarHit_trackMax;
    }
    return point.x < thumb.origin.x ? kJRSUI_ScrollBarHit_trackMin : kJRSUI_ScrollBarHit_trackMax;
}

/* Clicking in the track pages, as a Mac does unless told otherwise. */
Boolean JRSUIControlShouldScrollToClick(void) { return false; }

CGRect JRSUIControlGetScrollBarPartBounds(JRSUIControlRef c, CGRect frame, int part)
{
    if (!c)
        return CGRectZero;
    CGRect thumb = thumb_rect(c, frame);
    BOOL vertical = scroll_vertical(c);
    switch (part) {
    case kJRSUI_ScrollBarPart_thumb:
        return thumb;
    case kJRSUI_ScrollBarPart_trackMin:
        if (vertical)
            return c->flipped ? CGRectMake(frame.origin.x, frame.origin.y, frame.size.width, thumb.origin.y - frame.origin.y)
                              : CGRectMake(frame.origin.x, CGRectGetMaxY(thumb), frame.size.width,
                                           CGRectGetMaxY(frame) - CGRectGetMaxY(thumb));
        return CGRectMake(frame.origin.x, frame.origin.y, thumb.origin.x - frame.origin.x, frame.size.height);
    case kJRSUI_ScrollBarPart_trackMax:
        if (vertical)
            return c->flipped ? CGRectMake(frame.origin.x, CGRectGetMaxY(thumb), frame.size.width,
                                           CGRectGetMaxY(frame) - CGRectGetMaxY(thumb))
                              : CGRectMake(frame.origin.x, frame.origin.y, frame.size.width, thumb.origin.y - frame.origin.y);
        return CGRectMake(CGRectGetMaxX(thumb), frame.origin.y, CGRectGetMaxX(frame) - CGRectGetMaxX(thumb),
                          frame.size.height);
    default:
        return CGRectZero;   /* no arrows */
    }
}

/* How far a drag of offset pixels moves the thumb, as a share of the
 * distance it can travel. */
CGFloat JRSUIControlGetScrollBarOffsetFor(JRSUIControlRef c, CGRect frame, CGFloat offset, CGFloat visibleAmount,
                                          CGFloat extent)
{
    if (!c)
        return 0;
    CGFloat track = scroll_vertical(c) ? frame.size.height : frame.size.width;
    CGFloat proportion = extent > 0 ? fmax(0, fmin(1, visibleAmount / extent)) : 1;
    CGFloat length = fmax(fmin(18, track), track * proportion);
    CGFloat travel = track - length;
    return travel > 0 ? offset / travel : 0;
}

/* ---- text ---------------------------------------------------------------------------------- */

/* Java's hints (sun.awt.SunHints): fractional metrics 2 is on; antialiasing
 * 1 is off, anything else draws smooth. */
enum { JRS_ANTIALIAS = 1, JRS_FRACTIONAL = 2 };

JRSFontRenderingStyle JRSFontGetRenderingStyleForHints(int fractionalMetricsHint, int antialiasHint)
{
    JRSFontRenderingStyle style = 0;
    if (antialiasHint != 1)
        style |= JRS_ANTIALIAS;
    if (fractionalMetricsHint == 2)
        style |= JRS_FRACTIONAL;
    return style;
}

Boolean JRSFontStyleUsesFractionalMetrics(JRSFontRenderingStyle style) { return (style & JRS_FRACTIONAL) != 0; }

JRSFontRenderingStyle JRSFontAlignStyleForFractionalMeasurement(JRSFontRenderingStyle style)
{
    return style | JRS_FRACTIONAL;
}

void JRSFontSetRenderingStyleOnContext(CGContextRef g, JRSFontRenderingStyle style)
{
    if (!g)
        return;
    bool smooth = (style & JRS_ANTIALIAS) != 0;
    CGContextSetShouldAntialias(g, smooth);
    CGContextSetShouldSmoothFonts(g, smooth);
    CGContextSetAllowsFontSubpixelPositioning(g, (style & JRS_FRACTIONAL) != 0);
    CGContextSetShouldSubpixelPositionFonts(g, (style & JRS_FRACTIONAL) != 0);
}

/* Each glyph's box, and (as a Mac's does, which Java's callers rely on for
 * their arguments' places: the box is returned in memory) all of them
 * together. */
CGRect JRSFontGetBoundingBoxesForGlyphsAndStyle(CTFontRef font, const CGAffineTransform *tx, JRSFontRenderingStyle style,
                                                const CGGlyph glyphs[], size_t count, CGRect bboxes[])
{
    CGRect all = CGRectNull;
    if (!bboxes || !count)
        return CGRectZero;
    if (!font || !glyphs) {
        for (size_t i = 0; i < count; i++)
            bboxes[i] = CGRectZero;
        return CGRectZero;
    }
    CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationDefault, glyphs, bboxes, (CFIndex)count);
    for (size_t i = 0; i < count; i++) {
        CGRect b = bboxes[i];
        if (tx)
            b = CGRectApplyAffineTransform(b, *tx);
        if (!(style & JRS_FRACTIONAL) && !CGRectIsEmpty(b))
            b = CGRectIntegral(b);   /* whole pixels, as such text is drawn */
        bboxes[i] = b;
        if (!CGRectIsEmpty(b))
            all = CGRectUnion(all, b);
    }
    return CGRectIsNull(all) ? CGRectZero : all;
}

/* A font that has these characters, when the font asked about lacks them;
 * the font itself (retained) when it has them. */
CTFontRef JRSFontCreateFallbackFontForCharacters(CTFontRef font, const UniChar *characters, CFIndex length)
{
    if (!font || !characters || length <= 0)
        return NULL;
    CFStringRef s = CFStringCreateWithCharacters(NULL, characters, length);
    if (!s)
        return NULL;
    CTFontRef f = CTFontCreateForString(font, s, CFRangeMake(0, CFStringGetLength(s)));
    CFRelease(s);
    return f;
}

/* ---- menus --------------------------------------------------------------------------------- */

/* Java makes each of its menus with this, and tells its own menus from the
 * application's (the one with the program's name) by asking. */
static char jrs_java_menu;

@implementation NSMenu (JavaRuntimeSupport)
+ (NSMenu *)javaMenuWithTitle:(NSString *)title
{
    NSMenu *m = [[[self alloc] initWithTitle:title ?: @""] autorelease];
    objc_setAssociatedObject(m, &jrs_java_menu, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return m;
}
- (BOOL)isJavaMenu { return objc_getAssociatedObject(self, &jrs_java_menu) != nil; }

/* Java's own delegate for a menu, which hears when the menu opens and
 * closes; it is also the menu's delegate, and is not retained, as a
 * menu's delegate never is (freemac 1.NEXT). */
static char jrs_java_menu_delegate;
- (void)setJavaMenuDelegate:(id)delegate
{
    objc_setAssociatedObject(self, &jrs_java_menu_delegate, delegate, OBJC_ASSOCIATION_ASSIGN);
    [self setDelegate:delegate];
}
- (id)javaMenuDelegate { return objc_getAssociatedObject(self, &jrs_java_menu_delegate); }
@end

/* ---- key events ---------------------------------------------------------------------------- */

/* Java asks of each key it is given whether an input method will take it
 * instead, as press-and-hold for an accent does, and if so leaves it to the
 * input method. Here none holds a key back: a composing input method still
 * reaches Java through the text input calls the key goes to first
 * (freemac 1.NEXT, Logisim). */
@implementation NSEvent (JavaRuntimeSupport)
- (BOOL)willBeHandledByComplexInputMethod { return NO; }
@end
