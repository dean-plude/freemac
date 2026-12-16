/* SPDX-License-Identifier: GPL-3.0-or-later
 * Newer AppKit names (sdk/include/AppKit/AppKitNewer.h; freemac 1.232,
 * Ferry 0.56.0): safe areas, display links, symbol configurations and a
 * few symbol images of Ferry's own drawing, menu section headers, the
 * system fills, dynamic colours, scroll phases and control switches.
 * Written from Apple's public documentation. */
#import "AInternal.h"
#import <objc/runtime.h>

/* ---- views ---------------------------------------------------------------------------------- */

static char safe_area_key, clips_key;

@implementation NSView (FerrySafeArea)
/* The guide is the view's bounds less its safe-area insets (only the
 * additional ones a program sets, AppKitDocumentApps.m), kept by four
 * constraints whose constants follow the insets. */
static void fit_safe_area(NSView *v, NSLayoutGuide *g)
{
    NSEdgeInsets i = [v safeAreaInsets];
    for (NSLayoutConstraint *c in [v constraints]) {
        if ([c firstItem] != g)
            continue;
        switch ([c firstAttribute]) {
        case NSLayoutAttributeLeading: [c setConstant:i.left]; break;
        case NSLayoutAttributeTrailing: [c setConstant:-i.right]; break;
        case NSLayoutAttributeTop: [c setConstant:i.top]; break;
        case NSLayoutAttributeBottom: [c setConstant:-i.bottom]; break;
        default: break;
        }
    }
}
- (NSLayoutGuide *)safeAreaLayoutGuide
{
    NSLayoutGuide *g = objc_getAssociatedObject(self, &safe_area_key);
    if (!g) {
        g = [[[NSLayoutGuide alloc] init] autorelease];
        [g setIdentifier:@"NSViewSafeAreaLayoutGuide"];
        [self addLayoutGuide:g];
        objc_setAssociatedObject(self, &safe_area_key, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NSLayoutConstraint activateConstraints:@[
            [[g leadingAnchor] constraintEqualToAnchor:[self leadingAnchor]],
            [[g trailingAnchor] constraintEqualToAnchor:[self trailingAnchor]],
            [[g topAnchor] constraintEqualToAnchor:[self topAnchor]],
            [[g bottomAnchor] constraintEqualToAnchor:[self bottomAnchor]],
        ]];
        fit_safe_area(self, g);
    }
    return g;
}
/* A guide a nib gives the view: its safe area (or layout margins, which are
 * none here) follows the view's edges as the one made on demand does;
 * any other is the program's own. */
void AViewAdoptLayoutGuide(NSView *v, NSLayoutGuide *g)
{
    NSString *ident = [g identifier];
    BOOL safe = [ident isEqualToString:@"NSViewSafeAreaLayoutGuide"];
    BOOL margins = [ident isEqualToString:@"NSViewLayoutMarginsGuide"];
    if (safe && objc_getAssociatedObject(v, &safe_area_key))
        return;
    [v addLayoutGuide:g];
    if (!safe && !margins)
        return;
    if (safe)
        objc_setAssociatedObject(v, &safe_area_key, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [NSLayoutConstraint activateConstraints:@[
        [[g leadingAnchor] constraintEqualToAnchor:[v leadingAnchor]],
        [[g trailingAnchor] constraintEqualToAnchor:[v trailingAnchor]],
        [[g topAnchor] constraintEqualToAnchor:[v topAnchor]],
        [[g bottomAnchor] constraintEqualToAnchor:[v bottomAnchor]],
    ]];
    if (safe)
        fit_safe_area(v, g);
}
- (void)_safeAreaInsetsChanged
{
    NSLayoutGuide *g = objc_getAssociatedObject(self, &safe_area_key);
    if (g)
        fit_safe_area(self, g);
}
- (BOOL)clipsToBounds { return [objc_getAssociatedObject(self, &clips_key) boolValue]; }
- (void)setClipsToBounds:(BOOL)c
{
    objc_setAssociatedObject(self, &clips_key, c ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSView (FerryDisplayLink)
- (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)selector
{
    return [CADisplayLink displayLinkWithTarget:target selector:selector];
}
@end
@implementation NSWindow (FerryDisplayLink)
- (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)selector
{
    return [CADisplayLink displayLinkWithTarget:target selector:selector];
}
@end
@implementation NSScreen (FerryDisplayLink)
- (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)selector
{
    return [CADisplayLink displayLinkWithTarget:target selector:selector];
}
/* How fast the screen redraws (macOS 12): its display mode's refresh rate,
 * 60 times a second when that isn't known. Ferry's screens have a fixed
 * rate, so the shortest and longest intervals are the same. */
static double ferry_screen_hz(NSScreen *screen)
{
    CGDirectDisplayID d = (CGDirectDisplayID)[[screen deviceDescription][@"NSScreenNumber"] unsignedIntValue];
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(d ? d : CGMainDisplayID());
    double hz = m ? CGDisplayModeGetRefreshRate(m) : 0;
    if (m)
        CGDisplayModeRelease(m);
    return hz >= 1 ? hz : 60;
}
- (NSInteger)maximumFramesPerSecond { return (NSInteger)(ferry_screen_hz(self) + 0.5); }
- (NSTimeInterval)minimumRefreshInterval { return 1.0 / ferry_screen_hz(self); }
- (NSTimeInterval)maximumRefreshInterval { return 1.0 / ferry_screen_hz(self); }
- (NSTimeInterval)displayUpdateGranularity { return 0; }
- (NSTimeInterval)lastDisplayUpdateTimestamp { return [[NSProcessInfo processInfo] systemUptime]; }
@end

/* ---- symbol configurations ------------------------------------------------------------------- */

@implementation NSImageSymbolConfiguration {
    CGFloat _size;
    NSFontWeight _weight;
    BOOL _hasWeight;
    NSImageSymbolScale _scale;
    NSColor *_color;
    NSArray *_palette;
}
+ (instancetype)configurationWithPointSize:(CGFloat)size weight:(NSFontWeight)weight
{
    return [self configurationWithPointSize:size weight:weight scale:0];
}
+ (instancetype)configurationWithPointSize:(CGFloat)size weight:(NSFontWeight)weight scale:(NSImageSymbolScale)scale
{
    NSImageSymbolConfiguration *c = [[[self alloc] init] autorelease];
    c->_size = size;
    c->_weight = weight;
    c->_hasWeight = YES;
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationWithTextStyle:(NSString *)style scale:(NSImageSymbolScale)scale
{
    extern CGFloat AFontTextStyleSize(NSString *, NSFontWeight *);
    NSFontWeight w;
    CGFloat size = AFontTextStyleSize(style, &w);
    NSImageSymbolConfiguration *c = [self configurationWithPointSize:size weight:w scale:scale];
    return c;
}
+ (instancetype)configurationWithTextStyle:(NSString *)style
{
    return [self configurationWithTextStyle:style scale:0];
}
+ (instancetype)configurationWithScale:(NSImageSymbolScale)scale
{
    NSImageSymbolConfiguration *c = [[[self alloc] init] autorelease];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationWithHierarchicalColor:(NSColor *)color
{
    NSImageSymbolConfiguration *c = [[[self alloc] init] autorelease];
    c->_color = [color retain];
    return c;
}
+ (instancetype)configurationWithPaletteColors:(NSArray *)colors
{
    NSImageSymbolConfiguration *c = [[[self alloc] init] autorelease];
    c->_palette = [colors copy];
    c->_color = [[colors firstObject] retain];
    return c;
}
+ (instancetype)configurationPreferringMulticolor { return [[[self alloc] init] autorelease]; }
+ (instancetype)configurationPreferringMonochrome { return [[[self alloc] init] autorelease]; }
+ (instancetype)configurationPreferringHierarchical { return [[[self alloc] init] autorelease]; }
- (void)dealloc
{
    [_color release];
    [_palette release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSImageSymbolConfiguration *c = [[NSImageSymbolConfiguration alloc] init];
    c->_size = _size;
    c->_weight = _weight;
    c->_hasWeight = _hasWeight;
    c->_scale = _scale;
    c->_color = [_color retain];
    c->_palette = [_palette copy];
    return c;
}
- (instancetype)configurationByApplyingConfiguration:(NSImageSymbolConfiguration *)o
{
    NSImageSymbolConfiguration *c = [[self copy] autorelease];
    if (o->_size > 0)
        c->_size = o->_size;
    if (o->_hasWeight) {
        c->_weight = o->_weight;
        c->_hasWeight = YES;
    }
    if (o->_scale)
        c->_scale = o->_scale;
    if (o->_color) {
        [c->_color release];
        c->_color = [o->_color retain];
    }
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder
{
    [coder encodeDouble:_size forKey:@"pointSize"];
    [coder encodeDouble:_weight forKey:@"weight"];
    [coder encodeInteger:_scale forKey:@"scale"];
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super init])) {
        _size = [coder decodeDoubleForKey:@"pointSize"];
        _weight = [coder decodeDoubleForKey:@"weight"];
        _hasWeight = [coder containsValueForKey:@"weight"];
        _scale = [coder decodeIntegerForKey:@"scale"];
    }
    return self;
}
- (BOOL)isEqual:(id)o
{
    if (![o isKindOfClass:[NSImageSymbolConfiguration class]])
        return NO;
    NSImageSymbolConfiguration *c = o;
    return c->_size == _size && c->_weight == _weight && c->_scale == _scale &&
           (c->_color == _color || [c->_color isEqual:_color]);
}
- (NSUInteger)hash { return (NSUInteger)(_size * 100) ^ (NSUInteger)_scale; }
- (CGFloat)_ferryPointSize { return _size; }
- (NSFontWeight)_ferryWeight { return _hasWeight ? _weight : NSFontWeightRegular; }
- (NSImageSymbolScale)_ferryScale { return _scale; }
- (NSColor *)_ferryColor { return _color; }
@end

/* ---- symbol images ----------------------------------------------------------------------------
 * SF Symbols are Apple's artwork, which Ferry hasn't got. For a few
 * common names Ferry draws a plain image of its own: simple strokes in the
 * spirit of the name, as template images, so that they take the control's
 * colour. Any other name finds nothing, as on a Mac for a name it doesn't
 * know. */

static char symbol_name_key, symbol_config_key;

typedef void (*symbol_drawer)(NSRect r, CGFloat line);

static NSBezierPath *stroke_path(CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p setLineWidth:line];
    [p setLineCapStyle:NSLineCapStyleRound];
    [p setLineJoinStyle:NSLineJoinStyleRound];
    return p;
}
static NSPoint at(NSRect r, CGFloat x, CGFloat y)
{
    return NSMakePoint(NSMinX(r) + x * NSWidth(r), NSMinY(r) + y * NSHeight(r));
}
static void draw_plus(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.5, 0.1)];
    [p lineToPoint:at(r, 0.5, 0.9)];
    [p moveToPoint:at(r, 0.1, 0.5)];
    [p lineToPoint:at(r, 0.9, 0.5)];
    [p stroke];
}
static void draw_minus(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.1, 0.5)];
    [p lineToPoint:at(r, 0.9, 0.5)];
    [p stroke];
}
static void chevron(NSRect r, CGFloat line, NSPoint a, NSPoint b, NSPoint c)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, a.x, a.y)];
    [p lineToPoint:at(r, b.x, b.y)];
    [p lineToPoint:at(r, c.x, c.y)];
    [p stroke];
}
/* the drawing is flipped: y goes down */
static void draw_chevron_right(NSRect r, CGFloat l) { chevron(r, l, NSMakePoint(0.35, 0.12), NSMakePoint(0.72, 0.5), NSMakePoint(0.35, 0.88)); }
static void draw_chevron_left(NSRect r, CGFloat l) { chevron(r, l, NSMakePoint(0.65, 0.12), NSMakePoint(0.28, 0.5), NSMakePoint(0.65, 0.88)); }
static void draw_chevron_down(NSRect r, CGFloat l) { chevron(r, l, NSMakePoint(0.12, 0.33), NSMakePoint(0.5, 0.7), NSMakePoint(0.88, 0.33)); }
static void draw_chevron_up(NSRect r, CGFloat l) { chevron(r, l, NSMakePoint(0.12, 0.67), NSMakePoint(0.5, 0.3), NSMakePoint(0.88, 0.67)); }
static void draw_xmark(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.18, 0.18)];
    [p lineToPoint:at(r, 0.82, 0.82)];
    [p moveToPoint:at(r, 0.82, 0.18)];
    [p lineToPoint:at(r, 0.18, 0.82)];
    [p stroke];
}
static void draw_checkmark(NSRect r, CGFloat l) { chevron(r, l, NSMakePoint(0.12, 0.52), NSMakePoint(0.4, 0.8), NSMakePoint(0.88, 0.2)); }
static void draw_video(NSRect r, CGFloat line)
{
    /* a camera's body and its lens's wedge */
    NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMinX(r), NSMinY(r) + NSHeight(r) * 0.22,
                                                                            NSWidth(r) * 0.66, NSHeight(r) * 0.56)
                                                         xRadius:NSWidth(r) * 0.1
                                                         yRadius:NSWidth(r) * 0.1];
    [body fill];
    NSBezierPath *wedge = [NSBezierPath bezierPath];
    [wedge moveToPoint:at(r, 0.7, 0.5)];
    [wedge lineToPoint:at(r, 1.0, 0.26)];
    [wedge lineToPoint:at(r, 1.0, 0.74)];
    [wedge closePath];
    [wedge fill];
}
static void draw_delete_backward(NSRect r, CGFloat line)
{
    /* a key pointing left, with a cross in it */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.04, 0.5)];
    [p lineToPoint:at(r, 0.32, 0.18)];
    [p lineToPoint:at(r, 0.96, 0.18)];
    [p lineToPoint:at(r, 0.96, 0.82)];
    [p lineToPoint:at(r, 0.32, 0.82)];
    [p closePath];
    [p moveToPoint:at(r, 0.5, 0.36)];
    [p lineToPoint:at(r, 0.76, 0.64)];
    [p moveToPoint:at(r, 0.76, 0.36)];
    [p lineToPoint:at(r, 0.5, 0.64)];
    [p stroke];
}
static void draw_trash(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.1, 0.2)];
    [p lineToPoint:at(r, 0.9, 0.2)];
    [p moveToPoint:at(r, 0.38, 0.2)];
    [p lineToPoint:at(r, 0.38, 0.08)];
    [p lineToPoint:at(r, 0.62, 0.08)];
    [p lineToPoint:at(r, 0.62, 0.2)];
    [p moveToPoint:at(r, 0.2, 0.2)];
    [p lineToPoint:at(r, 0.26, 0.92)];
    [p lineToPoint:at(r, 0.74, 0.92)];
    [p lineToPoint:at(r, 0.8, 0.2)];
    [p stroke];
}
static void draw_circle(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, line / 2 + NSWidth(r) * 0.06, line / 2 + NSWidth(r) * 0.06)];
    [p setLineWidth:line];
    [p stroke];
}
static void draw_circle_fill(NSRect r, CGFloat line)
{
    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, NSWidth(r) * 0.06, NSWidth(r) * 0.06)] fill];
}
/* a badge: a dot half the size of a circle, in its middle */
static NSRect badge_rect(NSRect r, CGFloat inset)
{
    return NSInsetRect(r, NSWidth(r) * 0.25 + inset, NSHeight(r) * 0.25 + inset);
}
static void draw_circlebadge(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:badge_rect(r, line / 2)];
    [p setLineWidth:line];
    [p stroke];
}
static void draw_circlebadge_fill(NSRect r, CGFloat line) { [[NSBezierPath bezierPathWithOvalInRect:badge_rect(r, 0)] fill]; }
/* two badges: a dot with a smaller one at its top right */
static void draw_circlebadge_2_fill(NSRect r, CGFloat line)
{
    CGFloat w = NSWidth(r), h = NSHeight(r);
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(r) + 0.12 * w, NSMinY(r) + 0.3 * h, 0.58 * w, 0.58 * h)] fill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(r) + 0.6 * w, NSMinY(r) + 0.08 * h, 0.32 * w, 0.32 * h)] fill];
}
/* a flag on a pole, waving to the right */
static void flag_shape(NSRect r, CGFloat line, BOOL fill)
{
    NSBezierPath *pole = [NSBezierPath bezierPath];
    [pole moveToPoint:at(r, 0.22, 0.08)];
    [pole lineToPoint:at(r, 0.22, 0.94)];
    [pole setLineWidth:line];
    [pole setLineCapStyle:NSLineCapStyleRound];
    [pole stroke];
    NSBezierPath *f = [NSBezierPath bezierPath];
    [f moveToPoint:at(r, 0.22, 0.12)];
    [f curveToPoint:at(r, 0.84, 0.14) controlPoint1:at(r, 0.45, 0.0) controlPoint2:at(r, 0.6, 0.26)];
    [f lineToPoint:at(r, 0.84, 0.56)];
    [f curveToPoint:at(r, 0.22, 0.56) controlPoint1:at(r, 0.6, 0.66) controlPoint2:at(r, 0.45, 0.44)];
    [f closePath];
    [f setLineWidth:line];
    [f setLineJoinStyle:NSLineJoinStyleRound];
    if (fill)
        [f fill];
    [f stroke];
}
static void draw_flag(NSRect r, CGFloat line) { flag_shape(r, line, NO); }
static void draw_flag_fill(NSRect r, CGFloat line) { flag_shape(r, line, YES); }
/* a paper clip: a long loop turning back inside itself, tilted */
static void draw_paperclip(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    CGFloat w = NSWidth(r);
    [p moveToPoint:at(r, 0.62, 0.3)];
    [p lineToPoint:at(r, 0.62, 0.72)];
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.72) radius:w * 0.12 startAngle:0 endAngle:180 clockwise:NO];
    [p lineToPoint:at(r, 0.38, 0.2)];
    [p appendBezierPathWithArcWithCenter:at(r, 0.55, 0.2) radius:w * 0.17 startAngle:180 endAngle:0 clockwise:NO];
    [p lineToPoint:at(r, 0.72, 0.8)];
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.8) radius:w * 0.22 startAngle:0 endAngle:180 clockwise:NO];
    [p lineToPoint:at(r, 0.28, 0.32)];
    NSAffineTransform *t = [NSAffineTransform transform];
    NSPoint c = at(r, 0.5, 0.5);
    [t translateXBy:c.x yBy:c.y];
    [t rotateByDegrees:35];
    [t translateXBy:-c.x yBy:-c.y];
    [p transformUsingAffineTransform:t];
    [p setLineWidth:line];
    [p setLineCapStyle:NSLineCapStyleRound];
    [p stroke];
}
static void draw_ellipsis(NSRect r, CGFloat line)
{
    CGFloat d = NSWidth(r) * 0.18;
    for (int i = 0; i < 3; i++)
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(r) + NSWidth(r) * (0.1 + i * 0.31), NSMidY(r) - d / 2, d, d)] fill];
}
static void draw_magnifier(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(r) + NSWidth(r) * 0.08, NSMinY(r) + NSHeight(r) * 0.08,
                                                                        NSWidth(r) * 0.58, NSHeight(r) * 0.58)];
    [p setLineWidth:line];
    [p stroke];
    NSBezierPath *h = stroke_path(line * 1.3);
    [h moveToPoint:at(r, 0.6, 0.6)];
    [h lineToPoint:at(r, 0.92, 0.92)];
    [h stroke];
}

