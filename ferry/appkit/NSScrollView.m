/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: scrolling. An NSScrollView holds an NSClipView, which
 * shows part of its document view by moving its own bounds origin, and
 * NSScrollers beside it. Scrollers take room beside the content (the
 * "legacy" style), which works the same with a mouse and a touchpad. The
 * clip view follows its document view's flippedness, as on a Mac, so a
 * flipped document starts at the top. A document with a header view (a
 * table) gets it shown above the clip view in a second clip view, which
 * scrolls sideways with the first, and its corner view above the vertical
 * scroller. */
#import "AInternal.h"

NSNotificationName const NSScrollViewWillStartLiveScrollNotification = @"NSScrollViewWillStartLiveScrollNotification";
NSNotificationName const NSScrollViewDidLiveScrollNotification = @"NSScrollViewDidLiveScrollNotification";
NSNotificationName const NSScrollViewDidEndLiveScrollNotification = @"NSScrollViewDidEndLiveScrollNotification";

static const CGFloat scroller_width = 15;

/* ---- NSScroller ----------------------------------------------------------------------- */

@implementation NSScroller {
    CGFloat _proportion;
    double _position;
    NSScrollerStyle _style;
    NSInteger _knobStyle;
    NSScrollerPart _hit;
    CGFloat _grab;   /* where in the knob the pointer took it */
}
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style
{
    return size == NSControlSizeRegular || size == NSControlSizeLarge ? scroller_width : 11;
}
+ (CGFloat)scrollerWidth { return scroller_width; }
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size { return [self scrollerWidthForControlSize:size scrollerStyle:0]; }
+ (NSScrollerStyle)preferredScrollerStyle { return NSScrollerStyleLegacy; }
+ (BOOL)isCompatibleWithOverlayScrollers { return YES; }

- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame]))
        _proportion = 1;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super initWithCoder:coder])) {
        _proportion = [coder containsValueForKey:@"NSPercent"] ? [coder decodeDoubleForKey:@"NSPercent"] : 1;
        _position = [coder decodeDoubleForKey:@"NSCurValue"];
    }
    return self;
}
- (BOOL)_vertical { return [self frame].size.height >= [self frame].size.width; }
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (CGFloat)knobProportion { return _proportion; }
- (void)setKnobProportion:(CGFloat)p
{
    _proportion = fmin(fmax(p, 0), 1);
    [self setNeedsDisplay:YES];
}
- (double)doubleValue { return _position; }
- (void)setDoubleValue:(double)v
{
    _position = fmin(fmax(v, 0), 1);
    [self setNeedsDisplay:YES];
}
- (float)floatValue { return (float)_position; }
- (void)setFloatValue:(float)v { [self setDoubleValue:v]; }
- (void)setFloatValue:(float)v knobProportion:(CGFloat)p
{
    [self setKnobProportion:p];
    [self setDoubleValue:v];
}
- (NSScrollerStyle)scrollerStyle { return _style; }
- (void)setScrollerStyle:(NSScrollerStyle)s { _style = s; }
- (NSInteger)knobStyle { return _knobStyle; }
- (void)setKnobStyle:(NSInteger)s { _knobStyle = s; }
- (NSScrollerPart)hitPart { return _hit; }
- (BOOL)isEnabled { return [super isEnabled] && _proportion < 1; }

- (NSRect)rectForPart:(NSScrollerPart)part
{
    NSRect b = [self bounds];
    BOOL v = [self _vertical];
    CGFloat length = v ? b.size.height : b.size.width;
    CGFloat knob = fmax(length * _proportion, fmin(20, length));
    CGFloat at = (length - knob) * _position;
    switch (part) {
    case NSScrollerKnob:
        if (_proportion >= 1)
            return NSZeroRect;
        return v ? NSMakeRect(0, at, b.size.width, knob) : NSMakeRect(at, 0, knob, b.size.height);
    case NSScrollerKnobSlot:
        return b;
    case NSScrollerDecrementPage:
        return v ? NSMakeRect(0, 0, b.size.width, at) : NSMakeRect(0, 0, at, b.size.height);
    case NSScrollerIncrementPage:
        return v ? NSMakeRect(0, at + knob, b.size.width, length - at - knob)
                 : NSMakeRect(at + knob, 0, length - at - knob, b.size.height);
    default:
        return NSZeroRect;
    }
}
- (NSScrollerPart)testPart:(NSPoint)p
{
    p = [self convertPoint:p fromView:nil];
    if (!NSMouseInRect(p, [self bounds], YES))
        return NSScrollerNoPart;
    for (NSScrollerPart part = NSScrollerDecrementPage; part <= NSScrollerIncrementPage; part++)
        if (NSMouseInRect(p, [self rectForPart:part], YES))
            return part;
    return NSScrollerKnobSlot;
}

- (void)drawKnobSlotInRect:(NSRect)rect highlight:(BOOL)flag
{
    [[NSColor colorWithCalibratedWhite:0.97 alpha:1] setFill];
    NSRectFill(rect);
    [[NSColor colorWithCalibratedWhite:0.88 alpha:1] setFill];
    NSRectFill([self _vertical] ? NSMakeRect(0, 0, 1, rect.size.height) : NSMakeRect(0, 0, rect.size.width, 1));
}
- (void)drawKnob
{
    NSRect k = [self rectForPart:NSScrollerKnob];
    if (NSIsEmptyRect(k))
        return;
    k = NSInsetRect(k, 3.5, 3.5);
    CGFloat r = fmin(k.size.width, k.size.height) / 2;
    NSColor *c = [NSColor colorWithCalibratedWhite:_hit == NSScrollerKnob ? 0.45 : 0.62 alpha:1];
    /* An overlay scroller's knob floats over the content, so it is see-through,
     * light over dark content and dark over light (freemac 1.382: SolveSpace's
     * dark property browser). */
    if (_style == NSScrollerStyleOverlay)
        c = [NSColor colorWithCalibratedWhite:_knobStyle == 2 ? 1 : _knobStyle == 1 ? 0 : 0.5
                                        alpha:_hit == NSScrollerKnob ? 0.7 : 0.45];
    AFillRoundedRect(k, r, c, nil);
}
- (void)drawRect:(NSRect)dirty
{
    /* An overlay scroller has no track: only its knob shows over the content. */
    if (_style != NSScrollerStyleOverlay)
        [self drawKnobSlotInRect:[self bounds] highlight:NO];
    if ([self isEnabled])
        [self drawKnob];
}

