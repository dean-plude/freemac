/* SPDX-License-Identifier: GPL-3.0-or-later
 * PDFKit's annotations, borders and widget looks (freemac 1.NEXT), written
 * for freemac from Apple's public PDFKit documentation and the PDF
 * specification's annotation keys; no Apple code or headers were used.
 * Built without ARC.
 *
 * An annotation keeps its values under the PDF's own keys (/Rect, /C,
 * /Contents and so on), so -valueForAnnotationKey:, the properties and a
 * program's own keys all read the same store. One read from a file stays
 * tied to Poppler's annotation, and Poppler draws it with the page, until
 * something that changes how it looks is set: then it's taken off
 * Poppler's page and drawn here from then on, as the ones a program makes
 * are. Drawing is plain: shapes, lines with their ends, ink, highlight,
 * underline and strike-out over the text, free text, a note icon and a
 * stamp's name. */
#import "APDFKit.h"

NSString *const FerryPDFAnnotationChangedNotification = @"FerryPDFAnnotationChanged";

PDFAnnotationKey const PDFAnnotationKeyAppearanceDictionary = @"/AP";
PDFAnnotationKey const PDFAnnotationKeyAppearanceState = @"/AS";
PDFAnnotationKey const PDFAnnotationKeyBorder = @"/Border";
PDFAnnotationKey const PDFAnnotationKeyColor = @"/C";
PDFAnnotationKey const PDFAnnotationKeyContents = @"/Contents";
PDFAnnotationKey const PDFAnnotationKeyFlags = @"/F";
PDFAnnotationKey const PDFAnnotationKeyDate = @"/M";
PDFAnnotationKey const PDFAnnotationKeyName = @"/NM";
PDFAnnotationKey const PDFAnnotationKeyPage = @"/P";
PDFAnnotationKey const PDFAnnotationKeyParent = @"/Parent";
PDFAnnotationKey const PDFAnnotationKeyPopup = @"/Popup";
PDFAnnotationKey const PDFAnnotationKeyRect = @"/Rect";
PDFAnnotationKey const PDFAnnotationKeySubtype = @"/Subtype";
PDFAnnotationKey const PDFAnnotationKeyTitle = @"/T";
PDFAnnotationKey const PDFAnnotationKeyAction = @"/A";
PDFAnnotationKey const PDFAnnotationKeyAdditionalActions = @"/AA";
PDFAnnotationKey const PDFAnnotationKeyBorderStyle = @"/BS";
PDFAnnotationKey const PDFAnnotationKeyDefaultAppearance = @"/DA";
PDFAnnotationKey const PDFAnnotationKeyDestination = @"/Dest";
PDFAnnotationKey const PDFAnnotationKeyHighlightingMode = @"/H";
PDFAnnotationKey const PDFAnnotationKeyInklist = @"/InkList";
PDFAnnotationKey const PDFAnnotationKeyInteriorColor = @"/IC";
PDFAnnotationKey const PDFAnnotationKeyLinePoints = @"/L";
PDFAnnotationKey const PDFAnnotationKeyLineEndingStyles = @"/LE";
PDFAnnotationKey const PDFAnnotationKeyIconName = @"/Name";
PDFAnnotationKey const PDFAnnotationKeyOpen = @"/Open";
PDFAnnotationKey const PDFAnnotationKeyQuadPoints = @"/QuadPoints";
PDFAnnotationKey const PDFAnnotationKeyQuadding = @"/Q";
PDFAnnotationKey const PDFAnnotationKeyTextLabel = @"/T";
PDFAnnotationKey const PDFAnnotationKeyWidgetAppearanceDictionary = @"/MK";
PDFAnnotationKey const PDFAnnotationKeyWidgetBorderColor = @"/BC";
PDFAnnotationKey const PDFAnnotationKeyWidgetBackgroundColor = @"/BG";
PDFAnnotationKey const PDFAnnotationKeyWidgetCaption = @"/CA";
PDFAnnotationKey const PDFAnnotationKeyWidgetDefaultValue = @"/DV";
PDFAnnotationKey const PDFAnnotationKeyWidgetDownCaption = @"/AC";
PDFAnnotationKey const PDFAnnotationKeyWidgetFieldFlags = @"/Ff";
PDFAnnotationKey const PDFAnnotationKeyWidgetFieldType = @"/FT";
PDFAnnotationKey const PDFAnnotationKeyWidgetMaxLen = @"/MaxLen";
PDFAnnotationKey const PDFAnnotationKeyWidgetOptions = @"/Opt";
PDFAnnotationKey const PDFAnnotationKeyWidgetRotation = @"/R";
PDFAnnotationKey const PDFAnnotationKeyWidgetRolloverCaption = @"/RC";
PDFAnnotationKey const PDFAnnotationKeyWidgetTextLabelUI = @"/TU";
PDFAnnotationKey const PDFAnnotationKeyWidgetValue = @"/V";

PDFAnnotationSubtype const PDFAnnotationSubtypeText = @"/Text";
PDFAnnotationSubtype const PDFAnnotationSubtypeLink = @"/Link";
PDFAnnotationSubtype const PDFAnnotationSubtypeFreeText = @"/FreeText";
PDFAnnotationSubtype const PDFAnnotationSubtypeLine = @"/Line";
PDFAnnotationSubtype const PDFAnnotationSubtypeSquare = @"/Square";
PDFAnnotationSubtype const PDFAnnotationSubtypeCircle = @"/Circle";
PDFAnnotationSubtype const PDFAnnotationSubtypeHighlight = @"/Highlight";
PDFAnnotationSubtype const PDFAnnotationSubtypeUnderline = @"/Underline";
PDFAnnotationSubtype const PDFAnnotationSubtypeStrikeOut = @"/StrikeOut";
PDFAnnotationSubtype const PDFAnnotationSubtypeInk = @"/Ink";
PDFAnnotationSubtype const PDFAnnotationSubtypeStamp = @"/Stamp";
PDFAnnotationSubtype const PDFAnnotationSubtypePopup = @"/Popup";
PDFAnnotationSubtype const PDFAnnotationSubtypeWidget = @"/Widget";