/* freemac 1.264: more names, for HandBrake's toolbar and other apps' */
static NSRect part(NSRect r, CGFloat x, CGFloat y, CGFloat w, CGFloat h)
{
    return NSMakeRect(NSMinX(r) + x * NSWidth(r), NSMinY(r) + y * NSHeight(r), w * NSWidth(r), h * NSHeight(r));
}
static void fill_poly(NSRect r, int n, const CGFloat *xy)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    for (int i = 0; i < n; i++) {
        if (i)
            [p lineToPoint:at(r, xy[2 * i], xy[2 * i + 1])];
        else
            [p moveToPoint:at(r, xy[0], xy[1])];
    }
    [p closePath];
    [p fill];
}
static void stroke_rounded(NSRect box, CGFloat radius, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(box, line / 2, line / 2) xRadius:radius yRadius:radius];
    [p setLineWidth:line];
    [p stroke];
}
static void draw_play(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.22, 0.1)];
    [p lineToPoint:at(r, 0.86, 0.5)];
    [p lineToPoint:at(r, 0.22, 0.9)];
    [p closePath];
    [p stroke];
}
static void draw_play_fill(NSRect r, CGFloat line)
{
    const CGFloat xy[] = {0.2, 0.08, 0.9, 0.5, 0.2, 0.92};
    fill_poly(r, 3, xy);
}
static void draw_pause_fill(NSRect r, CGFloat line)
{
    [[NSBezierPath bezierPathWithRoundedRect:part(r, 0.18, 0.1, 0.22, 0.8) xRadius:NSWidth(r) * 0.04 yRadius:NSWidth(r) * 0.04] fill];
    [[NSBezierPath bezierPathWithRoundedRect:part(r, 0.6, 0.1, 0.22, 0.8) xRadius:NSWidth(r) * 0.04 yRadius:NSWidth(r) * 0.04] fill];
}
static void draw_pause(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line * 1.4);
    [p moveToPoint:at(r, 0.32, 0.12)];
    [p lineToPoint:at(r, 0.32, 0.88)];
    [p moveToPoint:at(r, 0.68, 0.12)];
    [p lineToPoint:at(r, 0.68, 0.88)];
    [p stroke];
}
static void draw_stop_fill(NSRect r, CGFloat line)
{
    [[NSBezierPath bezierPathWithRoundedRect:part(r, 0.12, 0.12, 0.76, 0.76) xRadius:NSWidth(r) * 0.1 yRadius:NSWidth(r) * 0.1] fill];
}
static void draw_stop(NSRect r, CGFloat line) { stroke_rounded(part(r, 0.12, 0.12, 0.76, 0.76), NSWidth(r) * 0.1, line); }
static void draw_forward_fill(NSRect r, CGFloat line)
{
    const CGFloat a[] = {0.04, 0.2, 0.5, 0.5, 0.04, 0.8}, b[] = {0.5, 0.2, 0.96, 0.5, 0.5, 0.8};
    fill_poly(r, 3, a);
    fill_poly(r, 3, b);
}
static void draw_backward_fill(NSRect r, CGFloat line)
{
    const CGFloat a[] = {0.96, 0.2, 0.5, 0.5, 0.96, 0.8}, b[] = {0.5, 0.2, 0.04, 0.5, 0.5, 0.8};
    fill_poly(r, 3, a);
    fill_poly(r, 3, b);
}
static void draw_film(NSRect r, CGFloat line)
{
    /* a strip of film: a frame with holes down both edges */
    NSRect box = part(r, 0.08, 0.04, 0.84, 0.92);
    stroke_rounded(box, NSWidth(r) * 0.08, line);
    NSBezierPath *p = stroke_path(line * 0.8);
    [p moveToPoint:at(r, 0.3, 0.06)];
    [p lineToPoint:at(r, 0.3, 0.94)];
    [p moveToPoint:at(r, 0.7, 0.06)];
    [p lineToPoint:at(r, 0.7, 0.94)];
    [p moveToPoint:at(r, 0.3, 0.5)];
    [p lineToPoint:at(r, 0.7, 0.5)];
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.27 + i * 0.23;
        [p moveToPoint:at(r, 0.1, y)];
        [p lineToPoint:at(r, 0.3, y)];
        [p moveToPoint:at(r, 0.7, y)];
        [p lineToPoint:at(r, 0.9, y)];
    }
    [p stroke];
}
static void photo_in(NSRect r, CGFloat line)
{
    stroke_rounded(part(r, 0.04, 0.16, 0.92, 0.7), NSWidth(r) * 0.1, line);
    const CGFloat hill[] = {0.1, 0.8, 0.38, 0.48, 0.58, 0.68, 0.7, 0.58, 0.9, 0.8};
    fill_poly(r, 5, hill);
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.62, 0.28, 0.14, 0.14)] fill];
}
static void draw_photo(NSRect r, CGFloat line) { photo_in(r, line); }
static void draw_photo_badge_plus(NSRect r, CGFloat line)
{
    photo_in(part(r, 0, 0.06, 0.8, 0.8), line);
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.56, 0.56, 0.44, 0.44)] fill];
    [[NSGraphicsContext currentContext] saveGraphicsState];
    [[NSGraphicsContext currentContext] setCompositingOperation:NSCompositingOperationClear];
    draw_plus(part(r, 0.64, 0.64, 0.28, 0.28), line * 0.9);
    [[NSGraphicsContext currentContext] restoreGraphicsState];
}
static void draw_photo_stack(NSRect r, CGFloat line)
{
    photo_in(part(r, 0, 0.12, 0.88, 0.88), line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.16, 0.14)];
    [p lineToPoint:at(r, 0.92, 0.14)];
    [p lineToPoint:at(r, 0.92, 0.66)];
    [p stroke];
}
static void draw_sliders(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    const CGFloat knob[3] = {0.66, 0.3, 0.55};
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.2 + i * 0.3;
        [p moveToPoint:at(r, 0.06, y)];
        [p lineToPoint:at(r, 0.94, y)];
    }
    [p stroke];
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.2 + i * 0.3, d = 0.2;
        [[NSBezierPath bezierPathWithOvalInRect:part(r, knob[i] - d / 2, y - d / 2, d, d)] fill];
    }
}
static void draw_eye(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.04, 0.5)];
    [p curveToPoint:at(r, 0.96, 0.5) controlPoint1:at(r, 0.3, 0.08) controlPoint2:at(r, 0.7, 0.08)];
    [p curveToPoint:at(r, 0.04, 0.5) controlPoint1:at(r, 0.7, 0.92) controlPoint2:at(r, 0.3, 0.92)];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.36, 0.36, 0.28, 0.28)] fill];
}
static void draw_viewfinder_text(NSRect r, CGFloat line)
{
    /* four corners, and lines of text inside */
    NSBezierPath *p = stroke_path(line);
    const CGFloat c[4][2] = {{0.06, 0.06}, {0.94, 0.06}, {0.94, 0.94}, {0.06, 0.94}};
    for (int i = 0; i < 4; i++) {
        CGFloat dx = c[i][0] < 0.5 ? 0.26 : -0.26, dy = c[i][1] < 0.5 ? 0.26 : -0.26;
        [p moveToPoint:at(r, c[i][0] + dx, c[i][1])];
        [p lineToPoint:at(r, c[i][0], c[i][1])];
        [p lineToPoint:at(r, c[i][0], c[i][1] + dy)];
    }
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.33 + i * 0.17;
        [p moveToPoint:at(r, 0.28, y)];
        [p lineToPoint:at(r, i == 2 ? 0.56 : 0.72, y)];
    }
    [p stroke];
}
static void draw_list_bullet(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.2 + i * 0.3, d = 0.14;
        [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.06, y - d / 2, d, d)] fill];
        [p moveToPoint:at(r, 0.34, y)];
        [p lineToPoint:at(r, 0.94, y)];
    }
    [p stroke];
}
static void draw_gear(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line * 1.6);
    for (int i = 0; i < 8; i++) {
        CGFloat a = i * M_PI / 4;
        [p moveToPoint:at(r, 0.5 + 0.3 * cos(a), 0.5 + 0.3 * sin(a))];
        [p lineToPoint:at(r, 0.5 + 0.44 * cos(a), 0.5 + 0.44 * sin(a))];
    }
    [p stroke];
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:part(r, 0.2, 0.2, 0.6, 0.6)];
    [ring setLineWidth:line];
    [ring stroke];
    NSBezierPath *hub = [NSBezierPath bezierPathWithOvalInRect:part(r, 0.38, 0.38, 0.24, 0.24)];
    [hub setLineWidth:line];
    [hub stroke];
}
static void draw_folder(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.06, 0.2)];
    [p lineToPoint:at(r, 0.38, 0.2)];
    [p lineToPoint:at(r, 0.46, 0.3)];
    [p lineToPoint:at(r, 0.94, 0.3)];
    [p lineToPoint:at(r, 0.94, 0.86)];
    [p lineToPoint:at(r, 0.06, 0.86)];
    [p closePath];
    [p moveToPoint:at(r, 0.06, 0.42)];
    [p lineToPoint:at(r, 0.94, 0.42)];
    [p stroke];
}
static void draw_doc(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.16, 0.04)];
    [p lineToPoint:at(r, 0.6, 0.04)];
    [p lineToPoint:at(r, 0.84, 0.28)];
    [p lineToPoint:at(r, 0.84, 0.96)];
    [p lineToPoint:at(r, 0.16, 0.96)];
    [p closePath];
    [p moveToPoint:at(r, 0.6, 0.04)];
    [p lineToPoint:at(r, 0.6, 0.28)];
    [p lineToPoint:at(r, 0.84, 0.28)];
    [p stroke];
}
static void draw_share(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.34, 0.4)];
    [p lineToPoint:at(r, 0.16, 0.4)];
    [p lineToPoint:at(r, 0.16, 0.96)];
    [p lineToPoint:at(r, 0.84, 0.96)];
    [p lineToPoint:at(r, 0.84, 0.4)];
    [p lineToPoint:at(r, 0.66, 0.4)];
    [p moveToPoint:at(r, 0.5, 0.64)];
    [p lineToPoint:at(r, 0.5, 0.04)];
    [p moveToPoint:at(r, 0.32, 0.2)];
    [p lineToPoint:at(r, 0.5, 0.04)];
    [p lineToPoint:at(r, 0.68, 0.2)];
    [p stroke];
}
static void draw_info_circle(NSRect r, CGFloat line)
{
    draw_circle(r, line);
    NSBezierPath *p = stroke_path(line * 1.2);
    [p moveToPoint:at(r, 0.5, 0.46)];
    [p lineToPoint:at(r, 0.5, 0.74)];
    [p stroke];
    CGFloat d = 0.1;
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.5 - d / 2, 0.27, d, d)] fill];
}
static void draw_arrow_clockwise(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.54) radius:NSWidth(r) * 0.36 startAngle:-60 endAngle:240 clockwise:NO];
    [p stroke];
    NSPoint tip = NSMakePoint(NSMidX(r) + NSWidth(r) * 0.36 * cos(-60 * M_PI / 180),
                              NSMinY(r) + NSHeight(r) * 0.54 + NSWidth(r) * 0.36 * sin(-60 * M_PI / 180));
    NSBezierPath *h = stroke_path(line);
    [h moveToPoint:NSMakePoint(tip.x - NSWidth(r) * 0.2, tip.y + NSHeight(r) * 0.02)];
    [h lineToPoint:tip];
    [h lineToPoint:NSMakePoint(tip.x + NSWidth(r) * 0.02, tip.y + NSHeight(r) * 0.22)];
    [h stroke];
}
static void draw_square_grid(NSRect r, CGFloat line)
{
    for (int i = 0; i < 4; i++)
        stroke_rounded(part(r, 0.06 + (i % 2) * 0.5, 0.06 + (i / 2) * 0.5, 0.38, 0.38), NSWidth(r) * 0.06, line);
}
static void draw_sidebar_left(NSRect r, CGFloat line)
{
    stroke_rounded(part(r, 0.04, 0.12, 0.92, 0.76), NSWidth(r) * 0.1, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.36, 0.14)];
    [p lineToPoint:at(r, 0.36, 0.86)];
    [p stroke];
}
static void draw_sidebar_right(NSRect r, CGFloat line)
{
    stroke_rounded(part(r, 0.04, 0.12, 0.92, 0.76), NSWidth(r) * 0.1, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.64, 0.14)];
    [p lineToPoint:at(r, 0.64, 0.86)];
    [p stroke];
}
/* a square inside a ring, and filled, a square cut out of a disc */
static void draw_stop_circle(NSRect r, CGFloat line)
{
    draw_circle(r, line);
    [[NSBezierPath bezierPathWithRoundedRect:part(r, 0.36, 0.36, 0.28, 0.28) xRadius:NSWidth(r) * 0.03
                                     yRadius:NSWidth(r) * 0.03] fill];
}
static void draw_stop_circle_fill(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:part(r, 0.06, 0.06, 0.88, 0.88)];
    [p appendBezierPath:[NSBezierPath bezierPathWithRect:part(r, 0.36, 0.36, 0.28, 0.28)]];
    p.windingRule = NSWindingRuleEvenOdd;
    [p fill];
}
static void draw_star(NSRect r, CGFloat line, BOOL fill)
{
    NSBezierPath *p = stroke_path(line);
    for (int i = 0; i < 10; i++) {
        CGFloat a = -M_PI / 2 + i * M_PI / 5, k = i % 2 ? 0.2 : 0.46;
        NSPoint q = at(r, 0.5 + k * cos(a), 0.54 + k * sin(a));
        if (i)
            [p lineToPoint:q];
        else
            [p moveToPoint:q];
    }
    [p closePath];
    if (fill)
        [p fill];
    else
        [p stroke];
}
static void draw_star_line(NSRect r, CGFloat line) { draw_star(r, line, NO); }
static void draw_star_fill(NSRect r, CGFloat line) { draw_star(r, line, YES); }
static void draw_house(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.04, 0.5)];
    [p lineToPoint:at(r, 0.5, 0.08)];
    [p lineToPoint:at(r, 0.96, 0.5)];
    [p moveToPoint:at(r, 0.18, 0.4)];
    [p lineToPoint:at(r, 0.18, 0.92)];
    [p lineToPoint:at(r, 0.82, 0.92)];
    [p lineToPoint:at(r, 0.82, 0.4)];
    [p stroke];
}
static void draw_person(NSRect r, CGFloat line)
{
    NSBezierPath *head = [NSBezierPath bezierPathWithOvalInRect:part(r, 0.32, 0.06, 0.36, 0.36)];
    [head setLineWidth:line];
    [head stroke];
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.1, 0.94)];
    [p curveToPoint:at(r, 0.9, 0.94) controlPoint1:at(r, 0.12, 0.48) controlPoint2:at(r, 0.88, 0.48)];
    [p closePath];
    [p stroke];
}
static void draw_bell(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.1, 0.78)];
    [p lineToPoint:at(r, 0.9, 0.78)];
    [p curveToPoint:at(r, 0.78, 0.4) controlPoint1:at(r, 0.8, 0.68) controlPoint2:at(r, 0.78, 0.6)];
    [p curveToPoint:at(r, 0.22, 0.4) controlPoint1:at(r, 0.78, 0.04) controlPoint2:at(r, 0.22, 0.04)];
    [p curveToPoint:at(r, 0.1, 0.78) controlPoint1:at(r, 0.22, 0.6) controlPoint2:at(r, 0.2, 0.68)];
    [p moveToPoint:at(r, 0.4, 0.9)];
    [p lineToPoint:at(r, 0.6, 0.9)];
    [p stroke];
}
static void draw_pencil(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.12, 0.88)];
    [p lineToPoint:at(r, 0.16, 0.66)];
    [p lineToPoint:at(r, 0.72, 0.1)];
    [p lineToPoint:at(r, 0.9, 0.28)];
    [p lineToPoint:at(r, 0.34, 0.84)];
    [p closePath];
    [p moveToPoint:at(r, 0.62, 0.2)];
    [p lineToPoint:at(r, 0.8, 0.38)];
    [p stroke];
}
static void draw_paperplane(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.06, 0.44)];
    [p lineToPoint:at(r, 0.94, 0.06)];
    [p lineToPoint:at(r, 0.56, 0.94)];
    [p lineToPoint:at(r, 0.44, 0.56)];
    [p closePath];
    [p moveToPoint:at(r, 0.44, 0.56)];
    [p lineToPoint:at(r, 0.94, 0.06)];
    [p stroke];
}

