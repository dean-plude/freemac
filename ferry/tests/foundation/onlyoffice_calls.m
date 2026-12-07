/* SPDX-License-Identifier: GPL-3.0-or-later
 * What ONLYOFFICE's official download asks of the system outside its
 * windows (freemac 1.380): the profiles and system_profiler tools that
 * Chromium starts to learn whether the machine is managed, the old
 * number-to-text calls it writes a spreadsheet's numbers with, its own
 * program through /proc/self/exe, the bundle's localised info dictionary,
 * the files of every font, and a bitmap's properties. */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <mach-o/dyld.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static NSString *run(NSString *tool, NSArray *args, int *status)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:tool];
    [task setArguments:args];
    NSPipe *pipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [task launch];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    *status = [task terminationStatus];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

int main(void)
{
    @autoreleasepool {
        int status;
        NSString *out = run(@"/usr/bin/profiles", @[ @"status", @"-type", @"enrollment" ], &status);
        printf("profiles status: %d\n%s", status, [out UTF8String]);
        out = run(@"/usr/bin/profiles", @[ @"list" ], &status);
        printf("profiles list: %d, %s", status, [out UTF8String]);
        out = run(@"/usr/sbin/system_profiler", @[ @"-xml", @"SPConfigurationProfileDataType" ], &status);
        NSArray *plist = [NSPropertyListSerialization propertyListWithData:[out dataUsingEncoding:NSUTF8StringEncoding]
                                                                   options:0 format:NULL error:NULL];
        printf("system_profiler -xml: %d, %lu type, %s, %lu items\n", status, (unsigned long)[plist count],
               [[plist[0] objectForKey:@"_dataType"] UTF8String], (unsigned long)[[plist[0] objectForKey:@"_items"] count]);
        out = run(@"/usr/sbin/system_profiler", @[ @"SPHardwareDataType" ], &status);
        printf("system_profiler plain: %d, %lu bytes\n", status, (unsigned long)[out length]);

        char buf[64];
        printf("gcvt: %s %s %s\n", gcvt(360.0, 15, buf), gcvt(0.25, 15, buf + 20), gcvt(1234567.0, 3, buf + 40));
        int dec, sign;
        char *e = ecvt(-3.5, 4, &dec, &sign);
        printf("ecvt: %s point %d sign %d\n", e, dec, sign != 0);
        char *f = fcvt(2.125, 2, &dec, &sign);
        printf("fcvt: %s point %d sign %d\n", f, dec, sign != 0);

        char exe[4096], link[4096];
        uint32_t size = sizeof exe;
        _NSGetExecutablePath(exe, &size);
        ssize_t n = readlink("/proc/self/exe", link, sizeof link - 1);
        link[n > 0 ? n : 0] = 0;
        printf("/proc/self/exe is the program: %s\n", n > 0 && !strcmp(realpath(exe, NULL), link) ? "yes" : link);

        CFDictionaryRef local = CFBundleGetLocalInfoDictionary(CFBundleGetMainBundle());
        printf("local info dictionary: %s\n", local && CFGetTypeID(local) == CFDictionaryGetTypeID() ? "yes" : "no");

        NSArray *urls = (__bridge_transfer NSArray *)CTFontManagerCopyAvailableFontURLs();
        BOOL files = [urls count] > 0;
        for (NSURL *u in urls)
            files = files && [u isFileURL] && [[NSFileManager defaultManager] fileExistsAtPath:[u path]];
        printf("font files: %s, each once: %s\n", files ? "yes" : "no",
               [[NSSet setWithArray:urls] count] == [urls count] ? "yes" : "no");

        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        printf("frames: %d, current %d\n", [[rep valueForProperty:NSImageFrameCount] intValue],
               [[rep valueForProperty:NSImageCurrentFrame] intValue]);
        [rep setProperty:NSImageGamma withValue:@0.5];
        [rep setProperty:NSImageInterlaced withValue:@YES];
        [rep setProperty:NSImageInterlaced withValue:nil];
        printf("gamma %.1f, interlaced %s\n", [[rep valueForProperty:NSImageGamma] doubleValue],
               [rep valueForProperty:NSImageInterlaced] ? "set" : "cleared");
    }
    return 0;
}