PDFAnnotationWidgetSubtype const PDFAnnotationWidgetSubtypeButton = @"/Btn";
PDFAnnotationWidgetSubtype const PDFAnnotationWidgetSubtypeChoice = @"/Ch";
PDFAnnotationWidgetSubtype const PDFAnnotationWidgetSubtypeSignature = @"/Sig";
PDFAnnotationWidgetSubtype const PDFAnnotationWidgetSubtypeText = @"/Tx";

PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleNone = @"/None";
PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleSquare = @"/Square";
PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleCircle = @"/Circle";
PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleDiamond = @"/Diamond";
PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleOpenArrow = @"/OpenArrow";
PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleClosedArrow = @"/ClosedArrow";

NSString *const PDFAnnotationTextIconTypeComment = @"/Comment";
NSString *const PDFAnnotationTextIconTypeKey = @"/Key";
NSString *const PDFAnnotationTextIconTypeNote = @"/Note";
NSString *const PDFAnnotationTextIconTypeHelp = @"/Help";
NSString *const PDFAnnotationTextIconTypeNewParagraph = @"/NewParagraph";
NSString *const PDFAnnotationTextIconTypeParagraph = @"/Paragraph";
NSString *const PDFAnnotationTextIconTypeInsert = @"/Insert";

PDFAnnotationHighlightingMode const PDFAnnotationHighlightingModeNone = @"/N";
PDFAnnotationHighlightingMode const PDFAnnotationHighlightingModeInvert = @"/I";
PDFAnnotationHighlightingMode const PDFAnnotationHighlightingModeOutline = @"/O";
PDFAnnotationHighlightingMode const PDFAnnotationHighlightingModePush = @"/P";

PDFBorderKey const PDFBorderKeyLineWidth = @"/W";
PDFBorderKey const PDFBorderKeyStyle = @"/S";
PDFBorderKey const PDFBorderKeyDashPattern = @"/D";

static NSString *const icon_names[] = {@"/Comment", @"/Key", @"/Note", @"/Help", @"/NewParagraph", @"/Paragraph",
                                       @"/Insert"};
static NSString *const line_names[] = {@"/None", @"/Square", @"/Circle", @"/Diamond", @"/OpenArrow", @"/ClosedArrow"};

static NSString *slashed(NSString *name)
{
    if (!name.length)
        return name;
    return [name hasPrefix:@"/"] ? name : [@"/" stringByAppendingString:name];
}
/* one spelling for each key: the slash, and /InkList however it's cased */
static NSString *key_for(NSString *key)
{
    key = slashed(key);
    if ([key caseInsensitiveCompare:@"/InkList"] == NSOrderedSame)
        return PDFAnnotationKeyInklist;
    return key;
}

/* ---- borders --------------------------------------------------------------------- */

@implementation PDFBorder {
    PDFBorderStyle _style;
    CGFloat _lineWidth, _h, _v;
    NSArray *_dash;
}
- (instancetype)init
{
    if ((self = [super init]))
        _lineWidth = 1;
    return self;
}
- (void)dealloc
{
    [_dash release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFBorder *b = [[PDFBorder alloc] init];
    b->_style = _style;
    b->_lineWidth = _lineWidth;
    b->_h = _h;
    b->_v = _v;
    b->_dash = [_dash copy];
    return b;
}
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeInteger:_style forKey:@"style"];
    [c encodeDouble:_lineWidth forKey:@"lineWidth"];
    [c encodeObject:_dash forKey:@"dashPattern"];
}
- (instancetype)initWithCoder:(NSCoder *)c
{
    if ((self = [self init])) {
        _style = [c decodeIntegerForKey:@"style"];
        _lineWidth = [c decodeDoubleForKey:@"lineWidth"];
        _dash = [[c decodeObjectForKey:@"dashPattern"] copy];
    }
    return self;
}
- (PDFBorderStyle)style { return _style; }
- (void)setStyle:(PDFBorderStyle)s { _style = s; }
- (CGFloat)lineWidth { return _lineWidth; }
- (void)setLineWidth:(CGFloat)w { _lineWidth = MAX(0, w); }
- (NSArray *)dashPattern { return _dash; }
- (void)setDashPattern:(NSArray *)d
{
    d = [d copy];
    [_dash release];
    _dash = d;
}
- (CGFloat)horizontalCornerRadius { return _h; }
- (void)setHorizontalCornerRadius:(CGFloat)r { _h = r; }
- (CGFloat)verticalCornerRadius { return _v; }
- (void)setVerticalCornerRadius:(CGFloat)r { _v = r; }
- (NSDictionary *)borderKeyValues
{
    static NSString *const styles[] = {@"/S", @"/D", @"/B", @"/I", @"/U"};
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[PDFBorderKeyLineWidth] = @(_lineWidth);
    d[PDFBorderKeyStyle] = styles[_style >= 0 && _style <= 4 ? _style : 0];
    if (_dash.count)
        d[PDFBorderKeyDashPattern] = _dash;
    return d;
}
- (void)ferryApplyTo:(NSBezierPath *)path
{
    path.lineWidth = _lineWidth;
    if (_style == kPDFBorderStyleDashed) {
        NSArray *dash = _dash.count ? _dash : @[ @3 ];
        CGFloat lengths[8];
        NSInteger n = MIN((NSInteger)dash.count, 8);
        for (NSInteger i = 0; i < n; i++)
            lengths[i] = [dash[i] doubleValue];
        [path setLineDash:lengths count:n phase:0];
    }
}
- (void)drawInRect:(NSRect)rect
{
    if (_lineWidth <= 0)
        return;
    NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSInsetRect(rect, _lineWidth / 2, _lineWidth / 2)];
    [self ferryApplyTo:p];
    if (_style == kPDFBorderStyleUnderline) {
        p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(NSMinX(rect), NSMinY(rect) + _lineWidth / 2)];
        [p lineToPoint:NSMakePoint(NSMaxX(rect), NSMinY(rect) + _lineWidth / 2)];
        p.lineWidth = _lineWidth;
    }
    [p stroke];
}
@end

/* ---- widget looks ---------------------------------------------------------------- */