/* freemac 1.275: the symbols Transmission's toolbar, status bar and inspector ask for */
static NSBezierPath *disc(NSRect r)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, NSWidth(r) * 0.06, NSWidth(r) * 0.06)];
    p.windingRule = NSWindingRuleEvenOdd;
    return p;
}
static void draw_pause_circle_fill(NSRect r, CGFloat line)
{
    NSBezierPath *p = disc(r);
    [p appendBezierPathWithRect:part(r, 0.33, 0.3, 0.12, 0.4)];
    [p appendBezierPathWithRect:part(r, 0.55, 0.3, 0.12, 0.4)];
    [p fill];
}
static void draw_arrow_clockwise_circle_fill(NSRect r, CGFloat line)
{
    [disc(r) fill];
    [[NSColor whiteColor] set];
    NSRect in = NSInsetRect(r, NSWidth(r) * 0.24, NSWidth(r) * 0.24);
    draw_arrow_clockwise(in, fmax(1, line * 0.9));
}
static void draw_arrow_up_arrow_down(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.3, 0.92)];
    [p lineToPoint:at(r, 0.3, 0.08)];
    [p moveToPoint:at(r, 0.12, 0.26)];
    [p lineToPoint:at(r, 0.3, 0.08)];
    [p lineToPoint:at(r, 0.48, 0.26)];
    [p moveToPoint:at(r, 0.7, 0.08)];
    [p lineToPoint:at(r, 0.7, 0.92)];
    [p moveToPoint:at(r, 0.52, 0.74)];
    [p lineToPoint:at(r, 0.7, 0.92)];
    [p lineToPoint:at(r, 0.88, 0.74)];
    [p stroke];
}
static void draw_doc_badge_plus(NSRect r, CGFloat line)
{
    draw_doc(part(r, 0.0, 0.0, 0.84, 0.92), line);
    NSBezierPath *b = [NSBezierPath bezierPathWithOvalInRect:part(r, 0.5, 0.5, 0.5, 0.5)];
    [b fill];
    [[NSColor whiteColor] set];
    NSBezierPath *p = stroke_path(fmax(1, line * 0.9));
    [p moveToPoint:at(r, 0.75, 0.6)];
    [p lineToPoint:at(r, 0.75, 0.9)];
    [p moveToPoint:at(r, 0.6, 0.75)];
    [p lineToPoint:at(r, 0.9, 0.75)];
    [p stroke];
}
static void draw_doc_on_doc(NSRect r, CGFloat line)
{
    stroke_rounded(part(r, 0.06, 0.06, 0.58, 0.68), NSWidth(r) * 0.08, line);
    stroke_rounded(part(r, 0.36, 0.26, 0.58, 0.68), NSWidth(r) * 0.08, line);
}
static void draw_globe(NSRect r, CGFloat line)
{
    draw_circle(r, line);
    NSRect in = NSInsetRect(r, NSWidth(r) * 0.06, NSWidth(r) * 0.06);
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(in, NSWidth(in) * 0.27, 0)];
    [p setLineWidth:line];
    [p moveToPoint:at(r, 0.08, 0.5)];
    [p lineToPoint:at(r, 0.92, 0.5)];
    [p moveToPoint:at(r, 0.5, 0.06)];
    [p lineToPoint:at(r, 0.5, 0.94)];
    [p stroke];
}
static void draw_network(NSRect r, CGFloat line)
{
    /* three nodes joined to one */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.5, 0.22)];
    [p lineToPoint:at(r, 0.5, 0.5)];
    [p moveToPoint:at(r, 0.18, 0.78)];
    [p lineToPoint:at(r, 0.18, 0.62)];
    [p lineToPoint:at(r, 0.82, 0.62)];
    [p lineToPoint:at(r, 0.82, 0.78)];
    [p moveToPoint:at(r, 0.5, 0.5)];
    [p lineToPoint:at(r, 0.5, 0.78)];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.38, 0.04, 0.24, 0.24)] fill];
    for (int i = 0; i < 3; i++)
        [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.06 + i * 0.32, 0.72, 0.24, 0.24)] fill];
}
static void lock_body(NSRect r, CGFloat line, BOOL fill)
{
    NSBezierPath *shackle = stroke_path(line);
    [shackle moveToPoint:at(r, 0.3, 0.46)];
    [shackle lineToPoint:at(r, 0.3, 0.3)];
    [shackle curveToPoint:at(r, 0.7, 0.3) controlPoint1:at(r, 0.3, 0.02) controlPoint2:at(r, 0.7, 0.02)];
    [shackle lineToPoint:at(r, 0.7, 0.46)];
    [shackle stroke];
    NSRect body = part(r, 0.16, 0.44, 0.68, 0.52);
    if (fill)
        [[NSBezierPath bezierPathWithRoundedRect:body xRadius:NSWidth(r) * 0.08 yRadius:NSWidth(r) * 0.08] fill];
    else
        stroke_rounded(body, NSWidth(r) * 0.08, line);
}
static void draw_lock(NSRect r, CGFloat line) { lock_body(r, line, NO); }
static void draw_lock_fill(NSRect r, CGFloat line) { lock_body(r, line, YES); }
static void draw_person_2(NSRect r, CGFloat line)
{
    draw_person(part(r, 0.3, 0.06, 0.7, 0.88), line);
    draw_person(part(r, 0.0, 0.12, 0.56, 0.74), fmax(1, line * 0.85));
}
static void draw_speedometer(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.62) radius:NSWidth(r) * 0.42 startAngle:200 endAngle:340 clockwise:NO];
    [p moveToPoint:at(r, 0.5, 0.62)];
    [p lineToPoint:at(r, 0.72, 0.36)];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.42, 0.54, 0.16, 0.16)] fill];
}
static void draw_antenna(NSRect r, CGFloat line)
{
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.42, 0.42, 0.16, 0.16)] fill];
    NSBezierPath *p = stroke_path(line);
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.5) radius:NSWidth(r) * 0.22 startAngle:130 endAngle:230 clockwise:NO];
    [p stroke];
    p = stroke_path(line);
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.5) radius:NSWidth(r) * 0.4 startAngle:130 endAngle:230 clockwise:NO];
    [p stroke];
    p = stroke_path(line);
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.5) radius:NSWidth(r) * 0.22 startAngle:-50 endAngle:50 clockwise:NO];
    [p stroke];
    p = stroke_path(line);
    [p appendBezierPathWithArcWithCenter:at(r, 0.5, 0.5) radius:NSWidth(r) * 0.4 startAngle:-50 endAngle:50 clockwise:NO];
    [p stroke];
}
static void draw_tag(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.08, 0.1)];
    [p lineToPoint:at(r, 0.5, 0.1)];
    [p lineToPoint:at(r, 0.92, 0.52)];
    [p lineToPoint:at(r, 0.52, 0.92)];
    [p lineToPoint:at(r, 0.08, 0.5)];
    [p closePath];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.22, 0.24, 0.14, 0.14)] fill];
}
static void draw_key(NSRect r, CGFloat line)
{
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:part(r, 0.06, 0.3, 0.4, 0.4)];
    [ring setLineWidth:line];
    [ring stroke];
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.46, 0.5)];
    [p lineToPoint:at(r, 0.94, 0.5)];
    [p moveToPoint:at(r, 0.8, 0.5)];
    [p lineToPoint:at(r, 0.8, 0.7)];
    [p moveToPoint:at(r, 0.66, 0.5)];
    [p lineToPoint:at(r, 0.66, 0.66)];
    [p stroke];
}
static void draw_display(NSRect r, CGFloat line)
{
    stroke_rounded(part(r, 0.04, 0.1, 0.92, 0.62), NSWidth(r) * 0.06, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.5, 0.72)];
    [p lineToPoint:at(r, 0.5, 0.88)];
    [p moveToPoint:at(r, 0.3, 0.9)];
    [p lineToPoint:at(r, 0.7, 0.9)];
    [p stroke];
}
static void draw_cloud(NSRect r, CGFloat line)
{
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.24, 0.8)];
    [p curveToPoint:at(r, 0.26, 0.46) controlPoint1:at(r, 0.0, 0.8) controlPoint2:at(r, 0.02, 0.48)];
    [p curveToPoint:at(r, 0.7, 0.4) controlPoint1:at(r, 0.32, 0.12) controlPoint2:at(r, 0.66, 0.12)];
    [p curveToPoint:at(r, 0.76, 0.8) controlPoint1:at(r, 1.0, 0.4) controlPoint2:at(r, 1.0, 0.8)];
    [p closePath];
    [p stroke];
}
static void draw_square_grid_3x3_fill_square(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:part(r, 0.04, 0.04, 0.92, 0.92) xRadius:NSWidth(r) * 0.14 yRadius:NSWidth(r) * 0.14];
    p.windingRule = NSWindingRuleEvenOdd;
    for (int i = 0; i < 9; i++)
        [p appendBezierPathWithRect:part(r, 0.2 + (i % 3) * 0.22, 0.2 + (i / 3) * 0.22, 0.16, 0.16)];
    [p fill];
}
static void draw_nosign(NSRect r, CGFloat line)
{
    draw_circle(r, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.24, 0.24)];
    [p lineToPoint:at(r, 0.76, 0.76)];
    [p stroke];
}
/* freemac 1.367: Clipy's settings panes, Menu, Beta and Donate */
static void draw_filemenu_and_selection(NSRect r, CGFloat line)
{
    /* a menu: a box with a bar along its top, two lines of items, and the
     * chosen item filled in */
    stroke_rounded(part(r, 0.08, 0.1, 0.84, 0.8), NSHeight(r) * 0.1, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.1, 0.3)];
    [p lineToPoint:at(r, 0.9, 0.3)];
    [p moveToPoint:at(r, 0.24, 0.44)];
    [p lineToPoint:at(r, 0.62, 0.44)];
    [p moveToPoint:at(r, 0.24, 0.76)];
    [p lineToPoint:at(r, 0.56, 0.76)];
    [p stroke];
    [[NSBezierPath bezierPathWithRoundedRect:part(r, 0.18, 0.53, 0.64, 0.13) xRadius:NSHeight(r) * 0.04
                                     yRadius:NSHeight(r) * 0.04] fill];
}
static void test_tube(NSRect r, CGFloat x, CGFloat w, CGFloat top, CGFloat line)
{
    /* an upright tube open at the top, round at the bottom, half full */
    NSBezierPath *p = stroke_path(line);
    CGFloat bottom = 0.92 - w / 2;
    [p moveToPoint:at(r, x - w * 0.7, top)];
    [p lineToPoint:at(r, x + w * 0.7, top)];
    [p moveToPoint:at(r, x - w / 2, top)];
    [p lineToPoint:at(r, x - w / 2, bottom)];
    [p appendBezierPathWithArcWithCenter:at(r, x, bottom) radius:w / 2 * NSWidth(r) startAngle:180 endAngle:0 clockwise:YES];
    [p lineToPoint:at(r, x + w / 2, top)];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, x - w * 0.32, bottom - 0.02, w * 0.64, w * 0.64)] fill];
    [[NSBezierPath bezierPathWithRect:part(r, x - w * 0.32, (top + bottom) / 2 + 0.04, w * 0.64, bottom - (top + bottom) / 2 - 0.02)] fill];
}
static void draw_testtube_2(NSRect r, CGFloat line)
{
    test_tube(r, 0.32, 0.24, 0.1, line);
    test_tube(r, 0.68, 0.24, 0.22, line);
}
static void draw_cup_and_saucer(NSRect r, CGFloat line)
{
    /* a cup with a handle on the right, steam over it, on a saucer */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.12, 0.4)];
    [p lineToPoint:at(r, 0.7, 0.4)];
    [p curveToPoint:at(r, 0.41, 0.82) controlPoint1:at(r, 0.7, 0.7) controlPoint2:at(r, 0.6, 0.82)];
    [p curveToPoint:at(r, 0.12, 0.4) controlPoint1:at(r, 0.22, 0.82) controlPoint2:at(r, 0.12, 0.7)];
    [p moveToPoint:at(r, 0.69, 0.48)];
    [p curveToPoint:at(r, 0.66, 0.66) controlPoint1:at(r, 0.92, 0.46) controlPoint2:at(r, 0.9, 0.66)];
    [p moveToPoint:at(r, 0.04, 0.92)];
    [p lineToPoint:at(r, 0.86, 0.92)];
    [p moveToPoint:at(r, 0.32, 0.08)];
    [p curveToPoint:at(r, 0.32, 0.3) controlPoint1:at(r, 0.25, 0.15) controlPoint2:at(r, 0.39, 0.22)];
    [p moveToPoint:at(r, 0.5, 0.08)];
    [p curveToPoint:at(r, 0.5, 0.3) controlPoint1:at(r, 0.43, 0.15) controlPoint2:at(r, 0.57, 0.22)];
    [p stroke];
}
/* a name Ferry has no drawing for: a dashed rounded square, as a stand-in, rather than no image
   at all, since every name a real app asks for has a picture on a Mac */
