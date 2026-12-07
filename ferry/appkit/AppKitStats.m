/* SPDX-License-Identifier: GPL-3.0-or-later
 * What the Stats system monitor's official download calls in AppKit
 * besides (freemac 1.271, Ferry 0.94.0). Written from Apple's public
 * documentation and from Stats' own open-source code, which shows how it
 * uses each call; no Apple code was read. Built without ARC. */
#import "AInternal.h"

/* ---- drawing on a thread of its own ---------------------------------------------------- *
 * A Mac may draw such a view off the main thread; Ferry draws every view on
 * the main thread, which is always allowed, so the flag is only kept. */

static char concurrent_key;

@implementation NSView (FerryConcurrentDrawing)
- (BOOL)canDrawConcurrently { return [objc_getAssociatedObject(self, &concurrent_key) boolValue]; }
- (void)setCanDrawConcurrently:(BOOL)flag
{
    objc_setAssociatedObject(self, &concurrent_key, flag ? [NSNumber numberWithBool:YES] : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- an attributed string drawn in a rectangle ------------------------------------------ */

@implementation NSAttributedString (FerryDrawWithRect)
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options
{
    /* without NSStringDrawingUsesLineFragmentOrigin, a Mac draws one line
     * with the rectangle's origin on its baseline; drawing in the rectangle
     * looks the same for a single line */
    (void)options;
    [self drawInRect:rect];
}
@end

/* ---- a bitmap in another colour space --------------------------------------------------- *
 * Ferry keeps a bitmap's pixels as device RGB and draws them as sRGB, so a
 * converted bitmap is a copy of the same pixels. */

@implementation NSBitmapImageRep (FerryColorSpaceConversion)
- (NSBitmapImageRep *)bitmapImageRepByConvertingToColorSpace:(NSColorSpace *)targetSpace
                                             renderingIntent:(NSColorRenderingIntent)renderingIntent
{
    (void)renderingIntent;
    if (!targetSpace)
        return nil;
    CGImageRef image = [self CGImage];
    if (!image)
        return nil;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:image] autorelease];
    [rep setSize:[self size]];
    return rep;
}
- (NSBitmapImageRep *)bitmapImageRepByRetaggingWithColorSpace:(NSColorSpace *)newSpace
{
    return [self bitmapImageRepByConvertingToColorSpace:newSpace renderingIntent:NSColorRenderingIntentDefault];
}
/* The bitmap's colour space as an object (freemac 1.345, Brave): the named
 * space it was made with, gray or RGB. */
- (NSColorSpace *)colorSpace
{
    NSString *name = [self colorSpaceName];
    if ([name isEqualToString:NSDeviceWhiteColorSpace])
        return [NSColorSpace deviceGrayColorSpace];
    if ([name isEqualToString:NSCalibratedWhiteColorSpace])
        return [NSColorSpace genericGrayColorSpace];
    if ([name isEqualToString:NSDeviceCMYKColorSpace])
        return [NSColorSpace deviceCMYKColorSpace];
    if ([name isEqualToString:NSCalibratedRGBColorSpace])
        return [NSColorSpace genericRGBColorSpace];
    return [NSColorSpace sRGBColorSpace];
}
@end

/* ---- following the mouse until the block says stop -------------------------------------- */

@implementation NSEvent (FerryTrackEvents)
+ (void)trackEventsMatchingMask:(NSEventMask)mask timeout:(NSTimeInterval)timeout mode:(NSRunLoopMode)mode
                        handler:(void (^)(NSEvent *event, BOOL *stop))trackingHandler
{
    if (!trackingHandler)
        return;
    NSDate *deadline = timeout > 0 && timeout < 1e9 ? [NSDate dateWithTimeIntervalSinceNow:timeout]
                                                    : [NSDate distantFuture];
    BOOL stop = NO;
    while (!stop) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSEvent *event = [NSApp nextEventMatchingMask:mask untilDate:deadline
                                               inMode:mode ?: NSEventTrackingRunLoopMode dequeue:YES];
        trackingHandler(event, &stop);
        if (!event)
            stop = YES;
        [pool drain];
    }
}
@end

/* ---- a bitmap's properties (freemac 1.380, ONLYOFFICE) ------------------------------------ *
 * The settings a program gives a bitmap (its colour profile, how to save it,
 * the frame of an animation it shows), each kept by name and given back as
 * set. A frame count of one is what a still picture answers. */

NSBitmapImageRepPropertyKey const NSImageColorSyncProfileData = @"NSImageColorSyncProfileData";
NSBitmapImageRepPropertyKey const NSImageCompressionMethod = @"NSImageCompressionMethod";
NSBitmapImageRepPropertyKey const NSImageDitherTransparency = @"NSImageDitherTransparency";
NSBitmapImageRepPropertyKey const NSImageRGBColorTable = @"NSImageRGBColorTable";
NSBitmapImageRepPropertyKey const NSImageInterlaced = @"NSImageInterlaced";
NSBitmapImageRepPropertyKey const NSImageFrameCount = @"NSImageFrameCount";
NSBitmapImageRepPropertyKey const NSImageCurrentFrame = @"NSImageCurrentFrame";
NSBitmapImageRepPropertyKey const NSImageCurrentFrameDuration = @"NSImageCurrentFrameDuration";
NSBitmapImageRepPropertyKey const NSImageLoopCount = @"NSImageLoopCount";
NSBitmapImageRepPropertyKey const NSImageGamma = @"NSImageGamma";
NSBitmapImageRepPropertyKey const NSImageProgressive = @"NSImageProgressive";
NSBitmapImageRepPropertyKey const NSImageEXIFData = @"NSImageEXIFData";
NSBitmapImageRepPropertyKey const NSImageIPTCData = @"NSImageIPTCData";
NSBitmapImageRepPropertyKey const NSImageFallbackBackgroundColor = @"NSImageFallbackBackgroundColor";

static const char bitmap_properties_key;

@implementation NSBitmapImageRep (FerryProperties)
- (void)setProperty:(NSBitmapImageRepPropertyKey)property withValue:(id)value
{
    if (!property)
        return;
    NSMutableDictionary *d = objc_getAssociatedObject(self, &bitmap_properties_key);
    if (!d) {
        if (!value)
            return;
        d = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &bitmap_properties_key, d, OBJC_ASSOCIATION_RETAIN);
    }
    if (value)
        [d setObject:value forKey:property];
    else
        [d removeObjectForKey:property];
}
- (id)valueForProperty:(NSBitmapImageRepPropertyKey)property
{
    NSDictionary *d = objc_getAssociatedObject(self, &bitmap_properties_key);
    id v = property ? [d objectForKey:property] : nil;
    if (!v && [property isEqualToString:NSImageFrameCount])
        return [NSNumber numberWithInt:1];
    if (!v && [property isEqualToString:NSImageCurrentFrame])
        return [NSNumber numberWithInt:0];
    return v;
}
@end
