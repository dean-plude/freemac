/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * What the IINA video player calls besides the rest of AppKit (freemac
 * 1.262, Ferry 0.85.0): see AppKitIINA.h. Written from Apple's public
 * documentation; no Apple code was read. */
#import "AInternal.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <math.h>
#include <string.h>

static id assoc(id obj, const void *key) { return objc_getAssociatedObject(obj, key); }
static void set_assoc(id obj, const void *key, id value)
{
    objc_setAssociatedObject(obj, key, value, OBJC_ASSOCIATION_RETAIN);
}

/* ---- windows ------------------------------------------------------------------------- */

static char aspect_key, content_aspect_key;

static void apply_aspect(NSWindow *w, NSSize ratio)
{
    GtkWidget *g = [w _gtkWindow];
    if (!g)
        return;
    GdkGeometry geo = {0};
    if (ratio.width > 0 && ratio.height > 0) {
        geo.min_aspect = geo.max_aspect = ratio.width / ratio.height;
        gtk_window_set_geometry_hints(g, NULL, &geo, GDK_HINT_ASPECT);
    } else {
        gtk_window_set_geometry_hints(g, NULL, &geo, 0);
    }
}

@implementation NSWindow (FerryAspectRatio)
- (NSSize)aspectRatio { return [(NSValue *)assoc(self, &aspect_key) sizeValue]; }
- (void)setAspectRatio:(NSSize)ratio
{
    set_assoc(self, &aspect_key, [NSValue valueWithSize:ratio]);
    set_assoc(self, &content_aspect_key, nil);   /* as documented: the two replace each other */
    apply_aspect(self, ratio);
}
- (NSSize)contentAspectRatio { return [(NSValue *)assoc(self, &content_aspect_key) sizeValue]; }
- (void)setContentAspectRatio:(NSSize)ratio
{
    set_assoc(self, &content_aspect_key, [NSValue valueWithSize:ratio]);
    set_assoc(self, &aspect_key, nil);
    apply_aspect(self, ratio);
}
- (void)performWindowDragWithEvent:(NSEvent *)event
{
    GtkWidget *g = [self _gtkWindow];
    GdkEvent *e = gtk_get_current_event();
    if (g && e) {
        double x = 0, y = 0;
        unsigned button = 1;
        gdk_event_get_root_coords(e, &x, &y);
        gdk_event_get_button(e, &button);
        gtk_window_begin_move_drag(g, (int)button, (int)x, (int)y, gdk_event_get_time(e));
    }
    if (e)
        gdk_event_free(e);
}
@end

/* ---- gesture recognizers --------------------------------------------------------------- */

/* A recognizer watches the mouse presses that start in its view, before
 * the view gets them, and says what it saw by its state; a change to
 * Began, Changed, Ended or Cancelled sends its action to its target, and
 * the delegate can stop it from beginning. The click, press and pan
 * recognizers work from the mouse (freemac 1.411); a subclass an app
 * writes gets the same mouse calls and sets its own state. Ferry's windows
 * get no trackpad pinches or rotations, so magnification and rotation
 * recognizers never begin. */

static CGFloat moved_since(NSEvent *down, NSEvent *e)
{
    NSPoint a = [down locationInWindow], b = [e locationInWindow];
    return hypot(b.x - a.x, b.y - a.y);
}

@implementation NSGestureRecognizer {
    id _target;                       /* not retained, as on a Mac */
    SEL _action;
    id _delegate;                     /* not retained */
    NSView *_view;                    /* not retained */
    BOOL _enabled, _delaysPrimary, _delaysSecondary;
    NSGestureRecognizerState _state;
    NSUInteger _touchTypes;           /* kept: there are no touches here */
@public
    NSEvent *_down, *_last;           /* the press it is watching, and the latest event of it */
}
- (instancetype)initWithTarget:(id)target action:(SEL)action
{
    if ((self = [super init])) {
        _target = target;
        _action = action;
        _enabled = YES;
    }
    return self;
}
- (instancetype)init { return [self initWithTarget:nil action:NULL]; }
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [self initWithTarget:nil action:NULL])) {
        if ([coder containsValueForKey:@"NSGestureRecognizer.enabled"])
            _enabled = [coder decodeBoolForKey:@"NSGestureRecognizer.enabled"];
    }
    return self;
}
- (void)dealloc
{
    [_down release];
    [_last release];
    [super dealloc];
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeBool:_enabled forKey:@"NSGestureRecognizer.enabled"]; }
/* Which touches the recognizer takes (macOS 10.12.2: a Touch Bar's are
 * direct, a trackpad's indirect). Qt 6.8 sets it on the press recognizer
 * of every window's view, and without it Kdenlive ended before its first
 * window (freemac 1.446). Kept and given back; no touches arrive. */