/* freemac 1.398: SwiftBar's settings toolbar, Code Plugins, Shortcut Plugins and About */
static void draw_curlybraces(NSRect r, CGFloat line)
{
    /* { and }: each a curve in to a point at the middle and out again */
    NSBezierPath *p = stroke_path(line);
    for (int side = 0; side < 2; side++) {
        CGFloat s = side ? -1 : 1, c = side ? 1 : 0;   /* the right brace mirrors the left */
        CGFloat edge = c + s * 0.38, stem = c + s * 0.25, tip = c + s * 0.1;
        [p moveToPoint:at(r, edge, 0.1)];
        [p curveToPoint:at(r, stem, 0.24) controlPoint1:at(r, stem, 0.1) controlPoint2:at(r, stem, 0.16)];
        [p lineToPoint:at(r, stem, 0.4)];
        [p curveToPoint:at(r, tip, 0.5) controlPoint1:at(r, stem, 0.47) controlPoint2:at(r, tip + s * 0.06, 0.5)];
        [p curveToPoint:at(r, stem, 0.6) controlPoint1:at(r, tip + s * 0.06, 0.5) controlPoint2:at(r, stem, 0.53)];
        [p lineToPoint:at(r, stem, 0.76)];
        [p curveToPoint:at(r, edge, 0.9) controlPoint1:at(r, stem, 0.84) controlPoint2:at(r, stem, 0.9)];
    }
    [p stroke];
}
static void draw_flowchart(NSRect r, CGFloat line)
{
    /* one box above two, joined by lines that branch */
    CGFloat round = NSHeight(r) * 0.05;
    stroke_rounded(part(r, 0.27, 0.04, 0.46, 0.3), round, line);
    stroke_rounded(part(r, 0.02, 0.66, 0.4, 0.3), round, line);
    stroke_rounded(part(r, 0.58, 0.66, 0.4, 0.3), round, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.5, 0.34)];
    [p lineToPoint:at(r, 0.5, 0.5)];
    [p moveToPoint:at(r, 0.22, 0.66)];
    [p lineToPoint:at(r, 0.22, 0.5)];
    [p lineToPoint:at(r, 0.78, 0.5)];
    [p lineToPoint:at(r, 0.78, 0.66)];
    [p stroke];
}
static void draw_info(NSRect r, CGFloat line)
{
    /* a lower-case i with a foot: a dot over a stem */
    NSBezierPath *p = stroke_path(line * 1.2);
    [p moveToPoint:at(r, 0.4, 0.4)];
    [p lineToPoint:at(r, 0.53, 0.4)];
    [p lineToPoint:at(r, 0.53, 0.86)];
    [p moveToPoint:at(r, 0.38, 0.86)];
    [p lineToPoint:at(r, 0.66, 0.86)];
    [p stroke];
    CGFloat d = 0.14;
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.52 - d / 2, 0.1, d, d)] fill];
}
/* freemac 1.398: SwiftBar's help button */
static void draw_questionmark(NSRect r, CGFloat line)
{
    /* a hook over a short stem, and a dot */
    NSBezierPath *p = stroke_path(line * 1.2);
    CGFloat rad = NSWidth(r) * 0.17;
    NSPoint c = at(r, 0.5, 0.36);
    /* y runs down here, so the arc goes from the left round over the top */
    [p appendBezierPathWithArcWithCenter:c radius:rad startAngle:180 endAngle:450 clockwise:NO];
    [p lineToPoint:at(r, 0.5, 0.64)];
    [p stroke];
    CGFloat d = 0.11;
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.5 - d / 2, 0.74, d, d)] fill];
}
static void draw_questionmark_circle(NSRect r, CGFloat line)
{
    draw_circle(r, line);
    draw_questionmark(NSInsetRect(r, NSWidth(r) * 0.12, NSHeight(r) * 0.12), line);
}
/* freemac 1.283: Maccy's settings panes, Storage and Appearance */
static void draw_externaldrive(NSRect r, CGFloat line)
{
    /* a drive lying flat: a rounded box, a line across its front, a light */
    stroke_rounded(part(r, 0.06, 0.3, 0.88, 0.42), NSHeight(r) * 0.1, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.08, 0.52)];
    [p lineToPoint:at(r, 0.92, 0.52)];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.72, 0.58, 0.08, 0.08)] fill];
}
static void draw_paintpalette(NSRect r, CGFloat line)
{
    /* a palette: round, with a thumb hole, and four dabs of paint */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.62, 0.9)];
    [p curveToPoint:at(r, 0.06, 0.5) controlPoint1:at(r, 0.32, 0.94) controlPoint2:at(r, 0.06, 0.78)];
    [p curveToPoint:at(r, 0.5, 0.08) controlPoint1:at(r, 0.06, 0.24) controlPoint2:at(r, 0.26, 0.08)];
    [p curveToPoint:at(r, 0.94, 0.46) controlPoint1:at(r, 0.76, 0.08) controlPoint2:at(r, 0.94, 0.24)];
    [p curveToPoint:at(r, 0.74, 0.62) controlPoint1:at(r, 0.94, 0.6) controlPoint2:at(r, 0.84, 0.62)];
    [p curveToPoint:at(r, 0.62, 0.9) controlPoint1:at(r, 0.6, 0.62) controlPoint2:at(r, 0.56, 0.8)];
    [p stroke];
    const CGFloat dabs[4][2] = {{0.24, 0.5}, {0.34, 0.28}, {0.56, 0.22}, {0.74, 0.34}};
    for (int i = 0; i < 4; i++)
        [[NSBezierPath bezierPathWithOvalInRect:part(r, dabs[i][0] - 0.06, dabs[i][1] - 0.06, 0.12, 0.12)] fill];
}
/* freemac 1.285: Keka's preference panes, Appearance, Extensions and Love */
static void draw_paintbrush(NSRect r, CGFloat line)
{
    /* a brush on a slant: a handle up to the right, a ferrule, and the bristles' tip */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.9, 0.1)];
    [p lineToPoint:at(r, 0.48, 0.52)];
    [p stroke];
    NSBezierPath *tip = [NSBezierPath bezierPath];
    [tip moveToPoint:at(r, 0.4, 0.5)];
    [tip lineToPoint:at(r, 0.5, 0.6)];
    [tip curveToPoint:at(r, 0.06, 0.94) controlPoint1:at(r, 0.42, 0.86) controlPoint2:at(r, 0.2, 0.9)];
    [tip curveToPoint:at(r, 0.4, 0.5) controlPoint1:at(r, 0.14, 0.78) controlPoint2:at(r, 0.16, 0.56)];
    [tip closePath];
    [tip fill];
}
static void draw_puzzlepiece(NSRect r, CGFloat line)
{
    /* a piece with a knob on its top and on its right */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.1, 0.3)];
    [p lineToPoint:at(r, 0.35, 0.3)];
    [p appendBezierPathWithArcWithCenter:at(r, 0.45, 0.2) radius:NSWidth(r) * 0.13 startAngle:140 endAngle:400 clockwise:NO];
    [p lineToPoint:at(r, 0.8, 0.3)];
    [p lineToPoint:at(r, 0.8, 0.5)];
    [p appendBezierPathWithArcWithCenter:at(r, 0.9, 0.6) radius:NSWidth(r) * 0.12 startAngle:250 endAngle:110 clockwise:NO];
    [p lineToPoint:at(r, 0.8, 0.9)];
    [p lineToPoint:at(r, 0.1, 0.9)];
    [p closePath];
    [p stroke];
}
static NSBezierPath *heart_path(NSRect r)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:at(r, 0.5, 0.9)];
    [p curveToPoint:at(r, 0.04, 0.34) controlPoint1:at(r, 0.3, 0.72) controlPoint2:at(r, 0.04, 0.56)];
    [p curveToPoint:at(r, 0.5, 0.24) controlPoint1:at(r, 0.04, 0.06) controlPoint2:at(r, 0.4, 0.04)];
    [p curveToPoint:at(r, 0.96, 0.34) controlPoint1:at(r, 0.6, 0.04) controlPoint2:at(r, 0.96, 0.06)];
    [p curveToPoint:at(r, 0.5, 0.9) controlPoint1:at(r, 0.96, 0.56) controlPoint2:at(r, 0.7, 0.72)];
    [p closePath];
    return p;
}
static void draw_heart(NSRect r, CGFloat line)
{
    NSBezierPath *p = heart_path(r);
    [p setLineWidth:line];
    [p setLineJoinStyle:NSLineJoinStyleRound];
    [p stroke];
}
static void draw_heart_fill(NSRect r, CGFloat line) { [heart_path(r) fill]; }
/* freemac 1.317: symbols that Ice and Stats ask for */
static void arrowshape(NSRect r, CGFloat line, BOOL fill)
{
    /* a broad arrow pointing left: a triangle head and a square tail */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.06, 0.5)];
    [p lineToPoint:at(r, 0.48, 0.12)];
    [p lineToPoint:at(r, 0.48, 0.32)];
    [p lineToPoint:at(r, 0.94, 0.32)];
    [p lineToPoint:at(r, 0.94, 0.68)];
    [p lineToPoint:at(r, 0.48, 0.68)];
    [p lineToPoint:at(r, 0.48, 0.88)];
    [p closePath];
    if (fill)
        [p fill];
    [p stroke];
}
static void draw_arrowshape_left(NSRect r, CGFloat line) { arrowshape(r, line, NO); }
static void draw_arrowshape_left_fill(NSRect r, CGFloat line) { arrowshape(r, line, YES); }
static void draw_door(NSRect r, CGFloat line)
{
    /* a door in its frame, with a knob on the right */
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.08, 0.94)];
    [p lineToPoint:at(r, 0.92, 0.94)];
    [p stroke];
    stroke_rounded(part(r, 0.22, 0.06, 0.56, 0.88), NSWidth(r) * 0.04, line);
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.6, 0.48, 0.1, 0.1)] fill];
}
static void draw_sunglasses(NSRect r, CGFloat line)
{
    /* two dark lenses joined by a bridge */
    for (int i = 0; i < 2; i++) {
        NSBezierPath *lens = [NSBezierPath bezierPathWithRoundedRect:part(r, i ? 0.56 : 0.04, 0.34, 0.4, 0.34)
                                                             xRadius:NSWidth(r) * 0.12
                                                             yRadius:NSWidth(r) * 0.12];
        [lens fill];
    }
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.42, 0.42)];
    [p curveToPoint:at(r, 0.58, 0.42) controlPoint1:at(r, 0.46, 0.34) controlPoint2:at(r, 0.54, 0.34)];
    [p stroke];
}
static void draw_fanblades(NSRect r, CGFloat line)
{
    /* three blades, leaning the same way, around a hub */
    NSPoint c = at(r, 0.5, 0.5);
    CGFloat w = NSWidth(r);
    for (int i = 0; i < 3; i++) {
        NSAffineTransform *t = [NSAffineTransform transform];
        [t translateXBy:c.x yBy:c.y];
        [t rotateByDegrees:i * 120 + 20];
        NSBezierPath *b = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(-w * 0.13, -w * 0.47, w * 0.26, w * 0.42)];
        [b transformUsingAffineTransform:t];
        [b fill];
    }
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.38, 0.38, 0.24, 0.24)] fill];
}
static void draw_opticaldiscdrive(NSRect r, CGFloat line)
{
    /* a drive lying flat with a slot for the disc */
    stroke_rounded(part(r, 0.06, 0.28, 0.88, 0.44), NSHeight(r) * 0.08, line);
    NSBezierPath *p = stroke_path(line);
    [p moveToPoint:at(r, 0.22, 0.44)];
    [p lineToPoint:at(r, 0.78, 0.44)];
    [p stroke];
    [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.74, 0.56, 0.08, 0.08)] fill];
}
static void triangle_path(NSRect r, CGFloat line, BOOL filled)
{
    /* three points joined by dotted lines, as a triangle; each line stops
     * at the rim of the points it joins */
    const CGFloat pts[3][2] = {{0.5, 0.14}, {0.14, 0.84}, {0.86, 0.84}};
    const CGFloat rad = 0.11;
    NSBezierPath *p = stroke_path(line);
    for (int i = 0; i < 3; i++) {
        const CGFloat *a = pts[i], *b = pts[(i + 1) % 3];
        CGFloat dx = b[0] - a[0], dy = b[1] - a[1], len = hypot(dx, dy);
        CGFloat k = (rad + 0.08) / len;
        [p moveToPoint:at(r, a[0] + dx * k, a[1] + dy * k)];
        [p lineToPoint:at(r, b[0] - dx * k, b[1] - dy * k)];
    }
    const CGFloat dash[] = {line * 0.1, line * 2.2};
    [p setLineDash:dash count:2 phase:0];
    [p stroke];
    for (int i = 0; i < 3; i++) {
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:part(r, pts[i][0] - rad, pts[i][1] - rad, 2 * rad, 2 * rad)];
        if (filled) {
            [dot fill];
        } else {
            [dot setLineWidth:line];
            [dot stroke];
        }
    }
}
static void draw_point_3(NSRect r, CGFloat line) { triangle_path(r, line, NO); }
static void draw_point_3_filled(NSRect r, CGFloat line) { triangle_path(r, line, YES); }
static void draw_unknown_symbol(NSRect r, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:part(r, 0.1, 0.1, 0.8, 0.8) xRadius:NSWidth(r) * 0.14 yRadius:NSWidth(r) * 0.14];
    [p setLineWidth:line];
    const CGFloat dash[] = {line * 1.6, line * 1.4};
    [p setLineDash:dash count:2 phase:0];
    [p stroke];
}