- (CGFloat)_along:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    return [self _vertical] ? p.y : p.x;
}
- (void)_moveKnobTo:(CGFloat)start
{
    NSRect b = [self bounds], k = [self rectForPart:NSScrollerKnob];
    CGFloat room = ([self _vertical] ? b.size.height - k.size.height : b.size.width - k.size.width);
    [self setDoubleValue:room > 0 ? start / room : 0];
}
- (void)mouseDown:(NSEvent *)e
{
    if (![self isEnabled])
        return;
    _hit = [self testPart:[e locationInWindow]];
    NSRect k = [self rectForPart:NSScrollerKnob];
    CGFloat at = [self _along:e], knobStart = [self _vertical] ? k.origin.y : k.origin.x;
    if (_hit == NSScrollerKnob) {
        _grab = at - knobStart;
    } else if (_hit == NSScrollerDecrementPage || _hit == NSScrollerIncrementPage) {
        /* a click in the slot jumps there, as with "Jump to the spot that's clicked" */
        _grab = ([self _vertical] ? k.size.height : k.size.width) / 2;
        _hit = NSScrollerKnob;
        [self _moveKnobTo:at - _grab];
    }
    [self sendAction:[self action] to:[self target]];
    [self setNeedsDisplay:YES];
}
- (void)mouseDragged:(NSEvent *)e
{
    if (_hit != NSScrollerKnob)
        return;
    [self _moveKnobTo:[self _along:e] - _grab];
    [self sendAction:[self action] to:[self target]];
}
- (void)mouseUp:(NSEvent *)e
{
    _hit = NSScrollerNoPart;
    [self setNeedsDisplay:YES];
}
@end

/* ---- NSClipView ---------------------------------------------------------------------- */

@interface NSView (FerryClipViewSizing)
- (void)_clipViewResized:(NSClipView *)clip;
@end

