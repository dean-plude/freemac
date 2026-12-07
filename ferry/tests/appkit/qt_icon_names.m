/* SPDX-License-Identifier: GPL-3.0-or-later
 * The icon names Qt 6 asks the Mac's symbols for (freemac 1.378,
 * TeXstudio). Qt asks for every icon name an app gives, the app's own
 * among them ("compile", "bookmark1"), and draws the app's own picture
 * where the Mac says nil, so a dotless name that is none of the Mac's
 * symbols gives nil, where Ferry had given its dashed stand-in. A dotless
 * name that is a Mac symbol still gives an image, and the names Qt gives
 * the desktop's themed icons ("document.on.clipboard" for edit-paste)
 * draw a picture of their own. */
#import <Cocoa/Cocoa.h>

/* the symbol drawn at 30 by 30, as its pixels' alpha */
static NSData *pixels(NSString *name)
{
    NSImage *im = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    if (!im)
        return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:30 pixelsHigh:30
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                      isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:120 bitsPerPixel:32];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [im drawInRect:NSMakeRect(0, 0, 30, 30)];
    [NSGraphicsContext restoreGraphicsState];
    NSMutableData *a = [NSMutableData dataWithLength:900];
    unsigned char *p = [rep bitmapData], *o = [a mutableBytes];
    for (int i = 0; i < 900; i++)
        o[i] = p[i * 4 + 3] > 64;
    return a;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (NSString *name in @[ @"compile", @"bookmark1", @"viewlog", @"lbook3", @"close" ])
            printf("%s: %s\n", [name UTF8String],
                   [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] ? "an image" : "nil");
        for (NSString *name in @[ @"cart", @"trophy", @"escape", @"plus", @"trash" ])
            printf("%s: %s\n", [name UTF8String],
                   [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] ? "an image" : "nil");
        NSData *unknown = pixels(@"no.such.symbol.anywhere");
        printf("a made-up name with dots: %s\n", unknown ? "the stand-in" : "nil");
        for (NSString *name in @[ @"document.on.clipboard", @"arrowshape.right", @"square.arrowtriangle.4.outward",
                                 @"icloud.slash", @"text.page.badge.magnifyingglass" ]) {
            NSData *d = pixels(name);
            printf("%s: its own picture %s\n", [name UTF8String], d && ![d isEqual:unknown] ? "yes" : "no");
        }
    }
    return 0;
}
