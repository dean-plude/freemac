/* SPDX-License-Identifier: GPL-3.0-or-later
 * A program that links CoreGraphics alone and asks it about the displays
 * (freemac 1.291, Ferry 0.114.0), as Kap's permissions helper does. On a
 * Mac those calls are CoreGraphics'; Ferry keeps them with its windows, and
 * loads them for such a program, which has no AppKit of its own. Linked
 * against tools/coregraphics_display.tbd, which names them CoreGraphics'. */
#include <stdio.h>
#include <stdint.h>
#include <stddef.h>

typedef uint32_t CGDirectDisplayID;
typedef void *CGColorSpaceRef;
CGDirectDisplayID CGMainDisplayID(void);
size_t CGDisplayPixelsWide(CGDirectDisplayID display);
size_t CGDisplayPixelsHigh(CGDirectDisplayID display);
CGColorSpaceRef CGColorSpaceCreateDeviceRGB(void);
void CGColorSpaceRelease(CGColorSpaceRef space);

int main(void)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    printf("a colour space from CoreGraphics itself: %s\n", cs ? "yes" : "no");
    CGColorSpaceRelease(cs);
    CGDirectDisplayID main = CGMainDisplayID();
    printf("the main display: %s, %zux%zu\n", main ? "an ID" : "none", CGDisplayPixelsWide(main),
           CGDisplayPixelsHigh(main));
    return 0;
}