- (NSUInteger)allowedTouchTypes { return _touchTypes; }
- (void)setAllowedTouchTypes:(NSUInteger)types { _touchTypes = types; }
- (id)target { return _target; }
- (void)setTarget:(id)t { _target = t; }
- (SEL)action { return _action; }
- (void)setAction:(SEL)a { _action = a; }
- (NSGestureRecognizerState)state { return _state; }
- (void)setState:(NSGestureRecognizerState)state
{
    BOOL starting = _state == NSGestureRecognizerStatePossible &&
                    (state == NSGestureRecognizerStateBegan || state == NSGestureRecognizerStateEnded);
    if (starting && [_delegate respondsToSelector:@selector(gestureRecognizerShouldBegin:)] &&
        ![_delegate gestureRecognizerShouldBegin:self])
        state = NSGestureRecognizerStateFailed;
    _state = state;
    if (_target && _action && state != NSGestureRecognizerStatePossible && state != NSGestureRecognizerStateFailed)
        ((void (*)(id, SEL, id))objc_msgSend)(_target, _action, self);
}
- (void)reset { _state = NSGestureRecognizerStatePossible; }
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d { _delegate = d; }
- (BOOL)isEnabled { return _enabled; }
- (void)setEnabled:(BOOL)e
{
    _enabled = e;
    if (!e && (_state == NSGestureRecognizerStateBegan || _state == NSGestureRecognizerStateChanged))
        [self setState:NSGestureRecognizerStateCancelled];
}
- (NSView *)view { return _view; }
- (void)_setView:(NSView *)v { _view = v; }
- (BOOL)delaysPrimaryMouseButtonEvents { return _delaysPrimary; }
- (void)setDelaysPrimaryMouseButtonEvents:(BOOL)b { _delaysPrimary = b; }
- (BOOL)delaysSecondaryMouseButtonEvents { return _delaysSecondary; }
- (void)setDelaysSecondaryMouseButtonEvents:(BOOL)b { _delaysSecondary = b; }
- (BOOL)delaysOtherMouseButtonEvents { return NO; }
- (NSUInteger)_ferryButtons { return NSUIntegerMax; }   /* an app's own sees every button */
- (NSPoint)locationInView:(NSView *)view
{
    NSPoint p = _last ? [_last locationInWindow] : [([view window] ?: [_view window]) mouseLocationOutsideOfEventStream];
    return view ? [view convertPoint:p fromView:nil] : p;
}
- (BOOL)canPreventGestureRecognizer:(NSGestureRecognizer *)other { return YES; }
- (BOOL)canBePreventedByGestureRecognizer:(NSGestureRecognizer *)other { return YES; }
- (BOOL)shouldRequireFailureOfGestureRecognizer:(NSGestureRecognizer *)other { return NO; }
- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(NSGestureRecognizer *)other { return NO; }
- (void)mouseDown:(NSEvent *)e {}
- (void)mouseDragged:(NSEvent *)e {}
- (void)mouseUp:(NSEvent *)e {}
- (void)rightMouseDown:(NSEvent *)e { [self mouseDown:e]; }
- (void)rightMouseDragged:(NSEvent *)e { [self mouseDragged:e]; }
- (void)rightMouseUp:(NSEvent *)e { [self mouseUp:e]; }
- (void)otherMouseDown:(NSEvent *)e { [self mouseDown:e]; }
- (void)otherMouseDragged:(NSEvent *)e { [self mouseDragged:e]; }
- (void)otherMouseUp:(NSEvent *)e { [self mouseUp:e]; }
- (void)keyDown:(NSEvent *)e {}
- (void)keyUp:(NSEvent *)e {}
- (void)flagsChanged:(NSEvent *)e {}
- (void)tabletPoint:(NSEvent *)e {}
- (void)magnifyWithEvent:(NSEvent *)e {}
- (void)rotateWithEvent:(NSEvent *)e {}
- (void)pressureChangeWithEvent:(NSEvent *)e {}
@end

