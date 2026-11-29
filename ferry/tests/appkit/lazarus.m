/* SPDX-License-Identifier: GPL-3.0-or-later
 * What a Lazarus (Free Pascal) Cocoa program calls besides (freemac 1.NEXT,
 * for Double Commander): Carbon-era CoreFoundation dates and constant
 * strings, CoreImage colours, the newer toolbar items, a representation
 * drawn in part, cell attributes by number, a button cell's value as its
 * state, an event's (always nil) graphics context, the tick count,
 * opening an FSRef and refreshing the Services menu. */
#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#include <CoreServices/CoreServices.h>
#include <stdio.h>

CFStringRef __CFStringMakeConstantString(const char *cstr);

static void dates(void)
{
    CFGregorianDate g = {2001, 1, 1, 0, 0, 0};
    CFAbsoluteTime t = CFGregorianDateGetAbsoluteTime(g, NULL);
    printf("2001-01-01 is %g\n", t);
    CFGregorianDate leap = {2024, 2, 29, 13, 45, 30.5};
    CFAbsoluteTime lt = CFGregorianDateGetAbsoluteTime(leap, NULL);
    CFGregorianDate back = CFAbsoluteTimeGetGregorianDate(lt, NULL);
    printf("round trip: %d-%02d-%02d %02d:%02d:%.1f\n", (int)back.year, back.month, back.day, back.hour, back.minute,
           back.second);
    CFGregorianDate bad = {2023, 2, 29, 0, 0, 0};
    printf("valid: %d, Feb 29 2023: %d\n", CFGregorianDateIsValid(leap, kCFGregorianAllUnits),
           CFGregorianDateIsValid(bad, kCFGregorianAllUnits));
    CFTimeZoneRef plus2 = (__bridge CFTimeZoneRef)[NSTimeZone timeZoneForSecondsFromGMT:7200];
    CFGregorianDate local = CFAbsoluteTimeGetGregorianDate(0, plus2);
    printf("in GMT+2 the epoch is %02d:00\n", local.hour);
}

static void constant_strings(void)
{
    CFStringRef a = __CFStringMakeConstantString("Double Commander");
    char buf[64];
    char other[] = "Double Commander";
    CFStringRef b = __CFStringMakeConstantString(other);
    CFStringGetCString(a, buf, sizeof buf, kCFStringEncodingUTF8);
    printf("constant string \"%s\", the same one twice %d\n", buf, a == b);
}

static void colours(void)
{
    CIColor *c = [CIColor colorWithRed:0.25 green:0.5 blue:0.75 alpha:1];
    printf("CIColor %s, %zu components, alpha %g\n", [[c stringRepresentation] UTF8String],
           (size_t)[c numberOfComponents], [c alpha]);
    CIColor *d = [[CIColor alloc] initWithColor:[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:0.5]];
    printf("from NSColor: %g %g %g %g, equal to a copy %d\n", [d red], [d green], [d blue], [d alpha],
           [d isEqual:[d copy]]);
}

static void toolbar_items(void)
{
    NSMenuToolbarItem *m = [[NSMenuToolbarItem alloc] initWithItemIdentifier:@"menu"];
    printf("menu item: has a menu %d, indicator %d\n", [m menu] != nil, [m showsIndicator]);
    NSSearchToolbarItem *s = [[NSSearchToolbarItem alloc] initWithItemIdentifier:@"search"];
    printf("search item: field %d\n", [[s searchField] isKindOfClass:[NSSearchField class]]);
    NSSharingServicePickerToolbarItem *p = [[NSSharingServicePickerToolbarItem alloc] initWithItemIdentifier:@"share"];
    printf("share item: %s\n", [[p itemIdentifier] UTF8String]);
}

/* the left half of a red-and-blue bitmap, drawn over a whole white one */
static void rep_part(void)
{
    NSBitmapImageRep *src = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:1
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                      isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:8 bitsPerPixel:32];
    unsigned char *p = [src bitmapData];
    unsigned char px[8] = {255, 0, 0, 255, 0, 0, 255, 255};
    memcpy(p, px, 8);
    NSBitmapImageRep *dst = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                      isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:16 bitsPerPixel:32];
    memset([dst bitmapData], 255, 64);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:dst]];
    BOOL ok = [src drawInRect:NSMakeRect(0, 0, 4, 4) fromRect:NSMakeRect(0, 0, 1, 1)
                    operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    unsigned char *q = [dst bitmapData];
    printf("drew part of a bitmap: %d, corners red %d %d\n", ok, q[0] == 255 && q[2] == 0,
           q[60] == 255 && q[62] == 0);
}

static void cells(void)
{
    NSButtonCell *b = [[NSButtonCell alloc] initTextCell:@"Copy F5"];
    [b setCellAttribute:NSCellLightsByContents to:1];
    [b setCellAttribute:NSChangeBackgroundCell to:1];
    printf("highlights by contents %d, shows state by background %d\n",
           ([b highlightsBy] & NSContentsCellMask) != 0, ([b showsStateBy] & NSChangeBackgroundCellMask) != 0);
    [b setCellAttribute:NSCellDisabled to:1];
    printf("disabled %d, attribute reads %ld\n", ![b isEnabled], (long)[b cellAttribute:NSCellDisabled]);
    [b setCellAttribute:NSCellIsInsetButton to:1];
    printf("inset button kept %ld\n", (long)[b cellAttribute:NSCellIsInsetButton]);
    [b setIntValue:1];
    printf("a number sets the state: state %ld, title \"%s\", intValue %d\n", (long)[b state],
           [[b title] UTF8String], [b intValue]);
    [b setObjectValue:@0];
    printf("and back: state %ld, title \"%s\"\n", (long)[b state], [[b title] UTF8String]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        dates();
        constant_strings();
        colours();
        toolbar_items();
        rep_part();
        cells();
        NSEvent *e = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSZeroPoint modifierFlags:0
                                       timestamp:0 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:1];
        printf("an event's graphics context is nil %d\n", [e context] == nil);
        UInt32 t1 = TickCount();
        usleep(100000);
        UInt32 t2 = TickCount();
        printf("ticks went on by about 6: %d\n", t2 - t1 >= 4 && t2 - t1 <= 12);
        printf("opening no FSRef: %d\n", (int)LSOpenFSRef(NULL, NULL));
        NSUpdateDynamicServices();
        printf("services refreshed\n");
    }
    return 0;
}