@implementation NSClipView {
    NSView *_document;
    BOOL _drawsBackground, _copiesOnScroll, _adjustsInsets;
    NSColor *_background;
    NSEdgeInsets _insets;
}
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        _drawsBackground = _copiesOnScroll = YES;
        [self setAutoresizesSubviews:NO];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super initWithCoder:coder])) {
        _copiesOnScroll = YES;
        [self setAutoresizesSubviews:NO];
        /* a compiled nib keeps whether it draws its background in its flags,
         * the 4 bit (freemac 1.348: MacDown's editor, drawn on a dark layer
         * behind a clip view that doesn't, had come out white) */
        if ([coder containsValueForKey:@"NSDrawsBackground"])
            _drawsBackground = [coder decodeBoolForKey:@"NSDrawsBackground"];
        else if ([coder containsValueForKey:@"NScvFlags"])
            _drawsBackground = ([coder decodeIntForKey:@"NScvFlags"] & 4) != 0;
        else
            _drawsBackground = YES;
        _background = [[coder decodeObjectForKey:@"NSBGColor"] retain];
        NSView *doc = [coder decodeObjectForKey:@"NSDocView"] ?: [[self subviews] firstObject];
        if (doc)
            [self setDocumentView:doc];
    }
    return self;
}
- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_document release];
    [_background release];
    [super dealloc];
}
- (BOOL)isFlipped { return _document ? [_document isFlipped] : NO; }
- (BOOL)isOpaque { return _drawsBackground; }
- (id)documentView { return _document; }
- (void)setDocumentView:(NSView *)view
{
    if (view == _document)
        return;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_document) {
        [nc removeObserver:self name:NSViewFrameDidChangeNotification object:_document];
        if ([_document superview] == self)
            [_document removeFromSuperview];
        [_document release];
    }
    _document = [view retain];
    if (view) {
        if ([view superview] != self)
            [self addSubview:view];
        [view setPostsFrameChangedNotifications:YES];
        [nc addObserver:self selector:@selector(viewFrameChanged:) name:NSViewFrameDidChangeNotification object:view];
        if ([view respondsToSelector:@selector(_clipViewResized:)])
            [view _clipViewResized:self];
        NSRect f = [view frame];
        [self setBoundsOrigin:[self isFlipped] ? f.origin
                                               : NSMakePoint(f.origin.x, NSMaxY(f) - [self bounds].size.height)];
    }
    [self viewFrameChanged:nil];
}
- (void)willRemoveSubview:(NSView *)v
{
    [super willRemoveSubview:v];
    if (v == _document) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSViewFrameDidChangeNotification object:v];
        [_document autorelease];
        _document = nil;
    }
}
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)f
{
    _drawsBackground = f;
    [self setNeedsDisplay:YES];
}
- (NSColor *)backgroundColor { return _background ?: [NSColor controlBackgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c
{
    id wasBackground = _background;
    _background = [c copy];
    [wasBackground release];
    [self setNeedsDisplay:YES];
}
- (BOOL)copiesOnScroll { return _copiesOnScroll; }
- (void)setCopiesOnScroll:(BOOL)f { _copiesOnScroll = f; }
- (NSEdgeInsets)contentInsets { return _insets; }
/* Room left around the document, which it can be scrolled into: a bar laid
 * over the top of the view doesn't hide the first lines (freemac 1.399:
 * CodeEdit's editor under its tab bar). A view showing the document's start
 * keeps showing it from the new start. */
- (void)setContentInsets:(NSEdgeInsets)i
{
    NSRect b = [self bounds];
    CGFloat wasTop = [self isFlipped] ? -_insets.top : 0, wasLeft = -_insets.left;
    BOOL atTop = _document && [self isFlipped] && b.origin.y <= wasTop + 0.5;
    BOOL atLeft = _document && b.origin.x <= wasLeft + 0.5;
    _insets = i;
    if (!_document)
        return;
    if (atTop)
        b.origin.y = -i.top;
    if (atLeft)
        b.origin.x = -i.left;
    b = [self constrainBoundsRect:b];
    if (!NSEqualPoints(b.origin, [self bounds].origin))
        [self setBoundsOrigin:b.origin];
    [self setNeedsDisplay:YES];
    NSView *sv = [self superview];
    if ([sv respondsToSelector:@selector(reflectScrolledClipView:)])
        [(NSScrollView *)sv reflectScrolledClipView:self];
}
- (BOOL)automaticallyAdjustsContentInsets { return _adjustsInsets; }
- (void)setAutomaticallyAdjustsContentInsets:(BOOL)f { _adjustsInsets = f; }

- (NSRect)documentRect
{
    if (!_document)
        return [self bounds];
    NSRect f = [_document frame];
    NSSize b = [self bounds].size;
    f.size.width = fmax(f.size.width, b.width);
    f.size.height = fmax(f.size.height, b.height);
    return f;
}
- (NSRect)documentVisibleRect
{
    if (!_document)
        return NSZeroRect;
    /* the whole visible area, in the document's coordinates, even where
     * the document is smaller than it: TextMate sizes its text view from
     * this (freemac 1.NEXT) */
    return [self convertRect:[self bounds] toView:_document];
}
- (NSRect)constrainBoundsRect:(NSRect)r
{
    if (!_document)
        return r;
    NSRect d = [_document frame];
    /* the content insets widen the range it can be scrolled over */
    d.origin.x -= _insets.left;
    d.size.width += _insets.left + _insets.right;
    d.origin.y -= [self isFlipped] ? _insets.top : _insets.bottom;
    d.size.height += _insets.top + _insets.bottom;
    r.origin.x = fmax(d.origin.x, fmin(r.origin.x, NSMaxX(d) - r.size.width));
    if ([self isFlipped] || d.size.height >= r.size.height)
        r.origin.y = fmax(d.origin.y, fmin(r.origin.y, NSMaxY(d) - r.size.height));
    else /* a short, unflipped document sits at the top */
        r.origin.y = NSMaxY(d) - r.size.height;
    return r;
}
- (void)scrollToPoint:(NSPoint)p
{
    NSRect b = [self bounds];
    b.origin = p;
    b = [self constrainBoundsRect:b];
    if (NSEqualPoints(b.origin, [self bounds].origin))
        return;
    [self setBoundsOrigin:b.origin];
    [self setNeedsDisplay:YES];
    NSView *sv = [self superview];
    if ([sv respondsToSelector:@selector(reflectScrolledClipView:)])
        [(NSScrollView *)sv reflectScrolledClipView:self];
}
- (void)viewFrameChanged:(NSNotification *)note
{
    NSRect b = [self bounds], c = [self constrainBoundsRect:b];
    if (!NSEqualPoints(b.origin, c.origin))
        [self setBoundsOrigin:c.origin];
    [self setNeedsDisplay:YES];
    NSView *sv = [self superview];
    if ([sv respondsToSelector:@selector(reflectScrolledClipView:)])
        [(NSScrollView *)sv reflectScrolledClipView:self];
}
- (void)setFrameSize:(NSSize)size
{
    /* keep the top of the view where it is in an unflipped document */
    CGFloat top = NSMaxY([self bounds]);
    NSSize old = [self frame].size;
    [super setFrameSize:size];
    if (_document && ![self isFlipped])
        [self setBoundsOrigin:NSMakePoint([self bounds].origin.x, top - size.height)];
    if ([_document respondsToSelector:@selector(_clipViewResized:)])
        [_document _clipViewResized:self];
    /* A document view that sizes itself as its superview's size changes
     * (one of the program's own that overrides resizeWithOldSuperviewSize:)
     * is told, as on a Mac: GitUp's commit graph is at least as big as the
     * room it is shown in (freemac 1.365). So is the document of a scroll
     * view that is a window's whole content, when its autoresizing mask says
     * it grows with the room: a Lazarus window is built that way, and
     * PeaZip's dialogs kept their first size when the window grew. Lazarus's
     * own scrolling panels size theirs, and resizing them too sent its
     * layout round in circles (freemac 1.384). */
    else if (_document && !NSEqualSizes(old, size) &&
             ((([_document autoresizingMask] & (NSViewWidthSizable | NSViewHeightSizable)) &&
               [self superview] && [[self superview] window] &&
               [[[self superview] window] contentView] == [self superview]) ||
              [_document methodForSelector:@selector(resizeWithOldSuperviewSize:)] !=
                  [NSView instanceMethodForSelector:@selector(resizeWithOldSuperviewSize:)]))
        [_document resizeWithOldSuperviewSize:old];
    [self viewFrameChanged:nil];
}
- (BOOL)autoscroll:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    NSRect b = [self bounds];
    NSPoint o = b.origin;
    if (p.x < NSMinX(b)) o.x -= NSMinX(b) - p.x;
    if (p.x > NSMaxX(b)) o.x += p.x - NSMaxX(b);
    if (p.y < NSMinY(b)) o.y -= NSMinY(b) - p.y;
    if (p.y > NSMaxY(b)) o.y += p.y - NSMaxY(b);
    if (NSEqualPoints(o, b.origin))
        return NO;
    [self scrollToPoint:o];
    return YES;
}
- (void)drawRect:(NSRect)dirty
{
    if (_drawsBackground) {
        [[self backgroundColor] setFill];
        NSRectFill(dirty);
    }
}
@end

/* Holds a scroll view's horizontally floating subviews, the document's way up. */
@interface FerryFloatingLayer : NSView {
@public
    BOOL flipped;
}
@end
@implementation FerryFloatingLayer
- (BOOL)isFlipped { return flipped; }
/* clicks it doesn't take go on to the document under it */
- (NSView *)hitTest:(NSPoint)p
{
    NSView *v = [super hitTest:p];
    return v == self ? nil : v;
}
@end

/* ---- NSScrollView --------------------------------------------------------------------- */

@implementation NSScrollView {
    NSClipView *_clip;
    NSScroller *_vertical, *_horizontal;
    BOOL _hasV, _hasH, _autohides, _drawsBackground;
    NSBorderType _border;
    CGFloat _lineV, _lineH, _pageV, _pageH, _magnification, _minMag, _maxMag;
    NSScrollerStyle _style;
    NSScrollElasticity _elasticV, _elasticH;
    BOOL _dynamic, _predominant, _magnifies, _adjustsInsets, _findBar, _rulerV, _rulerH, _rulersVisible;
    NSEdgeInsets _contentInsets, _scrollerInsets;
    NSInteger _findBarPosition;
    BOOL _tiling;
    NSClipView *_headerClip;   /* shows the document's header view, if it has one */
    NSRulerView *_hRuler, *_vRuler;
    NSMutableArray *_floating;   /* [view, axis, offset] for each floating subview */
    NSView *_floatingLayer;      /* holds the ones that float horizontally */
    NSView *_findBarView;        /* a text finder's bar, shown along the top or bottom */
}

static NSSize border_size(NSBorderType t) { return t == NSNoBorder ? NSZeroSize : NSMakeSize(1, 1); }

+ (NSSize)contentSizeForFrameSize:(NSSize)s horizontalScrollerClass:(Class)h verticalScrollerClass:(Class)v
                       borderType:(NSBorderType)type controlSize:(NSControlSize)size
                    scrollerStyle:(NSScrollerStyle)style
{
    NSSize b = border_size(type);
    CGFloat w = [NSScroller scrollerWidthForControlSize:size scrollerStyle:style];
    return NSMakeSize(s.width - 2 * b.width - (v ? w : 0), s.height - 2 * b.height - (h ? w : 0));
}
+ (NSSize)frameSizeForContentSize:(NSSize)s horizontalScrollerClass:(Class)h verticalScrollerClass:(Class)v
                       borderType:(NSBorderType)type controlSize:(NSControlSize)size
                    scrollerStyle:(NSScrollerStyle)style
{
    NSSize b = border_size(type);
    CGFloat w = [NSScroller scrollerWidthForControlSize:size scrollerStyle:style];
    return NSMakeSize(s.width + 2 * b.width + (v ? w : 0), s.height + 2 * b.height + (h ? w : 0));
}
+ (NSSize)contentSizeForFrameSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v
                       borderType:(NSBorderType)type
{
    return [self contentSizeForFrameSize:s horizontalScrollerClass:h ? [NSScroller class] : Nil
                   verticalScrollerClass:v ? [NSScroller class] : Nil borderType:type controlSize:0 scrollerStyle:0];
}
+ (NSSize)frameSizeForContentSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v
                       borderType:(NSBorderType)type
{
    return [self frameSizeForContentSize:s horizontalScrollerClass:h ? [NSScroller class] : Nil
                   verticalScrollerClass:v ? [NSScroller class] : Nil borderType:type controlSize:0 scrollerStyle:0];
}

- (void)_setUp
{
    _lineV = _lineH = 10;
    _pageV = _pageH = 10;
    _magnification = _minMag = _maxMag = 1;
    _drawsBackground = _dynamic = _predominant = YES;
    [self setAutoresizesSubviews:NO];
}
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        [self _setUp];
        NSClipView *clip = [[NSClipView alloc] initWithFrame:[self bounds]];
        [self setContentView:clip];
        [clip release];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super initWithCoder:coder])) {
        [self _setUp];
        /* a nib lists the clip view and scrollers among the subviews too */
        NSClipView *clip = [coder decodeObjectForKey:@"NSContentView"];
        NSScroller *v = [coder decodeObjectForKey:@"NSVScroller"], *h = [coder decodeObjectForKey:@"NSHScroller"];
        NSClipView *header = [coder containsValueForKey:@"NSHeaderClipView"] ? [coder decodeObjectForKey:@"NSHeaderClipView"] : nil;
        if ([coder containsValueForKey:@"NSCornerView"])
            [coder decodeObjectForKey:@"NSCornerView"]; /* the table keeps it too; tile places it */
        for (NSView *sub in [self subviews]) {
            if ([sub isKindOfClass:[NSClipView class]] && sub != clip && sub != header &&
                [[(NSClipView *)sub documentView] isKindOfClass:[NSTableHeaderView class]]) {
                if (!header)
                    header = (NSClipView *)sub;
            } else if (!clip && [sub isKindOfClass:[NSClipView class]] && sub != header)
                clip = (NSClipView *)sub;
            else if ([sub isKindOfClass:[NSScroller class]]) {
                if ([(NSScroller *)sub _vertical] && !v)
                    v = (NSScroller *)sub;
                else if (!h && sub != v)
                    h = (NSScroller *)sub;
            }
        }
        _tiling = YES;
        if ([header isKindOfClass:[NSClipView class]] && header != clip) {
            _headerClip = [header retain];
            [_headerClip setDrawsBackground:NO];
        }
        if (clip)
            [self setContentView:clip];
        else {
            clip = [[[NSClipView alloc] initWithFrame:[self bounds]] autorelease];
            [self setContentView:clip];
        }
        if (v) {
            [self setVerticalScroller:v];
            _hasV = ![v isHidden];
        }
        if (h) {
            [self setHorizontalScroller:h];
            _hasH = ![h isHidden];
        }
        if ([coder containsValueForKey:@"NSsFlags"]) {
            /* the border is the flags' low two bits */
            _border = (NSBorderType)([coder decodeInt64ForKey:@"NSsFlags"] & 3);
        }
        if ([coder containsValueForKey:@"NSAutohidesScrollers"])
            _autohides = [coder decodeBoolForKey:@"NSAutohidesScrollers"];
        if (_clip)   /* a scroll view draws its background as its clip view does */
            _drawsBackground = [_clip drawsBackground];
        _tiling = NO;
        [self tile];
    }
    return self;
}
- (void)dealloc
{
    [_findBarView release];
    [_floating release];
    [_floatingLayer release];
    [_clip release];
    [_vertical release];
    [_horizontal release];
    [_headerClip release];
    if ([_hRuler scrollView] == self)
        [_hRuler setScrollView:nil];
    if ([_vRuler scrollView] == self)
        [_vRuler setScrollView:nil];
    [_hRuler release];
    [_vRuler release];
    [super dealloc];
}
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return _drawsBackground; }