/* a click: let go near where it was pressed, after as many clicks as it wants */
@implementation NSClickGestureRecognizer {
    NSUInteger _mask, _clicks, _touches;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action
{
    if ((self = [super initWithTarget:target action:action])) {
        _mask = 1;
        _clicks = 1;
        _touches = 1;
    }
    return self;
}
- (NSUInteger)buttonMask { return _mask; }
- (void)setButtonMask:(NSUInteger)m { _mask = m; }
- (NSUInteger)_ferryButtons { return _mask; }
- (NSUInteger)numberOfClicksRequired { return _clicks; }
- (void)setNumberOfClicksRequired:(NSUInteger)n { _clicks = n; }
- (NSUInteger)numberOfTouchesRequired { return _touches; }
- (void)setNumberOfTouchesRequired:(NSUInteger)n { _touches = n; }
- (void)mouseDragged:(NSEvent *)e
{
    if ([self state] == NSGestureRecognizerStatePossible && moved_since(_down, e) > 5)
        [self setState:NSGestureRecognizerStateFailed];
}
- (void)mouseUp:(NSEvent *)e
{
    if ([self state] != NSGestureRecognizerStatePossible)
        return;
    if (moved_since(_down, e) <= 5 && (NSUInteger)[e clickCount] >= _clicks)
        [self setState:NSGestureRecognizerStateEnded];
    else
        [self setState:NSGestureRecognizerStateFailed];
}
@end

/* a press: held still long enough, then followed as it moves until let go */
@implementation NSPressGestureRecognizer {
    NSUInteger _mask, _touches;
    NSTimeInterval _duration;
    CGFloat _movement;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action
{
    if ((self = [super initWithTarget:target action:action])) {
        _mask = 1;
        _touches = 1;
        _duration = 0.5;
        _movement = 10;
    }
    return self;
}
- (NSUInteger)buttonMask { return _mask; }
- (void)setButtonMask:(NSUInteger)m { _mask = m; }
- (NSUInteger)_ferryButtons { return _mask; }
- (NSUInteger)numberOfTouchesRequired { return _touches; }
- (void)setNumberOfTouchesRequired:(NSUInteger)n { _touches = n; }
- (NSTimeInterval)minimumPressDuration { return _duration; }
- (void)setMinimumPressDuration:(NSTimeInterval)d { _duration = d; }
- (CGFloat)allowableMovement { return _movement; }
- (void)setAllowableMovement:(CGFloat)m { _movement = m; }
- (void)_ferryHeld
{
    if ([self state] == NSGestureRecognizerStatePossible && _down)
        [self setState:NSGestureRecognizerStateBegan];
}
- (void)mouseDown:(NSEvent *)e
{
    [self performSelector:@selector(_ferryHeld) withObject:nil afterDelay:fmax(_duration, 0)
                  inModes:@[NSRunLoopCommonModes, NSEventTrackingRunLoopMode]];
}
- (void)mouseDragged:(NSEvent *)e
{
    NSGestureRecognizerState s = [self state];
    if (s == NSGestureRecognizerStatePossible && moved_since(_down, e) > _movement) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_ferryHeld) object:nil];
        [self setState:NSGestureRecognizerStateFailed];
    } else if (s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateChanged)
        [self setState:NSGestureRecognizerStateChanged];
}
- (void)mouseUp:(NSEvent *)e
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_ferryHeld) object:nil];
    NSGestureRecognizerState s = [self state];
    if (s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateChanged)
        [self setState:NSGestureRecognizerStateEnded];
    else if (s == NSGestureRecognizerStatePossible)
        [self setState:NSGestureRecognizerStateFailed];
}
@end

