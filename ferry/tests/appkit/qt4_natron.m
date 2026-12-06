/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Qt 4 asks of Carbon and AppKit besides (freemac 1.361, Ferry 0.177.0:
 * Natron): a key or mouse event's Carbon form, holding its key, characters
 * and modifiers or the buttons held once it happened; HITheme's slider and
 * scroll bar parts, text measuring and menu items; and the older Core
 * Foundation, Launch Services, printing and pasteboard calls it makes. The
 * declarations are written here from Apple's public documentation. */
#import <Cocoa/Cocoa.h>

typedef int32_t OSStatus;
OSStatus GetEventParameter(const void *event, uint32_t name, uint32_t type, uint32_t *outType, unsigned long size,
                           unsigned long *outSize, void *data);
uint32_t GetEventClass(const void *event);
uint32_t GetEventKind(const void *event);

#pragma pack(push, 2)
typedef struct {
    uint32_t version;
    uint16_t kind;
    CGRect bounds;
    int32_t min, max, value;
    uint32_t reserved;
    uint16_t attributes;
    uint8_t enableState, filler1;
    union {
        struct { uint8_t thumbDir, pressState; } slider;
        struct { int32_t viewsize; uint8_t pressState; } scrollbar;
    } trackInfo;
} TrackInfo;
typedef struct {
    uint32_t version;
    uint16_t itemType, state;
} MenuItemInfo;
typedef struct {
    uint32_t version, state;
    uint16_t fontID;
    uint32_t hflush, vflush, options, truncPos, truncLines;
    uint8_t truncated, filler1;
    CTFontRef font;
} TextInfo;
#pragma pack(pop)
OSStatus HIThemeGetTrackPartBounds(const TrackInfo *info, int16_t part, CGRect *out);
Boolean HIThemeHitTestTrack(const TrackInfo *info, const CGPoint *point, int16_t *part);
OSStatus HIThemeGetTrackDragRect(const TrackInfo *info, CGRect *out);
OSStatus HIThemeGetTextDimensions(CFTypeRef string, CGFloat width, TextInfo *info, CGFloat *w, CGFloat *h, CGFloat *base);
OSStatus HIThemeDrawMenuItem(const CGRect *menu, const CGRect *item, const MenuItemInfo *info, CGContextRef c,
                             uint32_t orientation, CGRect *content);

CFStringRef CFStringCreateWithPascalString(CFAllocatorRef alloc, const unsigned char *p, CFStringEncoding enc);
Boolean CFStringGetPascalString(CFStringRef s, unsigned char *buffer, CFIndex size, CFStringEncoding enc);
CFDataRef CFPropertyListCreateXMLData(CFAllocatorRef alloc, CFPropertyListRef plist);
CFPropertyListRef CFPropertyListCreateFromXMLData(CFAllocatorRef alloc, CFDataRef data, CFOptionFlags options,
                                                  CFStringRef *error);
OSStatus PMSessionGetDestinationType(void *session, void *settings, uint16_t *type);
OSStatus PasteboardCopyPasteLocation(void *pasteboard, CFURLRef *location);
void CGContextSetCompositeOperation(CGContextRef c, int op);

