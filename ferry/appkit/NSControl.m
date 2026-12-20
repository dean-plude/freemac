/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: NSControl, NSButton and NSTextField. Ferry draws its own
 * simple controls with Core Graphics (rounded push buttons, check boxes,
 * radio buttons, labels and editable text fields), in a plain light style
 * of its own. Controls keep their state themselves rather than in NSCell
 * objects; a text field edits its own text, without a separate field
 * editor. A text field being edited in a table's cell (NSTableView.m)
 * hands Return, Tab, Shift-Tab and Escape to its table, which moves the
 * editing on; the end-of-editing notification says how editing ended,
 * under "NSTextMovement", as Apple documents.
 *
 * Formatters (Ferry 0.17.0): a control with a formatter shows its value
 * with stringForObjectValue:; a text field starts editing from
 * editingStringForObjectValue:, refuses keystrokes isPartialStringValid:
 * refuses, and reads the text with getObjectValue:forString:
 * errorDescription: when editing ends or Return is pressed. If that fails
 * it beeps, asks its delegate control:didFailToFormatString:
 * errorDescription: (YES keeps the string as the value) and otherwise
 * keeps editing. What the user changes reaches the control's bindings
 * (NSKeyValueBinding.m). */
#import "AInternal.h"

NSNotificationName const NSControlTextDidBeginEditingNotification = @"NSControlTextDidBeginEditingNotification";
NSNotificationName const NSControlTextDidChangeNotification = @"NSControlTextDidChangeNotification";
NSNotificationName const NSControlTextDidEndEditingNotification = @"NSControlTextDidEndEditingNotification";
NSString *const NSTextMovementUserInfoKey = @"NSTextMovement";

static NSColor *accent(void) { return [NSColor controlAccentColor]; }
static BOOL is_low_surrogate(unichar c) { return c >= 0xDC00 && c <= 0xDFFF; }

/* A line of text: its width, and where each character starts. */
static CTLineRef make_line(NSString *s, NSFont *font, NSColor *color)
{
    return CTLineCreateWithAttributedString((CFAttributedStringRef)AAttributed(s, font, color));
}

/* The text cut short with "…" so that it fits width: its end, its start or
 * its middle dropped, as the line break mode says. */
static NSString *truncated(NSString *text, NSFont *font, NSColor *color, CGFloat width, NSLineBreakMode mode)
{
    NSUInteger n = [text length];
    NSString *best = @"\u2026";
    NSUInteger lo = 0, hi = n;
    while (lo < hi) {
        NSUInteger keep = (lo + hi + 1) / 2;
        NSString *candidate;
        if (mode == NSLineBreakByTruncatingHead) {
            NSRange r = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(n - keep, keep)];
            candidate = [@"\u2026" stringByAppendingString:[text substringWithRange:r]];
        } else if (mode == NSLineBreakByTruncatingMiddle) {
            NSUInteger front = (keep + 1) / 2, back = keep / 2;
            NSRange a = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, front)];
            NSRange b = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(n - back, back)];
            candidate = [NSString stringWithFormat:@"%@\u2026%@", [text substringWithRange:a], [text substringWithRange:b]];
        } else {
            NSRange r = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, keep)];
            NSString *front = [[text substringWithRange:r]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            candidate = [front stringByAppendingString:@"\u2026"];
        }
        CTLineRef l = make_line(candidate, font, color);
        double w = CTLineGetTypographicBounds(l, NULL, NULL, NULL);
        CFRelease(l);
        if (w <= width) {
            best = candidate;
            lo = keep;
        } else {
            hi = keep - 1;
        }
    }
    return best;
}

/* ---- NSControl -------------------------------------------------------------------- */

@implementation NSControl {
@protected
    id _target;
    SEL _action;
    NSInteger _tag;
    BOOL _enabled, _continuous, _highlighted;
    id _value;
    NSFont *_font;
    NSTextAlignment _alignment;
    NSLineBreakMode _lineBreak;
    NSControlSize _controlSize;
    NSCell *_cell;
    NSFormatter *_formatter;
}

/* Defaults for a new control; subclasses add theirs. Used both by
 * initWithFrame: and when a control is loaded from a nib. */
- (void)_setDefaults
{
    _enabled = YES;
    _value = @"";
    _alignment = NSTextAlignmentNatural;
    _lineBreak = NSLineBreakByClipping;
}

/* A cell class the app's own code chose: one set with +setCellClass:, or
 * an +cellClass of the app's own control class that answers a cell class
 * of the app's own. Ferry's controls keep their state themselves, but an
 * app's control that keeps its state in its own cell (ShortcutRecorder's
 * recorder, for one) needs the cell made, as a Mac's -initWithFrame: makes
 * it (freemac 1.224, Ferry 0.48.0). */
static NSMutableDictionary *chosen_cell_classes;

static Class apps_cell_class(Class control)
{
    for (Class c = control; c && c != [NSControl class]; c = class_getSuperclass(c)) {
        Class chosen = nil;
        @synchronized([NSControl class]) {
            chosen = chosen_cell_classes[NSStringFromClass(c)];
        }
        if (chosen)
            return chosen;
    }
    Class cls = [control cellClass];
    if (!cls || ![cls isSubclassOfClass:[NSCell class]])
        return nil;
    /* class_getImageName answers in a buffer of its own, so the first answer
     * is kept before the second is asked for */
    const char *image = class_getImageName([NSControl class]);
    char *mine = image ? strdup(image) : NULL;
    const char *theirs = class_getImageName(cls);
    BOOL apps = mine && theirs && strcmp(mine, theirs);
    free(mine);
    return apps ? cls : nil;
}

BOOL ACellSyncing;

BOOL AIsAppsCell(NSCell *cell)
{
    static char *mine;
    if (!cell)
        return NO;
    if (!mine) {
        const char *image = class_getImageName([NSControl class]);
        mine = strdup(image ? image : "");
    }
    const char *theirs = class_getImageName(object_getClass(cell));
    return theirs && *mine && strcmp(mine, theirs) != 0;
}

void ACellChanged(NSCell *cell)
{
    /* Ferry's own cells, such as the one a button made in code gets, are
     * left alone, and the control's cell is asked with syncing already on:
     * asking a button for its cell sets that cell's title again */
    if (ACellSyncing || !(AIsAppsCell(cell) || ACellFromNib(cell)) || [cell isKindOfClass:[NSPopUpButtonCell class]])
        return;
    NSControl *control = (NSControl *)[cell controlView];
    if (![control isKindOfClass:[NSControl class]])
        return;
    ACellSyncing = YES;
    if ([control cell] == cell)
        [control _takeValueFromCell:cell];
    ACellSyncing = NO;
}

/* what the control is set to, given to the program's own cell */
static void to_apps_cell(NSControl *control, NSCell *cell, void (^set)(NSCell *))
{
    /* a pop-up's cell holds its items and choice already */
    if (ACellSyncing || !(AIsAppsCell(cell) || ACellFromNib(cell)) || [cell controlView] != control
        || [cell isKindOfClass:[NSPopUpButtonCell class]])
        return;
    ACellSyncing = YES;
    set(cell);
    ACellSyncing = NO;
}

- (void)_takeValueFromCell:(NSCell *)cell
{
    [self setObjectValue:[cell objectValue]];
    if ([cell font])
        [self setFont:[cell font]];
}

- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        [self _setDefaults];
        Class cls = _cell ? nil : apps_cell_class([self class]);
        if (cls) {
            _cell = [[cls alloc] init];
            [_cell setControlView:self];
        }
    }
    return self;
}

/* From a nib: the view's keys, then the settings kept in the cell. */
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if (!(self = [super initWithCoder:coder]))
        return nil;
    [self _setDefaults];
    NSCell *cell = [coder decodeObjectForKey:@"NSCell"];
    if ([cell isKindOfClass:[NSCell class]]) {
        _cell = [cell retain];
        [cell setControlView:self];
        [self _takeFromCell:cell];
        ACellSetFromNib(cell);
    }
    if ([coder containsValueForKey:@"NSEnabled"])
        _enabled = [coder decodeBoolForKey:@"NSEnabled"];
    if ([coder containsValueForKey:@"NSTag"])
        _tag = [coder decodeIntegerForKey:@"NSTag"];
    /* Nibs from Xcode 9 and later say on the control whether it is
     * continuous, and no longer in its cell's flags: VLC's position slider
     * is continuous this way, and acts on the presses and drags only, so
     * with the cell's word for it a click on the slider did nothing
     * (freemac 1.447). */
    if ([coder containsValueForKey:@"NSControlContinuous"]) {
        _continuous = [coder decodeBoolForKey:@"NSControlContinuous"];
        [_cell setContinuous:_continuous];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder
{
    [super encodeWithCoder:coder];
    [coder encodeBool:_enabled forKey:@"NSEnabled"];
    [coder encodeBool:_continuous forKey:@"NSControlContinuous"];
    if (_cell)
        [coder encodeObject:_cell forKey:@"NSCell"];
}
- (void)_takeFromCell:(NSCell *)cell
{
    _enabled = [cell isEnabled];
    _tag = [cell tag];
    _continuous = [cell isContinuous];
    _controlSize = [cell controlSize];
    if ([cell font])
        [self setFont:[cell font]];
    _alignment = [cell alignment];
    if ([cell target])
        _target = [cell target];
    if ([cell action])
        _action = [cell action];
    if ([cell formatter])
        [self setFormatter:[cell formatter]];
}

+ (Class)cellClass
{
    Class chosen = nil;
    @synchronized([NSControl class]) {
        chosen = chosen_cell_classes[NSStringFromClass(self)];
    }
    return chosen ?: [NSActionCell class];
}
+ (void)setCellClass:(Class)cls
{
    @synchronized([NSControl class]) {
        if (!chosen_cell_classes)
            chosen_cell_classes = [[NSMutableDictionary alloc] init];
        if (cls)
            chosen_cell_classes[NSStringFromClass(self)] = cls;
        else
            [chosen_cell_classes removeObjectForKey:NSStringFromClass(self)];
    }
}
- (NSCell *)cell { return _cell; }
- (void)setCell:(NSCell *)cell
{
    [cell retain];
    [_cell release];
    _cell = cell;
    [cell setControlView:self];
}

- (void)dealloc
{
    [_value release];
    [_font release];
    [_cell release];
    [_formatter release];
    [super dealloc];
}

/* The formatter is the cell's too, as on a Mac, where the control asks its cell. */
- (NSFormatter *)formatter { return _formatter; }
- (void)setFormatter:(NSFormatter *)f
{
    [f retain];
    [_formatter release];
    _formatter = f;
    if ([_cell formatter] != f)
        [_cell setFormatter:f];
    [self setNeedsDisplay:YES];
}

- (id)target { return _target; }
- (void)setTarget:(id)target { _target = target; }
- (SEL)action { return _action; }
- (void)setAction:(SEL)action { _action = action; }
/* Which mouse events send the action: mouse-up unless the app asks
 * otherwise. A button asked to send it on mouse-down does so (freemac 1.380,
 * ONLYOFFICE's document tabs, whose action follows the mouse itself until
 * it goes up, to drag the tab); other controls keep sending on mouse-up. */
static char send_mask_key;
- (NSInteger)sendActionOn:(NSInteger)mask
{
    NSNumber *old = objc_getAssociatedObject(self, &send_mask_key);
    objc_setAssociatedObject(self, &send_mask_key, @(mask), OBJC_ASSOCIATION_RETAIN);
    return old ? [old integerValue] : NSEventMaskLeftMouseUp;
}
- (NSInteger)_sendActionMask
{
    NSNumber *mask = objc_getAssociatedObject(self, &send_mask_key);
    return mask ? [mask integerValue] : NSEventMaskLeftMouseUp;
}
- (NSInteger)tag { return _tag; }
- (void)setTag:(NSInteger)tag { _tag = tag; }
- (BOOL)isEnabled { return _enabled; }
- (void)setEnabled:(BOOL)flag
{
    _enabled = flag;
    [self setNeedsDisplay:YES];
}
- (BOOL)isContinuous { return _continuous; }
- (void)setContinuous:(BOOL)flag { _continuous = flag; }
- (BOOL)isHighlighted { return _highlighted; }
- (void)setHighlighted:(BOOL)flag
{
    _highlighted = flag;
    [self setNeedsDisplay:YES];
}
- (NSFont *)font { return _font ?: [NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:_controlSize]]; }
- (void)setFont:(NSFont *)font
{
    [font retain];
    [_font release];
    _font = font;
    to_apps_cell(self, _cell, ^(NSCell *c) { [c setFont:font]; });
    [self setNeedsDisplay:YES];
}
- (NSTextAlignment)alignment { return _alignment; }
- (void)setAlignment:(NSTextAlignment)a
{
    _alignment = a;
    [self setNeedsDisplay:YES];
}
- (NSLineBreakMode)lineBreakMode { return _lineBreak; }
- (void)setLineBreakMode:(NSLineBreakMode)m
{
    _lineBreak = m;
    [self setNeedsDisplay:YES];
}
/* Whether text that doesn't fit is squeezed a little before it is cut
 * short (macOS 10.11); kept, as the desktop's text doesn't squeeze
 * (freemac 1.278). */
