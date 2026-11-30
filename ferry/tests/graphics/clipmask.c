/* SPDX-License-Identifier: GPL-3.0-or-later
 * Clipping to a mask image (freemac 1.290, Ferry 0.113.0), as TextMate
 * tints its gutter's fold arrows: the arrow's picture is the mask and a
 * colour is filled through it. A grey image's light parts let paint
 * through, an image mask's samples work the other way, an image with
 * alpha uses its alpha, the image's first row is the top of the rectangle,
 * nothing is painted outside the rectangle, the mask follows a scaled and
 * moved CTM, two masks together let through only where both do, and
 * restoring the graphics state takes the mask away. Checked pixel by pixel. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

#define W 40
#define H 40

static CGContextRef ctx;

static int alpha_at(int x, int y)
{
    const unsigned char *d = CGBitmapContextGetData(ctx);
    return d[(H - 1 - y) * CGBitmapContextGetBytesPerRow(ctx) + x * 4 + 3];
}

static void clear(void) { CGContextClearRect(ctx, CGRectMake(0, 0, W, H)); }

static void fill(void)
{
    CGContextSetRGBFillColor(ctx, 1, 0, 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, W, H));
}

static void yes_no(const char *what, int x, int y, int expect_paint)
{
    int a = alpha_at(x, y);
    printf("%s: %s\n", what, (expect_paint ? a > 200 : a < 50) ? "right" : "wrong");
}

/* 4x4 pixels, one byte each, rows from the top */
static CGImageRef gray4(const unsigned char *px)
{
    CGColorSpaceRef g = CGColorSpaceCreateDeviceGray();
    CGDataProviderRef p = CGDataProviderCreateWithData(NULL, px, 16, NULL);
    CGImageRef im = CGImageCreate(4, 4, 8, 8, 4, g, (CGBitmapInfo)kCGImageAlphaNone, p, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(p);
    CGColorSpaceRelease(g);
    return im;
}

int main(void)
{
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    ctx = CGBitmapContextCreate(NULL, W, H, 8, 0, rgb, kCGImageAlphaPremultipliedLast);

    /* white on the left, black on the right */
    static const unsigned char lr[16] = {255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0};
    /* white in the top two rows only */
    static const unsigned char top[16] = {255, 255, 255, 255, 255, 255, 255, 255, 0, 0, 0, 0, 0, 0, 0, 0};
    CGImageRef left = gray4(lr), upper = gray4(top);

    clear();
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), left);
    fill();
    CGContextRestoreGState(ctx);
    yes_no("a grey mask's white lets paint through", 5, 20, 1);
    yes_no("its black keeps paint out", 35, 20, 0);

    clear();
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), upper);
    fill();
    CGContextRestoreGState(ctx);
    yes_no("the image's first row is the top of the rectangle", 20, 35, 1);
    yes_no("and its last row the bottom", 20, 5, 0);

    clear();
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(10, 10, 20, 20), left);
    fill();
    CGContextRestoreGState(ctx);
    yes_no("inside the rectangle, where the mask is white", 15, 20, 1);
    yes_no("outside the rectangle, nothing", 5, 20, 0);
    yes_no("above the rectangle, nothing", 15, 35, 0);

    clear();
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, 20, 0);
    CGContextScaleCTM(ctx, 0.5, 1);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), left);
    CGContextConcatCTM(ctx, CGAffineTransformInvert(CGContextGetCTM(ctx)));
    fill();
    CGContextRestoreGState(ctx);
    yes_no("with a moved and scaled CTM, painted where the mask lies", 25, 20, 1);
    yes_no("and not in the mask's dark half", 35, 20, 0);
    yes_no("nor left of where the mask was put", 10, 20, 0);

    /* an image mask: a sample of 0 paints, 1 keeps paint out */
    clear();
    CGDataProviderRef p = CGDataProviderCreateWithData(NULL, lr, 16, NULL);
    CGImageRef m = CGImageMaskCreate(4, 4, 8, 8, 4, p, NULL, false);
    CGDataProviderRelease(p);
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), m);
    fill();
    CGContextRestoreGState(ctx);
    yes_no("an image mask's 0 samples let paint through", 35, 20, 1);
    yes_no("its 1 samples keep it out", 5, 20, 0);
    CGImageRelease(m);

    /* an image with alpha: opaque on the left half */
    unsigned char rgba[64];
    for (int i = 0; i < 16; i++) {
        int opaque = (i % 4) < 2;
        rgba[i * 4] = rgba[i * 4 + 1] = rgba[i * 4 + 2] = 0;
        rgba[i * 4 + 3] = opaque ? 255 : 0;
    }
    p = CGDataProviderCreateWithData(NULL, rgba, 64, NULL);
    CGImageRef a = CGImageCreate(4, 4, 8, 32, 16, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast, p, NULL, false,
                                 kCGRenderingIntentDefault);
    CGDataProviderRelease(p);
    clear();
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), a);
    fill();
    CGContextRestoreGState(ctx);
    yes_no("an image with alpha lets paint through where it is opaque", 5, 20, 1);
    yes_no("and not where it is clear", 35, 20, 0);
    CGImageRelease(a);

    clear();
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), left);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), upper);
    fill();
    CGContextRestoreGState(ctx);
    yes_no("two masks: painted where both let paint through", 5, 35, 1);
    yes_no("not where only the first does", 5, 5, 0);
    yes_no("not where only the second does", 35, 35, 0);

    clear();
    CGContextSaveGState(ctx);
    CGContextClipToMask(ctx, CGRectMake(0, 0, 40, 40), left);
    CGContextRestoreGState(ctx);
    fill();
    yes_no("after restoring the state, the mask is gone", 35, 20, 1);

    CGImageRelease(left);
    CGImageRelease(upper);
    CGContextRelease(ctx);
    CGColorSpaceRelease(rgb);
    return 0;
}