@implementation PDFAppearanceCharacteristics {
    PDFWidgetControlType _controlType;
    NSColor *_bg, *_bc;
    NSInteger _rotation;
    NSString *_caption, *_rollover, *_down;
}
- (instancetype)init
{
    if ((self = [super init]))
        _controlType = kPDFWidgetUnknownControl;
    return self;
}
- (void)dealloc
{
    [_bg release];
    [_bc release];
    [_caption release];
    [_rollover release];
    [_down release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFAppearanceCharacteristics *a = [[PDFAppearanceCharacteristics alloc] init];
    a.controlType = _controlType;
    a.backgroundColor = _bg;
    a.borderColor = _bc;
    a.rotation = _rotation;
    a.caption = _caption;
    a.rolloverCaption = _rollover;
    a.downCaption = _down;
    return a;
}
- (PDFWidgetControlType)controlType { return _controlType; }
- (void)setControlType:(PDFWidgetControlType)t { _controlType = t; }
#define COPY_PROP(get, set, ivar)                                                                                        \
    -(id)get { return ivar; }                                                                                            \
    -(void)set:(id)v                                                                                                     \
    {                                                                                                                    \
        v = [v copy];                                                                                                    \
        [ivar release];                                                                                                  \
        ivar = v;                                                                                                        \
    }
COPY_PROP(backgroundColor, setBackgroundColor, _bg)
COPY_PROP(borderColor, setBorderColor, _bc)
COPY_PROP(caption, setCaption, _caption)
COPY_PROP(rolloverCaption, setRolloverCaption, _rollover)
COPY_PROP(downCaption, setDownCaption, _down)
- (NSInteger)rotation { return _rotation; }
- (void)setRotation:(NSInteger)r { _rotation = r; }
- (NSDictionary *)appearanceCharacteristicsKeyValues
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (_bg)
        d[PDFAnnotationKeyWidgetBackgroundColor] = _bg;
    if (_bc)
        d[PDFAnnotationKeyWidgetBorderColor] = _bc;
    if (_rotation)
        d[PDFAnnotationKeyWidgetRotation] = @(_rotation);
    if (_caption)
        d[PDFAnnotationKeyWidgetCaption] = _caption;
    if (_rollover)
        d[PDFAnnotationKeyWidgetRolloverCaption] = _rollover;
    if (_down)
        d[PDFAnnotationKeyWidgetDownCaption] = _down;
    return d;
}
@end

/* ---- annotations ----------------------------------------------------------------- */

/* the keys whose change alters how an annotation looks */
static BOOL changes_look(NSString *key, NSString *type)
{
    static NSSet *keys;
    if (!keys)
        keys = [[NSSet alloc] initWithObjects:@"/Rect", @"/C", @"/Border", @"/BS", @"/IC", @"/DA", @"/L", @"/LE",
                                              @"/Name", @"/QuadPoints", @"/InkList", @"/F", @"/Q", @"/AP", @"/AS",
                                              @"ferry.font", @"ferry.fontColor", nil];
    if ([keys containsObject:key])
        return YES;
    return [key isEqualToString:@"/Contents"] && ([type isEqualToString:@"FreeText"] || [type isEqualToString:@"Stamp"]);
}

@implementation PDFAnnotation {
    PDFPage *_page; /* not retained: the page holds its annotations */
    NSMutableDictionary *_values;
    PopplerAnnot *_poppler;
    BOOL _highlighted;
    NSTextAlignment _alignment;
}

+ (NSString *)ferryDefaultType { return nil; }

