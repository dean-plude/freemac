/* A font an app brings as data, added on one thread and drawn on another:
 * Pango's default font map is each thread's own, and fonts are loaded from
 * the map of the thread that loaded the first one (freemac 1.277: Flutter
 * adds its icon font on its UI thread, and its icons drew as boxes). */
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include "test_font.h"

static void *add_font(void *unused)
{
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:test_font length:sizeof test_font];
        NSArray *ds = (__bridge_transfer NSArray *)CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)data);
        CTFontRef f = ds.count ? CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)ds[0], 12, NULL) : NULL;
        printf("added on a thread: %d\n", f != NULL);
        if (f)
            CFRelease(f);
    }
    return NULL;
}

int main(void)
{
    @autoreleasepool {
        /* the main thread loads a font first */
        CTFontRef first = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        printf("a font first: %d\n", first != NULL);
        pthread_t t;
        pthread_create(&t, NULL, add_font, NULL);
        pthread_join(t, NULL);
        CTFontDescriptorRef d = CTFontDescriptorCreateWithAttributes(
            (__bridge CFDictionaryRef) @{(id)kCTFontFamilyNameAttribute : @"Ferry Test Glyphs"});
        CTFontRef f = CTFontCreateWithFontDescriptor(d, 20, NULL);
        NSString *family = (__bridge_transfer NSString *)CTFontCopyFamilyName(f);
        UniChar chars[2] = {'A', '~'};
        CGGlyph glyphs[2] = {0};
        BOOL mapped = CTFontGetGlyphsForCharacters(f, chars, glyphs, 2);
        printf("found on the main thread: %s, A and ~ are glyphs %d %d (%d)\n", family.UTF8String, glyphs[0],
               glyphs[1], mapped);
        CFRelease(f);
        CFRelease(d);
        CFRelease(first);
    }
    return 0;
}