- (NSClipView *)contentView { return _clip; }
- (void)setContentView:(NSClipView *)clip
{
    if (clip == _clip)
        return;
    if ([_clip superview] == self)
        [_clip removeFromSuperview];
    id wasClip = _clip;
    _clip = [clip retain];
    [wasClip release];
    if ([clip superview] != self)
        [self addSubview:clip positioned:NSWindowBelow relativeTo:nil];
    NSEdgeInsets i = _contentInsets;
    if (clip && (i.top || i.left || i.bottom || i.right))
        [clip setContentInsets:i];
    [self tile];
}
- (id)documentView { return [_clip documentView]; }
- (void)setDocumentView:(NSView *)v
{
    [_clip setDocumentView:v];
    [self tile];
}
- (NSSize)contentSize { return [_clip frame].size; }
- (NSRect)documentVisibleRect { return [_clip documentVisibleRect]; }

- (NSScroller *)_newScroller:(BOOL)vertical
{
    NSRect f = vertical ? NSMakeRect(0, 0, scroller_width, 100) : NSMakeRect(0, 0, 100, scroller_width);
    return [[NSScroller alloc] initWithFrame:f];
}
- (void)_adopt:(NSScroller *)s
{
    [s setTarget:self];
    [s setAction:@selector(_scrollerMoved:)];
    if ([s superview] != self)
        [self addSubview:s];
}
- (NSScroller *)verticalScroller
{
    if (!_vertical) {
        _vertical = [self _newScroller:YES];
        [self _adopt:_vertical];
        [_vertical setHidden:!_hasV];
    }
    return _vertical;
}
- (void)setVerticalScroller:(NSScroller *)s
{
    if (_vertical != s) {
        [_vertical removeFromSuperview];
        id wasVertical = _vertical;
        _vertical = [s retain];
        [wasVertical release];
    }
    [self _adopt:s];
    [self tile];
}
- (NSScroller *)horizontalScroller
{
    if (!_horizontal) {
        _horizontal = [self _newScroller:NO];
        [self _adopt:_horizontal];
        [_horizontal setHidden:!_hasH];
    }
    return _horizontal;
}
- (void)setHorizontalScroller:(NSScroller *)s
{
    if (_horizontal != s) {
        [_horizontal removeFromSuperview];
        id wasHorizontal = _horizontal;
        _horizontal = [s retain];
        [wasHorizontal release];
    }
    [self _adopt:s];
    [self tile];
}
- (BOOL)hasVerticalScroller { return _hasV; }
- (void)setHasVerticalScroller:(BOOL)f
{
    _hasV = f;
    if (f)
        [self verticalScroller];
    [self tile];
}
- (BOOL)hasHorizontalScroller { return _hasH; }
- (void)setHasHorizontalScroller:(BOOL)f
{
    _hasH = f;
    if (f)
        [self horizontalScroller];
    [self tile];
}
- (BOOL)autohidesScrollers { return _autohides; }
- (void)setAutohidesScrollers:(BOOL)f
{
    _autohides = f;
    [self tile];
}
- (NSBorderType)borderType { return _border; }
- (void)setBorderType:(NSBorderType)t
{
    _border = t;
    [self tile];
}
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)f
{
    _drawsBackground = f;
    [_clip setDrawsBackground:f];
}
- (NSColor *)backgroundColor { return [_clip backgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c { [_clip setBackgroundColor:c]; }
- (CGFloat)lineScroll { return _lineV; }
- (void)setLineScroll:(CGFloat)v { _lineV = _lineH = v; }
- (CGFloat)verticalLineScroll { return _lineV; }
- (void)setVerticalLineScroll:(CGFloat)v { _lineV = v; }
- (CGFloat)horizontalLineScroll { return _lineH; }
- (void)setHorizontalLineScroll:(CGFloat)v { _lineH = v; }
- (CGFloat)pageScroll { return _pageV; }
- (void)setPageScroll:(CGFloat)v { _pageV = _pageH = v; }
- (CGFloat)verticalPageScroll { return _pageV; }
- (void)setVerticalPageScroll:(CGFloat)v { _pageV = v; }
- (CGFloat)horizontalPageScroll { return _pageH; }
- (void)setHorizontalPageScroll:(CGFloat)v { _pageH = v; }
- (NSScrollerStyle)scrollerStyle { return _style; }
- (void)setScrollerStyle:(NSScrollerStyle)s
{
    /* scrollers take room when they show; overlay ones show only when there
     * is something to scroll */
    if (_style == s)
        return;
    _style = s;
    [self tile];
}
- (NSScrollElasticity)verticalScrollElasticity { return _elasticV; }
- (void)setVerticalScrollElasticity:(NSScrollElasticity)e { _elasticV = e; }
- (NSScrollElasticity)horizontalScrollElasticity { return _elasticH; }
- (void)setHorizontalScrollElasticity:(NSScrollElasticity)e { _elasticH = e; }
- (BOOL)scrollsDynamically { return _dynamic; }
- (void)setScrollsDynamically:(BOOL)f { _dynamic = f; }
- (BOOL)usesPredominantAxisScrolling { return _predominant; }
- (void)setUsesPredominantAxisScrolling:(BOOL)f { _predominant = f; }
- (BOOL)allowsMagnification { return _magnifies; }
- (void)setAllowsMagnification:(BOOL)f { _magnifies = f; }
- (CGFloat)magnification { return _magnification; }
- (void)setMagnification:(CGFloat)m { _magnification = m; } /* not applied */
- (CGFloat)minMagnification { return _minMag; }
- (void)setMinMagnification:(CGFloat)m { _minMag = m; }
- (CGFloat)maxMagnification { return _maxMag; }
- (void)setMaxMagnification:(CGFloat)m { _maxMag = m; }
- (NSEdgeInsets)contentInsets { return _contentInsets; }
- (void)setContentInsets:(NSEdgeInsets)i
{
    _contentInsets = i;
    [_clip setContentInsets:i];
}
- (NSEdgeInsets)scrollerInsets { return _scrollerInsets; }
- (void)setScrollerInsets:(NSEdgeInsets)i { _scrollerInsets = i; }
- (BOOL)automaticallyAdjustsContentInsets { return _adjustsInsets; }
- (void)setAutomaticallyAdjustsContentInsets:(BOOL)f { _adjustsInsets = f; }
/* The scroll view holds a text finder's bar (NSTextFinderBarContainer): shown, it takes its
 * own height along the top, or along the bottom when placed below the content (Vienna's
 * article view hands its bar here, freemac 1.366). */
- (BOOL)isFindBarVisible { return _findBar; }
- (void)setFindBarVisible:(BOOL)f
{
    _findBar = f;
    [self tile];
}
- (NSInteger)findBarPosition { return _findBarPosition; }
- (void)setFindBarPosition:(NSInteger)p
{
    _findBarPosition = p;
    [self tile];
}
- (NSView *)findBarView { return _findBarView; }
- (void)setFindBarView:(NSView *)view
{
    if (view == _findBarView)
        return;
    if ([_findBarView superview] == self)
        [_findBarView removeFromSuperview];
    [_findBarView release];
    _findBarView = [view retain];
    [self tile];
}
- (void)findBarViewDidChangeHeight { [self tile]; }
/* Rulers (Ferry 0.38.0, NSRulerView.m): made of rulerViewClass when asked
 * for, laid out by tile while rulersVisible is YES. */
static Class ruler_class;
+ (void)setRulerViewClass:(Class)cls { ruler_class = cls; }
+ (Class)rulerViewClass { return ruler_class ?: [NSRulerView class]; }
- (NSRulerView *)_newRuler:(NSRulerOrientation)o
{
    return [[[[self class] rulerViewClass] alloc] initWithScrollView:self orientation:o];
}
- (NSRulerView *)horizontalRulerView { return _hRuler; }
- (void)setHorizontalRulerView:(NSRulerView *)r
{
    if (r == _hRuler)
        return;
    if ([_hRuler superview] == self)
        [_hRuler removeFromSuperview];
    [r retain];
    [_hRuler release];
    _hRuler = r;
    [r setScrollView:self];
    [self tile];
}
- (NSRulerView *)verticalRulerView { return _vRuler; }
- (void)setVerticalRulerView:(NSRulerView *)r
{
    if (r == _vRuler)
        return;
    if ([_vRuler superview] == self)
        [_vRuler removeFromSuperview];
    [r retain];
    [_vRuler release];
    _vRuler = r;
    [r setScrollView:self];
    [self tile];
}
- (BOOL)hasVerticalRuler { return _rulerV; }
- (void)setHasVerticalRuler:(BOOL)f
{
    _rulerV = f;
    if (f && !_vRuler) {
        NSRulerView *r = [self _newRuler:NSVerticalRuler];
        [self setVerticalRulerView:r];
        [r release];
    }
    [self tile];
}
- (BOOL)hasHorizontalRuler { return _rulerH; }
- (void)setHasHorizontalRuler:(BOOL)f
{
    _rulerH = f;
    if (f && !_hRuler) {
        NSRulerView *r = [self _newRuler:NSHorizontalRuler];
        [self setHorizontalRulerView:r];
        [r release];
    }
    [self tile];
}
- (BOOL)rulersVisible { return _rulersVisible; }
- (void)setRulersVisible:(BOOL)f
{
    _rulersVisible = f;
    [self tile];
}
/* The rulers' room: the horizontal one along the top, the vertical one
 * down the left. */
- (CGFloat)_hRulerThickness { return _rulersVisible && _rulerH && _hRuler ? [_hRuler requiredThickness] : 0; }
- (CGFloat)_vRulerThickness { return _rulersVisible && _rulerV && _vRuler ? [_vRuler requiredThickness] : 0; }
- (void)flashScrollers {}

/* The document's header view and corner view, when it has them (a table
 * view with a header). */
- (NSView *)_documentHeader
{
    NSView *doc = [_clip documentView];
    NSView *header = [doc respondsToSelector:@selector(headerView)] ? [(id)doc headerView] : nil;
    return [header isKindOfClass:[NSView class]] ? header : nil;
}
- (CGFloat)_headerHeight
{
    NSView *header = [self _documentHeader];
    if (!header)
        return 0;
    CGFloat h = [header frame].size.height;
    return h > 0 ? h : 28;
}

/* Whether scrollers show only while there is something to scroll: with
 * autohiding, and with overlay scrollers, which on a Mac show only while
 * scrolling (freemac 1.299: AltTab's switcher had an empty scroller beside
 * its windows). */
- (BOOL)_hidesScrollers { return _autohides || _style == NSScrollerStyleOverlay; }

/* Which scrollers show inside room r. With autohiding, a scroller shows
 * only while the document is larger than the room left for it. */
- (void)_wantsVertical:(BOOL *)v horizontal:(BOOL *)h inside:(NSRect)r
{
    *v = _hasV;
    *h = _hasH;
    if (![self _hidesScrollers])
        return;
    NSSize doc = [[_clip documentView] frame].size;
    *v = _hasV && doc.height > r.size.height;
    *h = _hasH && doc.width > r.size.width - (*v ? scroller_width : 0);
    *v = _hasV && doc.height > r.size.height - (*h ? scroller_width : 0);
}

/* Lays out the clip view and the scrollers. With autohiding, a scroller
 * shows only while the document is larger than the room for it. */
- (void)tile
{
    if (_tiling || !_clip)
        return;
    _tiling = YES;
    NSRect b = NSInsetRect([self bounds], border_size(_border).width, border_size(_border).height);
    NSRect rulers = b;
    CGFloat hRuler = [self _hRulerThickness], vRuler = [self _vRulerThickness];
    b.origin.x += vRuler;
    b.size.width = fmax(b.size.width - vRuler, 0);
    b.origin.y += hRuler;
    b.size.height = fmax(b.size.height - hRuler, 0);
    if (_findBarView) {
        BOOL shown = _findBar;
        CGFloat bar = shown ? fmin(NSHeight([_findBarView frame]), b.size.height) : 0;
        BOOL below = _findBarPosition == 2; /* NSScrollViewFindBarPositionBelowContent */
        if (shown && [_findBarView superview] != self)
            [self addSubview:_findBarView];
        [_findBarView setHidden:!shown];
        if (shown) {
            CGFloat y = below ? NSMaxY(b) - bar : b.origin.y;
            [_findBarView setFrame:NSMakeRect(b.origin.x, y, b.size.width, bar)];
            if (!below)
                b.origin.y += bar;
            b.size.height = fmax(b.size.height - bar, 0);
        }
    }
    NSView *header = [self _documentHeader];
    CGFloat headerHeight = [self _headerHeight];
    b.origin.y += headerHeight;
    b.size.height = fmax(b.size.height - headerHeight, 0);
    BOOL v, h;
    [self _wantsVertical:&v horizontal:&h inside:b];
    NSRect content = b;
    if (v)
        content.size.width -= scroller_width;
    if (h)
        content.size.height -= scroller_width;
    content.size.width = fmax(content.size.width, 0);
    content.size.height = fmax(content.size.height, 0);
    if (!NSEqualRects([_clip frame], content)) {
        [_clip setFrameOrigin:content.origin];
        [_clip setFrameSize:content.size];
    }
    if (_vertical) {
        [_vertical setHidden:!v];
        [_vertical setFrame:NSMakeRect(NSMaxX(content), b.origin.y, scroller_width, content.size.height)];
    }
    if (_horizontal) {
        [_horizontal setHidden:!h];
        [_horizontal setFrame:NSMakeRect(b.origin.x, NSMaxY(content), content.size.width, scroller_width)];
    }
    if (header) {
        if (!_headerClip) {
            _headerClip = [[NSClipView alloc] initWithFrame:NSZeroRect];
            [_headerClip setDrawsBackground:NO];
        }
        if ([_headerClip superview] != self)
            [self addSubview:_headerClip];
        if ([_headerClip documentView] != header)
            [_headerClip setDocumentView:header];
        [_headerClip setHidden:NO];
        [_headerClip setFrame:NSMakeRect(b.origin.x, b.origin.y - headerHeight, content.size.width, headerHeight)];
        NSView *doc = [_clip documentView];
        NSView *corner = [doc respondsToSelector:@selector(cornerView)] ? [(id)doc cornerView] : nil;
        if ([corner isKindOfClass:[NSView class]]) {
            if ([corner superview] != self)
                [self addSubview:corner];
            [corner setHidden:!v];
            [corner setFrame:NSMakeRect(NSMaxX(content), b.origin.y - headerHeight, scroller_width, headerHeight)];
        }
    } else if (_headerClip) {
        [_headerClip setHidden:YES];
    }
    [_hRuler setHidden:hRuler <= 0];
    [_vRuler setHidden:vRuler <= 0];
    if (hRuler > 0) {
        if ([_hRuler superview] != self)
            [self addSubview:_hRuler];
        [_hRuler setFrame:NSMakeRect(b.origin.x, rulers.origin.y, content.size.width, hRuler)];
    }
    if (vRuler > 0) {
        if ([_vRuler superview] != self)
            [self addSubview:_vRuler];
        [_vRuler setFrame:NSMakeRect(rulers.origin.x, content.origin.y, vRuler, content.size.height)];
    }
    _tiling = NO;
    [self reflectScrolledClipView:_clip];
    [self setNeedsDisplay:YES];
}
- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self tile];
}
- (void)resizeSubviewsWithOldSize:(NSSize)old { [self tile]; }

