/* SPDX-License-Identifier: GPL-3.0-or-later
 * What an app copies stays on the clipboard after it quits (freemac 1.351,
 * Ferry 0.169.0), as on a Mac, where the pasteboard outlives the app that
 * copied. Flameshot's capture process copies a picture and quits straight
 * after. A picture with no text goes on the system clipboard as an image,
 * and whatever the app still owns there as it exits is handed to wl-copy,
 * which serves it on. An app that copied nothing hands on nothing. Run on an X
 * display, with a stand-in wl-copy that writes down what it was given.
 * Ferry's own test, written from Apple's public documentation. */
#import <Cocoa/Cocoa.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        const char *what = argc > 1 ? argv[1] : "image";
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        if (!strcmp(what, "image")) {
            /* a 2 by 2 picture, half red, written as PNG */
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2
                                                                             pixelsHigh:2 bitsPerSample:8
                                                                        samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                         colorSpaceName:NSDeviceRGBColorSpace
                                                                            bytesPerRow:8 bitsPerPixel:32];
            memset([rep bitmapData], 0xff, 16);
            [rep bitmapData][1] = [rep bitmapData][2] = 0;
            NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            printf("a picture: made %d, put %d\n", [png length] > 8, [pb setData:png forType:NSPasteboardTypePNG]);
        } else if (!strcmp(what, "text")) {
            printf("text: put %d\n", [pb setString:@"kept after quitting" forType:NSPasteboardTypeString]);
        }
        printf("types %s\n", [[[pb types] componentsJoinedByString:@", "] UTF8String]);
    }
    return 0;
}