- (instancetype)init { return [self initWithBounds:NSZeroRect]; }
- (instancetype)initWithBounds:(NSRect)bounds
{
    return [self initWithBounds:bounds forType:[[self class] ferryDefaultType] ?: PDFAnnotationSubtypeText
                 withProperties:nil];
}
- (instancetype)initWithBounds:(NSRect)bounds forType:(PDFAnnotationSubtype)type withProperties:(NSDictionary *)properties
{
    if (!(self = [super init]))
        return nil;
    _values = [[NSMutableDictionary alloc] init];
    _values[PDFAnnotationKeySubtype] = slashed(type.length ? type : PDFAnnotationSubtypeText);
    _values[PDFAnnotationKeyRect] = [NSValue valueWithRect:bounds];
    _values[PDFAnnotationKeyFlags] = @4; /* printed */
    _alignment = NSTextAlignmentLeft;
    for (NSString *key in properties)
        [self setValue:properties[key] forAnnotationKey:key];
    return self;
}
- (void)dealloc
{
    [self ferryForgetFile];
    [_values release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFAnnotation *a = [[[self class] alloc] initWithBounds:self.bounds forType:_values[PDFAnnotationKeySubtype]
                                             withProperties:nil];
    for (NSString *key in _values) {
        id v = _values[key];
        if ([key isEqualToString:PDFAnnotationKeyInklist]) {
            NSMutableArray *paths = [NSMutableArray array];
            for (NSBezierPath *p in v)
                [paths addObject:[[p copy] autorelease]];
            v = paths;
        } else if ([key isEqualToString:PDFAnnotationKeyPopup])
            continue;
        a->_values[key] = v;
    }
    a->_alignment = _alignment;
    return a;
}
- (void)encodeWithCoder:(NSCoder *)c
{
    [c encodeObject:self.type forKey:@"type"];
    [c encodeRect:self.bounds forKey:@"bounds"];
    [c encodeObject:self.contents forKey:@"contents"];
    [c encodeObject:self.color forKey:@"color"];
    [c encodeObject:self.userName forKey:@"userName"];
    [c encodeObject:self.border forKey:@"border"];
    [c encodeBool:self.shouldDisplay forKey:@"shouldDisplay"];
    [c encodeBool:self.shouldPrint forKey:@"shouldPrint"];
}
- (instancetype)initWithCoder:(NSCoder *)c
{
    if ((self = [self initWithBounds:[c decodeRectForKey:@"bounds"] forType:[c decodeObjectForKey:@"type"]
                      withProperties:nil])) {
        self.contents = [c decodeObjectForKey:@"contents"];
        self.color = [c decodeObjectForKey:@"color"];
        self.userName = [c decodeObjectForKey:@"userName"];
        self.border = [c decodeObjectForKey:@"border"];
        self.shouldDisplay = [c decodeBoolForKey:@"shouldDisplay"];
        self.shouldPrint = [c decodeBoolForKey:@"shouldPrint"];
    }
    return self;
}

/* ---- the file ---- */

- (void)ferryTieToFile:(PopplerAnnot *)annot
{
    if (annot == _poppler)
        return;
    [self ferryForgetFile];
    if (annot)
        _poppler = g_object_ref(annot);
}
- (BOOL)ferryDrawnByPoppler { return _poppler != NULL; }
- (void)ferryForgetFile
{
    if (_poppler)
        g_object_unref(_poppler);
    _poppler = NULL;
}
- (void)ferryLeaveFile
{
    if (!_poppler)
        return;
    PopplerPage *pp = [_page ferryPoppler];
    if (pp) {
        @synchronized(FerryPopplerGuard()) {
            poppler_page_remove_annot(pp, _poppler);
        }
        [_page.document ferryNoteFileChanged];
    }
    [self ferryForgetFile];
}

/* ---- the store ---- */

- (void)ferryChanged
{
    [[NSNotificationCenter defaultCenter] postNotificationName:FerryPDFAnnotationChangedNotification object:self];
}
- (void)ferrySet:(id)value forKey:(NSString *)key
{
    id old = _values[key];
    if (old == value || [old isEqual:value])
        return;
    if (_poppler && changes_look(key, self.type)) {
        [self ferryLeaveFile];
        [self ferryChanged];
    }
    if (value)
        _values[key] = value;
    else
        [_values removeObjectForKey:key];
    [self ferryChanged];
}
- (NSDictionary *)annotationKeyValues
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *key in _values)
        if ([key hasPrefix:@"/"])
            d[key] = _values[key];
    if (_page)
        d[PDFAnnotationKeyPage] = _page;
    return d;
}
- (id)valueForAnnotationKey:(PDFAnnotationKey)key
{
    key = key_for(key);
    if ([key isEqualToString:PDFAnnotationKeyPage])
        return _page;
    return _values[key];
}
- (BOOL)setValue:(id)value forAnnotationKey:(PDFAnnotationKey)key
{
    key = key_for(key);
    if (!key.length || [key isEqualToString:PDFAnnotationKeyPage])
        return NO;
    if ([key isEqualToString:PDFAnnotationKeySubtype] && [value isKindOfClass:[NSString class]])
        value = slashed(value);
    if ([key isEqualToString:PDFAnnotationKeyRect] && [value isKindOfClass:[NSString class]])
        value = [NSValue valueWithRect:NSRectFromString(value)];
    [self ferrySet:value forKey:key];
    return YES;
}
- (BOOL)setBoolean:(BOOL)value forAnnotationKey:(PDFAnnotationKey)key
{
    return [self setValue:@(value) forAnnotationKey:key];
}
- (BOOL)setRect:(NSRect)value forAnnotationKey:(PDFAnnotationKey)key
{
    return [self setValue:[NSValue valueWithRect:value] forAnnotationKey:key];
}
- (void)removeValueForAnnotationKey:(PDFAnnotationKey)key { [self ferrySet:nil forKey:key_for(key)]; }

#define OBJECT_PROP(get, set, key)                                                                                       \
    -(id)get { return _values[key]; }                                                                                   \
    -(void)set:(id)v { [self ferrySet:[[v copy] autorelease] forKey:key]; }
#define RETAIN_PROP(get, set, key)                                                                                       \
    -(id)get { return _values[key]; }                                                                                   \
    -(void)set:(id)v { [self ferrySet:v forKey:key]; }
#define BOOL_PROP(get, set, key)                                                                                         \
    -(BOOL)get { return [_values[key] boolValue]; }                                                                      \
    -(void)set:(BOOL)v { [self ferrySet:v ? @YES : nil forKey:key]; }

/* ---- what every annotation has ---- */

- (PDFPage *)page { return _page; }
- (void)setPage:(PDFPage *)page { _page = page; }
- (NSString *)type
{
    NSString *t = _values[PDFAnnotationKeySubtype];
    return [t hasPrefix:@"/"] ? [t substringFromIndex:1] : t;
}
- (void)setType:(NSString *)type { [self ferrySet:slashed(type) forKey:PDFAnnotationKeySubtype]; }
- (NSRect)bounds { return [_values[PDFAnnotationKeyRect] rectValue]; }
- (void)setBounds:(NSRect)r { [self ferrySet:[NSValue valueWithRect:r] forKey:PDFAnnotationKeyRect]; }
OBJECT_PROP(contents, setContents, PDFAnnotationKeyContents)
OBJECT_PROP(color, setColor, PDFAnnotationKeyColor)
RETAIN_PROP(border, setBorder, PDFAnnotationKeyBorder)
OBJECT_PROP(modificationDate, setModificationDate, PDFAnnotationKeyDate)
OBJECT_PROP(userName, setUserName, PDFAnnotationKeyTextLabel)
- (NSInteger)ferryFlags { return [_values[PDFAnnotationKeyFlags] integerValue]; }
- (void)ferrySetFlag:(NSInteger)flag on:(BOOL)on
{
    NSInteger f = self.ferryFlags;
    f = on ? f | flag : f & ~flag;
    [self ferrySet:@(f) forKey:PDFAnnotationKeyFlags];
}
- (BOOL)shouldDisplay { return !(self.ferryFlags & 2); }
- (void)setShouldDisplay:(BOOL)d { [self ferrySetFlag:2 on:!d]; }
- (BOOL)shouldPrint { return (self.ferryFlags & 4) != 0; }
- (void)setShouldPrint:(BOOL)p { [self ferrySetFlag:4 on:p]; }
- (BOOL)hasAppearanceStream { return _poppler != NULL || _values[PDFAnnotationKeyAppearanceDictionary] != nil; }
- (BOOL)isHighlighted { return _highlighted; }
- (void)setHighlighted:(BOOL)h
{
    if (h == _highlighted)
        return;
    _highlighted = h;
    [self ferryChanged];
}
- (PDFAction *)action { return _values[PDFAnnotationKeyAction]; }
- (void)setAction:(PDFAction *)a { [self ferrySet:a forKey:PDFAnnotationKeyAction]; }
RETAIN_PROP(mouseUpAction, setMouseUpAction, @"ferry.mouseUpAction")
- (NSURL *)URL
{
    id a = self.action;
    return [a isKindOfClass:[PDFActionURL class]] ? [(PDFActionURL *)a URL] : nil;
}
- (void)setURL:(NSURL *)url
{
    self.action = url ? [[[PDFActionURL alloc] initWithURL:url] autorelease] : nil;
}
- (PDFDestination *)destination
{
    PDFDestination *d = _values[PDFAnnotationKeyDestination];
    if (!d && [self.action isKindOfClass:[PDFActionGoTo class]])
        d = [(PDFActionGoTo *)self.action destination];
    return d;
}
- (void)setDestination:(PDFDestination *)d { [self ferrySet:d forKey:PDFAnnotationKeyDestination]; }
- (NSString *)fieldName { return _values[PDFAnnotationKeyTextLabel]; }
- (void)setFieldName:(NSString *)n { [self ferrySet:[[n copy] autorelease] forKey:PDFAnnotationKeyTextLabel]; }
OBJECT_PROP(toolTip, setToolTip, PDFAnnotationKeyWidgetTextLabelUI)
- (PDFAnnotation *)popup { return _values[PDFAnnotationKeyPopup]; }
- (void)setPopup:(PDFAnnotation *)p { [self ferrySet:p forKey:PDFAnnotationKeyPopup]; }
BOOL_PROP(isOpen, setOpen, PDFAnnotationKeyOpen)
OBJECT_PROP(caption, setCaption, PDFAnnotationKeyWidgetCaption)

