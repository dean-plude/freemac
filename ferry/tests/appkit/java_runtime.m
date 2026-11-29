/* SPDX-License-Identifier: GPL-3.0-or-later
 * What a Mac's Java runtime asks of JavaRuntimeSupport and
 * ExceptionHandling (freemac 1.NEXT, Logisim), with no display: an Aqua
 * button and scroll bar drawn into a bitmap, where a click lands on a
 * scroll bar and where its thumb goes, Java's font rendering styles, its
 * own menus and their delegates, whether an input method takes a key, and
 * the exception handler it installs. */
#import <Cocoa/Cocoa.h>
#import <ExceptionHandling/NSExceptionHandler.h>
#import <JavaRuntimeSupport/JavaRuntimeSupport.h>

static unsigned long painted(JRSUIRendererRef r, JRSUIControlRef c, int w, int h)
{
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(NULL, w, h, 8, w * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    JRSUIControlDraw(r, c, cg, CGRectMake(0, 0, w, h));
    const unsigned char *px = CGBitmapContextGetData(cg);
    unsigned long n = 0;
    for (int i = 0; i < w * h; i++)
        if (px[i * 4 + 3])
            n++;
    CGContextRelease(cg);
    return n;
}

int main(void)
{
    @autoreleasepool {
        JRSUIRendererRef r = JRSUIRendererCreate();
        JRSUIControlRef button = JRSUIControlCreate(true);
        JRSUIControlSetWidget(button, kJRSUI_Widget_buttonPush);
        JRSUIControlSetState(button, kJRSUI_State_active);
        JRSUIControlSetSize(button, kJRSUI_Size_regular);
        printf("a push button paints: %d\n", painted(r, button, 80, 24) > 80 * 24 / 2);
        JRSUIControlSetWidget(button, kJRSUI_Widget_background);
        JRSUIControlSetValueByKey(button, JRSUIGetKey(kJRSUI_Key_frameOnly), kCFBooleanTrue);
        printf("keys: widget %d, value %d\n", JRSUIGetKey(kJRSUI_Key_widget) != NULL, JRSUIGetKey(kJRSUI_Key_value) != NULL);
        JRSUIControlRelease(button);

        JRSUIControlRef bar = JRSUIControlCreate(true);
        JRSUIControlSetWidget(bar, kJRSUI_Widget_scrollBar);
        JRSUIControlSetOrientation(bar, kJRSUI_Orientation_vertical);
        JRSUIControlSetValueByKey(bar, JRSUIGetKey(kJRSUI_Key_thumbProportion), (__bridge CFTypeRef)@0.25);
        JRSUIControlSetValueByKey(bar, JRSUIGetKey(kJRSUI_Key_thumbStart), (__bridge CFTypeRef)@0.0);
        CGRect frame = CGRectMake(0, 0, 15, 200);
        CGRect thumb = JRSUIControlGetScrollBarPartBounds(bar, frame, kJRSUI_ScrollBarPart_thumb);
        printf("a vertical scroll bar's thumb: inside %d, a quarter tall %d, at the top %d\n",
               CGRectContainsRect(frame, thumb), fabs(thumb.size.height - 50) <= 2, thumb.origin.y <= 2);
        int top = JRSUIControlGetHitPart(r, bar, frame, CGPointMake(7, CGRectGetMidY(thumb)));
        int below = JRSUIControlGetHitPart(r, bar, frame, CGPointMake(7, 150));
        printf("hits: on the thumb %d, below it in the track %d\n", top == kJRSUI_ScrollBarHit_thumb,
               below != kJRSUI_ScrollBarHit_thumb && below != kJRSUI_Hit_none);
        CGFloat half = JRSUIControlGetScrollBarOffsetFor(bar, frame, 75, 50, 200);
        printf("the thumb dragged 75 of the 150 points it can travel: %.2f of the way\n", half);
        printf("a scroll bar paints: %d\n", painted(r, bar, 15, 200) > 0);
        JRSUIControlRelease(bar);
        JRSUIRendererRelease(r);

        JRSFontRenderingStyle plain = JRSFontGetRenderingStyleForHints(1, 1); /* off, off */
        JRSFontRenderingStyle fractional = JRSFontGetRenderingStyleForHints(2, 2); /* on, on */
        printf("font styles: fractional metrics off %d, on %d, once aligned %d\n",
               JRSFontStyleUsesFractionalMetrics(plain), JRSFontStyleUsesFractionalMetrics(fractional),
               JRSFontStyleUsesFractionalMetrics(JRSFontAlignStyleForFractionalMeasurement(plain)));
        CTFontRef font = CTFontCreateWithName(CFSTR("Lucida Grande"), 13, NULL);
        UniChar u = 'A';
        CGGlyph g = 0;
        CTFontGetGlyphsForCharacters(font, &u, &g, 1);
        CGRect box;
        JRSFontGetBoundingBoxesForGlyphsAndStyle(font, &CGAffineTransformIdentity, fractional, &g, 1, &box);
        printf("Lucida Grande's A: a glyph %d, a box %d\n", g != 0, box.size.width > 3 && box.size.height > 5);
        UniChar han = 0x4e2d;
        CTFontRef fallback = JRSFontCreateFallbackFontForCharacters(font, &han, 1);
        printf("a fallback for a Chinese character: %d\n", fallback != NULL);
        if (fallback)
            CFRelease(fallback);
        CFRelease(font);

        NSMenu *mine = [[NSMenu alloc] initWithTitle:@"App"];
        NSMenu *java = [NSMenu javaMenuWithTitle:@"File"];
        printf("menus: Java's %d, the program's %d\n", [java isJavaMenu], [mine isJavaMenu]);
        NSObject *delegate = [NSObject new];
        [java setJavaMenuDelegate:delegate];
        printf("its delegate: as Java's %d, as the menu's %d\n", [java javaMenuDelegate] == delegate,
               (id)[java delegate] == delegate);

        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
                                       timestamp:0 windowNumber:0 context:nil characters:@"e"
                     charactersIgnoringModifiers:@"e" isARepeat:NO keyCode:14];
        printf("an input method takes a key: %d\n", [key willBeHandledByComplexInputMethod]);

        NSExceptionHandler *h = [NSExceptionHandler defaultExceptionHandler];
        [h setExceptionHandlingMask:NSLogUncaughtExceptionMask | NSHandleUncaughtExceptionMask];
        printf("the exception handler: one %d, its mask %lu\n", h == [NSExceptionHandler defaultExceptionHandler],
               (unsigned long)[h exceptionHandlingMask]);
    }
    return 0;
}