static symbol_drawer symbol_drawer_lookup(NSString *name, BOOL variants)
{
    static NSDictionary *names;
    if (!names)
        names = [@{
            @"plus" : [NSValue valueWithPointer:(void *)draw_plus],
            @"minus" : [NSValue valueWithPointer:(void *)draw_minus],
            @"chevron.right" : [NSValue valueWithPointer:(void *)draw_chevron_right],
            @"chevron.forward" : [NSValue valueWithPointer:(void *)draw_chevron_right],
            @"chevron.left" : [NSValue valueWithPointer:(void *)draw_chevron_left],
            @"chevron.backward" : [NSValue valueWithPointer:(void *)draw_chevron_left],
            @"chevron.down" : [NSValue valueWithPointer:(void *)draw_chevron_down],
            @"chevron.up" : [NSValue valueWithPointer:(void *)draw_chevron_up],
            @"xmark" : [NSValue valueWithPointer:(void *)draw_xmark],
            @"checkmark" : [NSValue valueWithPointer:(void *)draw_checkmark],
            @"video" : [NSValue valueWithPointer:(void *)draw_video],
            @"video.fill" : [NSValue valueWithPointer:(void *)draw_video],
            @"delete.backward" : [NSValue valueWithPointer:(void *)draw_delete_backward],
            @"delete.left" : [NSValue valueWithPointer:(void *)draw_delete_backward],
            @"trash" : [NSValue valueWithPointer:(void *)draw_trash],
            @"circle" : [NSValue valueWithPointer:(void *)draw_circle],
            @"circle.fill" : [NSValue valueWithPointer:(void *)draw_circle_fill],
            @"circlebadge" : [NSValue valueWithPointer:(void *)draw_circlebadge],
            @"circlebadge.fill" : [NSValue valueWithPointer:(void *)draw_circlebadge_fill],
            @"circlebadge.2" : [NSValue valueWithPointer:(void *)draw_circlebadge_2_fill],
            @"circlebadge.2.fill" : [NSValue valueWithPointer:(void *)draw_circlebadge_2_fill],
            @"flag" : [NSValue valueWithPointer:(void *)draw_flag],
            @"flag.fill" : [NSValue valueWithPointer:(void *)draw_flag_fill],
            @"paperclip" : [NSValue valueWithPointer:(void *)draw_paperclip],
            @"ellipsis" : [NSValue valueWithPointer:(void *)draw_ellipsis],
            @"magnifyingglass" : [NSValue valueWithPointer:(void *)draw_magnifier],
            @"play" : [NSValue valueWithPointer:(void *)draw_play],
            @"play.fill" : [NSValue valueWithPointer:(void *)draw_play_fill],
            @"pause" : [NSValue valueWithPointer:(void *)draw_pause],
            @"pause.fill" : [NSValue valueWithPointer:(void *)draw_pause_fill],
            @"stop" : [NSValue valueWithPointer:(void *)draw_stop],
            @"stop.fill" : [NSValue valueWithPointer:(void *)draw_stop_fill],
            @"forward.fill" : [NSValue valueWithPointer:(void *)draw_forward_fill],
            @"backward.fill" : [NSValue valueWithPointer:(void *)draw_backward_fill],
            @"film" : [NSValue valueWithPointer:(void *)draw_film],
            @"photo" : [NSValue valueWithPointer:(void *)draw_photo],
            @"photo.badge.plus" : [NSValue valueWithPointer:(void *)draw_photo_badge_plus],
            @"photo.stack" : [NSValue valueWithPointer:(void *)draw_photo_stack],
            @"photo.on.rectangle" : [NSValue valueWithPointer:(void *)draw_photo_stack],
            @"slider.horizontal.3" : [NSValue valueWithPointer:(void *)draw_sliders],
            @"eye" : [NSValue valueWithPointer:(void *)draw_eye],
            @"text.viewfinder" : [NSValue valueWithPointer:(void *)draw_viewfinder_text],
            @"list.bullet" : [NSValue valueWithPointer:(void *)draw_list_bullet],
            @"gearshape" : [NSValue valueWithPointer:(void *)draw_gear],
            @"gear" : [NSValue valueWithPointer:(void *)draw_gear],
            @"curlybraces" : [NSValue valueWithPointer:(void *)draw_curlybraces],
            @"flowchart" : [NSValue valueWithPointer:(void *)draw_flowchart],
            @"info" : [NSValue valueWithPointer:(void *)draw_info],
            @"questionmark" : [NSValue valueWithPointer:(void *)draw_questionmark],
            @"questionmark.circle" : [NSValue valueWithPointer:(void *)draw_questionmark_circle],
            @"folder" : [NSValue valueWithPointer:(void *)draw_folder],
            @"doc" : [NSValue valueWithPointer:(void *)draw_doc],
            @"square.and.arrow.up" : [NSValue valueWithPointer:(void *)draw_share],
            @"info.circle" : [NSValue valueWithPointer:(void *)draw_info_circle],
            @"arrow.clockwise" : [NSValue valueWithPointer:(void *)draw_arrow_clockwise],
            @"square.grid.2x2" : [NSValue valueWithPointer:(void *)draw_square_grid],
            @"sidebar.left" : [NSValue valueWithPointer:(void *)draw_sidebar_left],
            @"sidebar.right" : [NSValue valueWithPointer:(void *)draw_sidebar_right],
            @"stop.circle" : [NSValue valueWithPointer:(void *)draw_stop_circle],
            @"stop.circle.fill" : [NSValue valueWithPointer:(void *)draw_stop_circle_fill],
            @"star" : [NSValue valueWithPointer:(void *)draw_star_line],
            @"star.fill" : [NSValue valueWithPointer:(void *)draw_star_fill],
            @"house" : [NSValue valueWithPointer:(void *)draw_house],
            @"person" : [NSValue valueWithPointer:(void *)draw_person],
            @"bell" : [NSValue valueWithPointer:(void *)draw_bell],
            @"pencil" : [NSValue valueWithPointer:(void *)draw_pencil],
            @"square.and.pencil" : [NSValue valueWithPointer:(void *)draw_pencil],
            @"paperplane" : [NSValue valueWithPointer:(void *)draw_paperplane],
            @"pause.circle.fill" : [NSValue valueWithPointer:(void *)draw_pause_circle_fill],
            @"arrow.clockwise.circle.fill" : [NSValue valueWithPointer:(void *)draw_arrow_clockwise_circle_fill],
            @"arrow.up.arrow.down" : [NSValue valueWithPointer:(void *)draw_arrow_up_arrow_down],
            @"doc.badge.plus" : [NSValue valueWithPointer:(void *)draw_doc_badge_plus],
            @"doc.on.doc" : [NSValue valueWithPointer:(void *)draw_doc_on_doc],
            @"globe" : [NSValue valueWithPointer:(void *)draw_globe],
            @"network" : [NSValue valueWithPointer:(void *)draw_network],
            @"lock" : [NSValue valueWithPointer:(void *)draw_lock],
            @"lock.fill" : [NSValue valueWithPointer:(void *)draw_lock_fill],
            @"person.2" : [NSValue valueWithPointer:(void *)draw_person_2],
            @"speedometer" : [NSValue valueWithPointer:(void *)draw_speedometer],
            @"antenna.radiowaves.left.and.right" : [NSValue valueWithPointer:(void *)draw_antenna],
            @"tag" : [NSValue valueWithPointer:(void *)draw_tag],
            @"nosign" : [NSValue valueWithPointer:(void *)draw_nosign],
            @"filemenu.and.selection" : [NSValue valueWithPointer:(void *)draw_filemenu_and_selection],
            @"testtube.2" : [NSValue valueWithPointer:(void *)draw_testtube_2],
            @"cup.and.saucer" : [NSValue valueWithPointer:(void *)draw_cup_and_saucer],
            @"cup.and.saucer.fill" : [NSValue valueWithPointer:(void *)draw_cup_and_saucer],
            @"externaldrive" : [NSValue valueWithPointer:(void *)draw_externaldrive],
            @"paintpalette" : [NSValue valueWithPointer:(void *)draw_paintpalette],
            @"key" : [NSValue valueWithPointer:(void *)draw_key],
            @"paintbrush" : [NSValue valueWithPointer:(void *)draw_paintbrush],
            @"paintbrush.fill" : [NSValue valueWithPointer:(void *)draw_paintbrush],
            @"puzzlepiece.extension" : [NSValue valueWithPointer:(void *)draw_puzzlepiece],
            @"puzzlepiece" : [NSValue valueWithPointer:(void *)draw_puzzlepiece],
            @"heart" : [NSValue valueWithPointer:(void *)draw_heart],
            @"heart.fill" : [NSValue valueWithPointer:(void *)draw_heart_fill],
            @"display" : [NSValue valueWithPointer:(void *)draw_display],
            @"cloud" : [NSValue valueWithPointer:(void *)draw_cloud],
            @"square.grid.3x3.fill.square" : [NSValue valueWithPointer:(void *)draw_square_grid_3x3_fill_square],
            @"arrowshape.left" : [NSValue valueWithPointer:(void *)draw_arrowshape_left],
            @"arrowshape.left.fill" : [NSValue valueWithPointer:(void *)draw_arrowshape_left_fill],
            @"door" : [NSValue valueWithPointer:(void *)draw_door],
            @"sunglasses" : [NSValue valueWithPointer:(void *)draw_sunglasses],
            @"fanblades" : [NSValue valueWithPointer:(void *)draw_fanblades],
            @"opticaldiscdrive" : [NSValue valueWithPointer:(void *)draw_opticaldiscdrive],
            @"point.3.connected.trianglepath.dotted" : [NSValue valueWithPointer:(void *)draw_point_3],
            @"point.3.filled.connected.trianglepath.dotted" : [NSValue valueWithPointer:(void *)draw_point_3_filled],
        } retain];
    symbol_drawer d = (symbol_drawer)[[names objectForKey:name] pointerValue];
    if (!variants)
        return d;
    /* a variant Ferry has no drawing of ("gearshape.2", "pin.fill",
     * "bell.badge") is drawn as the symbol it is a variant of, as close as
     * Ferry gets, rather than as a stand-in (freemac 1.283) */
    NSString *base = name;
    while (!d) {
        NSRange dot = [base rangeOfString:@"." options:NSBackwardsSearch];
        if (dot.location == NSNotFound || dot.location == 0)
            break;
        base = [base substringToIndex:dot.location];
        d = (symbol_drawer)[[names objectForKey:base] pointerValue];
    }
    return d;
}

static symbol_drawer symbol_drawer_exact(NSString *name) { return symbol_drawer_lookup(name, NO); }
static symbol_drawer symbol_drawer_for(NSString *name) { return symbol_drawer_lookup(name, YES); }

/* ---- symbols from the desktop's icon theme (freemac 1.289) ----------------------------
 *
 * A symbol Ferry has no drawing of is drawn from the freedesktop icon
 * theme's symbolic icon for the same idea, where there is one: Adwaita's,
 * which freemac installs, as a one-colour shape that takes the symbol's
 * colour as Ferry's own drawings do. The names below pair a symbol's name
 * (its meaning, as Apple's documentation lists symbols by) with the theme's
 * icon name; no picture is copied. */
