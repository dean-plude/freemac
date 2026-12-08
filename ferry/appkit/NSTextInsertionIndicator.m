/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * NSTextInsertionIndicator (freemac 1.401): the text cursor as a view of its
 * own. Text views written for macOS 14 and later make one and move it to the
 * insertion point; with the class missing they had no cursor at all. It
 * fills its frame with its colour as a rounded bar. In the automatic mode it
 * shows while its window is the key window. There is no glow effect here,
 * so the effects view inserter is kept but never called.
 */
#import "AInternal.h"

@implementation NSTextInsertionIndicator {
    NSTextInsertionIndicatorDisplayMode _displayMode;
    NSTextInsertionIndicatorAutomaticModeOptions _automaticModeOptions;
    NSColor *_color;
    void (^_inserter)(NSView *);
}

- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame]))
        _automaticModeOptions = NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView |
                                NSTextInsertionIndicatorAutomaticModeOptionsShowWhileTracking;
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_color release];
    [_inserter release];
    [super dealloc];
}

- (NSTextInsertionIndicatorDisplayMode)displayMode { return _displayMode; }
- (void)setDisplayMode:(NSTextInsertionIndicatorDisplayMode)mode
{
    if (_displayMode == mode)
        return;
    _displayMode = mode;
    [self setNeedsDisplay:YES];
}

- (NSColor *)color { return _color ? _color : [NSColor textInsertionPointColor]; }
- (void)setColor:(NSColor *)color
{
    if (color == _color)
        return;
    [_color release];
    _color = [color copy];
    [self setNeedsDisplay:YES];
}

- (NSTextInsertionIndicatorAutomaticModeOptions)automaticModeOptions { return _automaticModeOptions; }
- (void)setAutomaticModeOptions:(NSTextInsertionIndicatorAutomaticModeOptions)options { _automaticModeOptions = options; }

- (void (^)(NSView *))effectsViewInserter { return _inserter; }
- (void)setEffectsViewInserter:(void (^)(NSView *))inserter
{
    if (inserter == _inserter)
        return;
    [_inserter release];
    _inserter = [inserter copy];
}

/* whether the bar is drawn now */
- (BOOL)_shows
{
    switch (_displayMode) {
    case NSTextInsertionIndicatorDisplayModeHidden: return NO;
    case NSTextInsertionIndicatorDisplayModeVisible: return YES;
    default: {
        NSWindow *w = [self window];
        return w && [w isKeyWindow];
    }
    }
}

- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)point { return nil; }   /* clicks go to the text under it */

- (void)drawRect:(NSRect)dirty
{
    if (![self _shows])
        return;
    NSRect r = [self bounds];
    if (r.size.width <= 0 || r.size.height <= 0)
        return;
    CGFloat radius = MIN(r.size.width, r.size.height) / 2;
    [[self color] set];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}

- (void)_keyChanged:(NSNotification *)n { [self setNeedsDisplay:YES]; }

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:NSWindowDidBecomeKeyNotification object:nil];
    [nc removeObserver:self name:NSWindowDidResignKeyNotification object:nil];
    if ([self window]) {
        [nc addObserver:self selector:@selector(_keyChanged:) name:NSWindowDidBecomeKeyNotification object:[self window]];
        [nc addObserver:self selector:@selector(_keyChanged:) name:NSWindowDidResignKeyNotification object:[self window]];
    }
}
@end
