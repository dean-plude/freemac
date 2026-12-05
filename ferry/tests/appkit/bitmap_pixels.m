/* SPDX-License-Identifier: GPL-3.0-or-later
 * -[NSBitmapImageRep getPixel:atX:y:] and -setPixel:atX:y:, which read and
 * write a pixel's raw samples in the layout the program gave the rep. Qt 5
 * reads colours this way (OpenShot, freemac 1.336), and before them a call
 * stopped the program on an unrecognized selector. */
#import <Cocoa/Cocoa.h>

static void show(const char *what, NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
    NSUInteger px[5] = {9, 9, 9, 9, 9};
    [rep getPixel:px atX:x y:y];
    printf("%s:", what);
    for (NSInteger s = 0; s < rep.samplesPerPixel; s++)
        printf(" %lu", (unsigned long)px[s]);
    printf("\n");
}

static void show_color(const char *what, NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
    NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
    printf("%s: %.2f %.2f %.2f %.2f\n", what, c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent);
}

int main(void)
{
    @autoreleasepool {
        NSBitmapImageRep *rgba = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:3
                                                                      bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                           isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                        bytesPerRow:0 bitsPerPixel:0];
        unsigned char *p = rgba.bitmapData + 1 * rgba.bytesPerRow + 2 * 4;
        p[0] = 10, p[1] = 20, p[2] = 30, p[3] = 255;
        show("8-bit RGBA, written through bitmapData", rgba, 2, 1);
        NSUInteger red[4] = {255, 0, 0, 255};
        [rgba setPixel:red atX:3 y:2];
        show("8-bit RGBA, set to red", rgba, 3, 2);
        show_color("its colour", rgba, 3, 2);
        unsigned char *q = rgba.bitmapData + 2 * rgba.bytesPerRow + 3 * 4;
        printf("its bytes: %u %u %u %u\n", q[0], q[1], q[2], q[3]);
        show("outside the rep, left alone", rgba, 4, 0);

        NSBitmapImageRep *gray = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:3 pixelsHigh:2
                                                                      bitsPerSample:16 samplesPerPixel:1 hasAlpha:NO
                                                                           isPlanar:NO colorSpaceName:NSDeviceWhiteColorSpace
                                                                        bytesPerRow:0 bitsPerPixel:0];
        memset(gray.bitmapData, 0, gray.bytesPerRow * 2);
        NSUInteger white[1] = {65535}, mid[1] = {0x8000};
        [gray setPixel:white atX:1 y:0];
        [gray setPixel:mid atX:2 y:1];
        show("16-bit gray, set to white", gray, 1, 0);
        show("16-bit gray, set to half", gray, 2, 1);
        show("16-bit gray, untouched", gray, 0, 0);
        show_color("the white pixel's colour", gray, 1, 0);

        NSBitmapImageRep *bits = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:10 pixelsHigh:1
                                                                      bitsPerSample:1 samplesPerPixel:1 hasAlpha:NO
                                                                           isPlanar:NO colorSpaceName:NSDeviceWhiteColorSpace
                                                                        bytesPerRow:0 bitsPerPixel:0];
        memset(bits.bitmapData, 0, bits.bytesPerRow);
        NSUInteger on[1] = {1};
        [bits setPixel:on atX:0 y:0];
        [bits setPixel:on atX:9 y:0];
        printf("1-bit gray bytes: %#x %#x\n", bits.bitmapData[0], bits.bitmapData[1]);
        show("1-bit gray, pixel 9", bits, 9, 0);
        show("1-bit gray, pixel 5", bits, 5, 0);
    }
    return 0;
}
