/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Quicksilver asks of Ferry besides (freemac 1.NEXT): archives a Mac's
 * NSArchiver wrote (typedstreams, as its colour defaults are), read
 * through NSUnarchiver and the unarchiving value transformer; an app's own
 * mutable dictionary, array and set subclasses built from objects; a
 * bundle's executable architectures and mutable info dictionary; path
 * arrays; a window's drawers; relaunch on login; the apps LaunchServices
 * knows; the mounted volumes by path; a search in a locale; and System
 * Settings' Accessibility pane opened by URL, which asks the user. */
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

OSStatus _LSCopyAllApplicationURLs(CFArrayRef *outURLs);

/* ---- typedstreams, built by hand from the format ---- */

static NSMutableData *stream(void)
{
    NSMutableData *d = [NSMutableData data];
    [d appendBytes:"\x04\x0bstreamtyped\x81\xe8\x03" length:16];
    return d;
}
static void bytes(NSMutableData *d, const char *b, size_t n) { [d appendBytes:b length:n]; }
static void byte(NSMutableData *d, unsigned v)
{
    uint8_t b = (uint8_t)v;
    [d appendBytes:&b length:1];
}
/* A new shared or unshared string: its length, then its bytes. */
static void str(NSMutableData *d, const char *s)
{
    byte(d, (unsigned)strlen(s));
    bytes(d, s, strlen(s));
}
static void newstr(NSMutableData *d, const char *s)
{
    byte(d, 0x84);
    str(d, s);
}
static void real(NSMutableData *d, float f)
{
    byte(d, 0x83);
    [d appendBytes:&f length:4];
}

