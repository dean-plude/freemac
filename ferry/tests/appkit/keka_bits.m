/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Keka asks of Core Image and NSSound (freemac 1.285): colour filters
 * made with +[CIFilter filterWithName:keysAndValues:] (CIColorControls'
 * saturation, brightness and contrast, and CIHueAdjust), as Keka greys and
 * tints its progress window, and -[NSBundle pathForSoundResource:], which
 * finds a sound by name with or without its extension. */
#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#include <stdlib.h>
#include <unistd.h>

static CIImage *one_pixel(unsigned char r, unsigned char g, unsigned char b)
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:1 pixelsHigh:1
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                      isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0 bitsPerPixel:0];
    unsigned char *p = rep.bitmapData;
    p[0] = r, p[1] = g, p[2] = b, p[3] = 255;
    return [[CIImage alloc] initWithBitmapImageRep:rep];
}

static void show(const char *what, CIImage *im)
{
    if (!im) {
        printf("%s: no image\n", what);
        return;
    }
    CGImageRef cg = [[CIContext context] createCGImage:im fromRect:im.extent];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
    CGImageRelease(cg);
    unsigned char *p = rep.bitmapData;
    printf("%s: %d %d %d %d\n", what, p[0], p[1], p[2], p[3]);
}

int main(void)
{
    @autoreleasepool {
        CIImage *red = one_pixel(255, 0, 0), *mid = one_pixel(100, 150, 200);
        CIFilter *f = [CIFilter filterWithName:@"CIColorControls" keysAndValues:kCIInputImageKey, red,
                                               kCIInputSaturationKey, @0, nil];
        show("red with no saturation", f.outputImage);
        f = [CIFilter filterWithName:@"CIColorControls"];
        [f setValue:mid forKey:kCIInputImageKey];
        show("defaults leave it", f.outputImage);
        [f setValue:@0.2 forKey:kCIInputBrightnessKey];
        show("brighter", f.outputImage);
        [f setValue:@0 forKey:kCIInputBrightnessKey];
        [f setValue:@2 forKey:kCIInputContrastKey];
        show("more contrast", f.outputImage);
        f = [CIFilter filterWithName:@"CIHueAdjust" keysAndValues:kCIInputImageKey, red, kCIInputAngleKey, @(M_PI), nil];
        show("red turned half way round", f.outputImage);
        printf("keys: %s\n", [[[CIFilter filterWithName:@"CIHueAdjust"].inputKeys componentsJoinedByString:@" "] UTF8String]);
        printf("unknown with keys: %s\n",
               [CIFilter filterWithName:@"CINoSuchFilter" keysAndValues:kCIInputImageKey, red, nil] ? "made" : "nil");

        char dir[] = "/tmp/ferry-sounds-XXXXXX";
        if (!mkdtemp(dir))
            return 1;
        NSString *d = @(dir);
        [[NSData data] writeToFile:[d stringByAppendingPathComponent:@"Volume Unmount.aiff"] atomically:NO];
        NSBundle *b = [NSBundle bundleWithPath:d];
        for (NSString *name in @[ @"Volume Unmount", @"Volume Unmount.aiff", @"Nothing" ])
            printf("sound %s: %s\n", [name UTF8String],
                   [[[b pathForSoundResource:name] lastPathComponent] UTF8String] ?: "none");
        unlink([[d stringByAppendingPathComponent:@"Volume Unmount.aiff"] fileSystemRepresentation]);
        rmdir(dir);
    }
    return 0;
}