/* ---- form fields ---- */

OBJECT_PROP(widgetFieldType, setWidgetFieldType, PDFAnnotationKeyWidgetFieldType)
OBJECT_PROP(widgetStringValue, setWidgetStringValue, PDFAnnotationKeyWidgetValue)
OBJECT_PROP(widgetDefaultStringValue, setWidgetDefaultStringValue, PDFAnnotationKeyWidgetDefaultValue)
- (PDFWidgetControlType)widgetControlType
{
    NSNumber *n = _values[@"ferry.controlType"];
    return n ? n.integerValue : kPDFWidgetUnknownControl;
}
- (void)setWidgetControlType:(PDFWidgetControlType)t { [self ferrySet:@(t) forKey:@"ferry.controlType"]; }
- (PDFWidgetCellState)buttonWidgetState { return [_values[@"ferry.state"] integerValue]; }
- (void)setButtonWidgetState:(PDFWidgetCellState)s { [self ferrySet:@(s) forKey:@"ferry.state"]; }
OBJECT_PROP(buttonWidgetStateString, setButtonWidgetStateString, @"ferry.onState")
OBJECT_PROP(choices, setChoices, PDFAnnotationKeyWidgetOptions)
OBJECT_PROP(values, setValues, @"ferry.values")
BOOL_PROP(isListChoice, setListChoice, @"ferry.listChoice")
BOOL_PROP(isMultiline, setIsMultiline, @"ferry.multiline")
BOOL_PROP(isPasswordField, setIsPasswordField, @"ferry.password")
BOOL_PROP(comb, setComb, @"ferry.comb")
BOOL_PROP(allowsToggleToOff, setAllowsToggleToOff, @"ferry.toggleToOff")
BOOL_PROP(radiosInUnison, setRadiosInUnison, @"ferry.radiosInUnison")
BOOL_PROP(readOnly, setReadOnly, @"ferry.readOnly")
- (NSInteger)maximumLength { return [_values[PDFAnnotationKeyWidgetMaxLen] integerValue]; }
- (void)setMaximumLength:(NSInteger)n { [self ferrySet:n ? @(n) : nil forKey:PDFAnnotationKeyWidgetMaxLen]; }

/* ---- text ---- */

- (NSFont *)font { return _values[@"ferry.font"] ?: [NSFont systemFontOfSize:12]; }
- (void)setFont:(NSFont *)f { [self ferrySet:f forKey:@"ferry.font"]; }
- (NSColor *)fontColor { return _values[@"ferry.fontColor"] ?: [NSColor blackColor]; }
- (void)setFontColor:(NSColor *)c { [self ferrySet:[[c copy] autorelease] forKey:@"ferry.fontColor"]; }
- (NSTextAlignment)alignment { return _alignment; }
- (void)setAlignment:(NSTextAlignment)a
{
    _alignment = a;
    [self ferrySet:@(a == NSTextAlignmentCenter ? 1 : a == NSTextAlignmentRight ? 2 : 0)
            forKey:PDFAnnotationKeyQuadding];
}

/* ---- shapes and lines ---- */