/* A floating subview lives in the document view but stays put along its
 * axis as the document scrolls (freemac 1.280: CodeEdit's line-number
 * gutter floats horizontally). */
- (void)addFloatingSubview:(NSView *)view forAxis:(NSEventGestureAxis)axis
{
    NSView *doc = [_clip documentView];
    if (!view || !doc)
        return;
    if (!_floating)
        _floating = [[NSMutableArray alloc] init];
    NSRect f = [view frame];
    NSRect b = [_clip bounds];
    CGFloat offset = axis == NSEventGestureAxisHorizontal ? f.origin.x - b.origin.x : f.origin.y - b.origin.y;
    [_floating addObject:@[ view, @(axis), @(offset) ]];
    if (axis == NSEventGestureAxisHorizontal) {
        /* One that floats horizontally is placed up and down from below
         * the top content inset, as on a Mac: CodeEdit sets its gutter's y
         * to the text's less that inset (freemac 1.399). It sits in a view
         * of its own, over the document, whose y is shifted that much. */
        if (!_floatingLayer)
            _floatingLayer = [[FerryFloatingLayer alloc] initWithFrame:NSZeroRect];
        ((FerryFloatingLayer *)_floatingLayer)->flipped = [doc isFlipped];
        if ([_floatingLayer superview] != doc)
            [doc addSubview:_floatingLayer];
        [self _placeFloatingLayer];
        [_floatingLayer addSubview:view];
    } else
        [doc addSubview:view];
}
/* The view the horizontally floating subviews are in covers the document,
 * with its origin moved down by the top content inset. */