static void archives(void)
{
    /* a calibrated RGB colour */
    NSMutableData *c = stream();
    newstr(c, "@");
    byte(c, 0x84);                               /* a new object */
    byte(c, 0x84); newstr(c, "NSColor"); byte(c, 0);
    byte(c, 0x84); newstr(c, "NSObject"); byte(c, 0);
    byte(c, 0x85);                               /* end of its classes */
    newstr(c, "c"); byte(c, 1);                  /* calibrated RGB */
    newstr(c, "ffff");
    real(c, 0.5f); real(c, 0.25f); real(c, 1.0f); real(c, 0.75f);
    byte(c, 0x86);
    NSColor *color = [NSUnarchiver unarchiveObjectWithData:c];
    NSColor *rgb = [color colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
    printf("colour: %s, %.2f %.2f %.2f %.2f\n", color ? "read" : "nil", [rgb redComponent], [rgb greenComponent],
           [rgb blueComponent], [rgb alphaComponent]);
    NSValueTransformer *t = [NSValueTransformer valueTransformerForName:NSUnarchiveFromDataTransformerName];
    printf("through the transformer: %s\n", [[t transformedValue:c] isKindOfClass:[NSColor class]] ? "a colour" : "no");

    /* a dictionary of strings, its classes and strings shared */
    NSMutableData *d = stream();
    newstr(d, "@");                              /* string 0 */
    byte(d, 0x84);                               /* object 0 */
    byte(d, 0x84); newstr(d, "NSDictionary"); byte(d, 0);   /* class 1, string 1 */
    byte(d, 0x84); newstr(d, "NSObject"); byte(d, 0);       /* class 2, string 2 */
    byte(d, 0x85);
    newstr(d, "i"); byte(d, 2);                  /* string 3: two pairs */
    const char *words[] = {"name", "Ferry", "kind", "launcher"};
    for (int i = 0; i < 4; i++) {
        byte(d, 0x92);                           /* the "@" group again */
        byte(d, 0x84);                           /* a new string object */
        if (i == 0) {
            byte(d, 0x84); newstr(d, "NSString"); byte(d, 1);   /* class 4, string 4 */
            byte(d, 0x94);                       /* then NSObject, read before */
            newstr(d, "+");                      /* string 5 */
        } else {
            byte(d, 0x96);                       /* NSString, read before */
            byte(d, 0x97);                       /* the "+" group again */
        }
        str(d, words[i]);
        byte(d, 0x86);
    }
    byte(d, 0x86);
    NSDictionary *dict = [NSUnarchiver unarchiveObjectWithData:d];
    printf("dictionary: %lu pairs, name %s, kind %s\n", (unsigned long)[dict count], [dict[@"name"] UTF8String],
           [dict[@"kind"] UTF8String]);

    /* not a typedstream: nil, as before */
    printf("other data: %s\n", [NSUnarchiver unarchiveObjectWithData:[@"hello" dataUsingEncoding:4]] ? "read" : "nil");
}

/* ---- an app's own collection classes ---- */

@interface OwnDictionary : NSMutableDictionary {
    NSMutableDictionary *store;
}
@end
@implementation OwnDictionary
- (instancetype)init
{
    if ((self = [super init]))
        store = [[NSMutableDictionary alloc] init];
    return self;
}
- (NSUInteger)count { return [store count]; }
- (id)objectForKey:(id)key { return [store objectForKey:key]; }
- (NSEnumerator *)keyEnumerator { return [store keyEnumerator]; }
- (void)setObject:(id)o forKey:(id)k { [store setObject:o forKey:k]; }
- (void)removeObjectForKey:(id)k { [store removeObjectForKey:k]; }
@end

@interface OwnArray : NSMutableArray {
    NSMutableArray *store;
}
@end
@implementation OwnArray
- (instancetype)init
{
    if ((self = [super init]))
        store = [[NSMutableArray alloc] init];
    return self;
}
- (NSUInteger)count { return [store count]; }
- (id)objectAtIndex:(NSUInteger)i { return [store objectAtIndex:i]; }
- (void)insertObject:(id)o atIndex:(NSUInteger)i { [store insertObject:o atIndex:i]; }
- (void)removeObjectAtIndex:(NSUInteger)i { [store removeObjectAtIndex:i]; }
- (void)addObject:(id)o { [store addObject:o]; }
- (void)removeLastObject { [store removeLastObject]; }
- (void)replaceObjectAtIndex:(NSUInteger)i withObject:(id)o { [store replaceObjectAtIndex:i withObject:o]; }
@end

@interface OwnSet : NSMutableSet {
    NSMutableSet *store;
}
@end
@implementation OwnSet
- (instancetype)init
{
    if ((self = [super init]))
        store = [[NSMutableSet alloc] init];
    return self;
}
- (NSUInteger)count { return [store count]; }
- (id)member:(id)o { return [store member:o]; }
- (NSEnumerator *)objectEnumerator { return [store objectEnumerator]; }
- (void)addObject:(id)o { [store addObject:o]; }
- (void)removeObject:(id)o { [store removeObject:o]; }
@end

static void collections(void)
{
    id keys[] = {@"a", @"b"}, values[] = {@"1", @"2"};
    OwnDictionary *d = [[OwnDictionary alloc] initWithObjects:values forKeys:keys count:2];
    printf("own dictionary: %s, %lu, b=%s\n", [NSStringFromClass([d class]) UTF8String], (unsigned long)[d count],
           [d[@"b"] UTF8String]);
    OwnDictionary *e = [OwnDictionary dictionaryWithDictionary:@{@"x" : @"y"}];
    printf("from a dictionary: %lu, x=%s\n", (unsigned long)[e count], [e[@"x"] UTF8String]);
    OwnArray *a = [[OwnArray alloc] initWithObjects:values count:2];
    printf("own array: %lu, %s %s\n", (unsigned long)[a count], [a[0] UTF8String], [a[1] UTF8String]);
    OwnSet *s = [[OwnSet alloc] initWithObjects:values count:2];
    printf("own set: %lu, has 2 %d\n", (unsigned long)[s count], [s containsObject:@"2"]);
}

/* ---- bundles, paths and the rest ---- */

static void write_macho(NSString *path, const uint32_t *words, int n)
{
    NSMutableData *m = [NSMutableData dataWithBytes:words length:(NSUInteger)n * 4];
    [m setLength:4096];
    [m writeToFile:path atomically:NO];
}

static NSString *make_app(NSString *dir, NSString *name, const uint32_t *words, int n)
{
    NSString *app = [dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"app"]];
    NSString *macos = [app stringByAppendingPathComponent:@"Contents/MacOS"];
    [[NSFileManager defaultManager] createDirectoryAtPath:macos withIntermediateDirectories:YES attributes:nil error:NULL];
    [@{@"CFBundleExecutable" : name, @"CFBundleIdentifier" : [@"org.example." stringByAppendingString:name],
       @"LSMinimumSystemVersion" : @"10.13"}
        writeToFile:[app stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:NO];
    write_macho([macos stringByAppendingPathComponent:name], words, n);
    return app;
}

static void bundles(void)
{
    NSString *apps = [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"];
    /* a thin x86_64 program, and a fat one for arm64 and x86_64 (big-endian header) */
    uint32_t thin[] = {0xfeedfacf, 0x01000007, 3, 2};
    uint32_t fat[] = {0xbebafeca, 0x02000000, 0x0c000001, 0, 0, 0, 0, 0x07000001};
    NSBundle *t = [NSBundle bundleWithPath:make_app(apps, @"Thin", thin, 4)];
    NSBundle *f = [NSBundle bundleWithPath:make_app(apps, @"Fat", fat, 8)];
    printf("thin: %s\n", [[[t executableArchitectures] componentsJoinedByString:@","] UTF8String]);
    printf("fat: %s (arm64 %d, x86_64 %d)\n", [[[f executableArchitectures] componentsJoinedByString:@","] UTF8String],
           [[f executableArchitectures] containsObject:@(NSBundleExecutableArchitectureARM64)],
           [[f executableArchitectures] containsObject:@(NSBundleExecutableArchitectureX86_64)]);
    NSMutableDictionary *info = (NSMutableDictionary *)[t infoDictionary];
    [info removeObjectsForKeys:@[ @"LSMinimumSystemVersion" ]];
    printf("info dictionary changed in place: %d\n", [t infoDictionary][@"LSMinimumSystemVersion"] == nil);

    CFArrayRef all = NULL;
    OSStatus st = _LSCopyAllApplicationURLs(&all);
    BOOL thinListed = NO, allApps = YES;
    for (NSURL *u in (__bridge NSArray *)all) {
        if ([[u lastPathComponent] isEqualToString:@"Thin.app"])
            thinListed = YES;
        if (![[[u pathExtension] lowercaseString] isEqualToString:@"app"])
            allApps = NO;
    }
    printf("all apps: status %d, lists Thin %d, only apps %d\n", (int)st, thinListed, allApps);
    if (all)
        CFRelease(all);

    NSArray *paths = @[ @"/a/x.qsplugin", @"/a/y.app", @"/a/z.QSPLUGIN", @"/a/w.qspkg" ];
    printf("matching: %s\n",
           [[[paths pathsMatchingExtensions:@[ @"qsplugin", @"qspkg" ]] componentsJoinedByString:@" "] UTF8String]);
    printf("appended: %s\n",
           [[[@"/opt" stringsByAppendingPaths:@[ @"bin", @"lib/x" ]] componentsJoinedByString:@" "] UTF8String]);
}

static void desktop(void)
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:YES];
    printf("drawers: %lu\n", (unsigned long)[[w drawers] count]);
    [NSApp disableRelaunchOnLogin];
    [NSApp enableRelaunchOnLogin];
    printf("relaunch on login: no-op\n");

    NSArray *vols = [[NSWorkspace sharedWorkspace] mountedLocalVolumePaths];
    BOOL removableOK = YES;
    for (NSString *p in [[NSWorkspace sharedWorkspace] mountedRemovableMedia])
        if (!([p hasPrefix:@"/media/"] || [p hasPrefix:@"/run/media/"]))
            removableOK = NO;
    printf("volumes: first %s, removable under /media %d\n", [[vols firstObject] UTF8String], removableOK);

    CFRange r;
    Boolean found = CFStringFindWithOptionsAndLocale(CFSTR("Open Quicksilver"), CFSTR("QUICK"), CFRangeMake(0, 16),
                                                     kCFCompareCaseInsensitive, NULL, &r);
    printf("found in a locale: %d at %ld, compare %ld\n", found, (long)r.location,
           (long)CFStringCompareWithOptionsAndLocale(CFSTR("abc"), CFSTR("ABC"), CFRangeMake(0, 3),
                                                     kCFCompareCaseInsensitive, NULL));

    /* System Settings' Accessibility pane: freemac's own dialog asks instead */
    NSString *log = [NSHomeDirectory() stringByAppendingPathComponent:@"asked.log"];
    NSString *asker = [NSHomeDirectory() stringByAppendingPathComponent:@"asker.sh"];
    [[NSString stringWithFormat:@"#!/bin/sh\necho asked >> '%@'\n", log] writeToFile:asker atomically:NO
                                                                             encoding:NSUTF8StringEncoding error:NULL];
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:asker error:NULL];
    setenv("FERRY_ACCESS_ASKER", [asker fileSystemRepresentation], 1);
    printf("trusted before %d\n", AXIsProcessTrusted());
    NSURL *pane = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    printf("opened the pane %d\n", [[NSWorkspace sharedWorkspace] openURL:pane]);
    for (int i = 0; i < 100 && ![[NSFileManager defaultManager] fileExistsAtPath:log]; i++)
        usleep(20000);
    printf("asked: %s", [[NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:NULL] UTF8String] ?: "no\n");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        archives();
        collections();
        bundles();
        desktop();
    }
    return 0;
}