static const char *const themed_symbols[][2] = {
    {"sun.max", "weather-clear"}, {"sun.min", "display-brightness"}, {"sun.horizon", "daytime-sunrise"},
    {"sunrise", "daytime-sunrise"}, {"sunset", "daytime-sunset"}, {"moon", "weather-clear-night"},
    {"moon.stars", "weather-clear-night"}, {"cloud.sun", "weather-few-clouds"}, {"cloud.moon", "weather-few-clouds-night"},
    {"cloud.rain", "weather-showers"}, {"cloud.drizzle", "weather-showers-scattered"}, {"cloud.bolt", "weather-storm"},
    {"cloud.snow", "weather-snow"}, {"snowflake", "weather-snow"}, {"cloud.fog", "weather-fog"}, {"wind", "weather-windy"},
    {"tornado", "weather-tornado"}, {"safari", "web-browser"}, {"compass.drawing", "web-browser"},
    {"line.horizontal.3.decrease", "view-sort-descending"}, {"line.3.horizontal.decrease", "view-sort-descending"},
    {"arrow.up.arrow.down", "view-sort-ascending"}, {"largecircle.fill.circle", "radio-checked"},
    {"circle.inset.filled", "radio-checked"}, {"checkmark.circle", "emblem-ok"}, {"checkmark.seal", "emblem-ok"},
    {"checkmark.square", "checkbox-checked"}, {"minus.square", "checkbox-mixed"}, {"trash", "user-trash"},
    {"magnifyingglass", "system-search"}, {"plus.magnifyingglass", "zoom-in"}, {"minus.magnifyingglass", "zoom-out"},
    {"1.magnifyingglass", "zoom-original"}, {"text.magnifyingglass", "edit-find-replace"},
    {"xmark", "window-close"}, {"xmark.octagon", "process-stop"}, {"exclamationmark.octagon", "dialog-error"},
    {"exclamationmark.triangle", "dialog-warning"}, {"exclamationmark.circle", "dialog-warning"},
    {"questionmark.circle", "dialog-question"}, {"questionmark", "dialog-question"}, {"lifepreserver", "help-browser"},
    {"arrow.counterclockwise", "object-rotate-left"}, {"rotate.left", "object-rotate-left"},
    {"rotate.right", "object-rotate-right"}, {"arrow.uturn.backward", "edit-undo"}, {"arrow.uturn.left", "edit-undo"},
    {"arrow.uturn.forward", "edit-redo"}, {"arrow.uturn.right", "edit-redo"},
    {"arrow.triangle.2.circlepath", "emblem-synchronizing"}, {"arrow.2.circlepath", "emblem-synchronizing"},
    {"arrow.triangle.turn.up.right.diamond", "go-jump"}, {"arrow.up.right.square", "send-to"},
    {"arrow.up.forward.square", "send-to"}, {"arrow.up.right", "send-to"}, {"arrow.up.forward", "send-to"},
    {"arrow.up.forward.app", "send-to"}, {"arrow.up.to.line", "go-top"}, {"arrow.down.to.line", "go-bottom"},
    {"arrow.left", "go-previous"}, {"arrow.backward", "go-previous"}, {"arrow.right", "go-next"},
    {"arrow.forward", "go-next"}, {"arrow.up", "go-up"}, {"arrow.down", "go-down"},
    {"arrow.left.to.line", "go-first"}, {"arrow.right.to.line", "go-last"}, {"arrow.down.circle", "folder-download"},
    {"tray.and.arrow.down", "folder-download"}, {"square.and.arrow.down", "document-save"},
    {"square.and.arrow.down.on.square", "document-save-as"}, {"square.and.arrow.up.on.square", "send-to"},
    {"arrow.up.left.and.arrow.down.right", "view-fullscreen"}, {"arrow.down.right.and.arrow.up.left", "view-restore"},
    {"arrow.up.backward.and.arrow.down.forward", "view-fullscreen"},
    {"arrow.down.forward.and.arrow.up.backward", "view-restore"}, {"doc.text", "text-x-generic"},
    {"doc.plaintext", "text-x-generic"}, {"doc.richtext", "format-text-rich"}, {"doc.on.clipboard", "edit-paste"},
    {"clipboard", "edit-paste"}, {"list.clipboard", "edit-paste"}, {"scissors", "edit-cut"},
    {"document.on.document", "edit-copy"}, {"plus.square.on.square", "edit-copy"}, {"doc.zipper", "package-x-generic"},
    {"archivebox", "package-x-generic"}, {"shippingbox", "package-x-generic"}, {"cube", "package-x-generic"},
    {"printer", "printer"}, {"photo", "image-x-generic"}, {"photo.on.rectangle", "insert-image"},
    {"camera", "camera-photo"}, {"video", "camera-video"}, {"video.slash", "camera-disabled"},
    {"web.camera", "camera-web"}, {"mic", "audio-input-microphone"}, {"mic.slash", "microphone-disabled"},
    {"speaker", "audio-volume-low"}, {"speaker.wave.1", "audio-volume-low"}, {"speaker.wave.2", "audio-volume-medium"},
    {"speaker.wave.3", "audio-volume-high"}, {"speaker.slash", "audio-volume-muted"},
    {"speaker.zzz", "audio-volume-muted"}, {"hifispeaker", "audio-speakers"}, {"headphones", "audio-headphones"},
    {"airpods", "audio-headphones"}, {"play", "media-playback-start"}, {"pause", "media-playback-pause"},
    {"playpause", "media-playback-start"}, {"stop", "media-playback-stop"}, {"backward", "media-seek-backward"},
    {"forward", "media-seek-forward"}, {"backward.end", "media-skip-backward"}, {"forward.end", "media-skip-forward"},
    {"backward.frame", "media-skip-backward"}, {"forward.frame", "media-skip-forward"},
    {"record.circle", "media-record"}, {"shuffle", "media-playlist-shuffle"}, {"repeat.1", "media-playlist-repeat-song"},
    {"repeat", "media-playlist-repeat"}, {"eject", "media-eject"}, {"music.note", "audio-x-generic"},
    {"music.note.list", "audio-x-generic"}, {"waveform", "audio-x-generic"}, {"film", "video-x-generic"},
    {"captions.bubble", "media-view-subtitles"}, {"tv", "tv"}, {"keyboard", "input-keyboard"},
    {"computermouse", "input-mouse"}, {"gamecontroller", "input-gaming"}, {"desktopcomputer", "computer"},
    {"laptopcomputer", "computer"}, {"pc", "computer"}, {"macmini", "computer"}, {"iphone", "phone"},
    {"ipad", "tablet"}, {"display.2", "video-joined-displays"}, {"rectangle.on.rectangle", "view-mirror"},
    {"wifi.slash", "network-wireless-offline"}, {"wifi.exclamationmark", "network-wireless-no-route"},
    {"wifi", "network-wireless"}, {"cable.connector", "network-wired"}, {"bolt.horizontal", "network-wired"},
    {"server.rack", "network-server"}, {"xserve", "network-server"}, {"bolt", "thunderbolt"},
    {"battery.100", "battery-full"}, {"battery.100.bolt", "battery-full-charging"}, {"battery.75", "battery-good"},
    {"battery.50", "battery-good"}, {"battery.25", "battery-low"}, {"battery.0", "battery-empty"},
    {"power", "system-shutdown"}, {"poweroff", "system-shutdown"}, {"restart", "system-reboot"},
    {"bell.slash", "notifications-disabled"}, {"person.crop.circle", "avatar-default"},
    {"person.circle", "avatar-default"}, {"person.3", "system-users"}, {"person.badge.plus", "contact-new"},
    {"person.crop.rectangle", "x-office-address-book"}, {"envelope.open", "mail-read"}, {"envelope", "mail-unread"},
    {"paperclip", "mail-attachment"}, {"arrowshape.turn.up.left", "mail-reply-sender"},
    {"arrowshape.turn.up.left.2", "mail-reply-all"}, {"arrowshape.turn.up.right", "mail-forward"},
    {"link", "insert-link"}, {"bookmark", "user-bookmarks"}, {"book", "accessories-dictionary"},
    {"books.vertical", "accessories-dictionary"}, {"calendar", "x-office-calendar"},
    {"calendar.badge.plus", "appointment-new"}, {"clock", "preferences-system-time"},
    {"timer", "preferences-system-time"}, {"stopwatch", "preferences-system-time"}, {"alarm", "alarm"},
    {"hourglass", "content-loading"}, {"ellipsis", "view-more-horizontal"}, {"ellipsis.circle", "view-more-horizontal"},
    {"line.3.horizontal", "open-menu"}, {"list.number", "view-list-ordered"}, {"list.dash", "view-list"},
    {"list.bullet.rectangle", "view-list"}, {"checklist", "view-list-bullet"}, {"text.alignleft", "format-justify-left"},
    {"text.aligncenter", "format-justify-center"}, {"text.alignright", "format-justify-right"},
    {"text.justify", "format-justify-fill"}, {"bold", "format-text-bold"}, {"italic", "format-text-italic"},
    {"underline", "format-text-underline"}, {"strikethrough", "format-text-strikethrough"},
    {"increase.indent", "format-indent-more"}, {"decrease.indent", "format-indent-less"},
    {"text.badge.plus", "insert-text"}, {"textformat.size", "preferences-desktop-font"},
    {"textformat.abc", "tools-check-spelling"}, {"textformat", "font-x-generic"}, {"textbox", "insert-text"},
    {"character.textbox", "accessories-character-map"}, {"character", "accessories-character-map"},
    {"note.text", "text-editor"}, {"pencil.tip", "document-edit"}, {"terminal", "utilities-terminal"},
    {"apple.terminal", "utilities-terminal"}, {"chevron.left.forwardslash.chevron.right", "text-x-generic"},
    {"wrench.and.screwdriver", "applications-engineering"}, {"wrench", "applications-engineering"},
    {"hammer", "applications-engineering"}, {"internaldrive", "drive-harddisk"}, {"opticaldisc", "media-optical"},
    {"sdcard", "media-flash"}, {"folder.badge.plus", "folder-new"}, {"folder.badge.gearshape", "folder-templates"},
    {"macwindow.badge.plus", "window-new"}, {"macwindow", "window-restore"}, {"uiwindow.split.2x1", "view-dual"},
    {"rectangle.split.2x1", "view-dual"}, {"rectangle.split.1x2", "view-dual"}, {"square.split.2x1", "view-dual"},
    {"rectangle.grid.2x2", "view-grid"}, {"square.grid.3x2", "view-app-grid"}, {"rectangle.stack", "view-paged"},
    {"square.stack", "view-paged"}, {"plus.rectangle.on.rectangle", "tab-new"}, {"sidebar.squares.left", "sidebar-show"},
    {"scale.3d", "view-grid"}, {"arrow.2.squarepath", "media-playlist-repeat"}, {"pin", "view-pin"}, {"eye.slash", "view-conceal"}, {"lock.open", "changes-allow"},
    {"lock.shield", "security-high"}, {"checkmark.shield", "security-high"}, {"shield", "security-medium"},
    {"exclamationmark.shield", "security-low"}, {"hand.raised", "action-unavailable"},
    {"slider.horizontal.3", "preferences-other"}, {"slider.horizontal.below.rectangle", "preferences-other"},
    {"location", "find-location"}, {"mappin", "mark-location"}, {"mappin.and.ellipse", "mark-location"},
    {"map", "mark-location"}, {"airplane", "airplane-mode"}, {"star.leadinghalf.filled", "semi-starred"},
    {"star.slash", "non-starred"}, {"newspaper", "application-rss+xml"}, {"dot.radiowaves.up.forward", "application-rss+xml"},
    {"dot.radiowaves.left.and.right", "radio"}, {"app.badge", "software-update-available"},
    {"arrow.down.app", "system-software-install"}, {"app", "application-x-executable"},
    {"square.dashed", "edit-select"}, {"selection.pin.in.out", "edit-select"}, {"crop", "edit-select"},
    {"flip.horizontal", "object-flip-horizontal"}, {"eyedropper", "color-select"},
    {"bubble.left", "chat-message-new"}, {"bubble.right", "chat-message-new"}, {"message", "chat-message-new"},
    {"phone", "call-start"}, {"phone.down", "call-stop"}, {"accessibility", "preferences-desktop-accessibility"},
    {"figure.stand", "preferences-desktop-accessibility"}, {"globe.americas", "preferences-desktop-locale"},
    {"command", "preferences-desktop-keyboard-shortcuts"}, {"square.and.arrow.up.circle", "send-to"},
    {"cpu", "preferences-system-details"}, {"memorychip", "preferences-system-details"},
    {"chart.bar", "x-office-spreadsheet"}, {"tablecells", "x-office-spreadsheet"},
    {"rectangle.on.rectangle.angled", "x-office-presentation"}, {"scribble", "x-office-drawing"},
    {"lightbulb", "dialog-information"}, {"sparkles", "starred"}, {"gift", "emblem-favorite"},
    {"face.smiling", "face-smile"}, {"flag", "mail-mark-important"}, {"tag.slash", "edit-clear"},
    {"delete.left", "edit-clear"}, {"delete.backward", "edit-clear"}, {"clear", "edit-clear-all"},
    /* the names Qt 6 gives its themed icons (freemac 1.378, TeXstudio) */
    {"document.on.clipboard", "edit-paste"}, {"document.on.document", "edit-copy"},
    {"arrowshape.down", "go-down"}, {"arrowshape.up", "go-up"}, {"arrowshape.right", "go-next"},
    {"arrowshape.up.circle", "software-update-available"}, {"exclamationmark.transmission", "software-update-urgent"},
    {"arrow.trianglehead.2.clockwise.rotate.90", "mail-send-receive"}, {"atom", "applications-science"},
    {"battery.100percent", "battery-full"}, {"battery.25percent", "battery-low"},
    {"exclamationmark.arrow.triangle.2.circlepath", "dialog-warning"}, {"exclamationmark.bubble", "dialog-error"},
    {"exclamationmark.bubble.circle", "emblem-important"}, {"flipphone", "phone"}, {"icloud", "network-idle"},
    {"icloud.and.arrow.down", "network-receive"}, {"icloud.and.arrow.up", "network-transmit"},
    {"icloud.slash", "network-offline"}, {"xmark.icloud", "network-error"},
    {"arrow.trianglehead.2.clockwise.rotate.90.icloud", "network-transmit-receive"},
    {"info.circle.text.page", "document-properties"}, {"iphone.and.ipod", "phone"}, {"ipod", "multimedia-player"},
    {"mediastick", "media-flash"}, {"menubar.dock.rectangle", "user-desktop"}, {"recordingtape", "media-tape"},
    {"rectangle.landscape.rotate", "object-flip-horizontal"}, {"rectangle.portrait.rotate", "object-flip-vertical"},
    {"repet", "media-playlist-repeat"}, {"richtext.page", "document-print-preview"}, {"scanner", "scanner"},
    {"square.arrowtriangle.4.outward", "zoom-fit-best"}, {"text.page", "document-page-setup"},
    {"text.page.badge.magnifyingglass", "edit-find"}, {"theatermask.and.paintbrush", "applications-graphics"},
    {"tropicalstorm", "weather-storm"}, {"widget.small.badge.plus", "insert-object"},
};

static NSString *themed_symbol_icon(NSString *name)
{
    static NSDictionary *icons;
    if (!icons) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (size_t i = 0; i < sizeof themed_symbols / sizeof themed_symbols[0]; i++)
            [d setObject:@(themed_symbols[i][1]) forKey:@(themed_symbols[i][0])];
        icons = [d copy];
    }
    return [icons objectForKey:name];
}

/* The theme's icon for a symbol, by its name, the name without ".fill",
 * then shorter names ("speaker.wave.2.circle.fill" finds "speaker.wave.2"):
 * an image of black with the icon's shape as its alpha, drawn at 64
 * pixels; nil where the theme has none. */
