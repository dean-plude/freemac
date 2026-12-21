/* SPDX-License-Identifier: GPL-3.0-or-later
 * What LibreOffice asks of AppKit and Core Text before its first window
 * (freemac 1.444, Ferry 0.259.0).
 *
 * It reads a system colour by drawing a borderless custom NSBox one point
 * square into a bitmap of one pixel: the box filled its rectangle inset by
 * half a point, the pixel came out half covered, and every colour of the
 * suite's own theme was a blend with what the pixel held before. It lists
 * the fonts and keeps those whose descriptor says kCTFontEnabledAttribute
 * is 1: without the attribute there were none, and "No fonts could be
 * found on the system" ended the program. Its windows are asked
 * -deviceDescription, and colours are converted with
 * -colorUsingColorSpaceName:device:. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>

static void one_pixel(const char *name, NSColor *c)
{
    struct { unsigned char a, r, g, b; } px = {0x11, 0x11, 0x11, 0x11};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(&px, 1, 1, 8, 4, rgb,
                                            (uint32_t)kCGImageAlphaNoneSkipFirst | (uint32_t)kCGBitmapByteOrder32Big);
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];
    NSRect rect = {NSZeroPoint, NSMakeSize(1, 1)};
    NSBox *box = [[NSBox alloc] initWithFrame:rect];
    [box setBoxType:NSBoxCustom];
    [box setFillColor:c];
    [box setBorderType:NSNoBorder];
    [box displayRectIgnoringOpacity:rect inContext:gc];
    CGContextRelease(cg);
    CGColorSpaceRelease(rgb);
    printf("a one-pixel box of %s: %02x %02x %02x\n", name, px.r, px.g, px.b);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        one_pixel("red", [NSColor colorWithDeviceRed:1 green:0 blue:0 alpha:1]);
        one_pixel("green", [NSColor colorWithDeviceRed:0 green:1 blue:0 alpha:1]);
        one_pixel("mid grey", [NSColor colorWithDeviceRed:0.5 green:0.5 blue:0.5 alpha:1]);

        NSColor *c = [[NSColor colorWithCalibratedWhite:0.25 alpha:1] colorUsingColorSpaceName:NSDeviceRGBColorSpace
                                                                                         device:nil];
        printf("grey as device RGB: %.2f %.2f %.2f %.2f\n", c.redComponent, c.greenComponent, c.blueComponent,
               c.alphaComponent);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(60, 60, 320, 200)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        NSDictionary *dev = [w deviceDescription];
        NSSize size = [dev[NSDeviceSize] sizeValue];
        printf("the window's device: size %.0f x %.0f, is a screen %s, resolution %s\n", size.width, size.height,
               dev[NSDeviceIsScreen] ? "yes" : "no", dev[NSDeviceResolution] ? "yes" : "no");
        printf("it is %s\n", NSEqualSizes(size, w.frame.size) ? "the window's size" : "another size");

        CTFontCollectionRef all = CTFontCollectionCreateFromAvailableFonts(NULL);
        NSArray *fonts = CFBridgingRelease(CTFontCollectionCreateMatchingFontDescriptors(all));
        CFRelease(all);
        NSUInteger enabled = 0;
        for (id d in fonts) {
            NSNumber *n = CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)d,
                                                                          kCTFontEnabledAttribute));
            int v = 0;
            if (n && CFNumberGetValue((__bridge CFNumberRef)n, kCFNumberIntType, &v) && v == 1)
                enabled++;
        }
        printf("fonts: %s, enabled: %s\n", fonts.count ? "some" : "none",
               fonts.count && enabled == fonts.count ? "all of them" : "not all");
    }
    return 0;
}