- (void)_placeFloatingLayer
{
    NSView *doc = [_clip documentView];
    if (!_floatingLayer || [_floatingLayer superview] != doc)
        return;
    NSRect d = [doc bounds];
    CGFloat top = [_clip contentInsets].top;
    NSRect want = NSMakeRect(d.origin.x, d.origin.y - top, d.size.width, d.size.height + top);
    if (!NSEqualRects([_floatingLayer frame], want))
        [_floatingLayer setFrame:want];
    NSPoint origin = NSMakePoint(d.origin.x, d.origin.y - 2 * top);
    if (!NSEqualPoints([_floatingLayer bounds].origin, origin))
        [_floatingLayer setBoundsOrigin:origin];
}
- (void)_placeFloatingSubviews
{
    [self _placeFloatingLayer];
    NSRect b = [_clip bounds];
    for (NSArray *e in [[_floating copy] autorelease]) {
        NSView *v = [e objectAtIndex:0];
        if (![v superview]) {
            [_floating removeObject:e];
            continue;
        }
        NSInteger axis = [[e objectAtIndex:1] integerValue];
        CGFloat offset = [[e objectAtIndex:2] doubleValue];
        NSPoint o = [v frame].origin;
        if (axis == NSEventGestureAxisHorizontal)
            o.x = b.origin.x + offset;
        else
            o.y = b.origin.y + offset;
        if (!NSEqualPoints(o, [v frame].origin))
            [v setFrameOrigin:o];
    }
}

