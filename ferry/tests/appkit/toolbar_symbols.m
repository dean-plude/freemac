/* SPDX-License-Identifier: GPL-3.0-or-later
 * Toolbar buttons as NetNewsWire makes them (freemac 1.289): system symbols
 * Ferry has no drawing of its own come from the desktop's icon theme, so
 * "sun.max.fill" and "largecircle.fill.circle" draw a picture of their own
 * rather than the dashed stand-in a made-up name gets; and a textured
 * button whose width is tied to its height fits its image (its intrinsic
 * size counts in its fitting size), where it had come out 0 wide.
 * (1.317) Ice's and Stats' symbols have drawings of their own too. */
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

static int count(NSData *d)
{
    int n = 0;
    for (NSUInteger i = 0; i < [d length]; i++)
        n += ((const unsigned char *)[d bytes])[i];
    return n;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSData *unknown = pixels(@"no.such.symbol.anywhere");
        for (NSString *name in @[ @"sun.max.fill", @"largecircle.fill.circle", @"safari", @"arrowshape.left.fill",
                                 @"door.left.hand.closed", @"sunglasses.fill", @"fanblades.fill", @"opticaldiscdrive",
                                 @"point.3.filled.connected.trianglepath.dotted" ]) {
            NSData *d = pixels(name);
            printf("%s: drawn %s, not the stand-in %s\n", [name UTF8String], count(d) > 20 ? "yes" : "no",
                   d && ![d isEqual:unknown] ? "yes" : "no");
        }

        NSButton *b = [[NSButton alloc] init];
        [b setBezelStyle:NSBezelStyleTexturedRounded];
        [b setImage:[NSImage imageWithSystemSymbolName:@"doc.plaintext" accessibilityDescription:nil]];
        [b setImageScaling:NSImageScaleProportionallyDown];
        printf("a textured image button: %s\n", [NSStringFromSize([b fittingSize]) UTF8String]);
        [[[b widthAnchor] constraintEqualToAnchor:[b heightAnchor]] setActive:YES];
        printf("its width tied to its height: %s\n", [NSStringFromSize([b fittingSize]) UTF8String]);
    }
    return 0;
}
