/* SPDX-License-Identifier: GPL-3.0-or-later
 * A planar bitmap whose planes AppKit makes (freemac 1.439, Ferry 0.255.0):
 * they are one block, each plane straight after the one before, so a program
 * may fill the second at bitmapData plus bytesPerPlane, as Blender does for
 * its one-bit cursors (bitmap, then mask). */
#import <Cocoa/Cocoa.h>

int main(void)
{
    @autoreleasepool {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:16 pixelsHigh:16
                                                                     bitsPerSample:1 samplesPerPixel:2 hasAlpha:YES
                                                                          isPlanar:YES
                                                                    colorSpaceName:NSDeviceWhiteColorSpace
                                                                       bytesPerRow:2 bitsPerPixel:1];
        unsigned char *planes[5] = {0};
        [rep getBitmapDataPlanes:planes];
        NSInteger per = [rep bytesPerPlane];
        printf("planar: %d, planes: %ld, bytes in each: %ld\n", [rep isPlanar], (long)[rep numberOfPlanes], (long)per);
        printf("the second plane follows the first: %s\n", planes[1] == [rep bitmapData] + per ? "yes" : "no");

        /* white on the left half, opaque in the top half, written the way Blender writes them */
        uint16_t *words = (uint16_t *)[rep bitmapData];
        for (int y = 0; y < 16; y++) {
            words[y] = 0x00ff;                               /* the first byte of the row: the left eight pixels */
            words[per / 2 + y] = y < 8 ? 0xffff : 0;
        }
        NSColor *a = [rep colorAtX:2 y:2], *b = [rep colorAtX:12 y:2], *c = [rep colorAtX:2 y:12];
        printf("top left: white %.0f, alpha %.0f\n", [a whiteComponent], [a alphaComponent]);
        printf("top right: white %.0f, alpha %.0f\n", [b whiteComponent], [b alphaComponent]);
        printf("bottom left: alpha %.0f\n", [c alphaComponent]);
        NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
        [image addRepresentation:rep];
        NSCursor *cursor = [[NSCursor alloc] initWithImage:image hotSpot:NSMakePoint(1, 1)];
        printf("a cursor of it: %s\n", cursor ? "yes" : "no");
    }
    return 0;
}