static char tightening_key;
- (BOOL)allowsDefaultTighteningForTruncation { return [objc_getAssociatedObject(self, &tightening_key) boolValue]; }
- (void)setAllowsDefaultTighteningForTruncation:(BOOL)b
{
    objc_setAssociatedObject(self, &tightening_key, b ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSControlSize)controlSize { return _controlSize; }
- (void)setControlSize:(NSControlSize)s
{
    _controlSize = s;
    [self setNeedsDisplay:YES];
}

- (id)objectValue { return _value; }
- (void)setObjectValue:(id)value
{
    id v = [value copy];
    [_value release];
    _value = v;
    to_apps_cell(self, _cell, ^(NSCell *c) { [c setObjectValue:v]; });
    [self setNeedsDisplay:YES];
}
- (NSString *)stringValue
{
    if (_formatter && _value && ![_value isKindOfClass:[NSString class]]) {
        NSString *s = [_formatter stringForObjectValue:_value];
        if (s)
            return s;
    }
    if ([_value isKindOfClass:[NSString class]])
        return _value;
    if ([_value isKindOfClass:[NSAttributedString class]])
        return [_value string];
    if ([_value isKindOfClass:[NSNumber class]])
        return [_value stringValue];
    return _value ? [_value description] : @"";
}
/* With a formatter, a string is read into the value it stands for; one the
 * formatter can't read is kept as a string. */
- (void)setStringValue:(NSString *)s
{
    id obj = nil;
    if (_formatter && s && [_formatter getObjectValue:&obj forString:s errorDescription:NULL]) {
        [self setObjectValue:obj];
        return;
    }
    [self setObjectValue:s ?: @""];
}
- (NSAttributedString *)attributedStringValue
{
    if ([_value isKindOfClass:[NSAttributedString class]])
        return _value;
    return AAttributed([self stringValue], [self font], nil);
}
- (void)setAttributedStringValue:(NSAttributedString *)s { [self setObjectValue:s]; }
- (int)intValue { return [_value isKindOfClass:[NSNumber class]] ? [_value intValue] : [[self stringValue] intValue]; }
- (void)setIntValue:(int)v { [self setObjectValue:@(v)]; }
- (NSInteger)integerValue
{
    return [_value isKindOfClass:[NSNumber class]] ? [_value integerValue] : [[self stringValue] integerValue];
}
- (void)setIntegerValue:(NSInteger)v { [self setObjectValue:@(v)]; }
- (float)floatValue { return (float)[self doubleValue]; }
- (void)setFloatValue:(float)v { [self setObjectValue:@(v)]; }
- (double)doubleValue
{
    return [_value isKindOfClass:[NSNumber class]] ? [_value doubleValue] : [[self stringValue] doubleValue];
}
- (void)setDoubleValue:(double)v { [self setObjectValue:@(v)]; }
- (void)takeStringValueFrom:(id)sender { [self setStringValue:[sender stringValue]]; }
- (void)takeIntValueFrom:(id)sender { [self setIntValue:[sender intValue]]; }
- (void)takeDoubleValueFrom:(id)sender { [self setDoubleValue:[sender doubleValue]]; }

/* Editing, for the controls that edit text (NSTextField and NSTableView). */
- (BOOL)abortEditing { return NO; }
- (NSText *)currentEditor { return nil; }
- (void)validateEditing {}

- (BOOL)sendAction:(SEL)action to:(id)target
{
    if (!action)
        return NO;
    return [[NSApplication sharedApplication] sendAction:action to:target from:self];
}

- (void)performClick:(id)sender
{
    if (!_enabled)
        return;
    [self sendAction:_action to:_target];
}

- (NSSize)intrinsicContentSize { return NSMakeSize(-1, -1); }
/* Has the cell work out how it will draw in the control's bounds. */
- (void)calcSize { [[self cell] calcDrawInfo:[self bounds]]; }
- (void)sizeToFit
{
    NSSize s = [self intrinsicContentSize];
    if (s.width >= 0 && s.height >= 0)
        [self setFrameSize:s];
}
@end

/* ---- NSButton ------------------------------------------------------------------------ */

/* Each of Apple's control classes has its own -initWithFrame:. Apps that swap
 * one class's -initWithFrame: for their own (wxWidgets does this to NSTextField
 * at start-up) expect the swap to stay on that class. Where Ferry's class has
 * none of its own, the swap would land on NSControl's, which every control and
 * table shares, and the app's method would then run for all of them. So each
 * of these classes gets one that just calls its superclass's. */
@interface AOwnInitializers : NSObject
@end

@implementation AOwnInitializers
+ (void)load
{
    static const char *const names[] = {
        "NSButton", "NSTextField", "NSSecureTextField", "NSImageView", "NSSegmentedControl", "NSSlider",
        "NSStepper", "NSSwitch", "NSDatePicker", "NSColorWell", "NSLevelIndicator", "NSPathControl",
        "NSComboBox", "NSSearchField", "NSTokenField", "NSStatusBarButton", "NSScroller", "NSMatrix",
        "NSPopUpButton", "NSTableView", "NSOutlineView"};
    SEL sel = @selector(initWithFrame:);
    for (size_t i = 0; i < sizeof names / sizeof names[0]; i++) {
        Class cls = objc_getClass(names[i]);
        if (!cls)
            continue;
        unsigned int n = 0;
        BOOL own = NO;
        Method *ms = class_copyMethodList(cls, &n);
        for (unsigned int k = 0; k < n && !own; k++)
            own = sel_isEqual(method_getName(ms[k]), sel);
        free(ms);
        if (own)
            continue;
        Class up = class_getSuperclass(cls);
        IMP imp = imp_implementationWithBlock(^id(id me, NSRect frame) {
            IMP sup = class_getMethodImplementation(up, sel);
            return ((id (*)(id, SEL, NSRect))sup)(me, sel, frame);
        });
        class_addMethod(cls, sel, imp, method_getTypeEncoding(class_getInstanceMethod(cls, sel)));
    }
}
@end

/* A title with line breaks in it is drawn a line at a time, one under the
 * other, and measured as the widest line by the lines' height: Hex Fiend's
 * "Skip one-byte matches between / different bytes" checkbox was
 * drawn and sized as one long line, past the edge of its settings window
 * (freemac 1.405). */
static NSArray<NSAttributedString *> *title_lines(NSAttributedString *t)
{
    NSString *s = [t string];
    if ([s rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location == NSNotFound)
        return nil;
    NSMutableArray *lines = [NSMutableArray array];
    NSUInteger start = 0, n = [s length];
    while (start <= n) {
        NSRange r = [s rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet] options:0
                                         range:NSMakeRange(start, n - start)];
        NSUInteger end = r.location == NSNotFound ? n : r.location;
        [lines addObject:[t attributedSubstringFromRange:NSMakeRange(start, end - start)]];
        if (r.location == NSNotFound)
            break;
        start = end + 1;
        if ([s characterAtIndex:end] == '\r' && start < n && [s characterAtIndex:start] == '\n')
            start++;
    }
    return lines;
}
static NSSize title_size(NSAttributedString *t, CGFloat *lineHeight)
{
    NSArray *lines = title_lines(t);
    if (!lines) {
        NSSize s = ALineSize(t, NULL, NULL);
        if (lineHeight)
            *lineHeight = s.height;
        return s;
    }
    CGFloat w = 0, h = 0;
    for (NSAttributedString *l in lines) {
        CGFloat a = 0, d = 0;
        NSSize s = ALineSize([l length] ? l : AAttributed(@" ", [t length] ? [t attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil, nil), &a, &d);
        w = fmax(w, [l length] ? s.width : 0);
        h = fmax(h, s.height);
    }
    if (lineHeight)
        *lineHeight = h;
    return NSMakeSize(w, h * [lines count]);
}

/* A title broken into the lines it takes in a given width: its own line
 * breaks, then each line wrapped at spaces where it is wider than that
 * (freemac 1.417). A word wider than the width keeps a line to itself. */
static NSArray<NSAttributedString *> *title_wrapped(NSAttributedString *t, CGFloat width)
{
    NSArray *own = title_lines(t) ?: @[ t ];
    NSMutableArray *out = [NSMutableArray array];
    for (NSAttributedString *l in own) {
        if (ALineSize(l, NULL, NULL).width <= width) {
            [out addObject:l];
            continue;
        }
        NSString *s = [l string];
        NSUInteger n = [s length], start = 0, fit = NSNotFound;
        for (NSUInteger i = 0; i <= n; i++) {
            if (i < n && [s characterAtIndex:i] != ' ')
                continue;
            NSAttributedString *part = [l attributedSubstringFromRange:NSMakeRange(start, i - start)];
            if (ALineSize(part, NULL, NULL).width <= width || fit == NSNotFound) {
                fit = i;
                if (i < n)
                    continue;
            }
            [out addObject:[l attributedSubstringFromRange:NSMakeRange(start, fit - start)]];
            if (fit >= n)
                break;
            start = fit + 1;
            fit = NSNotFound;
            i = start - 1;
        }
    }
    return out;
}

@implementation NSButton {
    NSString *_title, *_alternateTitle, *_key;
    NSAttributedString *_attributedTitle, *_attributedAlternateTitle;
    NSButtonType _type;
    NSBezelStyle _bezel;
    NSControlStateValue _state;
    BOOL _mixed, _bordered, _transparent, _tracking, _inside;
    NSEventModifierFlags _keyMask;
    NSColor *_tint, *_bezelColor;
    id _image, _alternateImage;
    NSCellImagePosition _imagePosition;
    NSImageScaling _imageScaling;
    BOOL _imagePositionSet, _titleSet;
}

/* An image a button can draw: nibs also hold stand-ins for the system's
 * check box and radio button images, which aren't drawn as images. */
static NSImage *drawable(id image) { return [image isKindOfClass:[NSImage class]] ? image : nil; }

+ (instancetype)buttonWithTitle:(NSString *)title target:(id)target action:(SEL)action
{
    NSButton *b = [[[self alloc] initWithFrame:NSMakeRect(0, 0, 80, 32)] autorelease];
    [b setTitle:title];
    [b setTarget:target];
    [b setAction:action];
    [b sizeToFit];
    return b;
}
+ (instancetype)buttonWithImage:(NSImage *)image target:(id)target action:(SEL)action
{
    NSButton *b = [self buttonWithTitle:@"" target:target action:action];
    [b setImage:image];
    [b setImagePosition:NSImageOnly];
    [b sizeToFit];
    return b;
}
+ (instancetype)buttonWithTitle:(NSString *)title image:(NSImage *)image target:(id)target action:(SEL)action
{
    NSButton *b = [self buttonWithTitle:title target:target action:action];
    [b setImage:image];
    [b setImagePosition:NSImageLeading];
    [b sizeToFit];
    return b;
}
+ (instancetype)checkboxWithTitle:(NSString *)title target:(id)target action:(SEL)action
{
    NSButton *b = [self buttonWithTitle:title target:target action:action];
    [b setButtonType:NSButtonTypeSwitch];
    [b sizeToFit];
    return b;
}
+ (instancetype)radioButtonWithTitle:(NSString *)title target:(id)target action:(SEL)action
{
    NSButton *b = [self buttonWithTitle:title target:target action:action];
    [b setButtonType:NSButtonTypeRadio];
    [b sizeToFit];
    return b;
}

- (void)_setDefaults
{
    [super _setDefaults];
    _title = @"Button";
    _alternateTitle = @"";
    _key = @"";
    _type = NSButtonTypeMomentaryPushIn;
    _bezel = NSBezelStyleRounded;
    _bordered = YES;
    _alignment = NSTextAlignmentCenter;
}

+ (Class)cellClass { return [NSButtonCell class]; }

/* A button made in code has no cell, as Ferry's controls keep their state
 * themselves. A program that draws a button through its cell (Qt's style
 * draws its check boxes, radio buttons and push buttons with
 * [button.cell drawInteriorWithFrame:inView:] and drawBezelWithFrame:)
 * gets one made the first time it asks, given the button's settings each
 * time it asks, so the cell draws what the button shows. */
static char made_cell_key;

/* Whether a button's key equivalent was set after its state. Qt 5.15.12's
 * Mac style draws every push button and every tab with one shared NSButton:
 * a tab sets it to push on/off and its state, a push button sets its key
 * equivalent (Return for the default one, none for the others) and leaves
 * the state a selected tab left on, so the bezel takes its colour from
 * whichever of the two the program set last. */
static char key_after_state_key;
void ASetKeySetAfterState(id button, BOOL flag)
{
    if (flag || objc_getAssociatedObject(button, &key_after_state_key))
        objc_setAssociatedObject(button, &key_after_state_key, flag ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
BOOL AKeySetAfterState(id button) { return objc_getAssociatedObject(button, &key_after_state_key) != nil; }

- (NSCell *)cell
{
    NSCell *c = [super cell];
    if (!c && [[self class] cellClass] == [NSButtonCell class]) {
        c = [[[NSButtonCell alloc] init] autorelease];
        [self setCell:c];
        objc_setAssociatedObject(self, &made_cell_key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (c && objc_getAssociatedObject(self, &made_cell_key)) {
        NSButtonCell *b = (NSButtonCell *)c;
        [b setButtonType:_type];
        [b setAllowsMixedState:_mixed];
        [b setState:_state];
        [b setEnabled:[self isEnabled]];
        [b setHighlighted:[self isHighlighted]];
        if (_attributedTitle)   /* SWT gives its buttons attributed titles */
            [b setAttributedTitle:_attributedTitle];
        else
            [b setTitle:_title ?: @""];
        [b setAlternateTitle:_alternateTitle ?: @""];
        [b setKeyEquivalent:_key ?: @""];
        [b setBordered:_bordered];
        [b setTransparent:_transparent];
        [b setBezelStyle:_bezel];
        [b setAlignment:[self alignment]];
        [b setControlSize:[self controlSize]];
        [b setFont:[self font]];
        [b setImage:drawable(_image)];
        ASetKeySetAfterState(b, AKeySetAfterState(self));
    }
    return c;
}

- (void)_takeFromCell:(NSCell *)cell
{
    [super _takeFromCell:cell];
    [self setTitle:[cell title]];
    if ([cell isKindOfClass:[NSButtonCell class]]) {
        NSButtonCell *b = (NSButtonCell *)cell;
        [self setAlternateTitle:[b alternateTitle]];
        [self setKeyEquivalent:[b keyEquivalent]];
        ASetKeySetAfterState(self, NO);   /* a nib's button: neither came first */
        _keyMask = [b keyEquivalentModifierMask];
        _bezel = [b bezelStyle];
        _bordered = [b isBordered];
        _transparent = [b isTransparent];
        _mixed = [b allowsMixedState];
        if ([b _hasButtonType])
            [self setButtonType:[b _buttonType]];
        if (drawable([b image]))
            [self setImage:[b image]];
        if (drawable([b alternateImage]))
            [self setAlternateImage:[b alternateImage]];
        /* the nib's image position, for a button that has an image to
         * place (a check box's stand-in image isn't one) */
        if ([b _hasImagePosition] && drawable([b image]))
            [self setImagePosition:[b imagePosition]];
    }
    _state = [cell state];
}

- (void)dealloc
{
    [_title release];
    [_alternateTitle release];
    [_key release];
    [_attributedTitle release];
    [_attributedAlternateTitle release];
    [_tint release];
    [_bezelColor release];
    [_image release];
    [_alternateImage release];
    [super dealloc];
}

/* A cell of the app's own given to a button: on a Mac the title is the
 * cell's, so the button's title is now the one the cell was made with
 * (freemac 1.380: ONLYOFFICE's tab close buttons, made with initWithFrame:
 * and then given a cell with no title, showed "Button" squeezed into them). */
- (void)setCell:(NSCell *)cell
{
    [super setCell:cell];
    if (!ACellSyncing && AIsAppsCell(cell)) {
        id wasTitle = _title;
        _title = [[cell title] ?: @"" copy];
        [wasTitle release];
        [_attributedTitle release];
        _attributedTitle = nil;
        [self setNeedsDisplay:YES];
    }
}
- (NSString *)title { return _attributedTitle ? [_attributedTitle string] : _title; }

/* A button placed by constraints or in a stack view is laid out again when
 * a new title changes its natural size, as on a Mac: TextMate's Find window
 * shows how many were found in a button whose title was cut to its first
 * letter (freemac 1.403). */
- (BOOL)_measuresTitle
{
    NSView *s = [self superview];
    return s && ([s isKindOfClass:[NSStackView class]] ||
                 (AConstraintsInUse && ![self translatesAutoresizingMaskIntoConstraints]));
}

- (void)setTitle:(NSString *)t
{
    BOOL measure = [self _measuresTitle];
    NSSize before = measure ? [self intrinsicContentSize] : NSZeroSize;
    _titleSet = YES;
    id wasTitle = _title;
    _title = [t ?: @"" copy];
    [wasTitle release];
    [_attributedTitle release];
    _attributedTitle = nil;
    to_apps_cell(self, _cell, ^(NSCell *c) { [c setTitle:_title]; });
    [self setNeedsDisplay:YES];
    if (measure && !NSEqualSizes(before, [self intrinsicContentSize]))
        [self invalidateIntrinsicContentSize];
}
- (NSString *)alternateTitle { return _alternateTitle; }
- (void)setAlternateTitle:(NSString *)t
{
    id wasAlternateTitle = _alternateTitle;
    _alternateTitle = [t ?: @"" copy];
    [wasAlternateTitle release];
    [_attributedAlternateTitle release];
    _attributedAlternateTitle = nil;
    [self setNeedsDisplay:YES];
}
/* TextMate's Find window gives its toggles attributed alternate titles
 * (freemac 1.403: its Find window stopped at the missing method) */
- (NSAttributedString *)attributedAlternateTitle
{
    return _attributedAlternateTitle ?: AAttributed(_alternateTitle ?: @"", [self font], nil);
}
- (void)setAttributedAlternateTitle:(NSAttributedString *)t
{
    [self setAlternateTitle:[t string]];
    _attributedAlternateTitle = [t copy];
}
/* A toggle button that is on shows its alternate title, if it has one, as
 * a Mac's does. */
- (BOOL)_showsAlternateTitle
{
    return _state == NSControlStateValueOn && [_alternateTitle length] &&
           (_type == NSButtonTypeToggle || _type == NSButtonTypePushOnPushOff);
}
- (NSAttributedString *)attributedTitle { return _attributedTitle ?: AAttributed(_title, [self font], nil); }
- (void)setAttributedTitle:(NSAttributedString *)t
{
    BOOL measure = [self _measuresTitle];
    NSSize before = measure ? [self intrinsicContentSize] : NSZeroSize;
    _titleSet = YES;
    id wasAttributedTitle = _attributedTitle;
    _attributedTitle = [t copy];
    [wasAttributedTitle release];
    /* its title is the attributed title's words, as on a Mac (freemac 1.418) */
    if (t && ![[t string] isEqualToString:_title]) {
        id wasTitle = _title;
        _title = [[t string] copy];
        [wasTitle release];
    }
    to_apps_cell(self, _cell, ^(NSCell *c) {
      if ([c isKindOfClass:[NSButtonCell class]])
          [(NSButtonCell *)c setAttributedTitle:t];
    });
    [self setNeedsDisplay:YES];
    if (measure && !NSEqualSizes(before, [self intrinsicContentSize]))
        [self invalidateIntrinsicContentSize];
}
- (NSBezelStyle)bezelStyle { return _bezel; }
- (void)setBezelStyle:(NSBezelStyle)b
{
    _bezel = b;
    [self setNeedsDisplay:YES];
}
- (BOOL)allowsMixedState { return _mixed; }
- (void)setAllowsMixedState:(BOOL)f { _mixed = f; }
- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)f
{
    _bordered = f;
    [self setNeedsDisplay:YES];
}
- (BOOL)isTransparent { return _transparent; }
- (void)setTransparent:(BOOL)f
{
    _transparent = f;
    [self setNeedsDisplay:YES];
}
- (NSString *)keyEquivalent { return _key; }
- (void)setKeyEquivalent:(NSString *)k
{
    id wasKey = _key;
    _key = [k ?: @"" copy];
    [wasKey release];
    ASetKeySetAfterState(self, YES);
    [self setNeedsDisplay:YES];
}
- (NSEventModifierFlags)keyEquivalentModifierMask { return _keyMask; }
- (void)setKeyEquivalentModifierMask:(NSEventModifierFlags)m { _keyMask = m; }
- (NSColor *)contentTintColor { return _tint; }
- (void)setContentTintColor:(NSColor *)c
{
    id wasTint = _tint;
    _tint = [c retain];
    [wasTint release];
}
- (NSColor *)bezelColor { return _bezelColor; }
- (void)setBezelColor:(NSColor *)c
{
    id wasBezelColor = _bezelColor;
    _bezelColor = [c retain];
    [wasBezelColor release];
    [self setNeedsDisplay:YES];
}
- (NSImage *)image { return _image; }
- (void)setImage:(NSImage *)image
{
    [(id)image retain];
    [_image release];
    _image = image;
    [self setNeedsDisplay:YES];
}
- (NSImage *)alternateImage { return _alternateImage; }
- (void)setAlternateImage:(NSImage *)image
{
    [(id)image retain];
    [_alternateImage release];
    _alternateImage = image;
    [self setNeedsDisplay:YES];
}
/* Unless set, a button with an image and no title shows only the image,
 * and one with both shows the image before the title. A button made in
 * code and given an image but never a title shows only the image too, as
 * on a Mac: its title is the "Button" placeholder, which -setImage: there
 * doesn't bring into view (toolbar buttons made this way are images). */
- (NSCellImagePosition)imagePosition
{
    if (_imagePositionSet)
        return _imagePosition;
    if (!drawable(_image))
        return NSNoImage;
    return [[self title] length] && _titleSet ? NSImageLeft : NSImageOnly;
}
- (void)setImagePosition:(NSCellImagePosition)p
{
    _imagePosition = p;
    _imagePositionSet = YES;
    [self setNeedsDisplay:YES];
}
- (NSImageScaling)imageScaling { return _imageScaling; }
- (void)setImageScaling:(NSImageScaling)s
{
    _imageScaling = s;
    [self setNeedsDisplay:YES];
}
- (BOOL)imageHugsTitle { return YES; }
- (void)setImageHugsTitle:(BOOL)f {}
/* for its accessibility role (NSAccessibility.m) */
- (NSButtonType)_buttonType { return _type; }
- (void)setButtonType:(NSButtonType)type
{
    _type = type;
    if (type == NSButtonTypeSwitch || type == NSButtonTypeRadio)
        _alignment = NSTextAlignmentLeft;
    [self setNeedsDisplay:YES];
}

- (NSControlStateValue)state { return _state; }
- (void)setState:(NSControlStateValue)s
{
    if (s == NSControlStateValueMixed && !_mixed)
        s = NSControlStateValueOn;
    _state = s;
    ASetKeySetAfterState(self, NO);
    to_apps_cell(self, _cell, ^(NSCell *c) { [c setState:s]; });
    [self setNeedsDisplay:YES];
}
/* a button cell's value is its title; its state is the button's */
- (void)_takeValueFromCell:(NSCell *)cell
{
    if ([cell isKindOfClass:[NSButtonCell class]]) {
        NSAttributedString *t = [(NSButtonCell *)cell attributedTitle];
        if ([t length] || [_attributedTitle length] || [_title length])
            [self setAttributedTitle:t];
    }
    if ([cell state] != _state)
        [self setState:[cell state]];
    if ([cell font])
        [self setFont:[cell font]];
}
- (id)objectValue { return @(_state); }
- (void)setObjectValue:(id)v { [self setState:[v integerValue]]; }
- (NSString *)stringValue { return [NSString stringWithFormat:@"%ld", (long)_state]; }
- (void)setStringValue:(NSString *)s { [self setState:[s integerValue]]; }
- (int)intValue { return (int)_state; }
- (void)setIntValue:(int)v { [self setState:v]; }
- (NSInteger)integerValue { return _state; }
- (void)setIntegerValue:(NSInteger)v { [self setState:v]; }
- (double)doubleValue { return _state; }
- (void)setDoubleValue:(double)v { [self setState:(NSInteger)v]; }

static BOOL keeps_state(NSButtonType t)
{
    return t == NSButtonTypeSwitch || t == NSButtonTypeRadio || t == NSButtonTypeToggle ||
           t == NSButtonTypePushOnPushOff || t == NSButtonTypeOnOff;
}

- (void)setNextState
{
    /* A button drawn by the app's own cell class keeps its state as a Mac
     * cell does, moving to the next state at each click whatever the
     * button's type (freemac 1.380: ONLYOFFICE's document tabs, push
     * buttons with a cell of their own, select a tab only once its click
     * has turned it on). */
    NSCell *own = [super cell];
    if (!keeps_state(_type) && own && [own class] != [NSButtonCell class] &&
        !objc_getAssociatedObject(self, &made_cell_key)) {
        [self setState:_state == NSControlStateValueOff ? NSControlStateValueOn : NSControlStateValueOff];
        return;
    }
    if (!keeps_state(_type))
        return;
    if (_type == NSButtonTypeRadio) {
        [self setState:NSControlStateValueOn];
        return;
    }
    if (_state == NSControlStateValueOff)
        [self setState:NSControlStateValueOn];
    else if (_state == NSControlStateValueOn && _mixed)
        [self setState:NSControlStateValueMixed];
    else
        [self setState:_state == NSControlStateValueMixed ? NSControlStateValueOn : NSControlStateValueOff];
}

/* Radio buttons with the same superview and action are a group: turning
 * one on turns the others off. */
- (void)_turnOffSiblings
{
    if (_type != NSButtonTypeRadio)
        return;
    for (NSView *v in [[self superview] subviews])
        if (v != self && [v isKindOfClass:[NSButton class]]) {
            NSButton *b = (NSButton *)v;
            if (b->_type == NSButtonTypeRadio && b->_action == _action)
                [b setState:NSControlStateValueOff];
        }
}

- (void)highlight:(BOOL)flag { [self setHighlighted:flag]; }

- (void)performClick:(id)sender
{
    if (!_enabled)
        return;
    [self setNextState];
    [self _turnOffSiblings];
    ABindingsPush(self, NO);
    [self sendAction:_action to:_target];
}

- (void)mouseDown:(NSEvent *)event
{
    if (!_enabled)
        return;
    if ([self _sendActionMask] & NSEventMaskLeftMouseDown) {
        /* the action now; what follows the mouse is the action's own */
        [self performClick:self];
        return;
    }
    _tracking = _inside = YES;
    [self highlight:YES];
}
- (void)mouseDragged:(NSEvent *)event
{
    if (!_tracking)
        return;
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    _inside = [self mouse:p inRect:[self bounds]];
    if (_inside != _highlighted)
        [self highlight:_inside];
}
- (void)mouseUp:(NSEvent *)event
{
    if (!_tracking)
        return;
    _tracking = NO;
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    BOOL inside = [self mouse:p inRect:[self bounds]];
    [self highlight:NO];
    if (inside)
        [self performClick:self];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)keyDown:(NSEvent *)event
{
    if ([[event characters] isEqualToString:@" "] && _enabled)
        [self performClick:self];
    else
        [super keyDown:event];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if (!_enabled || ![_key length] || [self isHiddenOrHasHiddenAncestor])
        return NO;
    NSEventModifierFlags relevant = NSEventModifierFlagCommand | NSEventModifierFlagOption |
                                    NSEventModifierFlagControl | NSEventModifierFlagShift;
    if (([event modifierFlags] & relevant) != (_keyMask & relevant))
        return NO;
    NSString *typed = [event charactersIgnoringModifiers];
    BOOL same = [typed isEqualToString:_key] ||
                ([_key isEqualToString:@"\r"] && [typed isEqualToString:@"\x03"]);
    if (!same)
        return NO;
    [self highlight:YES];
    [self highlight:NO];
    [self performClick:self];
    return YES;
}

- (NSSize)intrinsicContentSize
{
    CGFloat line = 0;
    NSSize t = title_size([self attributedTitle], &line);
    if (_type == NSButtonTypeSwitch || _type == NSButtonTypeRadio)
        return NSMakeSize(ceil(t.width) + 22, 18 + ceil(t.height - line));
    NSCellImagePosition pos = [self imagePosition];
    NSSize im = pos != NSNoImage ? [drawable(_image) size] : NSZeroSize;
    /* A push button is a fixed height on a Mac, so an image beside its
     * title is scaled down into the bezel rather than making the button
     * taller (freemac 1.320: Rectangle's welcome window puts a 256-point
     * picture on its Recommended button, which Interface Builder sizes
     * 145 by 32). */
    if ([self _isFixedHeightPushButton] && pos != NSImageOnly && im.height > 16)
        im = NSMakeSize(im.width * 16 / im.height, 16);
    if (pos == NSImageOnly || pos == NSImageOverlaps || ![[self title] length])
        t = im.width > 0 ? im : t;
    else if (pos == NSImageAbove || pos == NSImageBelow)
        t = NSMakeSize(fmax(t.width, im.width), t.height + im.height + 2);
    else if (im.width > 0)
        t = NSMakeSize(t.width + im.width + 4, fmax(t.height, im.height));
    if (_bezel == NSBezelStyleDisclosure)   /* a triangle, and the title beside it */
        return [[self title] length] ? NSMakeSize(13 + 4 + ceil(t.width), fmax(13, ceil(t.height))) : NSMakeSize(13, 13);
    if (_bezel == NSBezelStyleRoundedDisclosure)
        return NSMakeSize(21, 21);
    if (!_bordered)
        return NSMakeSize(ceil(t.width) + 4, ceil(t.height) + 2);
    if (_bezel == NSBezelStyleInline)   /* a small badge, as in a source list */
        return NSMakeSize(fmax(ceil(t.width) + 12, 18), fmax(ceil(t.height) + 2, 16));
    if (_bezel == NSBezelStyleHelpButton)
        return NSMakeSize(25, 25);
    /* a small or mini button is the size Interface Builder gives it, so a
     * row laid out around one keeps its height (freemac 1.NEXT: VLC's mini
     * Reset buttons, 39 by 17, had a regular button's 60 by 32 and slipped
     * out of the panel they sit in) */
    NSControlSize size = [self controlSize];
    if (_bezel == NSBezelStyleRoundRect)
        return NSMakeSize(ceil(t.width) + 16, size == NSControlSizeSmall || size == NSControlSizeMini ? 17 : 19);
    if (pos == NSImageOnly)
        return NSMakeSize(fmax(ceil(t.width) + 16, 32), fmax(32, ceil(t.height) + 10));
    if (_bezel == NSBezelStyleRounded && size == NSControlSizeSmall)
        return NSMakeSize(ceil(t.width) + 25, 28);
    if (_bezel == NSBezelStyleRounded && size == NSControlSizeMini)
        return NSMakeSize(ceil(t.width) + 20, 16);
    return NSMakeSize(fmax(ceil(t.width) + 28, 60), fmax(32, ceil(t.height) + 10));
}

/* A regular rounded push button is drawn as a 22-point bezel in the middle
 * of its frame, 6 points in from each side (below); Auto Layout lines up
 * the bezel, as a Mac lines up its push buttons' alignment rects (freemac
 * 1.250). Its intrinsic size above is the frame it wants. */
- (BOOL)_isRegularPushButton
{
    return [self _isFixedHeightPushButton] && [self imagePosition] != NSImageOnly &&
           [self controlSize] == NSControlSizeRegular;
}
- (BOOL)_isFixedHeightPushButton
{
    return _bordered && _bezel == NSBezelStyleRounded && _type != NSButtonTypeSwitch && _type != NSButtonTypeRadio &&
           !([[self title] length] == 0 && drawable(_image) && [drawable(_image) size].height > 16);
}
/* A checkbox or radio button is drawn in an 18-point frame, and Auto Layout
 * lines up the middle of it: 14 points for a regular one, 2 in from the top
 * and bottom, so that a nib's checkboxes 20 points apart are 6 apart by
 * their constraints; 12 for a small one (freemac 1.348, MacDown's Markdown
 * and Rendering settings). */
- (NSEdgeInsets)alignmentRectInsets
{
    if ((_type == NSButtonTypeSwitch || _type == NSButtonTypeRadio) && [self imagePosition] != NSImageOnly) {
        NSControlSize size = [self controlSize];
        if (size == NSControlSizeRegular)
            return NSEdgeInsetsMake(2, 0, 2, 0);
        if (size == NSControlSizeSmall)
            return NSEdgeInsetsMake(3, 0, 3, 0);
    }
    if (![self _isRegularPushButton])
        return [super alignmentRectInsets];
    return NSEdgeInsetsMake(5, 6, 5, 6);   /* a 32-point frame round a 22-point bezel */
}
- (BOOL)_intrinsicSizeIsFrameSize
{
    static IMP mine;
    if (!mine)
        mine = class_getMethodImplementation([NSButton class], @selector(intrinsicContentSize));
    return class_getMethodImplementation(object_getClass(self), @selector(intrinsicContentSize)) == mine;
}

/* ---- drawing ---------------------------------------------------------------------- */

- (BOOL)_isDefault { return [_key isEqualToString:@"\r"] && _bordered; }

/* The image (scaled down to fit if need be) and the title, placed as the
 * image position says. */
- (void)_drawContentIn:(NSRect)rect color:(NSColor *)color
{
    NSImage *image = drawable(_state == NSControlStateValueOn && drawable(_alternateImage) ? _alternateImage : _image);
    NSCellImagePosition pos = image ? [self imagePosition] : NSNoImage;
    if (pos == NSNoImage) {
        [self _drawTitleIn:rect color:color];
        return;
    }
    NSSize s = [image size];
    BOOL titled = [[self title] length] && pos != NSImageOnly;
    CGFloat maxW = rect.size.width, maxH = rect.size.height;
    if (s.width > maxW || s.height > maxH || _imageScaling == NSImageScaleProportionallyUpOrDown) {
        CGFloat k = fmin(maxW / s.width, maxH / s.height);
        if (_imageScaling != NSImageScaleProportionallyUpOrDown)
            k = fmin(k, 1);
        s = NSMakeSize(s.width * k, s.height * k);
    }
    NSSize t = titled ? ALineSize([self attributedTitle], NULL, NULL) : NSZeroSize;
    NSRect img = NSMakeRect(NSMidX(rect) - s.width / 2, NSMidY(rect) - s.height / 2, s.width, s.height);
    NSRect text = rect;
    if (titled && pos != NSImageOverlaps) {
        BOOL flipped = [self isFlipped];
        if (pos == NSImageAbove || pos == NSImageBelow) {
            CGFloat total = s.height + 2 + t.height, top = NSMidY(rect) + total / 2;
            BOOL imageTop = (pos == NSImageAbove) != flipped;
            img.origin.y = imageTop ? top - s.height : top - total;
            text.origin.y = imageTop ? top - total : top - t.height;
            text.size.height = t.height;
        } else {
            BOOL imageFirst = pos != NSImageRight && pos != NSImageTrailing;
            CGFloat total = s.width + 4 + ceil(t.width);
            CGFloat x0 = _alignment == NSTextAlignmentLeft ? rect.origin.x : NSMidX(rect) - total / 2;
            /* too wide for the button: the picture keeps its place at its
             * edge and the title is the part cut off (freemac 1.409: the
             * 30-point picture buttons on Stats's last setup page, whose
             * titles only name them) */
            if (total > rect.size.width)
                x0 = imageFirst ? rect.origin.x : NSMaxX(rect) - total;
            img.origin.x = imageFirst ? x0 : x0 + total - s.width;
            text.origin.x = imageFirst ? x0 + s.width + 4 : x0;
            text.size.width = ceil(t.width) + 1;
        }
    }
    img = NSMakeRect(round(img.origin.x), round(img.origin.y), s.width, s.height);
    [image _drawInControlRect:img color:_tint ?: color fraction:_enabled ? 1 : 0.5];
    if (titled) {
        NSTextAlignment saved = _alignment;
        if (pos != NSImageOverlaps && pos != NSImageAbove && pos != NSImageBelow)
            _alignment = NSTextAlignmentLeft;
        [self _drawTitleIn:text color:color];
        _alignment = saved;
    }
}

/* A button with a title draws it centred up and down, so its baseline
 * moves with its middle (the solver's rule, NSLayoutConstraint.m). One
 * with only a picture keeps the view's own rule. */
- (int)_baselineRule:(BOOL)last offset:(CGFloat *)offset
{
    NSCellImagePosition pos = _image ? [self imagePosition] : NSNoImage;
    if (![[self title] length] || pos == NSImageOnly || pos == NSImageAbove || pos == NSImageBelow) {
        *offset = 0;
        return ABaselineAboveBottom;
    }
    NSFont *f = [self font];
    *offset = ([f ascender] + [f descender]) / 2;
    return ABaselineBelowMiddle;
}
- (CGFloat)firstBaselineOffsetFromTop
{
    CGFloat o;
    if ([self _baselineRule:NO offset:&o] != ABaselineBelowMiddle)
        return [self frame].size.height;
    return [self frame].size.height / 2 + o;
}
- (CGFloat)lastBaselineOffsetFromBottom
{
    CGFloat o;
    if ([self _baselineRule:YES offset:&o] != ABaselineBelowMiddle)
        return 0;
    return [self frame].size.height / 2 - o;
}
- (CGFloat)baselineOffsetFromBottom { return [self lastBaselineOffsetFromBottom]; }

- (void)_drawTitleIn:(NSRect)rect color:(NSColor *)color
{
    NSAttributedString *t = [self attributedTitle];
    if ([self _showsAlternateTitle])
        t = _attributedAlternateTitle ?: AAttributed(_alternateTitle, [self font], color);
    else if (!_attributedTitle)
        t = AAttributed(_title, [self font], color);
    NSArray *lines = title_lines(t);
    CGFloat line = 0;
    NSSize all = title_size(t, &line);
    if ([self _wrapsTitleIn:rect]) {
        lines = title_wrapped(t, rect.size.width);
        all.height = line * [lines count];
    }
    if (lines) {
        CGFloat top = [self isFlipped] ? NSMidY(rect) - all.height / 2 : NSMidY(rect) + all.height / 2;
        for (NSAttributedString *l in lines) {
            NSRect r = NSMakeRect(rect.origin.x, [self isFlipped] ? top : top - line, rect.size.width, line);
            if ([l length])
                [self _drawOneLine:l in:r];
            top += [self isFlipped] ? line : -line;
        }
        return;
    }
    [self _drawOneLine:t in:rect];
}
/* A checkbox or radio button whose line break mode is word wrapping wraps
 * its title to the width beside its box, as a Mac does, when its frame has
 * room for a second line; in a frame one line high it stays on one line,
 * so a nib's checkbox a little narrower than Ferry's text isn't cut in two
 * (freemac 1.417). */
- (BOOL)_wrapsTitleIn:(NSRect)rect
{
    if ((_type != NSButtonTypeSwitch && _type != NSButtonTypeRadio) || [self lineBreakMode] != NSLineBreakByWordWrapping)
        return NO;
    CGFloat line = 0;
    NSSize all = title_size([self attributedTitle], &line);
    return all.width > rect.size.width + 0.5 && rect.size.height >= 18 + line - 1;
}
/* The size a checkbox or radio button takes with its title wrapped to fit
 * a width (Ferry's own, for SwiftUI's toggles). */
- (NSSize)_ferrySizeWrappedToWidth:(CGFloat)width
{
    NSSize whole = [self intrinsicContentSize];
    if ((_type != NSButtonTypeSwitch && _type != NSButtonTypeRadio) || width >= whole.width)
        return whole;
    CGFloat line = 0;
    NSAttributedString *t = [self attributedTitle];
    title_size(t, &line);
    NSArray *lines = title_wrapped(t, fmax(width - 22, 1));
    CGFloat w = 0;
    for (NSAttributedString *l in lines)
        w = fmax(w, ALineSize(l, NULL, NULL).width);
    return NSMakeSize(fmin(ceil(w) + 22, whole.width), 18 + ceil(line * ([lines count] - 1)));
}
- (void)_drawOneLine:(NSAttributedString *)t in:(NSRect)rect
{
    CGFloat a, d;
    NSSize s = ALineSize(t, &a, &d);
    CGFloat x = rect.origin.x;
    if (_alignment == NSTextAlignmentCenter)
        x = NSMidX(rect) - s.width / 2;
    else if (_alignment == NSTextAlignmentRight)
        x = NSMaxX(rect) - s.width;
    CGFloat baseline = floor(NSMidY(rect) - (a + d) / 2 + d);
    if ([self isFlipped])
        baseline = ceil(NSMidY(rect) + (a + d) / 2 - d);
    ADrawLine(t, round(x), baseline);
}

/* Whether this button is a toolbar item's view. */
- (BOOL)_inToolbar
{
    static Class bar;
    if (!bar)
        bar = NSClassFromString(@"AToolbarView");
    for (NSView *v = [self superview]; v; v = [v superview])
        if ([v isKindOfClass:bar])
            return YES;
    return NO;
}

/* A textured button that is a toolbar item's view (freemac 1.289), as
 * NetNewsWire's are: drawn as the toolbar draws its own items, a 28-point
 * rounded box, with its picture at a toolbar's size; a system symbol is
 * drawn 17 points tall whatever size it was made at, so it reads as a
 * toolbar icon rather than a text-sized glyph, and any other picture is
 * only made smaller to fit. */
- (void)_drawToolbarButtonIn:(NSRect)b text:(NSColor *)text dim:(CGFloat)dim
{
    CGFloat h = fmin(b.size.height - 2, 28), w = fmax(fmin(b.size.width, 40), fmin(b.size.width, h + 4));
    NSRect box = NSMakeRect(round(NSMidX(b) - w / 2), round(NSMidY(b) - h / 2), w, h);
    BOOL on = keeps_state(_type) && _state == NSControlStateValueOn;
    AFillRoundedRect(NSInsetRect(box, 0, 1), 6, [NSColor colorWithWhite:1 alpha:0.9 * dim],
                     [NSColor colorWithWhite:0 alpha:0.12 * dim]);
    if (_highlighted || on)
        AFillRoundedRect(NSInsetRect(box, 0, 1), 6, [NSColor colorWithWhite:0 alpha:_highlighted ? 0.14 : 0.08], nil);
    NSImage *image = drawable(_state == NSControlStateValueOn && drawable(_alternateImage) ? _alternateImage : _image);
    if (!image || [self imagePosition] == NSNoImage || ([[self title] length] && [self imagePosition] != NSImageOnly &&
                                                         [self imagePosition] != NSImageOverlaps)) {
        [self _drawContentIn:NSInsetRect(box, 6, 1) color:[text colorWithAlphaComponent:0.62 * dim]];
        return;
    }
    NSSize s = [image size];
    CGFloat maxW = box.size.width - 8, maxH = fmin(box.size.height - 6, 20);
    CGFloat k = fmin(maxW / fmax(s.width, 1), maxH / fmax(s.height, 1));
    if ([image _ferrySymbolName])
        k = fmin(k, 17 / fmax(s.height, 1));
    else
        k = fmin(k, 1);
    s = NSMakeSize(s.width * k, s.height * k);
    NSRect ir = NSMakeRect(round(NSMidX(box) - s.width / 2), round(NSMidY(box) - s.height / 2), s.width, s.height);
    [image _drawInControlRect:ir color:_tint ?: [NSColor colorWithWhite:0 alpha:0.62] fraction:_enabled ? 1 : 0.4];
}

- (void)drawRect:(NSRect)dirty
{
    if (_transparent)
        return;
    NSRect b = [self bounds];
    BOOL focused = [[self window] firstResponder] == self && [[self window] isKeyWindow];
    CGFloat dim = _enabled ? 1 : 0.45;
    BOOL dark = AViewIsDark(self);   /* in a HUD panel: light on dark */
    NSColor *text = [(dark ? ADarkText(nil) : [NSColor controlTextColor]) colorWithAlphaComponent:0.88 * dim];

    if (_type == NSButtonTypeSwitch || _type == NSButtonTypeRadio) {
        CGFloat size = 14;
        NSRect box = NSMakeRect(b.origin.x + 1, floor(NSMidY(b) - size / 2), size, size);
        /* beside the first line of a wrapped title (freemac 1.417) */
        NSRect title = NSMakeRect(NSMaxX(box) + 6, b.origin.y, NSMaxX(b) - NSMaxX(box) - 6, b.size.height);
        if ([self _wrapsTitleIn:title])
            box.origin.y = [self isFlipped] ? b.origin.y + 2 : NSMaxY(b) - 2 - size;
        BOOL on = _state != NSControlStateValueOff;
        NSColor *fill = on ? (_highlighted ? [accent() shadowWithLevel:0.2] : accent())
                      : dark ? [NSColor colorWithWhite:1 alpha:_highlighted ? 0.3 : 0.15]
                             : (_highlighted ? [NSColor colorWithWhite:0.88 alpha:1] : [NSColor whiteColor]);
        fill = [fill colorWithAlphaComponent:[fill alphaComponent] * dim];
        NSColor *edge = on ? nil : [NSColor colorWithWhite:dark ? 1 : 0 alpha:0.3 * dim];
        CGFloat radius = _type == NSButtonTypeRadio ? size / 2 : 3.5;
        AFillRoundedRect(box, radius, fill, edge);
        if (on) {
            [[NSColor colorWithWhite:1 alpha:dim] set];
            if (_type == NSButtonTypeRadio) {
                [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(box, 4.5, 4.5)] fill];
            } else if (_state == NSControlStateValueMixed) {
                NSRectFill(NSMakeRect(box.origin.x + 3.5, NSMidY(box) - 1, size - 7, 2));
            } else {
                NSBezierPath *tick = [NSBezierPath bezierPath];
                BOOL f = [self isFlipped];
                CGFloat y0 = box.origin.y, h = size;
                #define Y(v) (f ? y0 + h - (v) : y0 + (v))
                [tick moveToPoint:NSMakePoint(box.origin.x + 3.5, Y(7.2))];
                [tick lineToPoint:NSMakePoint(box.origin.x + 6, Y(4.5))];
                [tick lineToPoint:NSMakePoint(box.origin.x + 10.5, Y(10))];
                #undef Y
                [tick setLineWidth:2];
                [tick setLineCapStyle:NSLineCapStyleRound];
                [tick setLineJoinStyle:NSLineJoinStyleRound];
                [tick stroke];
            }
        }
        if (focused)
            AFillRoundedRect(NSInsetRect(box, -2, -2), radius + 2, nil, [NSColor keyboardFocusIndicatorColor]);
        [self _drawTitleIn:NSMakeRect(NSMaxX(box) + 6, b.origin.y, NSMaxX(b) - NSMaxX(box) - 6, b.size.height)
                     color:text];
        return;
    }

    /* a disclosure triangle (freemac 1.NEXT): a grey chevron, pointing at
     * its title when closed and down when open, as an outline's are */
    if (_bezel == NSBezelStyleDisclosure) {
        NSColor *c = dark ? ADarkText([NSColor secondaryLabelColor]) : [NSColor secondaryLabelColor];
        c = [c colorWithAlphaComponent:[c alphaComponent] * dim * (_highlighted ? 0.6 : 1)];
        CGFloat side = fmin(13, fmin(b.size.width, b.size.height));
        NSRect r = NSMakeRect(b.origin.x, floor(NSMidY(b) - side / 2), side, side);
        ATableDrawChevron(r, _state == NSControlStateValueOn, c, [self isFlipped]);
        if ([[self title] length])
            [self _drawTitleIn:NSMakeRect(NSMaxX(r) + 4, b.origin.y, NSMaxX(b) - NSMaxX(r) - 4, b.size.height)
                         color:text];
        return;
    }
    /* a rounded button with a chevron that points down to open and up to
     * close */
    if (_bezel == NSBezelStyleRoundedDisclosure) {
        CGFloat side = fmin(fmin(b.size.width, b.size.height) - 2, 21);
        NSRect box = NSMakeRect(round(NSMidX(b) - side / 2), round(NSMidY(b) - side / 2), side, side);
        NSColor *fill = dark ? [NSColor colorWithWhite:1 alpha:_highlighted ? 0.32 : 0.18]
                             : (_highlighted ? [NSColor colorWithWhite:0.85 alpha:1] : [NSColor whiteColor]);
        AFillRoundedRect(box, 5, [fill colorWithAlphaComponent:[fill alphaComponent] * dim],
                         [NSColor colorWithWhite:dark ? 1 : 0 alpha:(dark ? 0.12 : 0.22) * dim]);
        if (focused)
            AFillRoundedRect(NSInsetRect(box, -2.5, -2.5), 7.5, nil, [NSColor keyboardFocusIndicatorColor]);
        BOOL open = _state == NSControlStateValueOn;
        /* drawn pointing down, or up by drawing it as the other way up */
        ATableDrawChevron(box, YES, text, open ? ![self isFlipped] : [self isFlipped]);
        return;
    }

    if (!_bordered) {
        [self _drawContentIn:b color:_highlighted ? [text shadowWithLevel:0.4] : text];
        return;
    }

    if (_bezel == NSBezelStyleInline) {
        /* a pill-shaped badge, filling the frame's height up to a line's */
        CGFloat h = fmin(b.size.height, 18);
        NSRect pill = NSMakeRect(b.origin.x, floor(NSMidY(b) - h / 2), b.size.width, h);
        NSColor *fill = [NSColor colorWithWhite:0 alpha:(_highlighted ? 0.4 : 0.25) * dim];
        AFillRoundedRect(pill, h / 2, fill, nil);
        [self _drawContentIn:NSInsetRect(pill, 4, 0) color:[NSColor colorWithWhite:1 alpha:dim]];
        return;
    }
    if (_bezel == NSBezelStyleHelpButton) {
        /* a round button with a question mark, 21 points across at most */
        CGFloat d = fmin(fmin(b.size.width, b.size.height) - 2, 21);
        NSRect circle = NSMakeRect(round(NSMidX(b) - d / 2), round(NSMidY(b) - d / 2), d, d);
        NSColor *fill = _highlighted ? [NSColor colorWithWhite:0.85 alpha:1] : [NSColor whiteColor];
        AFillRoundedRect(circle, d / 2, [fill colorWithAlphaComponent:dim], [NSColor colorWithWhite:0 alpha:0.22 * dim]);
        if (focused)
            AFillRoundedRect(NSInsetRect(circle, -2.5, -2.5), d / 2 + 2.5, nil, [NSColor keyboardFocusIndicatorColor]);
        NSAttributedString *q = AAttributed(@"?", [NSFont boldSystemFontOfSize:fmax(d * 0.62, 8)], text);
        CGFloat a, de;
        NSSize qs = ALineSize(q, &a, &de);
        CGFloat baseline = [self isFlipped] ? ceil(NSMidY(circle) + (a + de) / 2 - de)
                                            : floor(NSMidY(circle) - (a + de) / 2 + de);
        ADrawLine(q, round(NSMidX(circle) - qs.width / 2), baseline);
        return;
    }
    if ((_bezel == NSBezelStyleTexturedRounded || _bezel == NSBezelStyleTexturedSquare) && [self _inToolbar]) {
        [self _drawToolbarButtonIn:b text:text dim:dim];
        return;
    }
    /* a rounded push button, drawn in the middle of a taller frame as a Mac
     * does for the classic 32-point button frame */
    /* a large control's bezel is taller (freemac 1.231) */
    CGFloat h = fmin(b.size.height - 4, [self controlSize] == NSControlSizeLarge ? 28 : 22);
    CGFloat inset = b.size.height >= 28 ? 6 : 2;
    if (drawable(_image) && [drawable(_image) size].height > 16)   /* a tall image gets a tall bezel */
        h = fmax(h, fmin(b.size.height - 4, [drawable(_image) size].height + 8));
    NSRect bezel = NSMakeRect(b.origin.x + inset, floor(NSMidY(b) - h / 2), b.size.width - 2 * inset, h);
    BOOL pressedOn = keeps_state(_type) && _state == NSControlStateValueOn;
    NSColor *fill, *edge;
    if ([self _isDefault] || pressedOn) {
        fill = _highlighted ? [accent() shadowWithLevel:0.2] : accent();
        edge = nil;
        text = [NSColor colorWithWhite:1 alpha:dim];
    } else if (AViewIsDark(self)) {   /* a HUD panel's button: light on dark */
        fill = [NSColor colorWithWhite:1 alpha:_highlighted ? 0.32 : 0.18];
        edge = [NSColor colorWithWhite:1 alpha:0.12];
        text = ADarkText(text);
    } else {
        fill = _highlighted ? [NSColor colorWithWhite:0.85 alpha:1] : [NSColor whiteColor];
        edge = [NSColor colorWithWhite:0 alpha:0.22];
    }
    if (_bezelColor && !_highlighted) {
        fill = _bezelColor;
        /* the words in white over a dark bezel colour, as a Mac draws a
         * tinted button's (freemac 1.419) */
        CGFloat c[4] = {1, 1, 1, 1};
        [fill getRed:&c[0] green:&c[1] blue:&c[2] alpha:&c[3]];
        if (c[3] > 0.5 && 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2] < 0.7)
            text = [NSColor colorWithWhite:1 alpha:dim];
        edge = nil;
    }
    AFillRoundedRect(bezel, 5, [fill colorWithAlphaComponent:[fill alphaComponent] * dim], edge);
    if (focused)
        AFillRoundedRect(NSInsetRect(bezel, -2.5, -2.5), 7.5, nil, [NSColor keyboardFocusIndicatorColor]);
    [self _drawContentIn:NSInsetRect(bezel, [self imagePosition] == NSImageOnly ? 4 : 8, 1) color:text];
}
@end

/* ---- NSTextField --------------------------------------------------------------------- */

/* A text field made in code has no cell, as Ferry's controls keep their
 * state themselves. One that a program asks for (wxWidgets' labels set
 * their text, wrapping and alignment through [field cell]) is made then,
 * holding the field's settings, and passes what is set on it back to the
 * field (freemac 1.263). */
@interface FerryFieldCell : NSTextFieldCell {
@public
    BOOL _quiet; /* being filled from the field */
}
@end

@interface NSTextField (FerryFieldCell)
- (void)_cellSetWraps:(BOOL)wraps;
@end

#define FIELD ((NSTextField *)(_quiet ? nil : [self controlView]))
@implementation FerryFieldCell
/* what is read comes from the field, which may have changed since the cell
 * was made: SWT sizes its text fields by their cell's size (freemac 1.NEXT) */
- (id)objectValue { return FIELD ? [FIELD objectValue] : [super objectValue]; }
- (NSString *)stringValue { return FIELD ? [FIELD stringValue] : [super stringValue]; }
- (NSAttributedString *)attributedStringValue { return FIELD ? [FIELD attributedStringValue] : [super attributedStringValue]; }
- (NSFont *)font { return FIELD ? [FIELD font] : [super font]; }
- (void)setObjectValue:(id)v { [super setObjectValue:v]; [FIELD setObjectValue:v]; }
- (void)setStringValue:(NSString *)v { [super setStringValue:v]; [FIELD setStringValue:v]; }
- (void)setAttributedStringValue:(NSAttributedString *)v
{
    [super setAttributedStringValue:v];
    NSTextField *f = FIELD;
    if (!f)
        return;
    [f setAttributedStringValue:v];
    /* a paragraph style over the whole text sets the field's alignment and line breaks */
    NSParagraphStyle *style = [v length] ? [v attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (style) {
        [f setAlignment:[style alignment]];
        [f setLineBreakMode:[style lineBreakMode]];
    }
}
- (void)setFont:(NSFont *)v { [super setFont:v]; [FIELD setFont:v]; }
- (void)setAlignment:(NSTextAlignment)v { [super setAlignment:v]; [FIELD setAlignment:v]; }
- (void)setLineBreakMode:(NSLineBreakMode)v { [super setLineBreakMode:v]; [FIELD setLineBreakMode:v]; }
- (void)setWraps:(BOOL)v { [super setWraps:v]; [FIELD _cellSetWraps:v]; }
- (void)setEditable:(BOOL)v { [super setEditable:v]; [FIELD setEditable:v]; }
- (void)setSelectable:(BOOL)v { [super setSelectable:v]; [FIELD setSelectable:v]; }
- (void)setBezeled:(BOOL)v { [super setBezeled:v]; [FIELD setBezeled:v]; }
- (void)setBordered:(BOOL)v { [super setBordered:v]; [FIELD setBordered:v]; }
- (void)setEnabled:(BOOL)v { [super setEnabled:v]; [FIELD setEnabled:v]; }
- (void)setDrawsBackground:(BOOL)v { [super setDrawsBackground:v]; [FIELD setDrawsBackground:v]; }
- (void)setBackgroundColor:(NSColor *)v { [super setBackgroundColor:v]; [FIELD setBackgroundColor:v]; }
- (void)setTextColor:(NSColor *)v { [super setTextColor:v]; [FIELD setTextColor:v]; }
- (void)setPlaceholderString:(NSString *)v { [super setPlaceholderString:v]; [FIELD setPlaceholderString:v]; }
- (void)setUsesSingleLineMode:(BOOL)v { [super setUsesSingleLineMode:v]; [FIELD setUsesSingleLineMode:v]; }
@end
#undef FIELD

@implementation NSTextField {
    NSString *_placeholder;
    NSAttributedString *_placeholderAttributed;
    BOOL _editable, _selectable, _bezeled, _bordered, _drawsBackground, _singleLine;
    NSTextFieldBezelStyle _bezelStyle;
    NSColor *_background, *_textColor;
    id _delegate;
    NSInteger _maxLines;
    CGFloat _preferredWidth;
    /* editing */
    BOOL _editing, _began;
    BOOL _dirty;                    /* typed since the value was last read from the text */
    NSInteger _movement;            /* how the editing is ending: an NSTextMovement */
    NSMutableString *_text;
    NSUInteger _caret, _anchor;     /* the selection runs between them */
    CGFloat _scroll;                /* how far the text is scrolled left */
}

/* A field being edited is its own field editor (see currentEditor), so to
 * a program that asks whether the first responder is an NSText, to send
 * it the field editor's cut, copy, paste and select all, it says yes while
 * it is editing: Pika's ⌘A, ⌘C and ⌘V in its colour fields (freemac 1.389).
 * It takes those calls, and the selection's and the string's. */
- (BOOL)isKindOfClass:(Class)cls
{
    if (_editing && cls == [NSText class])
        return YES;
    return [super isKindOfClass:cls];
}

+ (instancetype)labelWithString:(NSString *)string
{
    NSTextField *f = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    [f setStringValue:string];
    [f setEditable:NO];
    [f setSelectable:NO];
    [f setBezeled:NO];
    [f setDrawsBackground:NO];
    [f setTextColor:[NSColor labelColor]];
    [f sizeToFit];
    return f;
}
+ (instancetype)wrappingLabelWithString:(NSString *)string
{
    NSTextField *f = [self labelWithString:string];
    [f setLineBreakMode:NSLineBreakByWordWrapping];
    f->_maxLines = 0;
    return f;
}
+ (instancetype)labelWithAttributedString:(NSAttributedString *)string
{
    NSTextField *f = [self labelWithString:@""];
    [f setAttributedStringValue:string];
    [f sizeToFit];
    return f;
}
+ (instancetype)textFieldWithString:(NSString *)string
{
    NSTextField *f = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    [f setStringValue:string];
    [f sizeToFit];
    [f setFrameSize:NSMakeSize(fmax([f frame].size.width, 96), [f frame].size.height)];
    return f;
}

- (void)_setDefaults
{
    [super _setDefaults];
    _editable = _selectable = _bezeled = _drawsBackground = YES;
    _maxLines = 1;
}

+ (Class)cellClass { return [NSTextFieldCell class]; }

- (void)_takeFromCell:(NSCell *)cell
{
    [super _takeFromCell:cell];
    [self setObjectValue:[cell objectValue] ?: @""];
    _editable = [cell isEditable];
    _selectable = [cell isSelectable];
    _bezeled = [cell isBezeled];
    _bordered = [cell isBordered];
    _lineBreak = [cell lineBreakMode];
    if ([cell wraps] && !_editable && _lineBreak == NSLineBreakByWordWrapping)
        _maxLines = 0;
    if ([cell isKindOfClass:[NSTextFieldCell class]]) {
        NSTextFieldCell *t = (NSTextFieldCell *)cell;
        if ([t placeholderAttributedString])
            [self setPlaceholderAttributedString:[t placeholderAttributedString]];
        else
            [self setPlaceholderString:[t placeholderString]];
        _drawsBackground = [t drawsBackground];
        if ([t backgroundColor])
            [self setBackgroundColor:[t backgroundColor]];
        if ([t textColor])
            [self setTextColor:[t textColor]];
    }
}

- (void)dealloc
{
    [_placeholder release];
    [_placeholderAttributed release];
    [_background release];
    [_textColor release];
    [_text release];
    [super dealloc];
}

- (NSString *)placeholderString { return _placeholder; }
- (void)setPlaceholderString:(NSString *)s
{
    id wasPlaceholder = _placeholder;
    _placeholder = [s copy];
    [wasPlaceholder release];
    [self setNeedsDisplay:YES];
}
- (NSAttributedString *)placeholderAttributedString { return _placeholderAttributed; }
- (void)setPlaceholderAttributedString:(NSAttributedString *)s
{
    id wasPlaceholderAttributed = _placeholderAttributed;
    _placeholderAttributed = [s copy];
    [wasPlaceholderAttributed release];
    [self setNeedsDisplay:YES];
}
- (BOOL)isEditable { return _editable; }
- (void)setEditable:(BOOL)f
{
    _editable = f;
    if (f)
        _selectable = YES;
}
- (BOOL)isSelectable { return _selectable; }
- (void)setSelectable:(BOOL)f { _selectable = f; }
- (BOOL)isBezeled { return _bezeled; }
- (void)setBezeled:(BOOL)f
{
    _bezeled = f;
    if (f)
        _bordered = NO;
    [self setNeedsDisplay:YES];
}
- (BOOL)isBordered { return _bordered; }
/* Bordered and bezeled are a field's two kinds of frame: setting either
 * takes the other away, and a field told it has no border has no frame at
 * all, as on a Mac (a field made in code is bezeled, and the usual way to
 * make it a bare label, as Flycut's bezel does, is -setBordered:NO). */
- (void)setBordered:(BOOL)f
{
    _bordered = f;
    _bezeled = NO;
    [self setNeedsDisplay:YES];
}
- (NSTextFieldBezelStyle)bezelStyle { return _bezelStyle; }
- (void)setBezelStyle:(NSTextFieldBezelStyle)s { _bezelStyle = s; }
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)f
{
    _drawsBackground = f;
    [self setNeedsDisplay:YES];
}
- (NSColor *)backgroundColor { return _background ?: [NSColor textBackgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c
{
    id wasBackground = _background;
    _background = [c retain];
    [wasBackground release];
    [self setNeedsDisplay:YES];
}
- (NSColor *)textColor { return _textColor ?: [NSColor textColor]; }
- (void)setTextColor:(NSColor *)c
{
    id wasTextColor = _textColor;
    _textColor = [c retain];
    [wasTextColor release];
    [self setNeedsDisplay:YES];
}
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d { _delegate = d; }
- (NSInteger)maximumNumberOfLines { return _maxLines; }
- (void)setMaximumNumberOfLines:(NSInteger)n { _maxLines = n; }
- (CGFloat)preferredMaxLayoutWidth { return _preferredWidth; }
- (void)setPreferredMaxLayoutWidth:(CGFloat)w { _preferredWidth = w; }
- (BOOL)usesSingleLineMode { return _singleLine; }
- (void)setUsesSingleLineMode:(BOOL)f { _singleLine = f; }

- (NSCell *)cell
{
    NSCell *c = [super cell];
    if (c || [[self class] cellClass] != [NSTextFieldCell class])
        return c;
    FerryFieldCell *f = [[FerryFieldCell alloc] init];
    f->_quiet = YES;
    [f setObjectValue:[self objectValue]];
    [f setFont:[self font]];
    [f setAlignment:[self alignment]];
    [f setLineBreakMode:[self lineBreakMode]];
    [f setWraps:_lineBreak == NSLineBreakByWordWrapping && _maxLines != 1];
    [f setEditable:_editable];
    [f setSelectable:_selectable];
    [f setBezeled:_bezeled];
    [f setBordered:_bordered];
    [f setEnabled:[self isEnabled]];
    [f setDrawsBackground:_drawsBackground];
    [f setTextColor:[self textColor]];
    if (_background)
        [f setBackgroundColor:_background];
    [f setPlaceholderString:_placeholder];
    [f setUsesSingleLineMode:_singleLine];
    [f setFormatter:[self formatter]];
    f->_quiet = NO;
    [self setCell:f];
    [f release];
    return f;
}

/* a cell told to wrap makes a label wrap its words, with no limit of lines */
- (void)_cellSetWraps:(BOOL)wraps
{
    if (wraps) {
        _lineBreak = NSLineBreakByWordWrapping;
        if (!_editable)
            _maxLines = 0;
    } else if (_lineBreak == NSLineBreakByWordWrapping) {
        _lineBreak = NSLineBreakByClipping;
        _maxLines = 1;
    }
    [self setNeedsDisplay:YES];
}

- (NSString *)stringValue { return _editing ? [[_text copy] autorelease] : [super stringValue]; }
- (void)setObjectValue:(id)value
{
    /* a label placed by constraints grows or shrinks with its text, as on a
     * Mac: MacPass's "wrong password" message was cut to the width of the
     * text in its nib (freemac 1.364) */
    BOOL measure = AConstraintsInUse && !_editable && [self superview] && ![self translatesAutoresizingMaskIntoConstraints];
    NSSize before = measure ? [self intrinsicContentSize] : NSZeroSize;
    [super setObjectValue:value];
    if (measure && !NSEqualSizes(before, [self intrinsicContentSize]))
        [self invalidateIntrinsicContentSize];
    if (_editing) {
        [_text setString:[self _editingString]];
        _caret = _anchor = [_text length];
        _dirty = NO;
    }
}

/* The text editing starts from: with a formatter, its editing string. */
- (NSString *)_editingString
{
    if (_formatter && _value && ![_value isKindOfClass:[NSString class]]) {
        NSString *s = [_formatter editingStringForObjectValue:_value];
        if (s)
            return s;
    }
    return [super stringValue];
}

/* What was typed becomes the value. With a formatter it is read with
 * getObjectValue:forString:errorDescription:; if that fails and complain is
 * YES, the field beeps and its delegate may accept the string as it is
 * (control:didFailToFormatString:errorDescription:). The delegate may also
 * refuse a value (control:isValidObject:). NO keeps the editing going. */
- (BOOL)_commitText:(BOOL)complain
{
    NSString *s = [[_text copy] autorelease];
    id obj = s;
    if (_formatter) {
        NSString *error = nil;
        obj = nil;
        if (![_formatter getObjectValue:&obj forString:s errorDescription:&error]) {
            if (!complain)
                return NO;
            NSBeep();
            if (![_delegate respondsToSelector:@selector(control:didFailToFormatString:errorDescription:)] ||
                ![_delegate control:self didFailToFormatString:s errorDescription:error])
                return NO;
            obj = s;
        }
    }
    if (complain && [_delegate respondsToSelector:@selector(control:isValidObject:)] &&
        ![_delegate control:self isValidObject:obj]) {
        NSBeep();
        return NO;
    }
    [super setObjectValue:obj];
    _dirty = NO;
    return YES;
}

/* Whether the field hides what is typed. A Mac's field asks its cell, so a
 * field whose cell an app swaps between a secure cell and a plain one shows
 * the password or bullets as the cell says: MacPass's eye button does that
 * (freemac 1.364). A field with no cell of its own goes by its class. */
- (BOOL)_hidesText
{
    NSCell *c = [super cell];
    if (c && ![c isKindOfClass:[FerryFieldCell class]])
        return [c isKindOfClass:[NSSecureTextFieldCell class]];
    return [self isKindOfClass:[NSSecureTextField class]];
}

/* What is shown: bullets in a secure field. */
- (NSString *)_shown:(NSString *)s
{
    if (![self _hidesText])
        return s;
    /* a secure cell that echoes no bullets shows nothing, as on a Mac */
    NSCell *c = [super cell];
    if ([c isKindOfClass:[NSSecureTextFieldCell class]] && ![(NSSecureTextFieldCell *)c echosBullets])
        return @"";
    NSMutableString *m = [NSMutableString string];
    for (NSUInteger i = 0; i < [s length]; i++)
        [m appendString:@"•"];
    return m;
}

- (NSSize)intrinsicContentSize
{
    /* a wrapping label with no width to wrap at, in a stack of views one
     * above the other, is as wide as its text up to the stack's width and
     * wraps there, rather than at whatever width its frame had: GitUp's
     * commit message wrapped after two words (freemac 1.404) */
    NSView *sup = [self superview];
    if ([self _wrapsFromTop] && !_editable && _preferredWidth <= 0 && [sup isKindOfClass:[NSStackView class]] &&
        [(NSStackView *)sup orientation] == NSUserInterfaceLayoutOrientationVertical) {
        NSEdgeInsets in = [(NSStackView *)sup edgeInsets];
        CGFloat room = NSWidth([sup bounds]) - in.left - in.right;
        if (room > 4) {
            CGFloat w = fmin([self _textSizeUnbounded:YES].width, floor(room));
            CGFloat saved = _preferredWidth;
            _preferredWidth = w - 4;
            NSSize t = [self _textSize];
            _preferredWidth = saved;
            return NSMakeSize(w, t.height);
        }
    }
    NSSize s = [self _textSize];
    /* an editable field has no width of its own, as on a Mac: its frame or
     * its constraints give it one, not what is typed (freemac 1.225); so
     * has a bezeled or bordered box that clips its line, made read-only after it
     * loaded: Vienna's article address bar took a long link's width and
     * widened its pane (freemac 1.366) */
    if (_editable || ((_bezeled || _bordered) && _lineBreak == NSLineBreakByClipping))
        s.width = -1;
    return s;
}
/* Its baselines as it draws its text (-_baseline): a wrapping label's
 * first line hangs from its top and its last sits on its bottom; any
 * other field centres its line, so the baseline moves with its middle.
 * What a field reports is the same, from its present frame. */
- (BOOL)_wrapsFromTop
{
    return !(_bezeled || _bordered) && _lineBreak == NSLineBreakByWordWrapping && _maxLines != 1;
}
- (int)_baselineRule:(BOOL)last offset:(CGFloat *)offset
{
    NSFont *f = [self font];
    CGFloat a = [f ascender], d = -[f descender];
    if ([self _wrapsFromTop]) {
        *offset = last ? d : a;
        return last ? ABaselineAboveBottom : ABaselineBelowTop;
    }
    *offset = (a - d) / 2;
    return ABaselineBelowMiddle;
}
- (CGFloat)firstBaselineOffsetFromTop
{
    CGFloat o;
    int rule = [self _baselineRule:NO offset:&o];
    return rule == ABaselineBelowTop ? o : [self frame].size.height / 2 + o;
}
- (CGFloat)lastBaselineOffsetFromBottom
{
    CGFloat o;
    int rule = [self _baselineRule:YES offset:&o];
    return rule == ABaselineAboveBottom ? o : [self frame].size.height / 2 - o;
}
- (CGFloat)baselineOffsetFromBottom { return [self lastBaselineOffsetFromBottom]; }
/* sizing to fit is to what it shows, editable or not */
/* A wrapping field sized to fit takes the width of its text on one line
 * (or its preferred width), not the width it had, as on a Mac: wxWidgets
 * sizes its labels this way and wraps them itself (freemac 1.296, KiCad). */
- (void)sizeToFit
{
    [self setFrameSize:[self _textSizeUnbounded:YES]];
}
/* A wrapping label that a Mac shows on one line stays on one line, a
 * little narrowed when it is a few points too long. Ferry's fonts are a
 * little wider than a Mac's and a nib leaves a label no more room than a
 * Mac needs, so "Download to:" in Transmission's Add window went onto two
 * lines and "Group:" lost its colon to a second line it had no room for
 * (freemac 1.402). It holds when the label's frame has room for one line
 * only and its text is at most about a tenth too wide. Returns the
 * text's width on one line, or 0 when it wraps as usual. */
- (CGFloat)_oneLineSqueezeWidth
{
    if (_editable || _editing || _bezeled || _bordered || _preferredWidth > 0 ||
        _lineBreak != NSLineBreakByWordWrapping || _maxLines == 1)
        return 0;
    NSString *text = [self _shown:[self stringValue]];
    if (![text length] || [text rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location != NSNotFound)
        return 0;
    NSRect tr = [self _textRect];
    NSFont *f = [self font];
    CGFloat line = [f ascender] - [f descender];
    if (tr.size.width <= 0 || tr.size.height <= 0 || tr.size.height >= 2 * line)
        return 0;
    CGFloat one = ALineSize(AAttributed(text, f, nil), NULL, NULL).width;
    if (one <= tr.size.width || one > tr.size.width * 1.1 + 1)
        return 0;
    return one;
}

- (NSSize)_textSize { return [self _textSizeUnbounded:NO]; }
- (NSSize)_textSizeUnbounded:(BOOL)unbounded
{
    NSAttributedString *s = [self _drawn:[self _shown:[self stringValue]] font:[self font] color:nil keepColor:YES];
    NSSize t;
    if (!unbounded && [self _oneLineSqueezeWidth] > 0) {
        t = NSMakeSize([self _textRect].size.width, ALineSize(s, NULL, NULL).height);
    } else if (_lineBreak == NSLineBreakByWordWrapping && _maxLines != 1) {
        CGFloat w = _preferredWidth > 0 ? _preferredWidth
                  : (!unbounded && [self frame].size.width > 0 ? [self frame].size.width - 4 : 1e6);
        /* never so narrow that a word must break between its letters:
         * Ferry's fonts are a little wider than a Mac's, and a nib leaves a
         * label no more room than a Mac needs (Mos's title, freemac 1.321) */
        if (w < 1e6 && _preferredWidth <= 0) {
            CGFloat word = 0;
            for (NSString *one in [[s string] componentsSeparatedByCharactersInSet:
                                                  [NSCharacterSet whitespaceAndNewlineCharacterSet]])
                if ([one length])
                    word = fmax(word, ALineSize(AAttributed(one, [self font], nil), NULL, NULL).width);
            if (word > w)
                w = ceil(word);
        }
        t = [s boundingRectWithSize:NSMakeSize(w, 0) options:NSStringDrawingUsesLineFragmentOrigin].size;
        /* no taller than the lines it may show, as on a Mac: NetNewsWire
         * sizes its article rows by a field of 3 lines (freemac 1.278) */
        if (_maxLines > 1) {
            NSMutableString *probe = [NSMutableString stringWithString:@"X"];
            for (NSInteger i = 1; i < _maxLines; i++)
                [probe appendString:@"\nX"];
            NSAttributedString *lines = AAttributed(probe, [self font], nil);
            CGFloat most = [lines boundingRectWithSize:NSMakeSize(1e6, 0) options:NSStringDrawingUsesLineFragmentOrigin].size.height;
            if (t.height > most)
                t.height = most;
        }
    } else if (!_editable && !_singleLine && [[s string] rangeOfString:@"\n"].location != NSNotFound) {
        // A label with its own line breaks (wxWidgets' Wrap inserts them)
        // measures as its widest line by all its lines, as on a Mac.
        t = [s boundingRectWithSize:NSMakeSize(1e6, 0) options:NSStringDrawingUsesLineFragmentOrigin].size;
    } else {
        t = ALineSize(s, NULL, NULL);
    }
    if (_bezeled || _bordered)
        return NSMakeSize(ceil(t.width) + 8, fmax(ceil(t.height) + 6, 22));
    return NSMakeSize(ceil(t.width) + 4, ceil(t.height));
}

/* ---- editing ------------------------------------------------------------------------- */

/* A disabled field takes no clicks, typing or Tab, as on a Mac: MacPass's
 * password sheet keeps its fields off until Password is ticked (freemac
 * 1.364). */
- (BOOL)acceptsFirstResponder
{
    return (_editable || _selectable) && [self isEnabled] && ![self refusesFirstResponder];
}

/* Turned off while it is being typed in, it keeps what was typed and stops. */
- (void)setEnabled:(BOOL)flag
{
    [super setEnabled:flag];
    if (!flag && _editing && [[self window] firstResponder] == self && ![self _editingTable])
        [[self window] makeFirstResponder:nil];
}

- (void)_startEditing
{
    _editing = YES;
    _began = _dirty = NO;
    [_text release];
    _text = [[self _editingString] mutableCopy];
    _anchor = 0;
    _caret = [_text length];     /* everything selected, as on a Mac */
    _scroll = 0;
    [self setNeedsDisplay:YES];
}

- (BOOL)becomeFirstResponder
{
    if (![self isEnabled])
        return NO;
    [self _startEditing];
    return YES;
}

/* A field that became first responder without NSTextField's own
 * becomeFirstResponder (Eclipse's SWT answers it itself for a one-line
 * field, and then selects the text, as a Mac starts the field editor then)
 * starts its editing on that, or on a click (freemac 1.NEXT, DBeaver). */
- (void)_startEditingIfFirstResponder
{
    if (!_editing && [[self window] firstResponder] == self)
        [self _startEditing];
}

- (void)_post:(NSNotificationName)name selector:(SEL)sel
{
    NSDictionary *info = [name isEqualToString:NSControlTextDidEndEditingNotification]
                             ? @{NSTextMovementUserInfoKey : @(_movement)}
                             : nil;
    NSNotification *n = [NSNotification notificationWithName:name object:self userInfo:info];
    if ([_delegate respondsToSelector:sel])
        ((void (*)(id, SEL, id))objc_msgSend)(_delegate, sel, n);
    [[NSNotificationCenter defaultCenter] postNotification:n];
}

/* The table whose cell this field is being edited in, if any. */
- (NSTableView *)_editingTable
{
    for (NSView *v = [self superview]; v; v = [v superview])
        if ([v isKindOfClass:[NSTableView class]])
            return [(NSTableView *)v _isEditingField:self] ? (NSTableView *)v : nil;
    return nil;
}
- (NSInteger)_textMovement { return _movement; }
- (void)_setTextMovement:(NSInteger)m { _movement = m; }
/* Puts back the value editing started with (Escape in a table's cell). */
- (void)_discardEditsTo:(id)value
{
    if (!_editing)
        return;
    [super setObjectValue:value];
    [_text setString:[self _editingString]];
    _caret = _anchor = [_text length];
    _dirty = NO;
    [self setNeedsDisplay:YES];
}
- (void)_placeCaretAtEnd
{
    if (_editing)
        _caret = _anchor = [_text length];
    [self setNeedsDisplay:YES];
}

- (BOOL)resignFirstResponder
{
    NSTableView *table = [[[self _editingTable] retain] autorelease];
    if (_editing) {
        /* the delegate may keep the editing going, unless it is cancelled;
         * the field is its own field editor, which the delegate is given
         * (Gas Mask reads the new name from it; nil read as a name with a
         * slash in it, freemac 1.NEXT) */
        if (_began && _movement != NSTextMovementCancel &&
            [_delegate respondsToSelector:@selector(control:textShouldEndEditing:)] &&
            ![_delegate control:self textShouldEndEditing:(NSText *)self]) {
            _movement = NSTextMovementOther;
            return NO;
        }
        /* a formatter that can't read the text keeps the editing going */
        if (_movement != NSTextMovementCancel && (_dirty || !_formatter) && ![self _commitText:_dirty]) {
            _movement = NSTextMovementOther;
            return NO;
        }
        [[self retain] autorelease];
        BOOL changed = _began && _movement != NSTextMovementCancel;
        _editing = NO;
        if (_movement == NSTextMovementCancel && !_formatter)
            [super setObjectValue:[[_text copy] autorelease]];
        if (changed)
            ABindingsPush(self, NO);
        /* in a table, the field's action is sent when editing ends with a
         * change, or by Return, so that its target can find the row with
         * rowForView: */
        if (table && _action && _movement != NSTextMovementCancel && (_began || _movement == NSTextMovementReturn))
            [self sendAction:_action to:_target];
        if (_began)
            [self textDidEndEditing:[NSNotification notificationWithName:NSTextDidEndEditingNotification object:self]];
        _began = NO;
        [_text release];
        _text = nil;
    }
    _movement = NSTextMovementOther;
    if (table)
        [table _editingFieldDidResign:self];
    [self setNeedsDisplay:YES];
    return YES;
}

/* Ends the editing and gives up what was typed. */
- (BOOL)abortEditing
{
    if (!_editing)
        return NO;
    NSTableView *table = [self _editingTable];
    if (table)
        return [table abortEditing];
    _began = _dirty = NO;
    [_text setString:[self _editingString]];
    _movement = NSTextMovementCancel;
    if ([[self window] firstResponder] == self)
        [[self window] makeFirstResponder:nil];
    else
        [self resignFirstResponder];
    return YES;
}
/* What has been typed becomes the field's value, if the formatter can read
 * it; the editing goes on. */
- (void)validateEditing
{
    if (_editing && (_dirty || !_formatter))
        [self _commitText:NO];
}

- (void)selectText:(id)sender
{
    if ([[self window] firstResponder] != self)
        [[self window] makeFirstResponder:self];
    [self _startEditingIfFirstResponder];
    _anchor = 0;
    _caret = [_text length];
    [self setNeedsDisplay:YES];
}

- (NSRange)_selection
{
    NSUInteger a = MIN(_caret, _anchor), b = MAX(_caret, _anchor);
    return NSMakeRange(a, b - a);
}

/* The field editor's calls (freemac 1.221, Ferry 0.45.0): a field being
 * edited is its own editor, so currentEditor answers the field, which takes
 * NSText's selection calls. */
- (NSText *)currentEditor { return _editing ? (NSText *)self : nil; }
- (NSRange)selectedRange { return _editing ? [self _selection] : NSMakeRange(NSNotFound, 0); }
- (void)setSelectedRange:(NSRange)r
{
    if (!_editing)
        return;
    NSUInteger n = [_text length], start = MIN(r.location, n);
    _anchor = start;
    _caret = start + MIN(r.length, n - start);
    [self setNeedsDisplay:YES];
}
- (NSString *)string { return [self stringValue]; }
- (void)setString:(NSString *)s { [self setStringValue:s ?: @""]; }

/* A Mac field editor tells its field through these NSText delegate methods,
 * and the field's own versions post the control notifications. Ferry's
 * field edits its own text, so it calls them itself, and a subclass that
 * overrides them, as Eclipse's SWT does to send its modify events, still
 * sees each change (freemac 1.NEXT). */
- (void)textDidBeginEditing:(NSNotification *)n
{
    [self _post:NSControlTextDidBeginEditingNotification selector:@selector(controlTextDidBeginEditing:)];
}
- (void)textDidChange:(NSNotification *)n
{
    [self _post:NSControlTextDidChangeNotification selector:@selector(controlTextDidChange:)];
}
- (void)textDidEndEditing:(NSNotification *)n
{
    [self _post:NSControlTextDidEndEditingNotification selector:@selector(controlTextDidEndEditing:)];
}

- (void)_changed
{
    if (!_began) {
        _began = YES;
        [self textDidBeginEditing:[NSNotification notificationWithName:NSTextDidBeginEditingNotification object:self]];
    }
    _dirty = YES;
    [self textDidChange:[NSNotification notificationWithName:NSTextDidChangeNotification object:self]];
    if (_continuous || ABindingsWantContinuous(self)) {
        [self validateEditing];
        ABindingsPush(self, YES);
    }
    if (_continuous)
        [self sendAction:_action to:_target];
    [self setNeedsDisplay:YES];
}

- (void)_replaceSelectionWith:(NSString *)s
{
    if (!_editable) {
        NSBeep();
        return;
    }
    /* the first change asks the delegate whether editing may begin */
    if (!_began && [_delegate respondsToSelector:@selector(control:textShouldBeginEditing:)] &&
        ![_delegate control:self textShouldBeginEditing:(NSText *)self]) {
        NSBeep();
        return;
    }
    NSRange r = [self _selection];
    if (_formatter) {
        /* the formatter may refuse the text as it would be, or give its own */
        NSMutableString *proposed = [[_text mutableCopy] autorelease];
        [proposed replaceCharactersInRange:r withString:s];
        NSString *fixed = nil, *error = nil;
        if (![_formatter isPartialStringValid:proposed newEditingString:&fixed errorDescription:&error]) {
            if ([_delegate respondsToSelector:@selector(control:didFailToValidatePartialString:errorDescription:)])
                [_delegate control:self didFailToValidatePartialString:proposed errorDescription:error];
            if (!fixed) {
                NSBeep();
                return;
            }
            [_text setString:fixed];
            _caret = _anchor = [_text length];
            [self _changed];
            return;
        }
    }
    [_text replaceCharactersInRange:r withString:s];
    _caret = _anchor = r.location + [s length];
    [self _changed];
}

- (void)keyDown:(NSEvent *)event
{
    if (_editing)
        [self interpretKeyEvents:@[ event ]];
    else
        [super keyDown:event];
}

- (void)insertText:(id)string
{
    NSString *s = [string isKindOfClass:[NSAttributedString class]] ? [string string] : string;
    if (_maxLines == 1)
        s = [[s componentsSeparatedByString:@"\n"] componentsJoinedByString:@" "];
    [self _replaceSelectionWith:s];
}

- (void)doCommandBySelector:(SEL)sel
{
    if ([_delegate respondsToSelector:@selector(control:textView:doCommandBySelector:)] &&
        [_delegate control:self textView:nil doCommandBySelector:sel])
        return;
    [super doCommandBySelector:sel];
}

/* The previous or next character boundary, keeping surrogate pairs whole. */
- (NSUInteger)_step:(NSUInteger)i forward:(BOOL)forward
{
    NSUInteger n = [_text length];
    if (forward) {
        if (i >= n)
            return n;
        i++;
        if (i < n && is_low_surrogate([_text characterAtIndex:i]))
            i++;
        return i;
    }
    if (i == 0)
        return 0;
    i--;
    if (i > 0 && is_low_surrogate([_text characterAtIndex:i]))
        i--;
    return i;
}

- (NSUInteger)_word:(NSUInteger)i forward:(BOOL)forward
{
    NSUInteger n = [_text length];
    NSCharacterSet *letters = [NSCharacterSet alphanumericCharacterSet];
    if (forward) {
        while (i < n && ![letters characterIsMember:[_text characterAtIndex:i]])
            i++;
        while (i < n && [letters characterIsMember:[_text characterAtIndex:i]])
            i++;
    } else {
        while (i > 0 && ![letters characterIsMember:[_text characterAtIndex:i - 1]])
            i--;
        while (i > 0 && [letters characterIsMember:[_text characterAtIndex:i - 1]])
            i--;
    }
    return i;
}

- (void)_moveTo:(NSUInteger)i select:(BOOL)select
{
    _caret = i;
    if (!select)
        _anchor = i;
    [self setNeedsDisplay:YES];
}

- (void)_deleteTo:(NSUInteger)i
{
    if ([self _selection].length == 0) {
        _anchor = i;
        if (_anchor == _caret)
            return;
    }
    [self _replaceSelectionWith:@""];
}

- (void)deleteBackward:(id)sender { [self _deleteTo:[self _step:_caret forward:NO]]; }
- (void)deleteForward:(id)sender { [self _deleteTo:[self _step:_caret forward:YES]]; }
- (void)deleteWordBackward:(id)sender { [self _deleteTo:[self _word:_caret forward:NO]]; }
- (void)deleteWordForward:(id)sender { [self _deleteTo:[self _word:_caret forward:YES]]; }
- (void)deleteToBeginningOfLine:(id)sender { [self _deleteTo:0]; }
- (void)deleteToEndOfLine:(id)sender { [self _deleteTo:[_text length]]; }
- (void)deleteToEndOfParagraph:(id)sender { [self _deleteTo:[_text length]]; }

/* The clipboard: the general pasteboard, which is this system's clipboard. */
- (void)copy:(id)sender
{
    NSRange r = [self _selection];
    if (!_editing || !r.length || [self _hidesText]) {
        NSBeep();
        return;
    }
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setString:[_text substringWithRange:r] forType:NSPasteboardTypeString];
}
- (void)cut:(id)sender
{
    if (!_editable || ![self _selection].length || [self _hidesText]) {
        NSBeep();
        return;
    }
    [self copy:sender];
    [self _replaceSelectionWith:@""];
}
- (void)paste:(id)sender
{
    NSString *s = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
    if (!s || !_editing) {
        NSBeep();
        return;
    }
    [self insertText:s];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL a = [item action];
    if (a == @selector(copy:))
        return _editing && [self _selection].length && ![self _hidesText];
    if (a == @selector(cut:))
        return _editing && _editable && [self _selection].length && ![self _hidesText];
    if (a == @selector(paste:))
        return _editing && _editable &&
               [[NSPasteboard generalPasteboard] availableTypeFromArray:@[ NSPasteboardTypeString ]] != nil;
    if (a == @selector(selectAll:))
        return _editing;
    return YES;
}
- (void)moveLeft:(id)sender
{
    NSRange r = [self _selection];
    [self _moveTo:r.length ? r.location : [self _step:_caret forward:NO] select:NO];
}
- (void)moveRight:(id)sender
{
    NSRange r = [self _selection];
    [self _moveTo:r.length ? NSMaxRange(r) : [self _step:_caret forward:YES] select:NO];
}
- (void)moveBackward:(id)sender { [self moveLeft:sender]; }
- (void)moveForward:(id)sender { [self moveRight:sender]; }
- (void)moveLeftAndModifySelection:(id)sender { [self _moveTo:[self _step:_caret forward:NO] select:YES]; }
- (void)moveRightAndModifySelection:(id)sender { [self _moveTo:[self _step:_caret forward:YES] select:YES]; }
- (void)moveWordLeft:(id)sender { [self _moveTo:[self _word:_caret forward:NO] select:NO]; }
- (void)moveWordRight:(id)sender { [self _moveTo:[self _word:_caret forward:YES] select:NO]; }
- (void)moveWordLeftAndModifySelection:(id)sender { [self _moveTo:[self _word:_caret forward:NO] select:YES]; }
- (void)moveWordRightAndModifySelection:(id)sender { [self _moveTo:[self _word:_caret forward:YES] select:YES]; }
- (void)moveToBeginningOfLine:(id)sender { [self _moveTo:0 select:NO]; }
- (void)moveToEndOfLine:(id)sender { [self _moveTo:[_text length] select:NO]; }
- (void)moveToBeginningOfLineAndModifySelection:(id)sender { [self _moveTo:0 select:YES]; }
- (void)moveToEndOfLineAndModifySelection:(id)sender { [self _moveTo:[_text length] select:YES]; }
- (void)moveToBeginningOfParagraph:(id)sender { [self moveToBeginningOfLine:sender]; }
- (void)moveToEndOfParagraph:(id)sender { [self moveToEndOfLine:sender]; }
- (void)moveToBeginningOfDocument:(id)sender { [self moveToBeginningOfLine:sender]; }
- (void)moveToEndOfDocument:(id)sender { [self moveToEndOfLine:sender]; }
- (void)moveToBeginningOfDocumentAndModifySelection:(id)sender { [self moveToBeginningOfLineAndModifySelection:sender]; }
- (void)moveToEndOfDocumentAndModifySelection:(id)sender { [self moveToEndOfLineAndModifySelection:sender]; }
- (void)moveUp:(id)sender { [self moveToBeginningOfLine:sender]; }
- (void)moveDown:(id)sender { [self moveToEndOfLine:sender]; }
- (void)moveUpAndModifySelection:(id)sender { [self moveToBeginningOfLineAndModifySelection:sender]; }
- (void)moveDownAndModifySelection:(id)sender { [self moveToEndOfLineAndModifySelection:sender]; }
- (void)selectAll:(id)sender
{
    if (!_editing)
        return;
    _anchor = 0;
    _caret = [_text length];
    [self setNeedsDisplay:YES];
}
- (void)noop:(id)sender {}

/* Return sends the action; then, as in a Mac dialog, the window's default
 * button gets the key too. */
- (void)insertNewline:(id)sender
{
    NSTableView *table = [self _editingTable];
    if (table) {
        [table _endEditingWithMovement:NSTextMovementReturn];
        return;
    }
    if (_maxLines != 1 && !_singleLine) {
        [self _replaceSelectionWith:@"\n"];
        return;
    }
    if ((_dirty || !_formatter) && ![self _commitText:_dirty])
        return;   /* the formatter couldn't read it: the editing goes on */
    if (_formatter) {
        /* shown again as the formatter writes it */
        [_text setString:[self _editingString]];
    }
    if (_began)
        ABindingsPush(self, NO);
    [self sendAction:_action to:_target];
    NSEvent *e = [[self window] currentEvent];
    if (e && [e type] == NSEventTypeKeyDown)
        [[self window] performKeyEquivalent:e];
    _anchor = 0;
    _caret = [_text length];
    [self setNeedsDisplay:YES];
}
- (void)insertNewlineIgnoringFieldEditor:(id)sender { [self _replaceSelectionWith:@"\n"]; }
- (void)insertTab:(id)sender
{
    NSTableView *table = [self _editingTable];
    if (table) {
        [table _endEditingWithMovement:NSTextMovementTab];
        return;
    }
    _movement = NSTextMovementTab;
    [[self window] selectKeyViewFollowingView:self];
    _movement = NSTextMovementOther;
}
- (void)insertBacktab:(id)sender
{
    NSTableView *table = [self _editingTable];
    if (table) {
        [table _endEditingWithMovement:NSTextMovementBacktab];
        return;
    }
    _movement = NSTextMovementBacktab;
    [[self window] selectKeyViewPrecedingView:self];
    _movement = NSTextMovementOther;
}
- (void)insertTabIgnoringFieldEditor:(id)sender { [self _replaceSelectionWith:@"\t"]; }
- (void)cancelOperation:(id)sender
{
    NSTableView *table = [self _editingTable];
    if (table) {
        [table _endEditingWithMovement:NSTextMovementCancel];
        return;
    }
    /* a button whose key is Escape takes it first; if none does, the
     * command goes on up the responder chain, where a window controller
     * or a panel may close the window (freemac 1.404, TextMate's Find
     * window) */
    NSEvent *e = [[self window] currentEvent];
    if (e && [e type] == NSEventTypeKeyDown && [[self window] performKeyEquivalent:e])
        return;
    [[self nextResponder] doCommandBySelector:@selector(cancelOperation:)];
}

/* ---- layout and drawing -------------------------------------------------------------- */

- (NSRect)_textRect
{
    NSRect b = [self bounds];
    if (_bezeled || _bordered)
        return NSInsetRect(b, 4, 2);
    return NSInsetRect(b, 2, 0);
}

- (CGFloat)_baseline
{
    NSRect r = [self _textRect];
    NSFont *f = [self font];
    CGFloat a = [f ascender], d = -[f descender];
    /* a box with room for more than a line shows its text from the top,
     * as it is typed in and when it isn't, whether it wraps or keeps to
     * one line; one a line tall keeps its line in the middle (freemac
     * 1.407: NetNewsWire's New Feed address box, a tall one-line box, had
     * the address in its middle while it was typed, then at its top) */
    BOOL tall = r.size.height >= 2 * (a + d) + 4;
    BOOL centred = (_bezeled || _bordered) ? !tall : !(_lineBreak == NSLineBreakByWordWrapping && _maxLines != 1);
    if (centred) {
        CGFloat y = floor(NSMidY(r) - (a + d) / 2 + d);
        return [self isFlipped] ? ceil(NSMidY(r) + (a + d) / 2 - d) : y;
    }
    return [self isFlipped] ? r.origin.y + a : NSMaxY(r) - a;
}

/* Where character i of the shown text starts, in view coordinates. */
- (CGFloat)_xOfIndex:(NSUInteger)i line:(CTLineRef)line
{
    return [self _textRect].origin.x - _scroll + CTLineGetOffsetForStringIndex(line, (CFIndex)i, NULL);
}

- (NSUInteger)_indexAtX:(CGFloat)x
{
    NSString *s = [self _shown:_editing ? _text : [self stringValue]];
    CTLineRef line = make_line(s, [self font], nil);
    CFIndex i = CTLineGetStringIndexForPosition(line, CGPointMake(x - [self _textRect].origin.x + _scroll, 0));
    CFRelease(line);
    if (i < 0)
        i = 0;
    if ((NSUInteger)i > [s length])
        i = (CFIndex)[s length];
    return (NSUInteger)i;
}

- (void)mouseDown:(NSEvent *)event
{
    if (!_selectable) {
        [super mouseDown:event];
        return;
    }
    if (!_editing) {
        [self _startEditingIfFirstResponder];
        return;   /* the click made us first responder, which selected everything */
    }
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    if ([event clickCount] >= 2) {
        [self selectAll:nil];
        return;
    }
    NSUInteger i = [self _indexAtX:p.x];
    [self _moveTo:i select:([event modifierFlags] & NSEventModifierFlagShift) != 0];
}

- (void)mouseDragged:(NSEvent *)event
{
    if (!_editing)
        return;
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    [self _moveTo:[self _indexAtX:p.x] select:YES];
}

/* The steps of drawing a text field that a search field (NSSearchField.m)
 * does its own way: the bezel, where the text is clipped, the placeholder. */
- (BOOL)_isEditing { return _editing; }
- (void)_drawBezelInRect:(NSRect)b focused:(BOOL)focused
{
    /* in a HUD panel a field is a see-through dark box with a light edge */
    BOOL dark = AViewIsDark(self);
    if (_drawsBackground) {
        NSColor *bg = [self backgroundColor];
        if (dark && (!_background || [_background isEqual:[NSColor textBackgroundColor]] ||
                     [_background isEqual:[NSColor controlBackgroundColor]] || [_background isEqual:[NSColor whiteColor]]))
            bg = [NSColor colorWithWhite:1 alpha:0.08];
        [bg setFill];
        NSRectFill(b);
    }
    [[NSColor colorWithWhite:(dark ? 1 : 0) alpha:(dark ? 0.22 : _bezeled ? 0.25 : 0.5)] setFill];
    NSFrameRect(b);
    if (focused) {
        [[NSColor keyboardFocusIndicatorColor] setStroke];
        NSBezierPath *ring = [NSBezierPath bezierPathWithRect:NSInsetRect(b, 1, 1)];
        [ring setLineWidth:2];
        [ring stroke];
    }
}
- (NSRect)_clipRect { return NSInsetRect([self bounds], 1, 1); }
- (NSAttributedString *)_shownPlaceholder
{
    if (_placeholderAttributed)
        return _placeholderAttributed;
    return _placeholder ? AAttributed(_placeholder, [self font], AViewIsDark(self) ? ADarkText([NSColor placeholderTextColor])
                                                                                  : [NSColor placeholderTextColor])
                        : nil;
}

/* The text to draw: the field's font and colour, with the runs of an
 * attributed value on top (a bold word, a colour), as on a Mac. When the
 * field's colour was changed for a selected row, the value's own colours
 * give way to it (freemac 1.404, TextMate's Find All results). */
- (NSAttributedString *)_drawn:(NSString *)shown font:(NSFont *)font color:(NSColor *)color keepColor:(BOOL)keep
{
    NSAttributedString *plain = AAttributed(shown, font, color);
    id value = _editing && _editable ? nil : [self objectValue];
    if (![value isKindOfClass:[NSAttributedString class]] || ![[value string] isEqualToString:shown])
        return plain;
    NSMutableAttributedString *m = [[plain mutableCopy] autorelease];
    [value enumerateAttributesInRange:NSMakeRange(0, [value length]) options:0
                           usingBlock:^(NSDictionary *attrs, NSRange r, BOOL *stop) {
        NSMutableDictionary *d = [[attrs mutableCopy] autorelease];
        /* the field's own alignment and line breaks win over the text's,
         * but the room the text puts between its lines stays (freemac
         * 1.436: SwiftUI's lineSpacing, a label's paragraph style) */
        NSParagraphStyle *ps = d[NSParagraphStyleAttributeName];
        [d removeObjectForKey:NSParagraphStyleAttributeName];
        if ([ps isKindOfClass:[NSParagraphStyle class]] && ([ps lineSpacing] > 0 || [ps lineHeightMultiple] > 0 ||
                                                             [ps paragraphSpacing] > 0 || [ps paragraphSpacingBefore] > 0)) {
            NSMutableParagraphStyle *room = [[[NSMutableParagraphStyle alloc] init] autorelease];
            [room setLineSpacing:[ps lineSpacing]];
            [room setLineHeightMultiple:[ps lineHeightMultiple]];
            /* and between its paragraphs (freemac 1.438) */
            [room setParagraphSpacing:[ps paragraphSpacing]];
            [room setParagraphSpacingBefore:[ps paragraphSpacingBefore]];
            d[NSParagraphStyleAttributeName] = room;
        }
        if (keep)
            [d removeObjectForKey:NSForegroundColorAttributeName];
        if ([d count])
            [m addAttributes:d range:r];
    }];
    return m;
}

- (void)drawRect:(NSRect)dirty
{
    NSRect b = [self bounds];
    BOOL focused = _editing && [[self window] isKeyWindow];
    if (_bezeled || _bordered) {
        [self _drawBezelInRect:b focused:focused];
    } else if (_drawsBackground) {
        [[self backgroundColor] setFill];
        NSRectFill(b);
    }

    NSRect tr = [self _textRect];
    NSFont *font = [self font];
    NSColor *color = _enabled ? [self textColor] : [NSColor disabledControlTextColor];
    if (AViewIsDark(self))
        color = ADarkText(color);
    BOOL keepColor = !_enabled;
    /* on a selected table row (its cell's background is emphasized) the
     * usual label colours turn white, as on a Mac */
    if (_enabled && !_editing && [_cell backgroundStyle] == NSBackgroundStyleEmphasized) {
        keepColor = YES;
        NSColor *c = [self textColor];
        if ([c isEqual:[NSColor labelColor]] || [c isEqual:[NSColor textColor]] || [c isEqual:[NSColor controlTextColor]])
            color = [NSColor whiteColor];
        else if ([c isEqual:[NSColor secondaryLabelColor]] || [c isEqual:[NSColor tertiaryLabelColor]])
            color = [NSColor colorWithWhite:1 alpha:0.8];
    }

    CGFloat squeeze = [self _oneLineSqueezeWidth];
    BOOL wrapping = _lineBreak == NSLineBreakByWordWrapping && _maxLines != 1 && squeeze <= 0;
    /* a label whose text has line breaks shows each line, as on a Mac (1.263) */
    BOOL lines = !_editable && !_singleLine &&
                 [[self stringValue] rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location != NSNotFound;
    /* (so does a label that can only be selected, when it is selected:
     * TextMate's Terminal settings opened with its notes picked, and drew
     * them as one line, freemac 1.404) */
    if ((!_editing || !_editable) && (wrapping || lines)) {
        NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
        [style setAlignment:_alignment];
        if (!wrapping)
            [style setLineBreakMode:_lineBreak];
        NSMutableAttributedString *s =
            [[[self _drawn:[self stringValue] font:font color:color keepColor:keepColor] mutableCopy] autorelease];
        NSParagraphStyle *room = [s length] ? [s attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL] : nil;
        if (room) {
            [style setLineSpacing:[room lineSpacing]];
            [style setLineHeightMultiple:[room lineHeightMultiple]];
            [style setParagraphSpacing:[room paragraphSpacing]];
            [style setParagraphSpacingBefore:[room paragraphSpacingBefore]];
        }
        [s addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, [s length])];
        [s drawInRect:tr];
        return;
    }

    NSString *text = _editing ? _text : [self stringValue];
    NSString *shown = [self _shown:text];
    CGFloat baseline = [self _baseline];
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext];
    CGContextSaveGState(cg);
    CGContextClipToRect(cg, [self _clipRect]);

    if (![shown length]) {
        NSAttributedString *ph = [self _shownPlaceholder];
        if (ph)
            ADrawLine(ph, tr.origin.x, baseline);
    }

    NSAttributedString *drawn = [self _drawn:shown font:font color:color keepColor:keepColor];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef)drawn);
    double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    /* a label too long for its room ends in an ellipsis when it truncates,
     * as on a Mac (SwiftUI's one-line texts, UTM's list, freemac 1.309).
     * A few points over is left clipped: Ferry's fonts are a little wider
     * than a Mac's, and an app's nib leaves its labels no more room than
     * a Mac needs, so there a whole word would give way to the ellipsis. */
    if (!_editing && width > tr.size.width + 3 && tr.size.width > 0 &&
        (_lineBreak == NSLineBreakByTruncatingTail || _lineBreak == NSLineBreakByTruncatingHead ||
         _lineBreak == NSLineBreakByTruncatingMiddle)) {
        NSString *cut = truncated(shown, font, color, tr.size.width, _lineBreak);
        CFRelease(line);
        shown = cut;
        drawn = AAttributed(shown, font, color);
        line = make_line(shown, font, color);
        width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    }
    CGFloat x = tr.origin.x;
    if (_editing) {
        /* keep the caret in view */
        CGFloat cx = CTLineGetOffsetForStringIndex(line, (CFIndex)_caret, NULL);
        if (cx - _scroll > tr.size.width - 2)
            _scroll = cx - tr.size.width + 2;
        if (cx - _scroll < 0)
            _scroll = cx;
        x -= _scroll;
    } else if (width < tr.size.width) {
        if (_alignment == NSTextAlignmentRight)
            x = NSMaxX(tr) - width;
        else if (_alignment == NSTextAlignmentCenter)
            x = NSMidX(tr) - width / 2;
    }
    CGFloat a = [font ascender], d = -[font descender];
    CGFloat top = [self isFlipped] ? baseline - a : baseline + a;
    CGFloat lineBottom = [self isFlipped] ? baseline + d : baseline - d;
    if (_editing) {
        NSRange sel = [self _selection];
        if (sel.length) {
            CGFloat x0 = x + CTLineGetOffsetForStringIndex(line, (CFIndex)sel.location, NULL);
            CGFloat x1 = x + CTLineGetOffsetForStringIndex(line, (CFIndex)NSMaxRange(sel), NULL);
            [(focused ? [NSColor selectedTextBackgroundColor] : [NSColor colorWithWhite:0.86 alpha:1]) setFill];
            NSRectFill(NSMakeRect(x0, fmin(top, lineBottom), x1 - x0, fabs(top - lineBottom)));
        }
    }
    if ([shown length] && squeeze > 0) {
        /* narrowed to its room, from its left edge */
        CGFloat x0 = tr.origin.x;
        CGContextSaveGState(cg);
        CGContextTranslateCTM(cg, x0, 0);
        CGContextScaleCTM(cg, tr.size.width / squeeze, 1);
        CGContextTranslateCTM(cg, -x0, 0);
        ADrawLine(drawn, x0, baseline);
        CGContextRestoreGState(cg);
    } else if ([shown length])
        ADrawLine(drawn, round(x * 2) / 2, baseline);
    if (_editing && focused && [self _selection].length == 0) {
        CGFloat cx = round(x + CTLineGetOffsetForStringIndex(line, (CFIndex)_caret, NULL)) + 0.5;
        [[NSColor textColor] setStroke];
        [NSBezierPath strokeLineFromPoint:NSMakePoint(cx, fmin(top, lineBottom))
                                  toPoint:NSMakePoint(cx, fmax(top, lineBottom))];
    }
    CFRelease(line);
    CGContextRestoreGState(cg);
}
/* For a subclass that changes the text being edited itself (a combo box
 * completing what was typed): the text and its selection, with no
 * notifications. */
- (void)_setEditingText:(NSString *)text selectedRange:(NSRange)range
{
    if (!_editing) {
        [self setStringValue:text];
        return;
    }
    [_text setString:text];
    NSUInteger n = [_text length];
    _anchor = MIN(range.location, n);
    _caret = MIN(NSMaxRange(range), n);
    _dirty = YES;
    [self setNeedsDisplay:YES];
}
- (NSRange)_selectedTextRange
{
    return _editing ? [self _selection] : NSMakeRange(NSNotFound, 0);
}
@end

@implementation NSSecureTextField
@end