OBJECT_PROP(interiorColor, setInteriorColor, PDFAnnotationKeyInteriorColor)
OBJECT_PROP(backgroundColor, setBackgroundColor, PDFAnnotationKeyWidgetBackgroundColor)
/* /L holds the line's ends in page space; the properties are from the bounds' corner */
- (NSArray *)ferryLine
{
    NSArray *l = _values[PDFAnnotationKeyLinePoints];
    if ([l isKindOfClass:[NSArray class]] && l.count == 4)
        return l;
    NSRect b = self.bounds;
    return @[ @(NSMinX(b)), @(NSMinY(b)), @(NSMaxX(b)), @(NSMaxY(b)) ];
}
- (NSPoint)startPoint
{
    NSArray *l = self.ferryLine;
    NSRect b = self.bounds;
    return NSMakePoint([l[0] doubleValue] - NSMinX(b), [l[1] doubleValue] - NSMinY(b));
}
- (NSPoint)endPoint
{
    NSArray *l = self.ferryLine;
    NSRect b = self.bounds;
    return NSMakePoint([l[2] doubleValue] - NSMinX(b), [l[3] doubleValue] - NSMinY(b));
}
- (void)setStartPoint:(NSPoint)p
{
    NSArray *l = self.ferryLine;
    NSRect b = self.bounds;
    [self ferrySet:@[ @(p.x + NSMinX(b)), @(p.y + NSMinY(b)), l[2], l[3] ] forKey:PDFAnnotationKeyLinePoints];
}
- (void)setEndPoint:(NSPoint)p
{
    NSArray *l = self.ferryLine;
    NSRect b = self.bounds;
    [self ferrySet:@[ l[0], l[1], @(p.x + NSMinX(b)), @(p.y + NSMinY(b)) ] forKey:PDFAnnotationKeyLinePoints];
}
+ (PDFLineStyle)lineStyleFromName:(NSString *)name
{
    name = slashed(name);
    for (NSInteger i = 0; i < 6; i++)
        if ([name isEqualToString:line_names[i]])
            return i;
    return kPDFLineStyleNone;
}
+ (NSString *)nameForLineStyle:(PDFLineStyle)style
{
    return line_names[style >= 0 && style < 6 ? style : 0];
}
- (PDFLineStyle)ferryLineStyle:(NSUInteger)i
{
    NSArray *le = _values[PDFAnnotationKeyLineEndingStyles];
    return [le isKindOfClass:[NSArray class]] && le.count > i ? [PDFAnnotation lineStyleFromName:le[i]] : kPDFLineStyleNone;
}
- (void)ferrySetLineStyle:(PDFLineStyle)s at:(NSUInteger)i
{
    NSMutableArray *le = [NSMutableArray arrayWithObjects:[PDFAnnotation nameForLineStyle:[self ferryLineStyle:0]],
                                                          [PDFAnnotation nameForLineStyle:[self ferryLineStyle:1]], nil];
    le[i] = [PDFAnnotation nameForLineStyle:s];
    [self ferrySet:le forKey:PDFAnnotationKeyLineEndingStyles];
}
- (PDFLineStyle)startLineStyle { return [self ferryLineStyle:0]; }
- (void)setStartLineStyle:(PDFLineStyle)s { [self ferrySetLineStyle:s at:0]; }
- (PDFLineStyle)endLineStyle { return [self ferryLineStyle:1]; }
- (void)setEndLineStyle:(PDFLineStyle)s { [self ferrySetLineStyle:s at:1]; }
OBJECT_PROP(quadrilateralPoints, setQuadrilateralPoints, PDFAnnotationKeyQuadPoints)
- (PDFMarkupType)markupType
{
    NSString *t = self.type;
    return [t isEqualToString:@"StrikeOut"] ? kPDFMarkupTypeStrikeOut
           : [t isEqualToString:@"Underline"] ? kPDFMarkupTypeUnderline
           : [t isEqualToString:@"Redact"] ? kPDFMarkupTypeRedact : kPDFMarkupTypeHighlight;
}
- (void)setMarkupType:(PDFMarkupType)m
{
    static NSString *const kinds[] = {@"/Highlight", @"/StrikeOut", @"/Underline", @"/Redact"};
    [self ferrySet:kinds[m >= 0 && m <= 3 ? m : 0] forKey:PDFAnnotationKeySubtype];
}
- (PDFTextAnnotationIconType)iconType
{
    NSString *n = _values[PDFAnnotationKeyIconName];
    for (NSInteger i = 0; i < 7; i++)
        if ([n isEqualToString:icon_names[i]])
            return i;
    return kPDFTextAnnotationIconNote;
}
- (void)setIconType:(PDFTextAnnotationIconType)t
{
    [self ferrySet:icon_names[t >= 0 && t < 7 ? t : 2] forKey:PDFAnnotationKeyIconName];
}
- (NSString *)stampName
{
    NSString *n = _values[PDFAnnotationKeyIconName];
    return [n hasPrefix:@"/"] ? [n substringFromIndex:1] : n;
}
- (void)setStampName:(NSString *)n { [self ferrySet:slashed(n) forKey:PDFAnnotationKeyIconName]; }
- (NSArray *)paths { return [[_values[PDFAnnotationKeyInklist] copy] autorelease] ?: @[]; }
- (void)addBezierPath:(NSBezierPath *)path
{
    if (!path)
        return;
    NSMutableArray *a = [NSMutableArray arrayWithArray:_values[PDFAnnotationKeyInklist] ?: @[]];
    [a addObject:path];
    [self ferrySet:a forKey:PDFAnnotationKeyInklist];
}
- (void)removeBezierPath:(NSBezierPath *)path
{
    NSMutableArray *a = [NSMutableArray arrayWithArray:_values[PDFAnnotationKeyInklist] ?: @[]];
    [a removeObjectIdenticalTo:path];
    [self ferrySet:a forKey:PDFAnnotationKeyInklist];
}

/* ---- drawing ---- */

- (void)setNeedsDisplay { [self ferryChanged]; }
- (void)drawWithBox:(PDFDisplayBox)box { [self drawWithBox:box inContext:ferry_pdf_current_context()]; }

static void draw_line_end(NSPoint at, NSPoint from, PDFLineStyle style, CGFloat w, NSColor *fill)
{
    if (style == kPDFLineStyleNone)
        return;
    CGFloat len = MAX(6, w * 4), angle = atan2(at.y - from.y, at.x - from.x);
    NSBezierPath *p = [NSBezierPath bezierPath];
    p.lineWidth = w;
    switch (style) {
    case kPDFLineStyleSquare:
        [p appendBezierPathWithRect:NSMakeRect(at.x - len / 2, at.y - len / 2, len, len)];
        break;
    case kPDFLineStyleCircle:
        [p appendBezierPathWithOvalInRect:NSMakeRect(at.x - len / 2, at.y - len / 2, len, len)];
        break;
    case kPDFLineStyleDiamond:
        [p moveToPoint:NSMakePoint(at.x + len / 2, at.y)];
        [p lineToPoint:NSMakePoint(at.x, at.y + len / 2)];
        [p lineToPoint:NSMakePoint(at.x - len / 2, at.y)];
        [p lineToPoint:NSMakePoint(at.x, at.y - len / 2)];
        [p closePath];
        break;
    default:
        [p moveToPoint:NSMakePoint(at.x - len * cos(angle - M_PI / 6), at.y - len * sin(angle - M_PI / 6))];
        [p lineToPoint:at];
        [p lineToPoint:NSMakePoint(at.x - len * cos(angle + M_PI / 6), at.y - len * sin(angle + M_PI / 6))];
        if (style == kPDFLineStyleClosedArrow)
            [p closePath];
        break;
    }
    if (style != kPDFLineStyleOpenArrow && fill) {
        [fill setFill];
        [p fill];
    }
    [p stroke];
}

