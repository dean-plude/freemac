/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry test (freemac 1.362): the list of available fonts gives each family's
 * plain face first: upright before italic, then the weight nearest Regular.
 * JavaFX takes the first upright face that isn't bold from this list as a
 * family's plain face, and file-name order put Inter Black ahead of Inter
 * Regular, so PDFsam drew all its text in Black. A family's faces also stay
 * together in the list.
 *
 * A collection asked for one family lists its faces lightest first, upright
 * before italic, and a descriptor naming only a family gives its Regular
 * face (freemac 1.395): Pango's Mac backend keeps the later of two faces it
 * rates the same, and rates a Thin face as regular, so Synfig Studio set all
 * its text in Inter Thin. */
#include <CoreFoundation/CoreFoundation.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static float trait(CTFontDescriptorRef d, CFStringRef key)
{
    CFDictionaryRef traits = (CFDictionaryRef)CTFontDescriptorCopyAttribute(d, kCTFontTraitsAttribute);
    float v = 0;
    if (traits) {
        CFNumberRef n = (CFNumberRef)CFDictionaryGetValue(traits, key);
        if (n)
            CFNumberGetValue(n, kCFNumberFloatType, &v);
        CFRelease(traits);
    }
    return v;
}

static int italic(CTFontDescriptorRef d)
{
    return ((unsigned)trait(d, kCTFontSymbolicTrait) & kCTFontItalicTrait) != 0;
}

static void family_of(CTFontDescriptorRef d, char *buf, size_t size)
{
    buf[0] = 0;
    CFStringRef f = (CFStringRef)CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute);
    if (f) {
        CFStringGetCString(f, buf, (CFIndex)size, kCFStringEncodingUTF8);
        CFRelease(f);
    }
}

int main(void)
{
    CTFontCollectionRef all = CTFontCollectionCreateFromAvailableFonts(NULL);
    CFArrayRef faces = all ? CTFontCollectionCreateMatchingFontDescriptors(all) : NULL;
    CFIndex n = faces ? CFArrayGetCount(faces) : 0;
    printf("some fonts listed: %s\n", n > 0 ? "yes" : "no");

    int split = 0, plain_not_first = 0, families = 0, several = 0;
    char seen[512][128];
    int nseen = 0;
    for (CFIndex i = 0; i < n;) {
        char fam[128];
        family_of(CFArrayGetValueAtIndex(faces, i), fam, sizeof fam);
        CFIndex end = i + 1;
        for (; end < n; end++) {
            char other[128];
            family_of(CFArrayGetValueAtIndex(faces, end), other, sizeof other);
            if (strcasecmp(fam, other))
                break;
        }
        for (int k = 0; k < nseen; k++)
            if (!strcasecmp(seen[k], fam)) {
                split++;
                if (split == 1)
                    printf("split family: %s\n", fam);
            }
        if (nseen < 512)
            snprintf(seen[nseen++], sizeof seen[0], "%s", fam);
        families++;
        if (end - i > 1)
            several++;

        /* the first face is upright if any is, and no upright face is nearer Regular */
        CTFontDescriptorRef first = CFArrayGetValueAtIndex(faces, i);
        float best = fabsf(trait(first, kCTFontWeightTrait));
        int any_upright = 0;
        for (CFIndex j = i; j < end; j++) {
            CTFontDescriptorRef d = CFArrayGetValueAtIndex(faces, j);
            if (italic(d))
                continue;
            any_upright = 1;
            if (fabsf(trait(d, kCTFontWeightTrait)) < best - 0.001f && !italic(first))
                plain_not_first++;
        }
        if (any_upright && italic(first))
            plain_not_first++;
        if (!strcmp(fam, "Inter")) {
            CFStringRef name = (CFStringRef)CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute);
            char buf[128] = "";
            if (name) {
                CFStringGetCString(name, buf, sizeof buf, kCFStringEncodingUTF8);
                CFRelease(name);
            }
            printf("Inter's first face: %s (weight %.2f, italic %d)\n", buf,
                   trait(first, kCTFontWeightTrait), italic(first));
        }
        i = end;
    }
    printf("families listed: %s, some with several faces: %s\n", families > 0 ? "yes" : "no",
           several > 0 ? "yes" : "no");
    printf("families split apart: %d\n", split);
    printf("families whose plain face isn't first: %d\n", plain_not_first);
    if (faces)
        CFRelease(faces);
    if (all)
        CFRelease(all);

    const void *keys[] = {kCTFontFamilyNameAttribute};
    const void *vals[] = {CFSTR("Inter")};
    CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, vals, 1, &kCFTypeDictionaryKeyCallBacks,
                                               &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef inter = CTFontDescriptorCreateWithAttributes(attrs);
    CFArrayRef one = CFArrayCreate(NULL, (const void **)&inter, 1, &kCFTypeArrayCallBacks);
    CTFontCollectionRef fam = CTFontCollectionCreateWithFontDescriptors(one, NULL);
    CFArrayRef list = fam ? CTFontCollectionCreateMatchingFontDescriptors(fam) : NULL;
    CFIndex m = list ? CFArrayGetCount(list) : 0;
    int out_of_order = 0, seen_italic = 0;
    for (CFIndex i = 0; i < m; i++) {
        CTFontDescriptorRef d = CFArrayGetValueAtIndex(list, i);
        if (italic(d))
            seen_italic = 1;
        else if (seen_italic)
            out_of_order++;
        if (i > 0) {
            CTFontDescriptorRef p = CFArrayGetValueAtIndex(list, i - 1);
            if (italic(p) == italic(d) && trait(p, kCTFontWeightTrait) > trait(d, kCTFontWeightTrait) + 0.001f)
                out_of_order++;
        }
    }
    printf("Inter's own faces: several %s, out of order %d\n", m > 1 ? "yes" : "no", out_of_order);
    CTFontRef plain = CTFontCreateWithFontDescriptor(inter, 12, NULL);
    CTFontDescriptorRef got = plain ? CTFontCopyFontDescriptor(plain) : NULL;
    printf("Inter by family alone: weight %.2f, italic %d\n", got ? trait(got, kCTFontWeightTrait) : -9.0f,
           got ? italic(got) : -1);
    if (got)
        CFRelease(got);
    if (plain)
        CFRelease(plain);
    if (list)
        CFRelease(list);
    if (fam)
        CFRelease(fam);
    CFRelease(one);
    CFRelease(inter);
    CFRelease(attrs);
    return 0;
}
