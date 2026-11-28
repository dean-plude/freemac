/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Tk's Aqua port, under Thonny and other Tkinter programs, asks of
 * AppKit, HITheme, Core Text and Core Graphics (freemac 1.NEXT): a view
 * whose plain layer is set before wantsLayer still draws; focusView inside
 * drawRect:; a menu's copy keeps its class and a replaced submenu lives
 * until the pool drains; windows announce going on and off screen and the
 * application hiding; the theme's fonts, tabs, grow box and menu metrics; a
 * typesetter's line breaks; and a stroked path's outline. HITheme calls are
 * declared as Apple's HITheme reference describes them. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

typedef int32_t HIOSStatus;
int32_t HIThemeGetUIFontType(uint16_t themeFont);
HIOSStatus HIThemeSetTextFill(int16_t textColor, void *info, CGContextRef c, uint32_t orientation);
typedef struct {
    uint32_t version;
    uint16_t style, direction;
} TabInfo;
HIOSStatus HIThemeDrawTab(const CGRect *bounds, const void *info, CGContextRef c, uint32_t orientation,
                          CGRect *labelRect);
HIOSStatus HIThemeGetGrowBoxBounds(const CGPoint *origin, const void *info, CGRect *out);
typedef struct {
    uint32_t version, state;
    uint16_t kind, value, adornment;
} ButtonInfo;
HIOSStatus HIThemeGetButtonContentBounds(const CGRect *bounds, const void *info, CGRect *out);
HIOSStatus GetThemeMenuItemExtra(uint16_t itemType, int16_t *height, int16_t *width);
HIOSStatus GetThemeMenuSeparatorHeight(int16_t *height);

static int drawn, focused;

@interface PlainLayerView : NSView
@end
@implementation PlainLayerView
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        self.layer = [CALayer layer];   /* before wantsLayer, as Tk does */
        self.wantsLayer = YES;
    }
    return self;
}
- (void)drawRect:(NSRect)rect
{
    drawn++;
    focused = [NSView focusView] == self;
}
@end

@interface SpecialMenu : NSMenu
@end
@implementation SpecialMenu
@end

@interface Watcher : NSObject
@property (strong) NSMutableArray *seen;
@end
@implementation Watcher
- (void)note:(NSNotification *)n
{
    [self.seen addObject:[[n name] stringByReplacingOccurrencesOfString:@"Notification" withString:@""]];
}
@end