/* each run of four corners of /QuadPoints, from the bounds' corner: top left, top right, bottom left, bottom right */
- (NSArray<NSValue *> *)ferryQuads
{
    NSArray *q = self.quadrilateralPoints;
    NSRect b = self.bounds;
    NSMutableArray *rects = [NSMutableArray array];
    for (NSUInteger i = 0; i + 3 < q.count; i += 4) {
        CGFloat minX = CGFLOAT_MAX, minY = CGFLOAT_MAX, maxX = -CGFLOAT_MAX, maxY = -CGFLOAT_MAX;
        for (NSUInteger k = 0; k < 4; k++) {
            NSPoint p = [q[i + k] pointValue];
            minX = MIN(minX, p.x);
            minY = MIN(minY, p.y);
            maxX = MAX(maxX, p.x);
            maxY = MAX(maxY, p.y);
        }
        [rects addObject:[NSValue valueWithRect:NSMakeRect(NSMinX(b) + minX, NSMinY(b) + minY, maxX - minX, maxY - minY)]];
    }
    if (!rects.count)
        [rects addObject:[NSValue valueWithRect:b]];
    return rects;
}

- (void)ferryDrawNoteIconIn:(NSRect)b color:(NSColor *)c
{
    NSRect r = NSInsetRect(b, 0.5, 0.5);
    CGFloat fold = MIN(r.size.width, r.size.height) * 0.3;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(NSMinX(r), NSMinY(r))];
    [p lineToPoint:NSMakePoint(NSMaxX(r), NSMinY(r))];
    [p lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r) - fold)];
    [p lineToPoint:NSMakePoint(NSMaxX(r) - fold, NSMaxY(r))];
    [p lineToPoint:NSMakePoint(NSMinX(r), NSMaxY(r))];
    [p closePath];
    [c setFill];
    [p fill];
    [[NSColor colorWithCalibratedWhite:0 alpha:0.6] setStroke];
    p.lineWidth = 1;
    [p stroke];
    NSBezierPath *lines = [NSBezierPath bezierPath];
    lines.lineWidth = 1;
    for (int i = 1; i <= 3; i++) {
        CGFloat y = NSMinY(r) + r.size.height * i / 4.5;
        [lines moveToPoint:NSMakePoint(NSMinX(r) + r.size.width * 0.2, y)];
        [lines lineToPoint:NSMakePoint(NSMaxX(r) - r.size.width * 0.2, y)];
    }
    [lines stroke];
}

- (void)drawWithBox:(PDFDisplayBox)box inContext:(CGContextRef)context
{
    if (!context || !self.shouldDisplay || _poppler)
        return;
    NSString *type = self.type;
    NSRect b = self.bounds;
    NSGraphicsContext *saved = [[NSGraphicsContext currentContext] retain];
    CGContextSaveGState(context);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:context flipped:NO]];
    PDFBorder *border = self.border;
    CGFloat w = border ? border.lineWidth : 1;
    NSColor *color = self.color;

    if ([type isEqualToString:@"Square"] || [type isEqualToString:@"Circle"]) {
        NSRect r = NSInsetRect(b, w / 2, w / 2);
        NSBezierPath *p = [type isEqualToString:@"Square"] ? [NSBezierPath bezierPathWithRect:r]
                                                          : [NSBezierPath bezierPathWithOvalInRect:r];
        if (self.interiorColor) {
            [self.interiorColor setFill];
            [p fill];
        }
        if (w > 0) {
            if (border)
                [border ferryApplyTo:p];
            else
                p.lineWidth = w;
            [color ?: [NSColor blackColor] setStroke];
            [p stroke];
        }
    } else if ([type isEqualToString:@"Line"]) {
        NSPoint s = self.startPoint, e = self.endPoint;
        s = NSMakePoint(s.x + NSMinX(b), s.y + NSMinY(b));
        e = NSMakePoint(e.x + NSMinX(b), e.y + NSMinY(b));
        NSBezierPath *p = [NSBezierPath bezierPath];
        if (border)
            [border ferryApplyTo:p];
        else
            p.lineWidth = w;
        [p moveToPoint:s];
        [p lineToPoint:e];
        [color ?: [NSColor blackColor] setStroke];
        [p stroke];
        draw_line_end(s, e, self.startLineStyle, w, self.interiorColor ?: color);
        draw_line_end(e, s, self.endLineStyle, w, self.interiorColor ?: color);
    } else if ([type isEqualToString:@"Ink"]) {
        [color ?: [NSColor blackColor] setStroke];
        NSAffineTransform *t = [NSAffineTransform transform];
        [t translateXBy:NSMinX(b) yBy:NSMinY(b)];
        for (NSBezierPath *path in self.paths) {
            NSBezierPath *p = [t transformBezierPath:path];
            if (border)
                [border ferryApplyTo:p];
            else
                p.lineWidth = w;
            p.lineCapStyle = NSLineCapStyleRound;
            p.lineJoinStyle = NSLineJoinStyleRound;
            [p stroke];
        }
    } else if ([type isEqualToString:@"Highlight"]) {
        CGContextSetBlendMode(context, kCGBlendModeMultiply);
        [color ?: [NSColor yellowColor] setFill];
        for (NSValue *v in self.ferryQuads)
            NSRectFill(v.rectValue);
    } else if ([type isEqualToString:@"Underline"] || [type isEqualToString:@"StrikeOut"]) {
        BOOL under = [type isEqualToString:@"Underline"];
        [color ?: [NSColor redColor] setStroke];
        for (NSValue *v in self.ferryQuads) {
            NSRect r = v.rectValue;
            CGFloat lw = MAX(1, r.size.height / 12), y = under ? NSMinY(r) + lw : NSMidY(r);
            NSBezierPath *p = [NSBezierPath bezierPath];
            p.lineWidth = lw;
            [p moveToPoint:NSMakePoint(NSMinX(r), y)];
            [p lineToPoint:NSMakePoint(NSMaxX(r), y)];
            [p stroke];
        }
    } else if ([type isEqualToString:@"FreeText"]) {
        if (color && color.alphaComponent > 0) {
            [color setFill];
            NSRectFill(b);
        }
        if (border && border.lineWidth > 0) {
            [[NSColor blackColor] setStroke];
            [border drawInRect:b];
        }
        NSMutableParagraphStyle *ps = [[[NSMutableParagraphStyle alloc] init] autorelease];
        ps.alignment = _alignment;
        NSDictionary *attrs = @{
            NSFontAttributeName : self.font,
            NSForegroundColorAttributeName : self.fontColor,
            NSParagraphStyleAttributeName : ps
        };
        [self.contents ?: @"" drawInRect:NSInsetRect(b, w + 1, w + 1) withAttributes:attrs];
    } else if ([type isEqualToString:@"Text"] || [type isEqualToString:@"Note"]) {
        [self ferryDrawNoteIconIn:b color:color ?: [NSColor yellowColor]];
    } else if ([type isEqualToString:@"Stamp"]) {
        NSString *name = self.stampName ?: @"Stamp";
        NSColor *c = color ?: [NSColor colorWithCalibratedRed:0.75 green:0.1 blue:0.1 alpha:1];
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 2, 2) xRadius:6 yRadius:6];
        p.lineWidth = 3;
        [c setStroke];
        [p stroke];
        CGFloat size = MAX(6, MIN(b.size.height * 0.5, b.size.width / MAX(1, name.length * 0.65)));
        NSDictionary *attrs = @{
            NSFontAttributeName : [NSFont boldSystemFontOfSize:size],
            NSForegroundColorAttributeName : c
        };
        NSSize s = [name sizeWithAttributes:attrs];
        [name drawAtPoint:NSMakePoint(NSMidX(b) - s.width / 2, NSMidY(b) - s.height / 2) withAttributes:attrs];
    }
    /* links, popups and form fields have no look of their own here */

    if (_highlighted) {
        [[NSColor colorWithCalibratedRed:0.2 green:0.4 blue:1 alpha:0.25] setFill];
        NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
    }
    CGContextRestoreGState(context);
    [NSGraphicsContext setCurrentContext:saved];
    [saved release];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %p %@ %@>", [self class], self, self.type, NSStringFromRect(self.bounds)];
}
@end