static void show_mouse(const char *what, NSEvent *e)
{
    const void *ref = [e eventRef];
    uint32_t chord = 99, clicks = 0;
    uint16_t button = 0;
    OSStatus s1 = GetEventParameter(ref, 'chor', 'magn', NULL, sizeof chord, NULL, &chord);
    GetEventParameter(ref, 'mbtn', 'mbtn', NULL, sizeof button, NULL, &button);
    GetEventParameter(ref, 'ccnt', 'magn', NULL, sizeof clicks, NULL, &clicks);
    printf("%s: class mous %d, kind %u, chord %u (%s), button %u, clicks %u\n", what,
           GetEventClass(ref) == 'mous', GetEventKind(ref), chord, s1 == 0 ? "read" : "missing", button, clicks);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* a key event */
        NSEvent *k = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                 modifierFlags:NSEventModifierFlagShift timestamp:1 windowNumber:0 context:nil
                                    characters:@"Q" charactersIgnoringModifiers:@"q" isARepeat:NO keyCode:12];
        const void *ref = [k eventRef];
        uint32_t code = 0, mods = 0;
        char c = 0;
        UniChar u[4] = {0};
        unsigned long un = 0;
        GetEventParameter(ref, 'kcod', 'magn', NULL, sizeof code, NULL, &code);
        GetEventParameter(ref, 'kmod', 'magn', NULL, sizeof mods, NULL, &mods);
        GetEventParameter(ref, 'kchr', 'TEXT', NULL, 1, NULL, &c);
        GetEventParameter(ref, 'kuni', 'utxt', NULL, sizeof u, &un, u);
        printf("key: class keyb %d, kind %u, code %u, shift %d, char %c, unicode %c (%lu bytes), same ref %d\n",
               GetEventClass(ref) == 'keyb', GetEventKind(ref), code, (mods & 0x200) != 0, c, (char)u[0], un,
               [k eventRef] == ref);

        /* mouse events: the chord holds the button on its press and drag, not after its release */
        show_mouse("press", [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(10, 10)
                                         modifierFlags:0 timestamp:2 windowNumber:0 context:nil eventNumber:0
                                            clickCount:1 pressure:1]);
        show_mouse("drag", [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged location:NSMakePoint(12, 10)
                                        modifierFlags:0 timestamp:3 windowNumber:0 context:nil eventNumber:0
                                           clickCount:1 pressure:1]);
        show_mouse("release", [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:NSMakePoint(12, 10)
                                           modifierFlags:0 timestamp:4 windowNumber:0 context:nil eventNumber:0
                                              clickCount:1 pressure:0]);
        show_mouse("right press", [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:NSMakePoint(5, 5)
                                               modifierFlags:0 timestamp:5 windowNumber:0 context:nil eventNumber:0
                                                  clickCount:1 pressure:1]);

        /* a horizontal slider at its middle, and a vertical scroll bar showing a quarter */
        TrackInfo slider = {0, 2, CGRectMake(0, 0, 114, 20), 0, 100, 50, 0, 1, 1};
        CGRect knob, drag;
        HIThemeGetTrackPartBounds(&slider, 129, &knob);
        HIThemeGetTrackDragRect(&slider, &drag);
        int16_t part = -1;
        CGPoint mid = CGPointMake(CGRectGetMidX(knob), CGRectGetMidY(knob)), left = CGPointMake(2, 10),
                right = CGPointMake(112, 10);
        printf("slider knob at %.0f, %.0f wide; drag span %.0f to %.0f\n", knob.origin.x, knob.size.width,
               drag.origin.x, CGRectGetMaxX(drag));
        HIThemeHitTestTrack(&slider, &mid, &part);
        printf("  over the knob: part %d;", part);
        HIThemeHitTestTrack(&slider, &left, &part);
        printf(" left of it: %d;", part);
        HIThemeHitTestTrack(&slider, &right, &part);
        printf(" right of it: %d\n", part);
        TrackInfo bar = {0, 0, CGRectMake(0, 0, 15, 400), 0, 300, 0, 0, 0, 1};
        bar.trackInfo.scrollbar.viewsize = 100;
        CGRect thumb;
        HIThemeGetTrackPartBounds(&bar, 129, &thumb);
        printf("scroll bar thumb: y %.0f, %.0f long\n", thumb.origin.y, thumb.size.height);

        /* text measured and a menu item's content rectangle */
        TextInfo ti = {1, 1, 0, 0, 0, 0, 0, 0, 0, 0, CTFontCreateWithName(CFSTR("Helvetica"), 13, NULL)};
        CGFloat w = 0, h = 0, base = 0;
        HIThemeGetTextDimensions(CFSTR("Read"), 0, &ti, &w, &h, &base);
        CGFloat w2 = 0;
        HIThemeGetTextDimensions(CFSTR("Read and Write"), 0, &ti, &w2, NULL, NULL);
        printf("text: some width %d, longer text wider %d, line height %d, baseline below %d\n", w > 10,
               w2 > w * 2, h >= 13 && h < 24, base < 0);
        CFRelease(ti.font);
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL pixelsWide:100 pixelsHigh:40 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        CGContextRef cg = [[NSGraphicsContext graphicsContextWithBitmapImageRep:rep] CGContext];
        CGRect menu = CGRectMake(0, 0, 100, 40), item = CGRectMake(0, 10, 100, 20), content;
        MenuItemInfo mi = {0, 0, 1 /* selected */};
        HIThemeDrawMenuItem(&menu, &item, &mi, cg, 0, &content);
        printf("menu item content: %s; selected item drawn %d\n", NSStringFromRect(NSRectFromCGRect(content)).UTF8String,
               [[rep colorAtX:50 y:20] alphaComponent] > 0.5);
        CGContextSetCompositeOperation(cg, 1 /* copy */);
        CGContextSetFillColorWithColor(cg, CGColorCreateGenericRGB(0, 0, 0, 0));
        CGContextFillRect(cg, CGRectMake(0, 0, 100, 40));
        printf("copy composite clears: %d\n", [[rep colorAtX:50 y:20] alphaComponent] < 0.05);

        /* Pascal strings and the XML property list calls */
        const unsigned char pas[] = "\x06Natron";
        CFStringRef ps = CFStringCreateWithPascalString(NULL, pas, kCFStringEncodingUTF8);
        unsigned char back[8] = {0}, small[4] = {0};
        Boolean ok = CFStringGetPascalString(ps, back, sizeof back, kCFStringEncodingUTF8);
        Boolean fits = CFStringGetPascalString(ps, small, sizeof small, kCFStringEncodingUTF8);
        printf("pascal: \"%s\", back %d length %d, in 4 bytes %d\n", [(__bridge NSString *)ps UTF8String], ok, back[0],
               fits);
        CFRelease(ps);
        CFDataRef xml = CFPropertyListCreateXMLData(NULL, (__bridge CFPropertyListRef) @{@"fps" : @24});
        CFStringRef err = NULL;
        NSDictionary *again = CFBridgingRelease(CFPropertyListCreateFromXMLData(NULL, xml, 0, &err));
        printf("xml plist round trip: %s, error %d\n", [again[@"fps"] description].UTF8String, err != NULL);
        CFDataRef junk = CFDataCreate(NULL, (const UInt8 *)"not a plist", 11);
        id none = CFBridgingRelease(CFPropertyListCreateFromXMLData(NULL, junk, 0, &err));
        printf("junk: plist %d, error given %d\n", none != nil, err != NULL);
        if (err)
            CFRelease(err);
        CFRelease(junk);
        CFRelease(xml);

        uint16_t dest = 0;
        PMSessionGetDestinationType(NULL, NULL, &dest);
        CFURLRef where = (CFURLRef)1;
        PasteboardCopyPasteLocation(NULL, &where);
        printf("print destination %u, paste location %s\n", dest, where ? "set" : "none");
    }
    return 0;
}