/* a pan: a press that moves; its translation is how far it has gone */
@implementation NSPanGestureRecognizer {
    NSUInteger _mask, _touches;
    NSPoint _start, _lastPoint, _velocity;  /* in the window */
    NSTimeInterval _lastTime;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action
{
    if ((self = [super initWithTarget:target action:action])) {
        _mask = 1;
        _touches = 1;
    }
    return self;
}
- (NSUInteger)buttonMask { return _mask; }
- (void)setButtonMask:(NSUInteger)m { _mask = m; }
- (NSUInteger)_ferryButtons { return _mask; }
- (NSUInteger)numberOfTouchesRequired { return _touches; }
- (void)setNumberOfTouchesRequired:(NSUInteger)n { _touches = n; }
static NSPoint in_view(NSView *view, NSPoint p) { return view ? [view convertPoint:p fromView:nil] : p; }
- (NSPoint)translationInView:(NSView *)view
{
    NSPoint now = _last ? [_last locationInWindow] : _start;
    NSPoint a = in_view(view ?: [self view], _start), b = in_view(view ?: [self view], now);
    return NSMakePoint(b.x - a.x, b.y - a.y);
}
- (void)setTranslation:(NSPoint)t inView:(NSView *)view
{
    /* moves the start so the translation now reads t */
    NSView *v = view ?: [self view];
    NSPoint now = in_view(v, _last ? [_last locationInWindow] : _start);
    NSPoint start = NSMakePoint(now.x - t.x, now.y - t.y);
    _start = v ? [v convertPoint:start toView:nil] : start;
}
- (NSPoint)velocityInView:(NSView *)view
{
    NSView *v = view ?: [self view];
    NSPoint o = in_view(v, NSZeroPoint), d = in_view(v, _velocity);
    return NSMakePoint(d.x - o.x, d.y - o.y);
}
- (void)mouseDown:(NSEvent *)e
{
    _start = _lastPoint = [e locationInWindow];
    _lastTime = [e timestamp];
    _velocity = NSZeroPoint;
}
- (void)mouseDragged:(NSEvent *)e
{
    NSPoint p = [e locationInWindow];
    NSTimeInterval dt = [e timestamp] - _lastTime;
    if (dt > 0.0005)
        _velocity = NSMakePoint((p.x - _lastPoint.x) / dt, (p.y - _lastPoint.y) / dt);
    _lastPoint = p;
    _lastTime = [e timestamp];
    NSGestureRecognizerState s = [self state];
    if (s == NSGestureRecognizerStatePossible) {
        if (moved_since(_down, e) >= 2)
            [self setState:NSGestureRecognizerStateBegan];
    } else if (s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateChanged)
        [self setState:NSGestureRecognizerStateChanged];
}
- (void)mouseUp:(NSEvent *)e
{
    NSGestureRecognizerState s = [self state];
    if (s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateChanged)
        [self setState:NSGestureRecognizerStateEnded];
    else if (s == NSGestureRecognizerStatePossible)
        [self setState:NSGestureRecognizerStateFailed];
}
@end

@implementation NSMagnificationGestureRecognizer {
    CGFloat _magnification;
}
- (CGFloat)magnification { return _magnification; }
- (void)setMagnification:(CGFloat)m { _magnification = m; }
@end

@implementation NSRotationGestureRecognizer {
    CGFloat _rotation;
}
- (CGFloat)rotation { return _rotation; }
- (void)setRotation:(CGFloat)r { _rotation = r; }
- (CGFloat)rotationInDegrees { return _rotation * 180 / M_PI; }
- (void)setRotationInDegrees:(CGFloat)d { _rotation = d * M_PI / 180; }
@end

/* The window's mouse presses pass through here before the view under the
 * mouse gets them. A press gathers the enabled recognizers of that view
 * and the views around it that take its button, and each sees the press,
 * its drags and its release. Once one has begun or ended, the rest of the
 * press is its own and the view gets no more of it. One that delays the
 * button keeps the press from the view until every recognizer has failed;
 * if one is recognized, the view never sees it. */
static NSMutableArray *watching;      /* the recognizers following the press */
static NSEvent *held_down;            /* a press kept from its view */
static NSView *held_view;
static BOOL taken;                    /* a recognizer has the press */

static BOOL running(NSGestureRecognizer *g)
{
    NSGestureRecognizerState s = [g state];
    return s == NSGestureRecognizerStatePossible || s == NSGestureRecognizerStateBegan ||
           s == NSGestureRecognizerStateChanged;
}

static BOOL delays(NSGestureRecognizer *g, NSEventType t)
{
    if (t == NSEventTypeLeftMouseDown)
        return [g delaysPrimaryMouseButtonEvents];
    if (t == NSEventTypeRightMouseDown)
        return [g delaysSecondaryMouseButtonEvents];
    return NO;
}

static void send_to(NSGestureRecognizer *g, NSEvent *e)
{
    [g->_last release];
    g->_last = [e retain];
    switch ([e type]) {
    case NSEventTypeLeftMouseDown: [g mouseDown:e]; break;
    case NSEventTypeRightMouseDown: [g rightMouseDown:e]; break;
    case NSEventTypeOtherMouseDown: [g otherMouseDown:e]; break;
    case NSEventTypeLeftMouseDragged: [g mouseDragged:e]; break;
    case NSEventTypeRightMouseDragged: [g rightMouseDragged:e]; break;
    case NSEventTypeOtherMouseDragged: [g otherMouseDragged:e]; break;
    case NSEventTypeLeftMouseUp: [g mouseUp:e]; break;
    case NSEventTypeRightMouseUp: [g rightMouseUp:e]; break;
    case NSEventTypeOtherMouseUp: [g otherMouseUp:e]; break;
    default: break;
    }
}

static void drop_held(void)
{
    [held_down release];
    held_down = nil;
    [held_view release];
    held_view = nil;
}

static void finish_press(void)
{
    for (NSGestureRecognizer *g in watching) {
        [NSObject cancelPreviousPerformRequestsWithTarget:g];
        [g->_down release];
        g->_down = nil;
        [g->_last release];
        g->_last = nil;
        [g reset];
    }
    [watching release];
    watching = nil;
    taken = NO;
}

BOOL AGestureEvent(NSWindow *window, NSEvent *e, NSView *view)
{
    NSEventType t = [e type];
    BOOL down = t == NSEventTypeLeftMouseDown || t == NSEventTypeRightMouseDown || t == NSEventTypeOtherMouseDown;
    BOOL up = t == NSEventTypeLeftMouseUp || t == NSEventTypeRightMouseUp || t == NSEventTypeOtherMouseUp;
    if (down) {
        if (watching)
            finish_press();
        drop_held();
        NSUInteger button = t == NSEventTypeLeftMouseDown ? 0 : t == NSEventTypeRightMouseDown ? 1 : (NSUInteger)[e buttonNumber];
        NSMutableArray *found = nil;
        for (NSView *v = view; v; v = [v superview])
            for (NSGestureRecognizer *g in [v gestureRecognizers]) {
                if (![g isEnabled] || !([g _ferryButtons] & (1u << button)))
                    continue;
                id d = [g delegate];
                if ([d respondsToSelector:@selector(gestureRecognizer:shouldAttemptToRecognizeWithEvent:)] &&
                    !((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, @selector(gestureRecognizer:shouldAttemptToRecognizeWithEvent:), g, e))
                    continue;
                if (!found)
                    found = [NSMutableArray array];
                [found addObject:g];
            }
        if (!found)
            return NO;
        watching = [found retain];
        BOOL keep = NO;
        for (NSGestureRecognizer *g in [[watching copy] autorelease]) {
            [g->_down release];
            g->_down = [e retain];
            send_to(g, e);
            if (delays(g, t) && running(g))
                keep = YES;
            if ([g state] == NSGestureRecognizerStateBegan || [g state] == NSGestureRecognizerStateChanged)
                taken = YES;
        }
        if (taken)
            return YES;
        if (keep) {
            held_down = [e retain];
            held_view = [view retain];
            return YES;
        }
        return NO;
    }
    if (!watching)
        return NO;
    BOOL ended = NO;
    for (NSGestureRecognizer *g in [[watching copy] autorelease])
        if (running(g)) {
            send_to(g, e);
            NSGestureRecognizerState s = [g state];
            /* one that has begun follows the rest of the press alone; a click,
             * recognized as it is let go, leaves the release to the view too,
             * which had the press */
            if (s == NSGestureRecognizerStateBegan || s == NSGestureRecognizerStateChanged)
                taken = YES;
            else if (s == NSGestureRecognizerStateEnded)
                ended = YES;
        }
    if (up)
        for (NSGestureRecognizer *g in watching)   /* still undecided at the release: not this one */
            if ([g state] == NSGestureRecognizerStatePossible)
                [g setState:NSGestureRecognizerStateFailed];
    BOOL give = !taken;
    if (held_down) {
        BOOL waiting = NO;
        for (NSGestureRecognizer *g in watching)
            if ([g state] == NSGestureRecognizerStatePossible)
                waiting = YES;
        if (taken || ended) {
            drop_held();     /* recognized: the view never had the press, so gets none of it */
            give = NO;
        }
        else if (waiting)
            give = NO;
        else {
            /* every recognizer failed: the view gets the press after all */
            NSEvent *d = [held_down retain];
            NSView *v = [held_view retain];
            drop_held();
            if ([d type] == NSEventTypeLeftMouseDown)
                [v mouseDown:d];
            else if ([d type] == NSEventTypeRightMouseDown)
                [v rightMouseDown:d];
            else
                [v otherMouseDown:d];
            [d release];
            [v release];
        }
    }
    if (up) {
        drop_held();
        finish_press();
    }
    return !give;
}

static char gestures_key;

@implementation NSView (FerryGestureRecognizers)
- (NSArray *)gestureRecognizers { return [[(NSArray *)assoc(self, &gestures_key) copy] autorelease] ?: @[]; }
- (void)setGestureRecognizers:(NSArray *)list
{
    for (NSGestureRecognizer *g in [self gestureRecognizers])
        [g _setView:nil];
    set_assoc(self, &gestures_key, [[list mutableCopy] autorelease]);
    for (NSGestureRecognizer *g in list)
        [g _setView:self];
}
- (void)addGestureRecognizer:(NSGestureRecognizer *)g
{
    if (!g)
        return;
    NSMutableArray *list = assoc(self, &gestures_key);
    if (!list) {
        list = [NSMutableArray array];
        set_assoc(self, &gestures_key, list);
    }
    if (![list containsObject:g]) {
        [[g view] removeGestureRecognizer:g];
        [list addObject:g];
        [g _setView:self];
    }
}
- (void)removeGestureRecognizer:(NSGestureRecognizer *)g
{
    NSMutableArray *list = assoc(self, &gestures_key);
    if (g && [list containsObject:g]) {
        [g _setView:nil];
        [list removeObject:g];
    }
}
@end

/* ---- a reversed path ------------------------------------------------------------------ */

@implementation NSBezierPath (FerryReversing)
- (NSBezierPath *)bezierPathByReversingPath
{
    NSBezierPath *out = [[self copy] autorelease];
    [out removeAllPoints];
    NSInteger n = [self elementCount];
    NSInteger i = 0;
    while (i < n) {
        /* one subpath: a move, then lines and curves, maybe a close */
        NSPoint pts[3];
        NSBezierPathElement e = [self elementAtIndex:i associatedPoints:pts];
        if (e != NSBezierPathElementMoveTo) {
            i++;
            continue;
        }
        NSInteger start = i++;
        NSPoint first = pts[0];
        BOOL closed = NO;
        while (i < n) {
            e = [self elementAtIndex:i associatedPoints:pts];
            if (e == NSBezierPathElementMoveTo)
                break;
            i++;
            if (e == NSBezierPathElementClosePath) {
                closed = YES;
                break;
            }
        }
        NSInteger end = closed ? i - 1 : i;   /* elements start..end-1 */
        /* the end point of element k */
        NSPoint (^endOf)(NSInteger) = ^NSPoint(NSInteger k) {
            NSPoint p[3];
            NSBezierPathElement t = [self elementAtIndex:k associatedPoints:p];
            return t == NSBezierPathElementCurveTo ? p[2] : p[0];
        };
        NSPoint last = endOf(end - 1);
        if (closed && (last.x != first.x || last.y != first.y)) {
            /* a close draws a line back to the start: the reverse starts there */
            [out moveToPoint:first];
            [out lineToPoint:last];
        } else {
            [out moveToPoint:last];
        }
        for (NSInteger k = end - 1; k > start; k--) {
            NSPoint p[3];
            NSBezierPathElement t = [self elementAtIndex:k associatedPoints:p];
            NSPoint to = endOf(k - 1);
            if (t == NSBezierPathElementCurveTo)
                [out curveToPoint:to controlPoint1:p[1] controlPoint2:p[0]];
            else
                [out lineToPoint:to];
        }
        if (closed)
            [out closePath];
    }
    return out;
}
@end

/* ---- the rest ------------------------------------------------------------------------- */

@implementation NSColor (FerrySystemEffect)
- (NSColor *)colorWithSystemEffect:(NSColorSystemEffect)effect
{
    switch (effect) {
    case NSColorSystemEffectPressed: return [self shadowWithLevel:0.15] ?: self;
    case NSColorSystemEffectDeepPressed: return [self shadowWithLevel:0.3] ?: self;
    case NSColorSystemEffectDisabled: return [self colorWithAlphaComponent:[self alphaComponent] * 0.5];
    case NSColorSystemEffectRollover: return [self highlightWithLevel:0.1] ?: self;
    default: return self;
    }
}
@end

static BOOL menu_bar_visible = YES;

@implementation NSMenu (FerryMenuBarVisible)
+ (BOOL)menuBarVisible { return menu_bar_visible; }
+ (void)setMenuBarVisible:(BOOL)visible { menu_bar_visible = visible; }
@end

@implementation NSTextView (FerrySelectedRanges)
- (void)setSelectedRanges:(NSArray *)ranges
{
    if ([ranges count])
        [self setSelectedRange:[ranges[0] rangeValue]];
}
@end

@implementation NSApplication (FerryTouchBarCustomization)
- (void)toggleTouchBarCustomizationPalette:(id)sender {}
@end

/* ---- CMTime values in an NSValue (AVFoundation's) ------------------------------------- */

#import <AVFoundation/AVFoundation.h>

@implementation NSValue (FerryCMTime)
+ (NSValue *)valueWithCMTime:(CMTime)t { return [NSValue valueWithBytes:&t objCType:@encode(CMTime)]; }
- (CMTime)CMTimeValue
{
    CMTime t = kCMTimeInvalid;
    if (!strcmp([self objCType], @encode(CMTime)))
        [self getValue:&t];
    return t;
}
+ (NSValue *)valueWithCMTimeRange:(CMTimeRange)r { return [NSValue valueWithBytes:&r objCType:@encode(CMTimeRange)]; }
- (CMTimeRange)CMTimeRangeValue
{
    CMTimeRange r = {kCMTimeInvalid, kCMTimeInvalid};
    if (!strcmp([self objCType], @encode(CMTimeRange)))
        [self getValue:&r];
    return r;
}
+ (NSValue *)valueWithCMTimeMapping:(CMTimeMapping)m { return [NSValue valueWithBytes:&m objCType:@encode(CMTimeMapping)]; }
- (CMTimeMapping)CMTimeMappingValue
{
    CMTimeMapping m = {{kCMTimeInvalid, kCMTimeInvalid}, {kCMTimeInvalid, kCMTimeInvalid}};
    if (!strcmp([self objCType], @encode(CMTimeMapping)))
        [self getValue:&m];
    return m;
}
@end
