/* SPDX-License-Identifier: GPL-3.0-or-later
 * The font calls Cairo's Quartz backend looks up when it starts, as the
 * GTK bundled with FontForge does (freemac 1.342): a character's glyph
 * with CGFontGetGlyphsForUnichars, the font's box, a glyph's outline as a
 * path with CGFontGetGlyphPath, and whether a context smooths its text.
 * Without any one of them Cairo makes no fonts at all, and every label
 * in FontForge drew as empty boxes. */
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <stdbool.h>
#include <stdio.h>

/* these three aren't in Apple's headers, though CoreGraphics has them */
bool CGFontGetGlyphsForUnichars(CGFontRef, const UniChar[], CGGlyph[], size_t);
CGPathRef CGFontGetGlyphPath(CGFontRef, CGAffineTransform *, int, CGGlyph);
bool CGContextGetAllowsFontSmoothing(CGContextRef);

int main(void)
{
    CTFontRef ct = CTFontCreateWithName(CFSTR("Menlo"), 20, NULL);
    CGFontRef font = CTFontCopyGraphicsFont(ct, NULL);
    UniChar chars[2] = {'H', 'i'};
    CGGlyph want[2], got[2];
    CTFontGetGlyphsForCharacters(ct, chars, want, 2);
    bool all = CGFontGetGlyphsForUnichars(font, chars, got, 2);
    printf("glyphs for H and i: all found %s, the same as Core Text's %s\n", all ? "yes" : "no",
           got[0] == want[0] && got[1] == want[1] && got[0] ? "yes" : "no");
    UniChar unmapped = 0xFFFF;
    CGGlyph none = 1;
    printf("a character the font hasn't: found %s, glyph %u\n",
           CGFontGetGlyphsForUnichars(font, &unmapped, &none, 1) ? "yes" : "no", none);

    CGRect box = CGFontGetFontBBox(font);
    int upem = CGFontGetUnitsPerEm(font);
    printf("the font's box: has width %s, reaches below the baseline %s, above the em %s\n",
           box.size.width > 0 ? "yes" : "no", box.origin.y < 0 ? "yes" : "no",
           CGRectGetMaxY(box) > upem / 2 ? "yes" : "no");

    CGAffineTransform at = CGAffineTransformMakeScale(20, 20);
    CGPathRef path = CGFontGetGlyphPath(font, &at, 0, got[0]);
    CGRect pb = path ? CGPathGetBoundingBox(path) : CGRectZero;
    CGRect gb;
    CGFontGetGlyphBBoxes(font, &got[0], 1, &gb);
    double want_h = gb.size.height * 20.0 / upem;
    printf("H's outline at 20 points: a path %s, as tall as its box %s, on the baseline %s\n", path ? "yes" : "no",
           pb.size.height > want_h - 0.5 && pb.size.height < want_h + 0.5 ? "yes" : "no",
           pb.origin.y > -0.5 && pb.origin.y < 0.5 ? "yes" : "no");
    if (path)
        CGPathRelease(path);

    static unsigned char px[16 * 16 * 4];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, 16, 16, 8, 64, cs, kCGImageAlphaPremultipliedLast);
    printf("a bitmap context smooths text: %s\n", CGContextGetAllowsFontSmoothing(c) ? "yes" : "no");
    return 0;
}
