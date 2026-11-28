/* SPDX-License-Identifier: GPL-3.0-or-later
 * The calls Hammerspoon's official download needs besides window
 * management (freemac 1.274), with no Wayfire: the displays' gamma tables
 * and configuration, the private display mode calls, NSHost, Foundation's
 * extras (keys by test, replacing a file with a backup, byte ranges, a map
 * table's keys, an attributed string's CF type), the paragraph style's
 * hyphenation and tightening, a path's curves made lines and its defaults,
 * text markers, and the desktop picture in the desktop's own settings. */
#import <Cocoa/Cocoa.h>
#include <ApplicationServices/ApplicationServices.h>
#include <stdlib.h>
#include <unistd.h>

struct mode_description {
    uint32_t mode, flags, width, height, depth;
    uint8_t unknown[170];
    uint16_t freq;
    uint8_t more[16];
    float density;
};
void CGSGetCurrentDisplayMode(CGDirectDisplayID d, int *mode);
void CGSGetNumberOfDisplayModes(CGDirectDisplayID d, int *count);
void CGSGetDisplayModeDescriptionOfLength(CGDirectDisplayID d, int idx, void *out, int length);
CFTypeRef AXTextMarkerCreate(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length);
CFIndex AXTextMarkerGetLength(CFTypeRef marker);
const UInt8 *AXTextMarkerGetBytePtr(CFTypeRef marker);

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGDirectDisplayID d = CGMainDisplayID();

        /* gamma */
        uint32_t cap = CGDisplayGammaTableCapacity(d);
        CGGammaValue r[256], g[256], b[256], r2[256], g2[256], b2[256];
        for (int i = 0; i < 256; i++)
            r[i] = g[i] = b[i] = powf(i / 255.0f, 2.0f);
        uint32_t n = 0;
        CGError set = CGSetDisplayTransferByTable(d, 256, r, g, b);
        CGError get = CGGetDisplayTransferByTable(d, 256, r2, g2, b2, &n);
        printf("gamma: capacity %u, set %d, get %d with %u samples, mid %.3f\n", cap, set, get, n, r2[128]);
        CGGammaValue rmin, rmax, rgamma, gmin, gmax, ggamma, bmin, bmax, bgamma;
        CGGetDisplayTransferByFormula(d, &rmin, &rmax, &rgamma, &gmin, &gmax, &ggamma, &bmin, &bmax, &bgamma);
        printf("formula: %.1f to %.1f, gamma %.1f\n", rmin, rmax, rgamma);
        CGDisplayRestoreColorSyncSettings();
        CGGetDisplayTransferByTable(d, 256, r2, g2, b2, &n);
        printf("restored: mid %.3f\n", r2[128]);

        /* configuration */
        CGDisplayConfigRef config = NULL;
        CGBeginDisplayConfiguration(&config);
        CGRect bounds = CGDisplayBounds(d);
        CGConfigureDisplayOrigin(config, d, (int32_t)bounds.origin.x, (int32_t)bounds.origin.y);
        printf("unchanged: %d\n", CGCompleteDisplayConfiguration(config, kCGConfigureForSession));
        CGBeginDisplayConfiguration(&config);
        CGConfigureDisplayOrigin(config, d, (int32_t)bounds.origin.x + 100, 0);
        printf("moved: %d\n", CGCompleteDisplayConfiguration(config, kCGConfigureForSession));
        CGBeginDisplayConfiguration(&config);
        printf("cancel: %d\n", CGCancelDisplayConfiguration(config));

        /* private display modes */
        int count = 0, current = -1;
        CGSGetNumberOfDisplayModes(d, &count);
        CGSGetCurrentDisplayMode(d, &current);
        struct mode_description m;
        memset(&m, 0xff, sizeof m);
        CGSGetDisplayModeDescriptionOfLength(d, current, &m, sizeof m);
        printf("modes: %d, current %d, depth %u density %.0f, the display's size %d\n", count, current, m.depth,
               m.density, m.width == (uint32_t)bounds.size.width && m.height == (uint32_t)bounds.size.height);

        /* NSHost */
        NSHost *host = [NSHost currentHost];
        printf("host: has names %d, localhost among them %d, has addresses %d, named %d\n", [host.names count] > 0,
               [host.names containsObject:@"localhost"], [host.addresses count] > 0, [host.localizedName length] > 0);
        printf("localhost resolves: %d\n", [[NSHost hostWithName:@"localhost"].addresses count] > 0);

        /* Foundation */
        NSDictionary *dict = @{@"a" : @1, @"b" : @2, @"c" : @3};
        NSArray *keys = [[[dict keysOfEntriesPassingTest:^BOOL(id k, id v, BOOL *stop) { return [v intValue] > 1; }]
            allObjects] sortedArrayUsingSelector:@selector(compare:)];
        printf("keys over 1: %s\n", [[keys componentsJoinedByString:@" "] UTF8String]);
        __block NSUInteger ranges = 0, total = 0;
        [[@"hello" dataUsingEncoding:NSUTF8StringEncoding]
            enumerateByteRangesUsingBlock:^(const void *bytes, NSRange range, BOOL *stop) {
                ranges++;
                total += range.length;
            }];
        printf("byte ranges: %lu with %lu bytes\n", (unsigned long)ranges, (unsigned long)total);
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hs%d", getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        NSURL *old = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"settings.lua"]];
        NSURL *fresh = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"settings.new"]];
        [@"old" writeToURL:old atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        [@"new" writeToURL:fresh atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        NSURL *result = nil;
        BOOL replaced = [[NSFileManager defaultManager] replaceItemAtURL:old withItemAtURL:fresh backupItemName:@"settings.bak"
                                                                 options:NSFileManagerItemReplacementWithoutDeletingBackupItem
                                                        resultingItemURL:&result error:NULL];
        NSString *now = [NSString stringWithContentsOfURL:old encoding:NSUTF8StringEncoding error:NULL];
        NSString *bak = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"settings.bak"]
                                                  encoding:NSUTF8StringEncoding error:NULL];
        printf("replaced: %d, now \"%s\", backup \"%s\", new file gone %d\n", replaced, [now UTF8String], [bak UTF8String],
               ![[NSFileManager defaultManager] fileExistsAtPath:fresh.path]);
        NSMapTable *table = [NSMapTable strongToStrongObjectsMapTable];
        [table setObject:@"x" forKey:@"k1"];
        [table setObject:@"y" forKey:@"k2"];
        printf("map table keys: %lu\n", (unsigned long)[NSAllMapTableKeys(table) count]);
        NSAttributedString *as = [[NSAttributedString alloc] initWithString:@"text"];
        printf("attributed string type: %d\n", CFGetTypeID((__bridge CFTypeRef)as) == CFAttributedStringGetTypeID());
        printf("forced default: %d\n", [[NSUserDefaults standardUserDefaults] objectIsForcedForKey:@"HSUploadCrashData"]);

        /* paragraph style */
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        printf("paragraph: hyphenation %.1f, tightening %.2f\n", ps.hyphenationFactor, ps.tighteningFactorForTruncation);
        ps.hyphenationFactor = 0.5;
        ps.allowsDefaultTighteningForTruncation = YES;
        NSParagraphStyle *copy = [ps copy];
        printf("copied: hyphenation %.1f, tightening allowed %d\n", copy.hyphenationFactor,
               copy.allowsDefaultTighteningForTruncation);

        /* paths */
        NSBezierPath *curve = [NSBezierPath bezierPath];
        [curve moveToPoint:NSMakePoint(0, 0)];
        [curve curveToPoint:NSMakePoint(100, 0) controlPoint1:NSMakePoint(0, 100) controlPoint2:NSMakePoint(100, 100)];
        NSBezierPath *flat = [curve bezierPathByFlatteningPath];
        int curves = 0;
        for (NSInteger i = 0; i < flat.elementCount; i++)
            curves += [flat elementAtIndex:i] == NSCurveToBezierPathElement;
        printf("flattened: more than 4 segments %d, curves left %d, same end %d\n", flat.elementCount > 4, curves,
               NSEqualPoints(flat.currentPoint, NSMakePoint(100, 0)));
        [NSBezierPath setDefaultLineWidth:1];
        [NSBezierPath setDefaultFlatness:0.25];
        printf("defaults: flatness %.2f, new path %.2f\n", [NSBezierPath defaultFlatness], [NSBezierPath bezierPath].flatness);
        [NSBezierPath setDefaultFlatness:0.6];

        /* text markers */
        UInt8 bytes[3] = {1, 2, 3};
        CFTypeRef marker = AXTextMarkerCreate(NULL, bytes, 3);
        printf("text marker: %ld bytes, the last %d\n", (long)AXTextMarkerGetLength(marker), AXTextMarkerGetBytePtr(marker)[2]);
        CFRelease(marker);

        /* the desktop picture, in a settings folder of the test's own */
        setenv("XDG_CONFIG_HOME", [dir fileSystemRepresentation], 1);
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        NSString *picPath = [dir stringByAppendingPathComponent:@"a #1.png"];
        [[NSData dataWithBytes:"png" length:3] writeToFile:picPath atomically:NO];
        NSURL *pic = [NSURL fileURLWithPath:picPath];
        BOOL ok = [ws setDesktopImageURL:pic forScreen:[NSScreen mainScreen] options:@{} error:NULL];
        NSString *ini = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"wf-shell.ini"]
                                                  encoding:NSUTF8StringEncoding error:NULL];
        printf("desktop picture: set %d, read back %d\n", ok,
               [[ws desktopImageURLForScreen:[NSScreen mainScreen]].path isEqual:pic.path]);
        printf("settings: %s", [[ini stringByReplacingOccurrencesOfString:dir withString:@"DIR"] UTF8String]);
        [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    }
    return 0;
}
