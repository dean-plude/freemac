/* SPDX-License-Identifier: GPL-3.0-or-later
 * A picture of a display (freemac 1.338, Ferry 0.156.0: Mumble's Settings
 * window, where Qt draws into a screen picture and crashed when there was
 * none). Without the user's say to record the screen the picture is
 * blank, black and opaque, at the display's size in pixels, as on a Mac;
 * a rectangle is cut to the display, and one off it gives nothing. */
#import <Cocoa/Cocoa.h>

static void show(const char *what, CGImageRef image, CGRect points)
{
    if (!image) {
        printf("%s: none\n", what);
        return;
    }
    CGFloat scale = [[NSScreen mainScreen] backingScaleFactor] ?: 1;
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    unsigned char px[4] = {1, 1, 1, 1};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(c, CGRectMake(0, 0, 1, 1), image);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    printf("%s: the size asked for %d, a pixel %d %d %d %d\n", what,
           w == (size_t)ceil(points.size.width * scale) && h == (size_t)ceil(points.size.height * scale),
           px[0], px[1], px[2], px[3]);
    CGImageRelease(image);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGDirectDisplayID d = CGMainDisplayID();
        CGRect b = CGDisplayBounds(d);
        if (CGRectIsEmpty(b)) {
            printf("no display\n");
            return 0;
        }
        show("the main display", CGDisplayCreateImage(d), CGRectMake(0, 0, b.size.width, b.size.height));
        show("a corner of it", CGDisplayCreateImageForRect(d, CGRectMake(10, 10, 40, 30)),
             CGRectMake(0, 0, 40, 30));
        show("half off its right edge", CGDisplayCreateImageForRect(d, CGRectMake(b.size.width - 20, 0, 40, 30)),
             CGRectMake(0, 0, 20, 30));
        show("off it", CGDisplayCreateImageForRect(d, CGRectMake(b.size.width + 100, 0, 40, 30)), CGRectZero);
        show("a display that isn't there", CGDisplayCreateImage(12345), CGRectZero);
    }
    return 0;
}