static NSImage *themed_symbol_locked(NSString *name);
static NSImage *themed_symbol(NSString *name)
{
    AIconThemeLock();    /* its cache and theme, from any thread (1.299) */
    NSImage *image = [[themed_symbol_locked(name) retain] autorelease];
    AIconThemeUnlock();
    return image;
}
static NSImage *themed_symbol_locked(NSString *name)
{
    static NSMutableDictionary *cache;
    static GtkIconTheme *theme;
    if (!cache)
        cache = [[NSMutableDictionary alloc] init];
    id hit = [cache objectForKey:name];
    if (hit)
        return hit == [NSNull null] ? nil : hit;
    NSString *icon = themed_symbol_icon(name);
    NSMutableArray *parts = [[[name componentsSeparatedByString:@"."] mutableCopy] autorelease];
    [parts removeObject:@"fill"];
    while ([parts count] && !icon) {
        icon = themed_symbol_icon([parts componentsJoinedByString:@"."]);
        [parts removeLastObject];
    }
    NSImage *image = nil;
    if (icon) {
        if (!theme) {
            theme = gtk_icon_theme_new();
            if (theme)
                gtk_icon_theme_set_custom_theme(theme, "Adwaita");
        }
        NSString *file = [icon stringByAppendingString:@"-symbolic"];
        GError *error = NULL;
        GdkPixbuf *pb = theme && gtk_icon_theme_has_icon(theme, [file UTF8String])
                            ? gtk_icon_theme_load_icon(theme, [file UTF8String], 64, GTK_ICON_LOOKUP_FORCE_SIZE, &error)
                            : NULL;
        if (error)
            g_error_free(error);
        if (pb && gdk_pixbuf_get_has_alpha(pb) && gdk_pixbuf_get_n_channels(pb) == 4) {
            int w = gdk_pixbuf_get_width(pb), h = gdk_pixbuf_get_height(pb), stride = gdk_pixbuf_get_rowstride(pb);
            const unsigned char *src = gdk_pixbuf_get_pixels(pb);
            NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
                                                                          bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                               isPlanar:NO
                                                                         colorSpaceName:NSDeviceRGBColorSpace
                                                                            bytesPerRow:w * 4
                                                                           bitsPerPixel:32] autorelease];
            unsigned char *dst = [rep bitmapData];
            if (dst) {
                for (int y = 0; y < h; y++)
                    for (int x = 0; x < w; x++) {
                        unsigned char *o = dst + (size_t)y * w * 4 + x * 4;
                        o[0] = o[1] = o[2] = 0;   /* black, premultiplied */
                        o[3] = src[(size_t)y * stride + x * 4 + 3];
                    }
                [rep setSize:NSMakeSize(w / 4.0, h / 4.0)];
                image = [[[NSImage alloc] initWithSize:NSMakeSize(w / 4.0, h / 4.0)] autorelease];
                [image addRepresentation:rep];
            }
        }
        if (pb)
            g_object_unref(pb);
    }
    [cache setObject:image ?: (id)[NSNull null] forKey:name];
    return image;
}

/* Draws a theme icon in the rectangle, in the colour set: the icon's shape
 * filled with that colour. */
static void draw_themed(NSImage *icon, NSRect r)
{
    [NSGraphicsContext saveGraphicsState];
    /* the symbol's own drawing is flipped, and the icon keeps its way up
     * in it (freemac 1.424: arrow.up was drawn pointing down) */
    [icon drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1
          respectFlipped:YES hints:nil];
    NSRectFillUsingOperation(r, NSCompositingOperationSourceAtop);
    [NSGraphicsContext restoreGraphicsState];
}

/* Mac symbols named without a dot. Ferry keeps a picture, its dashed box
 * where it has no drawing, for each of these; another dotless name it
 * has no picture of is taken for no symbol, and gives nil. */
static BOOL symbol_dotless_known(NSString *name)
{
    static NSSet *names;
    if (!names)
        names = [[NSSet alloc] initWithObjects:
    @"airplane", @"airpods", @"airpodspro", @"alarm", @"allergens", @"ant", @"antenna", @"aperture", @"app",
    @"appletv", @"applewatch", @"archivebox", @"backpack", @"bag", @"balloon", @"bandage", @"banknote",
    @"barcode", @"barometer", @"beats", @"bell", @"bicycle", @"binoculars", @"bird", @"birthday",
    @"bitcoinsign", @"bold", @"bolt", @"book", @"bookmark", @"books", @"brain", @"briefcase", @"bubble",
    @"building", @"bus", @"calendar", @"camera", @"capslock", @"capsule", @"car", @"carrot", @"cart",
    @"character", @"checkmark", @"circle", @"circlebadge", @"clock", @"cloud", @"command",
    @"compass", @"control", @"cpu", @"creditcard", @"crop", @"cross", @"crown", @"cube", @"cursorarrow",
    @"desktopcomputer", @"diamond", @"display", @"divide", @"doc", @"dollarsign", @"drop", @"ear",
    @"earbuds", @"eject", @"ellipsis", @"envelope", @"equal", @"escape", @"eurosign", @"exclamationmark",
    @"externaldrive", @"eye", @"eyedropper", @"faceid", @"facemask", @"fan", @"faxmachine", @"figure",
    @"film", @"fish", @"flag", @"flame", @"flashlight", @"folder", @"fossil", @"fuelpump",
    @"function", @"gamecontroller", @"gauge", @"gear", @"gearshape", @"gift", @"giftcard", @"globe",
    @"graduationcap", @"guitars", @"hammer", @"handbag", @"hare", @"headphones", @"heart",
    @"hexagon", @"hifispeaker", @"highlighter", @"homepod", @"hourglass", @"house", @"humidity", @"hurricane",
    @"infinity", @"info", @"internaldrive", @"ipad", @"iphone", @"italic", @"key", @"keyboard", @"ladybug",
    @"lanyardcard", @"laptopcomputer", @"lasso", @"leaf", @"level", @"lifepreserver", @"lightbulb", @"link",
    @"livephoto", @"location", @"lock", @"lungs", @"magazine", @"magnifyingglass", @"map", @"mappin",
    @"medal", @"memorychip", @"menucard", @"message", @"metronome", @"mic", @"minus", @"moon",
    @"mouth", @"multiply", @"network", @"newspaper", @"nose", @"number", @"octagon",
    @"opticaldiscdrive", @"opticid", @"option", @"oval", @"paintbrush", @"paintpalette", @"paperclip",
    @"paperplane", @"party", @"pawprint", @"pencil", @"pentagon", @"percent", @"person", @"personalhotspot",
    @"perspective", @"phone", @"photo", @"pianokeys", @"pills", @"pin", @"plus", @"popcorn", @"power",
    @"powerplug", @"printer", @"puzzlepiece", @"qrcode", @"questionmark", @"radio", @"rectangle",
    @"restart", @"return", @"rosette", @"ruler", @"scanner", @"scissors", @"scope",
    @"screwdriver", @"scribble", @"sdcard", @"seal", @"shield", @"shift", @"shippingbox", @"signature",
    @"signpost", @"simcard", @"skew", @"sleep", @"slowmo", @"smoke", @"snowflake", @"sparkle", @"sparkles",
    @"speaker", @"speedometer", @"square", @"squareshape", @"star", @"staroflife", @"sterlingsign",
    @"stethoscope", @"stopwatch", @"storefront", @"strikethrough", @"studentdesk", @"suitcase", @"sum",
    @"sun", @"swatchpalette", @"tablecells", @"tag", @"teddybear", @"textbox", @"textformat", @"theatermask",
    @"theatermasks", @"thermometer", @"ticket", @"timelapse", @"timer", @"tornado", @"tortoise", @"touchid",
    @"tram", @"trash", @"tray", @"tree", @"triangle", @"trophy", @"tuningfork", @"tv", @"umbrella",
    @"underline", @"video", @"viewfinder", @"wallet", @"waveform", @"wifi", @"wind", @"wrench", @"xmark",
    @"yensign",
    /* more of them, by their public names (freemac 1.398: SwiftBar's
     * menu asks for curlybraces and flowchart, and stops when it gets nil) */
    @"abc", @"accessibility", @"airplayaudio", @"airplayvideo", @"angle", @"atom", @"backward", @"baseball",
    @"basket", @"basketball", @"bathtub", @"cablecar", @"cat", @"chair", @"curlybraces", @"dehumidifier",
    @"deskclock", @"dice", @"dog", @"dumbbell", @"eraser", @"ferry", @"fireplace", @"flowchart", @"football",
    @"forward", @"greaterthan", @"humidifier", @"icloud", @"ipod", @"lessthan", @"lizard", @"macmini",
    @"macstudio", @"megaphone", @"microbe", @"motorcycle", @"mug", @"paragraphsign", @"pause", @"pill",
    @"play", @"playpause", @"rainbow", @"rays", @"repeat", @"sailboat", @"scooter", @"sensor", @"shower",
    @"shuffle", @"skateboard", @"skis", @"snowboard", @"soccerball", @"sofa", @"spigot", @"steeringwheel",
    @"stop", @"sunrise", @"sunset", @"surfboard", @"syringe", @"teletype", @"tennisball", @"tent",
    @"terminal", @"toilet", @"translate", @"tropicalstorm", @"volleyball", @"wineglass", nil];
    return [names containsObject:name];
}

/* Whether Ferry has a picture of the symbol: a drawing or a theme icon. */
static BOOL symbol_known(NSString *name)
{
    return symbol_drawer_exact(name) || themed_symbol(name) || symbol_drawer_for(name);
}

static NSImage *symbol_image(NSString *name, NSImageSymbolConfiguration *config)
{
    symbol_drawer draw = symbol_drawer_exact(name);
    NSImage *themed = draw || ![name length] ? nil : themed_symbol(name);
    if (!draw && !themed)
        draw = symbol_drawer_for(name);
    if (!draw && !themed && ![name length])
        return nil;
    if (!draw && !themed) {
        /* FERRY_SYMBOL_DEBUG=1 names each symbol Ferry has no drawing of */
        if (getenv("FERRY_SYMBOL_DEBUG"))
            fprintf(stderr, "Ferry: no drawing of the symbol %s\n", [name UTF8String]);
        draw = draw_unknown_symbol;
    }
    CGFloat size = [config _ferryPointSize] > 0 ? [config _ferryPointSize] : 13;
    NSImageSymbolScale scale = [config _ferryScale];
    size *= scale == NSImageSymbolScaleSmall ? 0.8 : scale == NSImageSymbolScaleLarge ? 1.25 : 1;
    NSFontWeight weight = config ? [config _ferryWeight] : NSFontWeightRegular;
    /* the weight from ultralight's -0.8 to black's 0.62: a line of 5% to 16% of the size */
    CGFloat line = fmax(1, size * (0.095 + 0.07 * weight));
    NSColor *color = [config _ferryColor];
    CGFloat side = ceil(size * 1.15);
    NSImage *image = [NSImage imageWithSize:NSMakeSize(side, side)
                                    flipped:YES
                             drawingHandler:^BOOL(NSRect dst) {
                               [(color ?: [NSColor blackColor]) set];
                               if (themed)
                                   draw_themed(themed, NSInsetRect(dst, side * 0.06, side * 0.06));
                               else
                                   draw(NSInsetRect(dst, side * 0.12, side * 0.12), line);
                               return YES;
                             }];
    [image setTemplate:color == nil];
    [image setAccessibilityDescription:name];
    objc_setAssociatedObject(image, &symbol_name_key, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (config)
        objc_setAssociatedObject(image, &symbol_config_key, config, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return image;
}

@implementation NSImage (FerrySymbols)
+ (NSImage *)imageWithSystemSymbolName:(NSString *)symbolName accessibilityDescription:(NSString *)description
{
    /* A Mac's symbols are named in lower case letters, digits and dots: any
     * other name is none of them, and a Mac gives nil for it, so the app
     * draws its own picture (wxWidgets asks for its art IDs, "wxART_WARNING",
     * this way first; freemac 1.296, KiCad). */
    if (![symbolName length] ||
        [symbolName rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:
                       @"abcdefghijklmnopqrstuvwxyz0123456789."] invertedSet]].location != NSNotFound)
        return nil;
    /* A name with no dot that Ferry has no picture of, and that is none of
     * the Mac's dotless symbols, is no symbol at all: Qt 6 asks for every icon name an app gives, the
     * app's own ("compile", "bookmark1", "viewlog") among them, and draws
     * the app's picture where a Mac says nil. A name with dots is kept, as
     * a dashed box, since a Swift app may count on getting an image for it
     * (freemac 1.378, TeXstudio). */
    if ([symbolName rangeOfString:@"."].location == NSNotFound && !symbol_dotless_known(symbolName) &&
        !symbol_known(symbolName))
        return nil;
    NSImage *image = symbol_image(symbolName, nil);
    if (description)
        [image setAccessibilityDescription:description];
    return image;
}
@end

@implementation NSImage (FerrySymbolName)
- (NSString *)_ferrySymbolName { return objc_getAssociatedObject(self, &symbol_name_key); }
@end

@implementation NSImage (NSImageSymbolConfiguration)
- (NSImage *)imageWithSymbolConfiguration:(NSImageSymbolConfiguration *)config
{
    NSString *name = objc_getAssociatedObject(self, &symbol_name_key);
    if (!name)
        return self;
    NSImageSymbolConfiguration *now = [self symbolConfiguration];
    return symbol_image(name, now && config ? [now configurationByApplyingConfiguration:config] : config ?: now);
}
- (NSImageSymbolConfiguration *)symbolConfiguration { return objc_getAssociatedObject(self, &symbol_config_key); }
@end

