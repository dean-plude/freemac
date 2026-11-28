/* SPDX-License-Identifier: GPL-3.0-or-later
 * Alacritty's font (freemac 1.272, Alacritty 0.14.0 through crossfont):
 * Menlo, which every Mac has, found as a collection of its faces, each of
 * which must say it is Menlo and the regular one "Regular", since
 * crossfont picks the face by its style name; here Menlo's faces are its
 * stand-in's, named as Menlo's. */
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static void faces(const char *what, NSArray *list)
{
    BOOL family = list.count > 0, regular = NO, bold = NO, ps = YES;
    for (id d in list) {
        CTFontDescriptorRef f = (__bridge CTFontDescriptorRef)d;
        NSString *fam = (__bridge_transfer NSString *)CTFontDescriptorCopyAttribute(f, kCTFontFamilyNameAttribute);
        NSString *style = (__bridge_transfer NSString *)CTFontDescriptorCopyAttribute(f, kCTFontStyleNameAttribute);
        NSString *name = (__bridge_transfer NSString *)CTFontDescriptorCopyAttribute(f, kCTFontNameAttribute);
        family = family && [fam isEqualToString:@"Menlo"];
        regular = regular || [style isEqualToString:@"Regular"];
        bold = bold || [style isEqualToString:@"Bold"];
        ps = ps && [name hasPrefix:@"Menlo-"];
    }
    printf("%s: %s faces, all Menlo %s, Regular %s, Bold %s, names Menlo-… %s\n", what,
           list.count >= 2 ? "some" : "too few", family ? "yes" : "no", regular ? "yes" : "no",
           bold ? "yes" : "no", ps ? "yes" : "no");
}

int main(void)
{
    @autoreleasepool {
        CTFontDescriptorRef menlo = CTFontDescriptorCreateWithAttributes(
            (__bridge CFDictionaryRef) @{(id)kCTFontFamilyNameAttribute : @"Menlo"});
        faces("matching descriptors",
              (__bridge_transfer NSArray *)CTFontDescriptorCreateMatchingFontDescriptors(menlo, NULL));
        NSArray *want = @[ (__bridge id)menlo ];
        CTFontCollectionRef c = CTFontCollectionCreateWithFontDescriptors((__bridge CFArrayRef)want, NULL);
        faces("collection", (__bridge_transfer NSArray *)CTFontCollectionCreateMatchingFontDescriptors(c));
        CFRelease(c);

        /* the regular face makes a font of the size asked */
        CTFontDescriptorRef regular = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef) @{
            (id)kCTFontFamilyNameAttribute : @"Menlo", (id)kCTFontStyleNameAttribute : @"Regular"
        });
        CTFontRef font = CTFontCreateWithFontDescriptor(regular, 11.25, NULL);
        printf("font %g pt, monospace %s\n", CTFontGetSize(font),
               CTFontGetSymbolicTraits(font) & kCTFontMonoSpaceTrait ? "yes" : "no");
        CFRelease(font);
        CFRelease(regular);
        CFRelease(menlo);
    }
    return 0;
}
