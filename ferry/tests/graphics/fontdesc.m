/* Core Text's font descriptors, a font's traits, names and tables, and the
 * font manager's family list, as Qt's font database uses them on a Mac; and a
 * font from data that isn't installed (test_font.h, Neovide). */
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include "test_font.h"
#include "test_font_xy.h"

int main(void)
{
    @autoreleasepool {
        NSArray *families = (__bridge_transfer NSArray *)CTFontManagerCopyAvailableFontFamilyNames();
        printf("families listed %d, no generic names %d\n", families.count > 3,
               ![families containsObject:@"Sans"] && ![families containsObject:@"Monospace"]);

        /* a Mac family that isn't installed finds its stand-in's faces */
        CTFontDescriptorRef fam = CTFontDescriptorCreateWithAttributes(
            (__bridge CFDictionaryRef) @{(id)kCTFontFamilyNameAttribute : @"Helvetica"});
        NSArray *faces = (__bridge_transfer NSArray *)CTFontDescriptorCreateMatchingFontDescriptors(fam, NULL);
        printf("Helvetica's faces %d\n", faces.count >= 2);
        BOOL bold = NO, regular = NO, named = YES;
        for (id d in faces) {
            NSDictionary *t = (__bridge_transfer NSDictionary *)CTFontDescriptorCopyAttribute(
                (__bridge CTFontDescriptorRef)d, kCTFontTraitsAttribute);
            NSString *style = (__bridge_transfer NSString *)CTFontDescriptorCopyAttribute(
                (__bridge CTFontDescriptorRef)d, kCTFontStyleNameAttribute);
            named = named && style.length > 0;
            unsigned s = [t[(id)kCTFontSymbolicTrait] unsignedIntValue];
            double w = [t[(id)kCTFontWeightTrait] doubleValue];
            if ((s & kCTFontBoldTrait) && w >= kCTFontWeightSemibold)
                bold = YES;
            if (!(s & (kCTFontBoldTrait | kCTFontItalicTrait)) && w == kCTFontWeightRegular)
                regular = YES;
        }
        printf("a bold face %d, a regular face %d, all named %d\n", bold, regular, named);

        /* a bold descriptor makes a bold font, at its size */
        CTFontDescriptorRef b = CTFontDescriptorCreateCopyWithSymbolicTraits(fam, kCTFontBoldTrait, kCTFontBoldTrait);
        CTFontRef font = CTFontCreateWithFontDescriptor(b, 15, NULL);
        printf("bold font %d, size %g\n", (CTFontGetSymbolicTraits(font) & kCTFontBoldTrait) != 0, CTFontGetSize(font));

        /* its own descriptor names it and gives its size and traits */
        CTFontDescriptorRef own = CTFontCopyFontDescriptor(font);
        NSString *family = (__bridge_transfer NSString *)CTFontDescriptorCopyAttribute(own, kCTFontFamilyNameAttribute);
        NSString *mine = (__bridge_transfer NSString *)CTFontCopyFamilyName(font);
        NSNumber *size = (__bridge_transfer NSNumber *)CTFontDescriptorCopyAttribute(own, kCTFontSizeAttribute);
        NSDictionary *traits = (__bridge_transfer NSDictionary *)CTFontCopyTraits(font);
        printf("own family %d, size %g, weight bold %d\n", [family isEqual:mine], size.doubleValue,
               [traits[(id)kCTFontWeightTrait] doubleValue] >= kCTFontWeightSemibold);
        NSString *style = (__bridge_transfer NSString *)CTFontCopyAttribute(font, kCTFontStyleNameAttribute);
        printf("style name %d\n", style.length > 0);

        /* the font file's tables and names */
        NSData *os2 = (__bridge_transfer NSData *)CTFontCopyTable(font, kCTFontTableOS2, 0);
        NSData *head = (__bridge_transfer NSData *)CTFontCopyTable(font, kCTFontTableHead, 0);
        const unsigned char *h = head.bytes;
        printf("OS/2 %d, head magic %d\n", os2.length >= 78,
               head.length >= 16 && h[12] == 0x5F && h[13] == 0x0F && h[14] == 0x3C && h[15] == 0xF5);
        NSString *unique = (__bridge_transfer NSString *)CTFontCopyName(font, kCTFontUniqueNameKey);
        NSString *ps = (__bridge_transfer NSString *)CTFontCopyName(font, kCTFontPostScriptNameKey);
        printf("unique name %d, PostScript name %d\n", unique.length > 0, ps.length > 0);
        /* the tags are the array's values themselves, as Skia reads them */
        CFArrayRef tables = CTFontCopyAvailableTables(font, 0);
        int has_cmap = 0, head_tag = 0;
        for (CFIndex i = 0; tables && i < CFArrayGetCount(tables); i++) {
            uintptr_t tag = (uintptr_t)CFArrayGetValueAtIndex(tables, i);
            has_cmap |= tag == kCTFontTableCmap;
            head_tag |= tag == kCTFontTableHead;
        }
        if (tables)
            CFRelease(tables);
        printf("tables include cmap %d\n", has_cmap && head_tag);

        /* glyph names both ways */
        UniChar a = 'A';
        CGGlyph g = 0;
        CTFontGetGlyphsForCharacters(font, &a, &g, 1);
        NSString *gname = (__bridge_transfer NSString *)CTFontCopyNameForGlyph(font, g);
        printf("glyph name round trip %d\n", !gname || CTFontGetGlyphWithName(font, (__bridge CFStringRef)gname) == g);

        /* a missing family matches nothing; a family's best match keeps the size */
        CTFontDescriptorRef none = CTFontDescriptorCreateWithAttributes(
            (__bridge CFDictionaryRef) @{(id)kCTFontFamilyNameAttribute : @"No Such Family 42"});
        printf("missing family %d\n", CTFontDescriptorCreateMatchingFontDescriptors(none, NULL) == NULL &&
                                          CTFontDescriptorCreateMatchingFontDescriptor(none, NULL) == NULL);
        CTFontDescriptorRef sized = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef) @{
            (id)kCTFontFamilyNameAttribute : @"Menlo", (id)kCTFontSizeAttribute : @11
        });
        CTFontDescriptorRef best = CTFontDescriptorCreateMatchingFontDescriptor(sized, NULL);
        NSNumber *bs = (__bridge_transfer NSNumber *)CTFontDescriptorCopyAttribute(best, kCTFontSizeAttribute);
        NSDictionary *bt = (__bridge_transfer NSDictionary *)CTFontDescriptorCopyAttribute(best, kCTFontTraitsAttribute);
        printf("Menlo's best %g pt, monospace %d\n", bs.doubleValue,
               ([bt[(id)kCTFontSymbolicTrait] unsignedIntValue] & kCTFontMonoSpaceTrait) != 0);

        /* the UI font's descriptor, as Qt's theme fonts start */
        CTFontRef ui = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
        CTFontDescriptorRef uid = CTFontCopyFontDescriptor(ui);
        NSNumber *us = (__bridge_transfer NSNumber *)CTFontDescriptorCopyAttribute(uid, kCTFontSizeAttribute);
        printf("system font %g pt\n", us.doubleValue);

        /* fallbacks, and a CGFont made from a font file's data */
        NSArray *cascade = (__bridge_transfer NSArray *)CTFontCopyDefaultCascadeListForLanguages(font, NULL);
        printf("cascade list %d\n", cascade != nil);
        NSURL *url = (__bridge_transfer NSURL *)CTFontCopyAttribute(font, kCTFontURLAttribute);
        (void)url;
        CGFontRef cg = CTFontCopyGraphicsFont(font, NULL);
        CFDataRef cmap = CGFontCopyTableForTag(cg, kCTFontTableCmap);
        printf("graphics font upem %d, cmap %d\n", CGFontGetUnitsPerEm(cg) == (int)CTFontGetUnitsPerEm(font),
               cmap != NULL);
        CTFontRef again = CTFontCreateWithGraphicsFont(cg, 20, NULL, NULL);
        NSString *again_family = (__bridge_transfer NSString *)CTFontCopyFamilyName(again);
        printf("font from graphics font %d, size %g\n", [again_family isEqual:mine], CTFontGetSize(again));

        /* descriptors from data: build a font file from the font's own tables */
        NSArray *fromData = nil;
        {
            NSMutableData *file = [NSMutableData data];
            uint32_t tags[] = {'OS/2', 'cmap', 'head', 'hhea', 'hmtx', 'maxp', 'name', 'post'};
            int n = 8;
            NSMutableArray *datas = [NSMutableArray array];
            for (int i = 0; i < n; i++)
                [datas addObject:(__bridge_transfer NSData *)CTFontCopyTable(font, tags[i], 0) ?: [NSData data]];
            unsigned char hdr[12] = {0, 1, 0, 0, 0, (unsigned char)n, 0, 0, 0, 0, 0, 0};
            [file appendBytes:hdr length:12];
            uint32_t off = 12 + 16 * n;
            for (int i = 0; i < n; i++) {
                uint32_t len = (uint32_t)[datas[i] length];
                unsigned char rec[16] = {tags[i] >> 24, tags[i] >> 16, tags[i] >> 8, tags[i], 0, 0, 0, 0,
                                         off >> 24, off >> 16, off >> 8, off, len >> 24, len >> 16, len >> 8, len};
                [file appendBytes:rec length:16];
                off += (len + 3) & ~3u;
            }
            for (int i = 0; i < n; i++) {
                [file appendData:datas[i]];
                unsigned pad = (4 - [datas[i] length] % 4) % 4;
                [file appendBytes:"\0\0\0" length:pad];
            }
            fromData = (__bridge_transfer NSArray *)CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)file);
            CGDataProviderRef p = CGDataProviderCreateWithCFData((__bridge CFDataRef)file);
            CGFontRef dataFont = CGFontCreateWithDataProvider(p);
            CTFontRef drawn = CTFontCreateWithGraphicsFont(dataFont, 13, NULL, NULL);
            printf("font from data drawn %d at %g pt\n", drawn != NULL, CTFontGetSize(drawn));
        }
        NSString *df = (__bridge_transfer NSString *)CTFontDescriptorCopyAttribute(
            (__bridge CTFontDescriptorRef)fromData.firstObject, kCTFontFamilyNameAttribute);
        printf("descriptors from data %d, family from its name table %d\n", (int)fromData.count, df.length > 0);

        /* A font an app carries as data, that isn't installed, as Neovide
         * loads its own (freemac 1.NEXT): the font itself, not a stand-in,
         * its glyphs and its family listed once registered. */
        NSArray *before = (__bridge_transfer NSArray *)CTFontManagerCopyAvailableFontFamilyNames();
        NSData *ownData = [NSData dataWithBytes:test_font length:sizeof test_font];
        CGDataProviderRef op = CGDataProviderCreateWithCFData((__bridge CFDataRef)ownData);
        CGFontRef og = CGFontCreateWithDataProvider(op);
        CGDataProviderRelease(op);
        NSString *ops = (__bridge_transfer NSString *)CGFontCopyPostScriptName(og);
        CTFontRef of = CTFontCreateWithGraphicsFont(og, 20, NULL, NULL);
        NSString *ofps = (__bridge_transfer NSString *)CTFontCopyPostScriptName(of);
        UniChar chars[3] = {'A', 'B', '~'};
        CGGlyph glyphs[3] = {0};
        BOOL mapped = CTFontGetGlyphsForCharacters(of, chars, glyphs, 3);
        printf("its own font from data: %d %d, glyphs %ld, A B ~ are %d %d %d (%d)\n",
               [ops isEqualToString:@"FerryTestGlyphs-Regular"], [ofps isEqualToString:ops],
               (long)CTFontGetGlyphCount(of), glyphs[0], glyphs[1], glyphs[2], mapped);
        CGSize adv;
        CTFontGetAdvancesForGlyphs(of, kCTFontOrientationHorizontal, glyphs, &adv, 1);
        printf("its own advance %g\n", adv.width);
        /* cairo and Xournal++ (freemac 1.329) */
        CGSize vt;
        CTFontGetVerticalTranslationsForGlyphs(of, glyphs, &vt, 1);
        printf("vertical translation x %g, up by the ascent %d\n", vt.width, vt.height == -CTFontGetAscent(of));
        NSArray *own_cascade = (__bridge_transfer NSArray *)CTFontCopyDefaultCascadeList(of);
        printf("a cascade list %d\n", own_cascade != nil);
        NSString *own_gname = (__bridge_transfer NSString *)CGFontCopyGlyphNameForGlyph(og, glyphs[0]);
        printf("glyph name, if the font has one: %d\n", own_gname == nil || own_gname.length > 0);
        printf("no Carbon fonts: %d\n", CGFontCreateWithPlatformFont(NULL) == NULL);
        CFErrorRef err = NULL;
        printf("registered %d\n", CTFontManagerRegisterGraphicsFont(og, &err));
        NSArray *after = (__bridge_transfer NSArray *)CTFontManagerCopyAvailableFontFamilyNames();
        printf("family listed after, not before: %d %d\n", [after containsObject:@"Ferry Test Glyphs"],
               ![before containsObject:@"Ferry Test Glyphs"]);
        CFRelease(of);
        CGFontRelease(og);

        /* Two files of one family, each with its own characters, as a web
         * page's font comes split by alphabet: each font made from a file's
         * descriptor is that file's, with the family's name (freemac 1.357,
         * Bruno drew its ⌘ and Cyrillic blank, from the other file). */
        NSData *xyData = [NSData dataWithBytes:test_font_xy length:sizeof test_font_xy];
        NSArray *abd = (__bridge_transfer NSArray *)CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)ownData);
        NSArray *xyd = (__bridge_transfer NSArray *)CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)xyData);
        CTFontRef ab = CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)abd.firstObject, 20, NULL);
        CTFontRef xy = CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)xyd.firstObject, 20, NULL);
        UniChar ca = 'A', x = 'X';
        CGGlyph ga = 0, gx = 0, gax = 0, gxa = 0;
        CTFontGetGlyphsForCharacters(ab, &ca, &ga, 1);
        CTFontGetGlyphsForCharacters(xy, &x, &gx, 1);
        CTFontGetGlyphsForCharacters(ab, &x, &gax, 1);
        CTFontGetGlyphsForCharacters(xy, &ca, &gxa, 1);
        NSString *abf = (__bridge_transfer NSString *)CTFontCopyFamilyName(ab);
        NSString *xyf = (__bridge_transfer NSString *)CTFontCopyFamilyName(xy);
        printf("one family in two files: A in the first %d, X in the second %d, not each other's %d %d\n",
               ga != 0, gx != 0, gax == 0, gxa == 0);
        printf("both show the family %d %d, glyph counts %ld %ld\n", [abf isEqualToString:@"Ferry Test Glyphs"],
               [xyf isEqualToString:@"Ferry Test Glyphs"], (long)CTFontGetGlyphCount(ab), (long)CTFontGetGlyphCount(xy));
        /* and a font made again from the second one's own descriptor */
        CTFontDescriptorRef xyDesc = CTFontCopyFontDescriptor(xy);
        CTFontRef xy2 = CTFontCreateWithFontDescriptor(xyDesc, 30, NULL);
        CGGlyph gx2 = 0;
        CTFontGetGlyphsForCharacters(xy2, &x, &gx2, 1);
        printf("again from its descriptor: X %d at %g pt\n", gx2 != 0, CTFontGetSize(xy2));
        NSArray *listed = (__bridge_transfer NSArray *)CTFontManagerCopyAvailableFontFamilyNames();
        BOOL inner = NO;
        for (NSString *f in listed)
            inner |= [f hasPrefix:@"FerryFile"];
        printf("no file's own name listed: %d\n", !inner);
        CFRelease(xy2);
        CFRelease(xyDesc);
        CFRelease(ab);
        CFRelease(xy);
    }
    return 0;
}
