/* SPDX-License-Identifier: GPL-3.0-or-later
 * What a Java runtime's own libraries ask of the system (freemac 1.378,
 * OpenRocket): the number formatter's symbols and a locale's calendar by
 * Core Foundation's names, an item's kind for the file dialogs, an alias with
 * mount flags, a datagram socket disconnected, a bundle's architectures and
 * a table's row and column counts by accessibility's names. No display is
 * needed. Ferry's own test. */
#import <Cocoa/Cocoa.h>
#import <CoreServices/CoreServices.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

int disconnectx(int s, unsigned int association, unsigned int connection);

static void symbol(CFNumberFormatterRef f, CFStringRef key, const char *label)
{
    CFStringRef v = CFNumberFormatterCopyProperty(f, key);
    printf("%s: %s\n", label, v ? [(__bridge NSString *)v UTF8String] : "(none)");
    if (v) CFRelease(v);
}

static void kind(const char *path)
{
    FSRef ref;
    LSItemInfoRecord info = {0};
    if (FSPathMakeRef((const UInt8 *)path, &ref, NULL) != noErr ||
        LSCopyItemInfoForRef(&ref, kLSRequestExtension | kLSRequestAllFlags, &info) != noErr) {
        printf("%s: no info\n", strrchr(path, '/') + 1);
        return;
    }
    printf("%s: file %d folder %d package %d app %d hidden %d extension %s\n", strrchr(path, '/') + 1,
           !!(info.flags & kLSItemInfoIsPlainFile), !!(info.flags & kLSItemInfoIsContainer),
           !!(info.flags & kLSItemInfoIsPackage), !!(info.flags & kLSItemInfoIsApplication),
           !!(info.flags & kLSItemInfoIsInvisible),
           info.extension ? [(__bridge NSString *)info.extension UTF8String] : "(none)");
    if (info.extension) CFRelease(info.extension);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        CFLocaleRef en = CFLocaleCreate(NULL, CFSTR("en_US"));
        CFNumberFormatterRef f = CFNumberFormatterCreate(NULL, en, kCFNumberFormatterDecimalStyle);
        symbol(f, kCFNumberFormatterExponentSymbol, "exponent");
        symbol(f, kCFNumberFormatterNaNSymbol, "not a number");
        symbol(f, kCFNumberFormatterPerMillSymbol, "per mille");
        symbol(f, kCFNumberFormatterCurrencyDecimalSeparator, "currency decimal");
        CFNumberFormatterSetProperty(f, kCFNumberFormatterInfinitySymbol, CFSTR("inf"));
        symbol(f, kCFNumberFormatterInfinitySymbol, "infinity, once set");
        CFNumberFormatterSetProperty(f, kCFNumberFormatterInternationalCurrencySymbol, CFSTR("XTS"));
        symbol(f, kCFNumberFormatterInternationalCurrencySymbol, "international currency, once set");
        CFRelease(f);
        CFTypeRef cal = CFLocaleGetValue(en, kCFLocaleCalendarIdentifier);
        printf("calendar: %s, gregorian: %s\n", cal ? [(__bridge NSString *)cal UTF8String] : "(none)",
               cal && CFEqual(cal, kCFGregorianCalendar) ? "yes" : "no");
        printf("japanese is %s\n", [(__bridge NSString *)kCFJapaneseCalendar UTF8String]);
        CFRelease(en);

        const char *dir = argc > 1 ? argv[1] : "/tmp";
        char buf[1024];
        snprintf(buf, sizeof buf, "%s/Thing.app/Contents", dir);
        mkdir(dir, 0755);
        snprintf(buf, sizeof buf, "%s/Thing.app", dir); mkdir(buf, 0755);
        snprintf(buf, sizeof buf, "%s/Thing.app/Contents", dir); mkdir(buf, 0755);
        snprintf(buf, sizeof buf, "%s/Thing.app/Contents/Info.plist", dir); fclose(fopen(buf, "w"));
        snprintf(buf, sizeof buf, "%s/notes.txt", dir); fclose(fopen(buf, "w"));
        snprintf(buf, sizeof buf, "%s/.hidden", dir); fclose(fopen(buf, "w"));
        snprintf(buf, sizeof buf, "%s/Plain", dir); mkdir(buf, 0755);
        const char *names[] = {"Thing.app", "notes.txt", ".hidden", "Plain"};
        for (int i = 0; i < 4; i++) {
            snprintf(buf, sizeof buf, "%s/%s", dir, names[i]);
            kind(buf);
        }
        snprintf(buf, sizeof buf, "%s/link.txt", dir);
        unlink(buf);
        symlink("notes.txt", buf);
        FSRef ref;
        Boolean folder = true, aliased = false;
        OSErr e = FSPathMakeRef((const UInt8 *)buf, &ref, NULL);
        if (e == noErr) e = FSResolveAliasFileWithMountFlags(&ref, true, &folder, &aliased, 0);
        UInt8 out[1024] = "";
        FSRefMakePath(&ref, out, sizeof out);
        printf("alias with mount flags: %d, aliased %d, folder %d, to %s\n", e, aliased, folder,
               strrchr((char *)out, '/') + 1);

        int s = socket(AF_INET, SOCK_DGRAM, 0);
        struct sockaddr_in to = {.sin_family = AF_INET, .sin_port = htons(9), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        printf("connected: %d\n", connect(s, (struct sockaddr *)&to, sizeof to));
        struct sockaddr_in peer;
        socklen_t len = sizeof peer;
        printf("disconnected: %d, has a peer after: %s\n", disconnectx(s, 0, 0),
               getpeername(s, (struct sockaddr *)&peer, &len) == 0 ? "yes" : "no");
        close(s);

        CFArrayRef archs = CFBundleCopyExecutableArchitectures(CFBundleGetMainBundle());
        printf("architectures: %ld, Intel: %s\n", archs ? (long)CFArrayGetCount(archs) : 0L,
               archs && [(__bridge NSArray *)archs containsObject:@(kCFBundleExecutableArchitectureX86_64)] ? "yes" : "no");
        if (archs) CFRelease(archs);
        printf("rows: %s, columns: %s\n", [NSAccessibilityRowCountAttribute UTF8String],
               [NSAccessibilityColumnCountAttribute UTF8String]);
    }
    return 0;
}