static char button_config_key;
@implementation NSButton (NSImageSymbolConfiguration)
- (NSImageSymbolConfiguration *)symbolConfiguration { return objc_getAssociatedObject(self, &button_config_key); }
- (void)setSymbolConfiguration:(NSImageSymbolConfiguration *)c
{
    objc_setAssociatedObject(self, &button_config_key, c, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if ([self image] && c)
        [self setImage:[[self image] imageWithSymbolConfiguration:c]];
}
@end
@implementation NSImageView (NSImageSymbolConfiguration)
- (NSImageSymbolConfiguration *)symbolConfiguration { return objc_getAssociatedObject(self, &button_config_key); }
- (void)setSymbolConfiguration:(NSImageSymbolConfiguration *)c
{
    objc_setAssociatedObject(self, &button_config_key, c, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if ([self image] && c)
        [self setImage:[[self image] imageWithSymbolConfiguration:c]];
}
@end

/* ---- menus ---------------------------------------------------------------------------------- */

static char header_key, visibility_key, attributed_key, item_subtitle_key;

@implementation NSMenuItem (FerryNewer)
+ (NSMenuItem *)sectionHeaderWithTitle:(NSString *)title
{
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title ?: @"" action:NULL keyEquivalent:@""] autorelease];
    [item setEnabled:NO];
    objc_setAssociatedObject(item, &header_key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return item;
}
- (BOOL)isSectionHeader { return objc_getAssociatedObject(self, &header_key) != nil; }
- (NSAttributedString *)attributedTitle { return objc_getAssociatedObject(self, &attributed_key); }
- (void)setAttributedTitle:(NSAttributedString *)t
{
    objc_setAssociatedObject(self, &attributed_key, t, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (t)
        [self setTitle:[t string]];
}
/* A second line under the title, from macOS 14.4; Electron sets it for a
 * context menu item's sublabel, as Notesnook's are (freemac 1.357). Kept,
 * and nil until set, as on a Mac. */
- (NSString *)subtitle { return objc_getAssociatedObject(self, &item_subtitle_key); }
- (void)setSubtitle:(NSString *)subtitle
{
    objc_setAssociatedObject(self, &item_subtitle_key, subtitle, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
- (NSMenuItemImageVisibility)preferredImageVisibility { return [objc_getAssociatedObject(self, &visibility_key) integerValue]; }
- (void)setPreferredImageVisibility:(NSMenuItemImageVisibility)v
{
    objc_setAssociatedObject(self, &visibility_key, v ? @(v) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- colours -------------------------------------------------------------------------------- */

#define FILL(name, opacity)                                                                                              \
    +(NSColor *)name                                                                                                   \
    {                                                                                                                  \
        static NSColor *c;                                                                                             \
        if (!c) {                                                                                                      \
            const CGFloat light[4] = {0, 0, 0, opacity}, dark[4] = {1, 1, 1, opacity * 1.6};                           \
            c = [ADynamicColor(@ #name, light, dark) retain];                                                          \
        }                                                                                                              \
        return c;                                                                                                      \
    }
@implementation NSColor (FerrySystemFills)
FILL(systemFillColor, 0.10)
FILL(secondarySystemFillColor, 0.08)
FILL(tertiarySystemFillColor, 0.05)
FILL(quaternarySystemFillColor, 0.03)
FILL(quinarySystemFillColor, 0.02)
/* a colour that asks the provider for itself in the appearance it's drawn
 * in (freemac 1.245) */
+ (NSColor *)colorWithName:(NSColorName)name dynamicProvider:(NSColor * (^)(NSAppearance *))provider
{
    return provider ? AColorWithProvider(name, provider) : [NSColor clearColor];
}
@end
#undef FILL

/* ---- popovers ------------------------------------------------------------------------------- */

static char full_size_key;
@implementation NSPopover (FerryNewer)
- (BOOL)hasFullSizeContent { return objc_getAssociatedObject(self, &full_size_key) != nil; }
- (void)setHasFullSizeContent:(BOOL)f
{
    objc_setAssociatedObject(self, &full_size_key, f ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- events --------------------------------------------------------------------------------- */

@implementation NSEvent (FerryPhases)
- (NSEventPhase)phase { return NSEventPhaseNone; }
- (NSEventPhase)momentumPhase { return NSEventPhaseNone; }
+ (BOOL)isSwipeTrackingFromScrollEventsEnabled { return NO; }
- (void)trackSwipeEventWithOptions:(NSEventSwipeTrackingOptions)options
          dampenAmountThresholdMin:(CGFloat)minDampen
                               max:(CGFloat)maxDampen
                      usingHandler:(void (^)(CGFloat, NSEventPhase, BOOL, BOOL *))handler
{
    if (!handler)
        return;
    CGFloat dx = [self scrollingDeltaX];
    CGFloat amount = dx > 0 ? 1 : dx < 0 ? -1 : 0;
    amount = fmax(minDampen, fmin(maxDampen, amount));
    BOOL stop = NO;
    handler(amount, NSEventPhaseEnded, YES, &stop);
}
@end

/* ---- controls ------------------------------------------------------------------------------- */

static char refuses_key, expansion_key, destructive_key, prominence_key, identifier_key;

@implementation NSControl (FerryRefusesFirstResponder)
- (BOOL)refusesFirstResponder
{
    id cell = [self respondsToSelector:@selector(cell)] ? [self cell] : nil;
    if (cell)
        return [cell refusesFirstResponder];
    return objc_getAssociatedObject(self, &refuses_key) != nil;
}
- (void)setRefusesFirstResponder:(BOOL)r
{
    id cell = [self respondsToSelector:@selector(cell)] ? [self cell] : nil;
    [cell setRefusesFirstResponder:r];
    objc_setAssociatedObject(self, &refuses_key, r ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSControl (FerryNewer) /* any control, as on a Mac (freemac 1.368: Ghostty sets it on a button) */
- (BOOL)allowsExpansionToolTips { return objc_getAssociatedObject(self, &expansion_key) != nil; }
- (void)setAllowsExpansionToolTips:(BOOL)a
{
    objc_setAssociatedObject(self, &expansion_key, a ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* The size the control best fits within the one given (macOS 10.10): its
 * cell's for those bounds, so a wrapping label grows taller in a narrow
 * width; a size with no limit asks for the natural size (freemac 1.399:
 * CodeEdit sizes its file list's rows by it). */
- (NSSize)sizeThatFits:(NSSize)size
{
    id cell = [self respondsToSelector:@selector(cell)] ? [self cell] : nil;
    if (cell == nil) return [self fittingSize];
    CGFloat w = (size.width <= 0 || size.width > 1e7) ? 1e7 : size.width;
    CGFloat h = (size.height <= 0 || size.height > 1e7) ? 1e7 : size.height;
    NSSize s = [cell cellSizeForBounds:NSMakeRect(0, 0, w, h)];
    if (s.width > w) s.width = w;
    return NSMakeSize(ceil(s.width), ceil(s.height));
}
@end

/* What kind of thing a text view or field is for (NSTextContent, macOS 11),
 * which a Mac offers saved passwords and codes by: kept (freemac 1.277:
 * Flutter sets it on its text input view). */
NSTextContentType const NSTextContentTypeUsername = @"username";
NSTextContentType const NSTextContentTypePassword = @"password";
NSTextContentType const NSTextContentTypeOneTimeCode = @"one-time-code";
static char content_type_key;
@implementation NSTextView (FerryTextContent)
- (NSTextContentType)contentType { return objc_getAssociatedObject(self, &content_type_key); }
- (void)setContentType:(NSTextContentType)t
{
    objc_setAssociatedObject(self, &content_type_key, t, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
@end
@implementation NSTextField (FerryTextContent)
- (NSTextContentType)contentType { return objc_getAssociatedObject(self, &content_type_key); }
- (void)setContentType:(NSTextContentType)t
{
    objc_setAssociatedObject(self, &content_type_key, t, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
@end

@implementation NSTextView (FerryTextLayoutManager)
- (instancetype)initUsingTextLayoutManager:(BOOL)usingTextLayoutManager
{
    return [self initWithFrame:NSZeroRect];
}
+ (instancetype)textViewUsingTextLayoutManager:(BOOL)usingTextLayoutManager
{
    return [[[self alloc] initUsingTextLayoutManager:usingTextLayoutManager] autorelease];
}
@end

@implementation NSButton (FerryNewer)
- (BOOL)hasDestructiveAction { return objc_getAssociatedObject(self, &destructive_key) != nil; }
- (void)setHasDestructiveAction:(BOOL)d
{
    objc_setAssociatedObject(self, &destructive_key, d ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSTintProminence)tintProminence { return [objc_getAssociatedObject(self, &prominence_key) integerValue]; }
- (void)setTintProminence:(NSTintProminence)p
{
    objc_setAssociatedObject(self, &prominence_key, p ? @(p) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSSlider (FerryNewer)
- (NSTintProminence)tintProminence { return [objc_getAssociatedObject(self, &prominence_key) integerValue]; }
- (void)setTintProminence:(NSTintProminence)p
{
    objc_setAssociatedObject(self, &prominence_key, p ? @(p) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSApplication (FerryNewer)
- (void)unhideWithoutActivation { [self unhide:nil]; }
@end

@implementation NSViewController (FerryIdentifier)
- (NSUserInterfaceItemIdentifier)identifier { return objc_getAssociatedObject(self, &identifier_key); }
- (void)setIdentifier:(NSUserInterfaceItemIdentifier)i
{
    objc_setAssociatedObject(self, &identifier_key, i, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
@end

/* ---- older calls ---- */

@implementation NSCell (FerryFieldEditing)
- (void)editWithFrame:(NSRect)rect inView:(NSView *)controlView editor:(NSText *)textObj delegate:(id)delegate
                event:(NSEvent *)event
{
    if ([controlView isKindOfClass:[NSTextField class]])
        [(NSTextField *)controlView selectText:nil];
}
- (void)selectWithFrame:(NSRect)rect inView:(NSView *)controlView editor:(NSText *)textObj delegate:(id)delegate
                  start:(NSInteger)selStart length:(NSInteger)selLength
{
    if (![controlView isKindOfClass:[NSTextField class]])
        return;
    NSTextField *field = (NSTextField *)controlView;
    [field selectText:nil];
    NSUInteger n = [[field stringValue] length];
    NSUInteger start = MIN((NSUInteger)MAX(selStart, 0), n);
    [(NSText *)[field currentEditor] setSelectedRange:NSMakeRange(start, MIN((NSUInteger)MAX(selLength, 0), n - start))];
}
- (void)endEditing:(NSText *)textObj
{
    NSView *v = [self controlView];
    NSWindow *w = [v window];
    if (w && [w firstResponder] == (NSResponder *)v)
        [w makeFirstResponder:nil];
}
@end

@implementation NSCell (FerryFocusRingMask)
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view
{
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(frame, 1, 1) xRadius:5 yRadius:5] fill];
}
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return frame; }
@end

static char button_background_key;
@implementation NSButtonCell (FerryBackgroundColor)
- (NSColor *)backgroundColor { return objc_getAssociatedObject(self, &button_background_key); }
- (void)setBackgroundColor:(NSColor *)c
{
    objc_setAssociatedObject(self, &button_background_key, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [[self controlView] setNeedsDisplay:YES];
}
@end

@implementation NSTextField (FerryMnemonic)
- (void)setTitleWithMnemonic:(NSString *)s
{
    NSRange amp = [s rangeOfString:@"&"];
    if (amp.location == NSNotFound)
        [self setStringValue:s ?: @""];
    else
        [self setStringValue:[[s substringToIndex:amp.location] stringByAppendingString:[s substringFromIndex:amp.location + 1]]];
}
@end

/* ---- haptic feedback (freemac 1.260) -------------------------------------------- */

/* A PC has no Force Touch trackpad, so feedback is accepted and nothing is
 * felt, as on a Mac without one. */
@interface AHapticPerformer : NSObject <NSHapticFeedbackPerformer>
@end
@implementation AHapticPerformer
- (void)performFeedbackPattern:(NSHapticFeedbackPattern)pattern
               performanceTime:(NSHapticFeedbackPerformanceTime)performanceTime
{
}
@end

@implementation NSHapticFeedbackManager
+ (id<NSHapticFeedbackPerformer>)defaultPerformer
{
    static AHapticPerformer *performer;
    if (!performer)
        performer = [[AHapticPerformer alloc] init];
    return performer;
}
@end

/* macOS 11: the line under a window's title bar, kept for the app to read
 * back (freemac 1.264, HandBrake's queue window) */
static char separator_key;
@implementation NSWindow (FerryTitlebarSeparator)
- (NSTitlebarSeparatorStyle)titlebarSeparatorStyle
{
    return [objc_getAssociatedObject(self, &separator_key) integerValue];
}
- (void)setTitlebarSeparatorStyle:(NSTitlebarSeparatorStyle)style
{
    objc_setAssociatedObject(self, &separator_key, style ? @(style) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- NSApplication's own scripting key-value calls (freemac 1.310, UTM) ----
 * The application object answers scripting's keys itself on a Mac, so these
 * are NSApplication's own methods, not only NSObject's. UTM swaps its own
 * versions in for NSApplication's as it starts; without NSApplication's own
 * methods the swap would land on NSObject's and every other object (UTM's VM
 * window controller, for one) would then call a method only the application
 * has. */
@implementation NSApplication (FerryScriptKeyValueCoding)
- (id)valueForKey:(NSString *)key { return [super valueForKey:key]; }
- (void)setValue:(id)value forKey:(NSString *)key { [super setValue:value forKey:key]; }
- (id)valueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key
{
    return [super valueAtIndex:index inPropertyWithKey:key];
}
- (void)replaceValueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key withValue:(id)value
{
    [super replaceValueAtIndex:index inPropertyWithKey:key withValue:value];
}
@end

/* ---- glass effect views (freemac 1.345, Brave) ----------------------------------------------- */

/* macOS 26's glass: a view that shows its content view over a tinted,
 * rounded backdrop. Ferry draws it as a light rounded fill, and lays the
 * content view over the whole of it. Chromium builds its window frame's
 * backdrop on it. */
@interface NSGlassEffectView : NSView
@end

@implementation NSGlassEffectView {
    NSView *_content;
    NSColor *_tint;
    CGFloat _radius;
    NSInteger _style;
}
- (void)dealloc
{
    [_content release];
    [_tint release];
    [super dealloc];
}
- (NSView *)contentView { return _content; }
- (void)setContentView:(NSView *)view
{
    if (view == _content)
        return;
    [_content removeFromSuperview];
    [_content release];
    _content = [view retain];
    if (view) {
        [view setFrame:[self bounds]];
        [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [self addSubview:view];
    }
}
- (CGFloat)cornerRadius { return _radius; }
- (void)setCornerRadius:(CGFloat)r
{
    _radius = r;
    [self setNeedsDisplay:YES];
}
- (NSColor *)tintColor { return _tint; }
- (void)setTintColor:(NSColor *)c
{
    [_tint autorelease];
    _tint = [c retain];
    [self setNeedsDisplay:YES];
}
- (NSInteger)style { return _style; }
- (void)setStyle:(NSInteger)s
{
    _style = s;
    [self setNeedsDisplay:YES];
}
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirty
{
    NSColor *c = _tint ?: [NSColor colorWithWhite:0.97 alpha:_style ? 0.5 : 0.85];
    [c setFill];
    [[NSBezierPath bezierPathWithRoundedRect:[self bounds] xRadius:_radius yRadius:_radius] fill];
}
@end

/* Groups glass views so they blend; Ferry keeps the spacing and shows the
 * content view as is. */
@interface NSGlassEffectContainerView : NSView
@end

@implementation NSGlassEffectContainerView {
    NSView *_content;
    CGFloat _spacing;
}
- (void)dealloc
{
    [_content release];
    [super dealloc];
}
- (NSView *)contentView { return _content; }
- (void)setContentView:(NSView *)view
{
    if (view == _content)
        return;
    [_content removeFromSuperview];
    [_content release];
    _content = [view retain];
    if (view) {
        [view setFrame:[self bounds]];
        [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [self addSubview:view];
    }
}
- (CGFloat)spacing { return _spacing; }
- (void)setSpacing:(CGFloat)s { _spacing = s; }
@end