static void rect_line(const char *what, CGRect r)
{
    printf("%s: %g,%g %gx%g\n", what, r.origin.x, r.origin.y, r.size.width, r.size.height);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 120, 80)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                      defer:NO];
        PlainLayerView *v = [[PlainLayerView alloc] initWithFrame:NSMakeRect(0, 0, 120, 80)];
        [w setContentView:v];
        [w display];
        printf("plain layer view drawn: %s, focus view inside drawRect: %d\n", drawn ? "yes" : "no", focused);
        printf("focus view outside drawing: %s\n", [NSView focusView] ? "a view" : "none");
        printf("live resize: %d\n", w.inLiveResize);

        Watcher *watch = [Watcher new];
        watch.seen = [NSMutableArray array];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        for (NSString *name in @[ NSWindowWillOrderOnScreenNotification, NSWindowDidOrderOnScreenNotification,
                                  NSWindowWillOrderOffScreenNotification, NSWindowDidOrderOffScreenNotification,
                                  NSApplicationWillHideNotification, NSApplicationDidHideNotification,
                                  NSApplicationWillUnhideNotification, NSApplicationDidUnhideNotification ])
            [nc addObserver:watch selector:@selector(note:) name:name object:nil];
        [w orderFront:nil];
        [w orderFront:nil];   /* already on screen: no more notices */
        [w orderOut:nil];
        [w orderFront:nil];
        [NSApp hide:nil];
        [NSApp unhide:nil];
        printf("notices: %s\n", [[watch.seen componentsJoinedByString:@" "] UTF8String]);
        [nc removeObserver:watch];

        [NSApp _setKeyWindow:w];
        printf("key after _setKeyWindow: %d\n", [NSApp keyWindow] == w);
        [NSApp _setKeyWindow:nil];
        printf("key after _setKeyWindow nil: %s\n", [NSApp keyWindow] ? "a window" : "none");
        [NSApp _setUseModalAppearance:YES];

        printf("full screen sizes: max %s, ", w.maxFullScreenContentSize.width == CGFLOAT_MAX ? "unbounded" : "bounded");
        w.minFullScreenContentSize = NSMakeSize(300, 200);
        printf("min %gx%g\n", w.minFullScreenContentSize.width, w.minFullScreenContentSize.height);
        NSDictionary *attrs = @{NSUnderlineStyleAttributeName : @1};
        printf("converted attributes kept: %d\n",
               [[[NSFontManager sharedFontManager] convertAttributes:attrs] isEqual:attrs]);

        SpecialMenu *special = [[SpecialMenu alloc] initWithTitle:@"S"];
        printf("menu copy class: %s\n", object_getClassName([special copy]));
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"I" action:NULL keyEquivalent:@""];
        __weak NSMenu *old;
        @autoreleasepool {
            NSMenu *first = [[NSMenu alloc] initWithTitle:@"first"];
            old = first;
            [item setSubmenu:first];
            first = nil;
            [item setSubmenu:[[NSMenu alloc] initWithTitle:@"second"]];
            [old setSupermenu:nil];   /* Tk's step, before the pool drains */
            printf("old submenu until the pool drains: %s\n", old ? "alive" : "gone");
        }
        printf("old submenu after: %s\n", old ? "alive" : "gone");
    }

    printf("theme fonts: %d %d %d %d %d\n", HIThemeGetUIFontType(0), HIThemeGetUIFontType(1),
           HIThemeGetUIFontType(3), HIThemeGetUIFontType(109), HIThemeGetUIFontType(55));
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 40, 40, 8, 160, rgb, kCGImageAlphaPremultipliedLast);
    printf("text fill: %d\n", HIThemeSetTextFill(1, NULL, c, 0));
    TabInfo tab = {1, 3, 0};
    CGRect bounds = CGRectMake(0, 0, 80, 20), label;
    HIThemeDrawTab(&bounds, &tab, c, 0, &label);
    rect_line("tab label", label);
    CGPoint origin = {10, 10};
    CGRect grow;
    HIThemeGetGrowBoxBounds(&origin, NULL, &grow);
    rect_line("grow box", grow);
    ButtonInfo check = {0, 1, 1, 0, 0};
    CGRect content;
    bounds = CGRectMake(0, 0, 100, 18);
    HIThemeGetButtonContentBounds(&bounds, &check, &content);
    rect_line("check box text", content);
    int16_t h = 0, wd = -1, sep = 0;
    GetThemeMenuItemExtra(0, &h, &wd);
    GetThemeMenuSeparatorHeight(&sep);
    printf("menu item extra %d,%d separator %d\n", h, wd, sep);

    CGContextBeginPath(c);
    CGContextMoveToPoint(c, 5, 20);
    CGContextAddLineToPoint(c, 35, 20);
    CGContextSetLineWidth(c, 4);
    CGContextReplacePathWithStrokedPath(c);
    rect_line("stroked line", CGContextGetPathBoundingBox(c));
    CGContextSetPatternPhase(c, CGSizeMake(1, 1));
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);

    CFStringRef text = CFSTR("one two three\nfour");
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    CFDictionaryRef fattrs = (__bridge CFDictionaryRef)@{(__bridge id)kCTFontAttributeName : (__bridge id)font};
    CFAttributedStringRef as = CFAttributedStringCreate(NULL, text, fattrs);
    CTTypesetterRef ts = CTTypesetterCreateWithAttributedString(as);
    CFIndex whole = CTTypesetterSuggestLineBreak(ts, 0, 1e9);
    CFIndex narrow = CTTypesetterSuggestLineBreak(ts, 0, 50);
    CFIndex cluster = CTTypesetterSuggestClusterBreak(ts, 0, 1);
    printf("breaks: paragraph %ld, narrow %s, cluster %ld\n", (long)whole, narrow > 0 && narrow < 13 ? "inside" : "outside",
           (long)cluster);
    CTLineRef line = CTTypesetterCreateLine(ts, CFRangeMake(0, 3));
    printf("line glyphs: %ld\n", (long)CTLineGetGlyphCount(line));
    CFRelease(line);
    CFRelease(ts);
    CFRelease(as);
    CFRelease(font);
    return 0;
}