/* Scroller positions run from the top (vertical) and the left (horizontal). */
- (void)reflectScrolledClipView:(NSClipView *)clip
{
    if (clip == _clip && [_floating count])
        [self _placeFloatingSubviews];
    if (clip != _clip || _tiling)
        return;
    NSRect d = [_clip documentView] ? [[_clip documentView] frame] : NSZeroRect, b = [_clip bounds];
    if ([self _hidesScrollers] && [_clip documentView]) {
        BOOL v, h;
        NSRect r = NSInsetRect([self bounds], border_size(_border).width, border_size(_border).height);
        r.size.height = fmax(r.size.height - [self _headerHeight] - [self _hRulerThickness], 0);
        r.size.width = fmax(r.size.width - [self _vRulerThickness], 0);
        [self _wantsVertical:&v horizontal:&h inside:r];
        if (v != (_vertical && ![_vertical isHidden]) || h != (_horizontal && ![_horizontal isHidden])) {
            [self tile];
            return;
        }
    }
    if (_vertical) {
        CGFloat room = d.size.height - b.size.height;
        double pos = room > 0 ? ([_clip isFlipped] ? (b.origin.y - d.origin.y) / room
                                                    : (NSMaxY(d) - NSMaxY(b)) / room)
                              : 0;
        [_vertical setFloatValue:(float)pos knobProportion:d.size.height > 0 ? b.size.height / d.size.height : 1];
    }
    if (_horizontal) {
        CGFloat room = d.size.width - b.size.width;
        [_horizontal setFloatValue:room > 0 ? (float)((b.origin.x - d.origin.x) / room) : 0
                    knobProportion:d.size.width > 0 ? b.size.width / d.size.width : 1];
    }
    if (_hRuler && ![_hRuler isHidden])
        [_hRuler setNeedsDisplay:YES];
    if (_vRuler && ![_vRuler isHidden])
        [_vRuler setNeedsDisplay:YES];
    if (_headerClip && ![_headerClip isHidden] && [_headerClip bounds].origin.x != b.origin.x) {
        [_headerClip setBoundsOrigin:NSMakePoint(b.origin.x, [_headerClip bounds].origin.y)];
        [_headerClip setNeedsDisplay:YES];
    }
}
- (void)_scrollerMoved:(NSScroller *)s
{
    NSRect d = [[_clip documentView] frame], b = [_clip bounds];
    NSPoint o = b.origin;
    if (s == _vertical) {
        CGFloat room = fmax(d.size.height - b.size.height, 0);
        o.y = [_clip isFlipped] ? d.origin.y + room * [s doubleValue] : NSMaxY(d) - b.size.height - room * [s doubleValue];
    } else {
        o.x = d.origin.x + fmax(d.size.width - b.size.width, 0) * [s doubleValue];
    }
    [_clip scrollToPoint:o];
}
/* Wheel and touchpad: positive deltas scroll toward the top and left. */
- (void)scrollWheel:(NSEvent *)e
{
    if (![_clip documentView]) {
        [super scrollWheel:e];
        return;
    }
    BOOL precise = [e hasPreciseScrollingDeltas];
    CGFloat dx = [e scrollingDeltaX] * (precise ? 1 : _lineH * 4);
    CGFloat dy = [e scrollingDeltaY] * (precise ? 1 : _lineV * 4);
    if (!_hasH)
        dx = 0;
    NSPoint o = [_clip bounds].origin;
    o.x -= dx;
    o.y += [_clip isFlipped] ? -dy : dy;
    [_clip scrollToPoint:o];
}
/* Page Up and Page Down move a page, less the page scroll kept in view;
 * Home and End go to the top and the bottom. A key the views inside it
 * leave alone comes up the responder chain to here, as on a Mac: an image,
 * a form or a SwiftUI pane scrolls from the keyboard (freemac 1.416). */