/* ---- the older kinds ---------------------------------------------------------------- */

#define KIND(cls, subtype)                                                                                               \
    @implementation cls                                                                                                  \
    +(NSString *)ferryDefaultType { return subtype; }                                                                    \
    @end
KIND(PDFAnnotationText, PDFAnnotationSubtypeText)
KIND(PDFAnnotationLink, PDFAnnotationSubtypeLink)
KIND(PDFAnnotationFreeText, PDFAnnotationSubtypeFreeText)
KIND(PDFAnnotationLine, PDFAnnotationSubtypeLine)
KIND(PDFAnnotationSquare, PDFAnnotationSubtypeSquare)
KIND(PDFAnnotationCircle, PDFAnnotationSubtypeCircle)
KIND(PDFAnnotationMarkup, PDFAnnotationSubtypeHighlight)
KIND(PDFAnnotationInk, PDFAnnotationSubtypeInk)
KIND(PDFAnnotationPopup, PDFAnnotationSubtypePopup)

@implementation PDFAnnotationStamp
+ (NSString *)ferryDefaultType { return PDFAnnotationSubtypeStamp; }
- (NSString *)name { return self.stampName; }
- (void)setName:(NSString *)n { self.stampName = n; }
@end

@implementation PDFAnnotationButtonWidget
+ (NSString *)ferryDefaultType { return PDFAnnotationSubtypeWidget; }
- (instancetype)initWithBounds:(NSRect)bounds forType:(PDFAnnotationSubtype)type withProperties:(NSDictionary *)p
{
    if ((self = [super initWithBounds:bounds forType:type withProperties:p]) && !self.widgetFieldType)
        self.widgetFieldType = PDFAnnotationWidgetSubtypeButton;
    return self;
}
- (PDFWidgetControlType)controlType { return self.widgetControlType; }
- (void)setControlType:(PDFWidgetControlType)t { self.widgetControlType = t; }
- (NSInteger)state { return self.buttonWidgetState; }
- (void)setState:(NSInteger)s { self.buttonWidgetState = s; }
- (NSString *)onStateValue { return self.buttonWidgetStateString; }
- (void)setOnStateValue:(NSString *)v { self.buttonWidgetStateString = v; }
@end

@implementation PDFAnnotationChoiceWidget
+ (NSString *)ferryDefaultType { return PDFAnnotationSubtypeWidget; }
- (instancetype)initWithBounds:(NSRect)bounds forType:(PDFAnnotationSubtype)type withProperties:(NSDictionary *)p
{
    if ((self = [super initWithBounds:bounds forType:type withProperties:p]) && !self.widgetFieldType)
        self.widgetFieldType = PDFAnnotationWidgetSubtypeChoice;
    return self;
}
- (NSString *)stringValue { return self.widgetStringValue; }
- (void)setStringValue:(NSString *)v { self.widgetStringValue = v; }
@end

@implementation PDFAnnotationTextWidget
+ (NSString *)ferryDefaultType { return PDFAnnotationSubtypeWidget; }
- (instancetype)initWithBounds:(NSRect)bounds forType:(PDFAnnotationSubtype)type withProperties:(NSDictionary *)p
{
    if ((self = [super initWithBounds:bounds forType:type withProperties:p]) && !self.widgetFieldType)
        self.widgetFieldType = PDFAnnotationWidgetSubtypeText;
    return self;
}
- (NSString *)stringValue { return self.widgetStringValue; }
- (void)setStringValue:(NSString *)v { self.widgetStringValue = v; }
- (NSInteger)rotation { return [[self valueForAnnotationKey:PDFAnnotationKeyWidgetRotation] integerValue]; }
- (void)setRotation:(NSInteger)r { [self setValue:@(r) forAnnotationKey:PDFAnnotationKeyWidgetRotation]; }
@end
