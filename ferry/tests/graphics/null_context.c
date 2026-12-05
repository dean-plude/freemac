/* SPDX-License-Identifier: GPL-3.0-or-later
 * Core Graphics calls given no context (freemac 1.338, Ferry 0.156.0:
 * Mumble's Settings window, where Qt draws into the context of a screen
 * picture it couldn't get). On a Mac they do nothing and give back an
 * empty answer, with a note on stderr, rather than crash. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

int main(void)
{
    CGContextRef none = NULL;
    CGContextSaveGState(none);
    CGContextTranslateCTM(none, 10, 20);
    CGContextScaleCTM(none, 2, 2);
    CGContextSetRGBFillColor(none, 1, 0, 0, 1);
    CGContextFillRect(none, CGRectMake(0, 0, 10, 10));
    CGContextMoveToPoint(none, 1, 1);
    CGContextAddLineToPoint(none, 5, 5);
    CGContextStrokePath(none);
    CGContextClipToRect(none, CGRectMake(0, 0, 5, 5));
    CGContextRestoreGState(none);
    CGAffineTransform t = CGContextGetCTM(none);
    printf("its transform: identity %d\n", CGAffineTransformIsIdentity(t));
    CGRect clip = CGContextGetClipBoundingBox(none);
    printf("its clip: null %d\n", CGRectIsNull(clip));
    CGPoint p = CGContextGetPathCurrentPoint(none);
    printf("its current point: %g,%g\n", p.x, p.y);
    printf("its path empty: %d\n", CGContextIsPathEmpty(none));
    CGPoint q = CGContextConvertPointToDeviceSpace(none, CGPointMake(3, 4));
    printf("a point to device space: %g,%g\n", q.x, q.y);
    printf("its interpolation: %d\n", (int)CGContextGetInterpolationQuality(none));
    printf("a copy of its path: %s\n", CGContextCopyPath(none) ? "one" : "none");
    printf("a bitmap's width: %zu\n", CGBitmapContextGetWidth(none));
    printf("still here\n");
    return 0;
}