- (void)_scrollDownBy:(CGFloat)dy
{
    if (![_clip documentView])
        return;
    NSPoint o = [_clip bounds].origin;
    o.y += [_clip isFlipped] ? dy : -dy;
    [_clip scrollToPoint:o];
}
- (CGFloat)_pageStep { return fmax([_clip bounds].size.height - _pageV, [_clip bounds].size.height / 2); }
- (void)scrollPageUp:(id)sender { [self _scrollDownBy:-[self _pageStep]]; }
- (void)scrollPageDown:(id)sender { [self _scrollDownBy:[self _pageStep]]; }
- (void)scrollLineUp:(id)sender { [self _scrollDownBy:-_lineV * 4]; }
- (void)scrollLineDown:(id)sender { [self _scrollDownBy:_lineV * 4]; }
- (void)scrollToBeginningOfDocument:(id)sender { [self _scrollDownBy:-1e9]; }
- (void)scrollToEndOfDocument:(id)sender { [self _scrollDownBy:1e9]; }
- (void)keyDown:(NSEvent *)e
{
    NSString *c = [e charactersIgnoringModifiers];
    unichar ch = [c length] == 1 ? [c characterAtIndex:0] : 0;
    NSEventModifierFlags m = [e modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagOption |
                                                  NSEventModifierFlagControl | NSEventModifierFlagShift);
    if ([_clip documentView] && !m) {
        switch (ch) {
        case NSPageUpFunctionKey: [self scrollPageUp:nil]; return;
        case NSPageDownFunctionKey: [self scrollPageDown:nil]; return;
        case NSHomeFunctionKey: [self scrollToBeginningOfDocument:nil]; return;
        case NSEndFunctionKey: [self scrollToEndOfDocument:nil]; return;
        }
    }
    [super keyDown:e];
}
- (void)drawRect:(NSRect)dirty
{
    CGFloat hRuler = [self _hRulerThickness], vRuler = [self _vRulerThickness];
    if (hRuler > 0 && vRuler > 0) {
        /* the corner between two rulers */
        NSRect b = NSInsetRect([self bounds], border_size(_border).width, border_size(_border).height);
        [[NSColor colorWithCalibratedWhite:0.965 alpha:1] setFill];
        NSRectFill(NSMakeRect(b.origin.x, b.origin.y, vRuler, hRuler));
    }
    if (_border != NSNoBorder) {
        /* in a HUD panel the border is a faint light line, not a light frame on the dark */
        if (AViewIsDark(self))
            [[NSColor colorWithCalibratedWhite:1 alpha:0.2] setFill];
        else
            [[NSColor colorWithCalibratedWhite:_border == NSLineBorder ? 0.3 : 0.72 alpha:1] setFill];
        NSFrameRectWithWidthUsingOperation([self bounds], 1, NSCompositingOperationSourceOver);
    }
}
@end

/* ---- scrolling from any view --------------------------------------------------------- */

@implementation NSView (NSScrolling)
- (NSScrollView *)enclosingScrollView
{
    for (NSView *v = [self superview]; v; v = [v superview])
        if ([v isKindOfClass:[NSScrollView class]])
            return (NSScrollView *)v;
    return nil;
}
- (NSClipView *)_enclosingClipView
{
    for (NSView *v = self; v; v = [v superview])
        if ([[v superview] isKindOfClass:[NSClipView class]] && [(NSClipView *)[v superview] documentView] == v)
            return (NSClipView *)[v superview];
    return nil;
}
- (BOOL)scrollRectToVisible:(NSRect)r
{
    NSClipView *clip = [self _enclosingClipView];
    if (!clip)
        return NO;
    r = [self convertRect:r toView:clip];
    NSRect b = [clip bounds];
    NSPoint o = b.origin;
    if (NSMinX(r) < NSMinX(b))
        o.x = NSMinX(r);
    else if (NSMaxX(r) > NSMaxX(b))
        o.x = fmin(NSMinX(r), NSMaxX(r) - b.size.width);
    if (NSMinY(r) < NSMinY(b))
        o.y = NSMinY(r);
    else if (NSMaxY(r) > NSMaxY(b))
        o.y = fmin(NSMinY(r), NSMaxY(r) - b.size.height);
    if (NSEqualPoints(o, b.origin))
        return NO;
    [clip scrollToPoint:o];
    return YES;
}
- (BOOL)autoscroll:(NSEvent *)e
{
    NSClipView *clip = [self _enclosingClipView];
    return clip ? [clip autoscroll:e] : NO;
}
- (NSRect)adjustScroll:(NSRect)proposed { return proposed; }
@end
