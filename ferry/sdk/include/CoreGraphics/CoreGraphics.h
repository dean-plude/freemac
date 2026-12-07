/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: the Core Graphics (Quartz 2D) subset Ferry provides. Written for
 * freemac from Apple's public API documentation; not Apple's header. Every
 * CG object is also an Objective-C object, so CFRetain and CFRelease work on
 * them as they do on a Mac. */
#ifndef _FERRY_COREGRAPHICS_H_
#define _FERRY_COREGRAPHICS_H_
#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>

#include <CoreGraphics/CGGeometry.h>

__FERRY_BEGIN

/* ---- colour spaces and colours ------------------------------------------------- */

typedef struct CGColorSpace *CGColorSpaceRef;
typedef struct CGColor *CGColorRef;
typedef enum {
    kCGColorSpaceModelUnknown = -1, kCGColorSpaceModelMonochrome, kCGColorSpaceModelRGB,
    kCGColorSpaceModelCMYK, kCGColorSpaceModelLab, kCGColorSpaceModelDeviceN, kCGColorSpaceModelIndexed,
    kCGColorSpaceModelPattern, kCGColorSpaceModelXYZ,
} CGColorSpaceModel;
typedef enum {
    kCGRenderingIntentDefault, kCGRenderingIntentAbsoluteColorimetric, kCGRenderingIntentRelativeColorimetric,
    kCGRenderingIntentPerceptual, kCGRenderingIntentSaturation,
} CGColorRenderingIntent;

extern const CFStringRef kCGColorSpaceSRGB;
extern const CFStringRef kCGColorSpaceGenericRGB;
extern const CFStringRef kCGColorSpaceGenericGray;
extern const CFStringRef kCGColorSpaceExtendedGray, kCGColorSpaceLinearGray;
extern const CFStringRef kCGColorSpaceGenericGrayGamma2_2;
extern const CFStringRef kCGColorSpaceLinearSRGB;
extern const CFStringRef kCGColorSpaceExtendedSRGB;
extern const CFStringRef kCGColorSpaceDisplayP3;
extern const CFStringRef kCGColorSpaceGenericCMYK;
extern const CFStringRef kCGColorSpaceGenericLab;
extern const CFStringRef kCGColorSpaceExtendedLinearSRGB;
extern const CFStringRef kCGColorSpaceDCIP3;
extern const CFStringRef kCGColorSpaceITUR_709;
extern const CFStringRef kCGColorSpaceITUR_2020;
extern const CFStringRef kCGColorSpaceAdobeRGB1998;
extern const CFStringRef kCGColorSpaceExtendedDisplayP3;
extern const CFStringRef kCGColorSpaceExtendedLinearDisplayP3, kCGColorSpaceExtendedLinearITUR_2020;
extern const CFStringRef kCGColorSpaceITUR_2100_PQ, kCGColorSpaceITUR_2100_HLG;
extern const CFStringRef kCGColorWhite;
extern const CFStringRef kCGColorBlack;
extern const CFStringRef kCGColorClear;

CGColorSpaceRef CGColorSpaceCreateDeviceRGB(void);
CGColorSpaceRef CGColorSpaceCreateDeviceGray(void);
CGColorSpaceRef CGColorSpaceCreateDeviceCMYK(void);
CGColorSpaceRef CGColorSpaceCreateWithName(CFStringRef name);
CGColorSpaceRef CGColorSpaceCreateLab(const CGFloat *whitePoint, const CGFloat *blackPoint, const CGFloat *range);
CGColorSpaceRef CGColorSpaceRetain(CGColorSpaceRef space);
void CGColorSpaceRelease(CGColorSpaceRef space);
size_t CGColorSpaceGetNumberOfComponents(CGColorSpaceRef space);
CGColorSpaceModel CGColorSpaceGetModel(CGColorSpaceRef space);
CFStringRef CGColorSpaceGetName(CGColorSpaceRef space);
CFStringRef CGColorSpaceCopyName(CGColorSpaceRef space);
CFTypeID CGColorSpaceGetTypeID(void);

CGColorRef CGColorCreate(CGColorSpaceRef space, const CGFloat *components);
#pragma clang arc_cf_code_audited begin
CGColorRef CGColorCreateGenericRGB(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) __attribute__((swift_name("CGColor.init(red:green:blue:alpha:)")));
#pragma clang arc_cf_code_audited end
#pragma clang arc_cf_code_audited begin
CGColorRef CGColorCreateGenericGray(CGFloat gray, CGFloat alpha) __attribute__((swift_name("CGColor.init(gray:alpha:)")));
#pragma clang arc_cf_code_audited end
CGColorRef CGColorCreateGenericCMYK(CGFloat c, CGFloat m, CGFloat y, CGFloat k, CGFloat alpha);
#pragma clang arc_cf_code_audited begin
CGColorRef CGColorCreateSRGB(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) __attribute__((swift_name("CGColor.init(srgbRed:green:blue:alpha:)")));
#pragma clang arc_cf_code_audited end
CGColorRef CGColorCreateCopy(CGColorRef color);
CGColorRef CGColorCreateCopyWithAlpha(CGColorRef color, CGFloat alpha);
CGColorRef CGColorCreateCopyByMatchingToColorSpace(CGColorSpaceRef space, CGColorRenderingIntent intent,
                                                   CGColorRef color, CFDictionaryRef options);
CGColorRef CGColorGetConstantColor(CFStringRef name);
CGColorRef CGColorRetain(CGColorRef color);
void CGColorRelease(CGColorRef color);
bool CGColorEqualToColor(CGColorRef a, CGColorRef b);
size_t CGColorGetNumberOfComponents(CGColorRef color);
const CGFloat *CGColorGetComponents(CGColorRef color);
CGFloat CGColorGetAlpha(CGColorRef color);
CGColorSpaceRef CGColorGetColorSpace(CGColorRef color);
CFTypeID CGColorGetTypeID(void);

/* ---- paths ------------------------------------------------------------------- */

typedef const struct CGPath *CGPathRef;
typedef struct CGPath *CGMutablePathRef;
typedef enum {
    kCGPathElementMoveToPoint, kCGPathElementAddLineToPoint, kCGPathElementAddQuadCurveToPoint,
    kCGPathElementAddCurveToPoint, kCGPathElementCloseSubpath,
} CGPathElementType;
typedef struct CGPathElement { CGPathElementType type; CGPoint *points; } CGPathElement;
typedef void (*CGPathApplierFunction)(void *info, const CGPathElement *element);
typedef CF_ENUM(int32_t, CGLineJoin) { kCGLineJoinMiter, kCGLineJoinRound, kCGLineJoinBevel };
typedef CF_ENUM(int32_t, CGLineCap) { kCGLineCapButt, kCGLineCapRound, kCGLineCapSquare };

CGMutablePathRef CGPathCreateMutable(void);
CGPathRef CGPathCreateCopy(CGPathRef path);
CGPathRef CGPathCreateCopyByTransformingPath(CGPathRef path, const CGAffineTransform *m);
CGMutablePathRef CGPathCreateMutableCopy(CGPathRef path);
CGMutablePathRef CGPathCreateMutableCopyByTransformingPath(CGPathRef path, const CGAffineTransform *m);
CGPathRef CGPathCreateWithRect(CGRect rect, const CGAffineTransform *m);
CGPathRef CGPathCreateWithEllipseInRect(CGRect rect, const CGAffineTransform *m);
CGPathRef CGPathCreateWithRoundedRect(CGRect rect, CGFloat cornerWidth, CGFloat cornerHeight,
                                      const CGAffineTransform *m);
CGPathRef CGPathRetain(CGPathRef path);
void CGPathRelease(CGPathRef path);
bool CGPathEqualToPath(CGPathRef a, CGPathRef b);
void CGPathMoveToPoint(CGMutablePathRef path, const CGAffineTransform *m, CGFloat x, CGFloat y);
void CGPathAddLineToPoint(CGMutablePathRef path, const CGAffineTransform *m, CGFloat x, CGFloat y);
void CGPathAddQuadCurveToPoint(CGMutablePathRef path, const CGAffineTransform *m, CGFloat cpx, CGFloat cpy,
                               CGFloat x, CGFloat y);
void CGPathAddCurveToPoint(CGMutablePathRef path, const CGAffineTransform *m, CGFloat cp1x, CGFloat cp1y,
                           CGFloat cp2x, CGFloat cp2y, CGFloat x, CGFloat y);
void CGPathCloseSubpath(CGMutablePathRef path);
void CGPathAddRect(CGMutablePathRef path, const CGAffineTransform *m, CGRect rect);
void CGPathAddRects(CGMutablePathRef path, const CGAffineTransform *m, const CGRect *rects, size_t count);
void CGPathAddLines(CGMutablePathRef path, const CGAffineTransform *m, const CGPoint *points, size_t count);
void CGPathAddEllipseInRect(CGMutablePathRef path, const CGAffineTransform *m, CGRect rect);
void CGPathAddRoundedRect(CGMutablePathRef path, const CGAffineTransform *m, CGRect rect, CGFloat cornerWidth,
                          CGFloat cornerHeight);
void CGPathAddRelativeArc(CGMutablePathRef path, const CGAffineTransform *m, CGFloat x, CGFloat y, CGFloat radius,
                          CGFloat startAngle, CGFloat delta);
void CGPathAddArc(CGMutablePathRef path, const CGAffineTransform *m, CGFloat x, CGFloat y, CGFloat radius,
                  CGFloat startAngle, CGFloat endAngle, bool clockwise);
void CGPathAddArcToPoint(CGMutablePathRef path, const CGAffineTransform *m, CGFloat x1, CGFloat y1, CGFloat x2,
                         CGFloat y2, CGFloat radius);
void CGPathAddPath(CGMutablePathRef path1, const CGAffineTransform *m, CGPathRef path2);
bool CGPathIsEmpty(CGPathRef path);
bool CGPathIsRect(CGPathRef path, CGRect *rect);
CGPoint CGPathGetCurrentPoint(CGPathRef path);
CGRect CGPathGetBoundingBox(CGPathRef path);
CGRect CGPathGetPathBoundingBox(CGPathRef path);
bool CGPathContainsPoint(CGPathRef path, const CGAffineTransform *m, CGPoint point, bool eoFill);
void CGPathApply(CGPathRef path, void *info, CGPathApplierFunction function);
CFTypeID CGPathGetTypeID(void);

/* ---- data providers, images and gradients ------------------------------------- */

typedef struct CGDataProvider *CGDataProviderRef;
typedef struct CGImage *CGImageRef;
typedef struct CGGradient *CGGradientRef;
typedef void (*CGDataProviderReleaseDataCallback)(void *info, const void *data, size_t size);

typedef CF_ENUM(uint32_t, CGImageAlphaInfo) {
    kCGImageAlphaNone, kCGImageAlphaPremultipliedLast, kCGImageAlphaPremultipliedFirst, kCGImageAlphaLast,
    kCGImageAlphaFirst, kCGImageAlphaNoneSkipLast, kCGImageAlphaNoneSkipFirst, kCGImageAlphaOnly,
};
typedef CF_ENUM(uint32_t, CGImageByteOrderInfo) {
    kCGImageByteOrderMask = 0x7000,
    kCGImageByteOrderDefault = (0 << 12),
    kCGImageByteOrder16Little = (1 << 12),
    kCGImageByteOrder32Little = (2 << 12),
    kCGImageByteOrder16Big = (3 << 12),
    kCGImageByteOrder32Big = (4 << 12),
};
typedef CF_ENUM(uint32_t, CGImagePixelFormatInfo) {
    kCGImagePixelFormatMask = 0xF0000,
    kCGImagePixelFormatPacked = (0 << 16),
    kCGImagePixelFormatRGB555 = (1 << 16),
    kCGImagePixelFormatRGB565 = (2 << 16),
    kCGImagePixelFormatRGB101010 = (3 << 16),
    kCGImagePixelFormatRGBCIF10 = (4 << 16),
};
typedef CF_OPTIONS(uint32_t, CGBitmapInfo) {
    kCGBitmapAlphaInfoMask = 0x1F,
    kCGBitmapFloatInfoMask = 0xF00,
    kCGBitmapFloatComponents = (1 << 8),
    kCGBitmapByteOrderMask = kCGImageByteOrderMask,
    kCGBitmapByteOrderDefault = kCGImageByteOrderDefault,
    kCGBitmapByteOrder16Little = kCGImageByteOrder16Little,
    kCGBitmapByteOrder32Little = kCGImageByteOrder32Little,
    kCGBitmapByteOrder16Big = kCGImageByteOrder16Big,
    kCGBitmapByteOrder32Big = kCGImageByteOrder32Big,
};
#define kCGBitmapByteOrder32Host kCGBitmapByteOrder32Little
#define kCGBitmapByteOrder16Host kCGBitmapByteOrder16Little

CGDataProviderRef CGDataProviderCreateWithData(void *info, const void *data, size_t size,
                                               CGDataProviderReleaseDataCallback releaseData);
CGDataProviderRef CGDataProviderCreateWithCFData(CFDataRef data);
typedef void (*CGDataProviderReleaseInfoCallback)(void *info);
typedef struct CGDataProviderSequentialCallbacks {
    unsigned int version;
    size_t (*getBytes)(void *info, void *buffer, size_t count);
    off_t (*skipForward)(void *info, off_t count);
    void (*rewind)(void *info);
    CGDataProviderReleaseInfoCallback releaseInfo;
} CGDataProviderSequentialCallbacks;
typedef struct CGDataProviderDirectCallbacks {
    unsigned int version;
    const void *(*getBytePointer)(void *info);
    void (*releaseBytePointer)(void *info, const void *pointer);
    size_t (*getBytesAtPosition)(void *info, void *buffer, off_t position, size_t count);
    CGDataProviderReleaseInfoCallback releaseInfo;
} CGDataProviderDirectCallbacks;
CGDataProviderRef CGDataProviderCreateSequential(void *info, const CGDataProviderSequentialCallbacks *callbacks);
CGDataProviderRef CGDataProviderCreateDirect(void *info, off_t size, const CGDataProviderDirectCallbacks *callbacks);
CGDataProviderRef CGDataProviderCreateWithFilename(const char *filename);
CGDataProviderRef CGDataProviderCreateWithURL(CFURLRef url);
CGDataProviderRef CGDataProviderRetain(CGDataProviderRef provider);
void CGDataProviderRelease(CGDataProviderRef provider);
CFDataRef CGDataProviderCopyData(CGDataProviderRef provider);
/* An ICC profile's space: Ferry draws RGB data in sRGB (grey and CMYK in its
 * own spaces), and a space has no profile to give back. */
CGColorSpaceRef CGColorSpaceCreateWithICCData(CFTypeRef data);
CGColorSpaceRef CGColorSpaceCreateICCBased(size_t nComponents, const CGFloat *range, CGDataProviderRef profile,
                                           CGColorSpaceRef alternate);
CFDataRef CGColorSpaceCopyICCData(CGColorSpaceRef space);
CFDataRef CGColorSpaceCopyICCProfile(CGColorSpaceRef space); /* the older name */
/* A space as a property list, to keep or send: its name when it has one,
 * otherwise its ICC profile; and back again. */
CFPropertyListRef CGColorSpaceCopyPropertyList(CGColorSpaceRef space);
CGColorSpaceRef CGColorSpaceCreateWithPropertyList(CFPropertyListRef plist);

/* ---- fonts as Core Graphics sees them (a font file's data, or a Core Text font's) ---- */

typedef struct CGFont *CGFontRef;
CGFontRef CGFontCreateWithDataProvider(CGDataProviderRef provider);
CGFontRef CGFontCreateWithFontName(CFStringRef name);
CGFontRef CGFontRetain(CGFontRef font);
void CGFontRelease(CGFontRef font);
CFStringRef CGFontCopyFullName(CGFontRef font);
CFStringRef CGFontCopyPostScriptName(CGFontRef font);
int CGFontGetUnitsPerEm(CGFontRef font);
CFStringRef CGFontCopyGlyphNameForGlyph(CGFontRef font, uint16_t glyph);
CGFontRef CGFontCreateWithPlatformFont(void *platformFontReference);
size_t CGFontGetNumberOfGlyphs(CGFontRef font);
CFDataRef CGFontCopyTableForTag(CGFontRef font, uint32_t tag);
CFTypeID CGFontGetTypeID(void);
bool CGFontGetGlyphAdvances(CGFontRef font, const uint16_t *glyphs /* CGGlyph */, size_t count, int *advances);
bool CGFontGetGlyphBBoxes(CGFontRef font, const uint16_t *glyphs /* CGGlyph */, size_t count, CGRect *bboxes);
CGRect CGFontGetFontBBox(CGFontRef font);
int CGFontGetXHeight(CGFontRef font);
/* the font's ascender, descender (below zero) and line gap, in font units (freemac 1.NEXT) */
int CGFontGetAscent(CGFontRef font);
int CGFontGetDescent(CGFontRef font);
int CGFontGetLeading(CGFontRef font);
int CGFontGetCapHeight(CGFontRef font);
CFArrayRef CGFontCopyTableTags(CGFontRef font);
CFArrayRef CGFontCopyVariationAxes(CGFontRef font);
CFDictionaryRef CGFontCopyVariations(CGFontRef font);
CGFontRef CGFontCreateCopyWithVariations(CGFontRef font, CFDictionaryRef variations);
extern const CFStringRef kCGFontVariationAxisName;
extern const CFStringRef kCGFontVariationAxisMinValue;
extern const CFStringRef kCGFontVariationAxisMaxValue;
extern const CFStringRef kCGFontVariationAxisDefaultValue;

CGImageRef CGImageCreate(size_t width, size_t height, size_t bitsPerComponent, size_t bitsPerPixel,
                         size_t bytesPerRow, CGColorSpaceRef space, CGBitmapInfo bitmapInfo,
                         CGDataProviderRef provider, const CGFloat *decode, bool shouldInterpolate,
                         CGColorRenderingIntent intent);
CGImageRef CGImageCreateWithPNGDataProvider(CGDataProviderRef source, const CGFloat *decode, bool shouldInterpolate,
                                            CGColorRenderingIntent intent);
CGImageRef CGImageCreateWithJPEGDataProvider(CGDataProviderRef source, const CGFloat *decode, bool shouldInterpolate,
                                             CGColorRenderingIntent intent);
CGImageRef CGImageCreateWithImageInRect(CGImageRef image, CGRect rect);
CGImageRef CGImageMaskCreate(size_t width, size_t height, size_t bitsPerComponent, size_t bitsPerPixel,
                             size_t bytesPerRow, CGDataProviderRef provider, const CGFloat *decode,
                             bool shouldInterpolate);
CGImageRef CGImageCreateWithMask(CGImageRef image, CGImageRef mask);
CGImageRef CGImageCreateCopy(CGImageRef image);
CGImageRef CGImageCreateCopyWithColorSpace(CGImageRef image, CGColorSpaceRef space);
CGImageRef CGImageRetain(CGImageRef image);
void CGImageRelease(CGImageRef image);
size_t CGImageGetWidth(CGImageRef image);
size_t CGImageGetHeight(CGImageRef image);
size_t CGImageGetBitsPerComponent(CGImageRef image);
size_t CGImageGetBitsPerPixel(CGImageRef image);
size_t CGImageGetBytesPerRow(CGImageRef image);
CGColorSpaceRef CGImageGetColorSpace(CGImageRef image);
CGImageAlphaInfo CGImageGetAlphaInfo(CGImageRef image);
CGBitmapInfo CGImageGetBitmapInfo(CGImageRef image);
CGDataProviderRef CGImageGetDataProvider(CGImageRef image);
bool CGImageIsMask(CGImageRef image);
CFTypeID CGImageGetTypeID(void);

typedef enum {
    kCGGradientDrawsBeforeStartLocation = (1 << 0),
    kCGGradientDrawsAfterEndLocation = (1 << 1),
} CGGradientDrawingOptions;
CGGradientRef CGGradientCreateWithColorComponents(CGColorSpaceRef space, const CGFloat *components,
                                                  const CGFloat *locations, size_t count);
CGGradientRef CGGradientCreateWithColors(CGColorSpaceRef space, CFArrayRef colors, const CGFloat *locations);
CGGradientRef CGGradientRetain(CGGradientRef gradient);
void CGGradientRelease(CGGradientRef gradient);

/* Functions and shadings (freemac 1.221, Ferry 0.45.0): a shading's colours
 * come from the program's function, which Ferry asks at 256 points along the
 * shading and draws as a gradient through them. */
typedef struct CGFunction *CGFunctionRef;
typedef void (*CGFunctionEvaluateCallback)(void *info, const CGFloat *in, CGFloat *out);
typedef void (*CGFunctionReleaseInfoCallback)(void *info);
typedef struct CGFunctionCallbacks {
    unsigned int version;
    CGFunctionEvaluateCallback evaluate;
    CGFunctionReleaseInfoCallback releaseInfo;
} CGFunctionCallbacks;
CGFunctionRef CGFunctionCreate(void *info, size_t domainDimension, const CGFloat *domain, size_t rangeDimension,
                               const CGFloat *range, const CGFunctionCallbacks *callbacks);
CGFunctionRef CGFunctionRetain(CGFunctionRef function);
void CGFunctionRelease(CGFunctionRef function);
typedef struct CGShading *CGShadingRef;
CGShadingRef CGShadingCreateAxial(CGColorSpaceRef space, CGPoint start, CGPoint end, CGFunctionRef function,
                                  bool extendStart, bool extendEnd);
CGShadingRef CGShadingCreateRadial(CGColorSpaceRef space, CGPoint start, CGFloat startRadius, CGPoint end,
                                   CGFloat endRadius, CGFunctionRef function, bool extendStart, bool extendEnd);
CGShadingRef CGShadingRetain(CGShadingRef shading);
void CGShadingRelease(CGShadingRef shading);

/* ---- contexts ----------------------------------------------------------------- */

typedef struct CGContext *CGContextRef;
typedef enum { kCGPathFill, kCGPathEOFill, kCGPathStroke, kCGPathFillStroke, kCGPathEOFillStroke } CGPathDrawingMode;
typedef enum {
    kCGTextFill, kCGTextStroke, kCGTextFillStroke, kCGTextInvisible, kCGTextFillClip, kCGTextStrokeClip,
    kCGTextFillStrokeClip, kCGTextClip,
} CGTextDrawingMode;
typedef enum {
    kCGInterpolationDefault = 0, kCGInterpolationNone = 1, kCGInterpolationLow = 2, kCGInterpolationMedium = 4,
    kCGInterpolationHigh = 3,
} CGInterpolationQuality;
typedef enum {
    kCGBlendModeNormal, kCGBlendModeMultiply, kCGBlendModeScreen, kCGBlendModeOverlay, kCGBlendModeDarken,
    kCGBlendModeLighten, kCGBlendModeColorDodge, kCGBlendModeColorBurn, kCGBlendModeSoftLight,
    kCGBlendModeHardLight, kCGBlendModeDifference, kCGBlendModeExclusion, kCGBlendModeHue,
    kCGBlendModeSaturation, kCGBlendModeColor, kCGBlendModeLuminosity, kCGBlendModeClear, kCGBlendModeCopy,
    kCGBlendModeSourceIn, kCGBlendModeSourceOut, kCGBlendModeSourceAtop, kCGBlendModeDestinationOver,
    kCGBlendModeDestinationIn, kCGBlendModeDestinationOut, kCGBlendModeDestinationAtop, kCGBlendModeXOR,
    kCGBlendModePlusDarker, kCGBlendModePlusLighter,
} CGBlendMode;
typedef uint16_t CGGlyph;

CGContextRef CGBitmapContextCreate(void *data, size_t width, size_t height, size_t bitsPerComponent,
                                   size_t bytesPerRow, CGColorSpaceRef space, uint32_t bitmapInfo);
void *CGBitmapContextGetData(CGContextRef c);
size_t CGBitmapContextGetWidth(CGContextRef c);
size_t CGBitmapContextGetHeight(CGContextRef c);
size_t CGBitmapContextGetBitsPerComponent(CGContextRef c);
size_t CGBitmapContextGetBitsPerPixel(CGContextRef c);
size_t CGBitmapContextGetBytesPerRow(CGContextRef c);
CGColorSpaceRef CGBitmapContextGetColorSpace(CGContextRef c);
CGImageAlphaInfo CGBitmapContextGetAlphaInfo(CGContextRef c);
CGBitmapInfo CGBitmapContextGetBitmapInfo(CGContextRef c);
CGImageRef CGBitmapContextCreateImage(CGContextRef c);

CGContextRef CGContextRetain(CGContextRef c);
void CGContextRelease(CGContextRef c);
CFTypeID CGContextGetTypeID(void);
void CGContextFlush(CGContextRef c);
void CGContextSynchronize(CGContextRef c);

void CGContextSaveGState(CGContextRef c);
void CGContextRestoreGState(CGContextRef c);
void CGContextScaleCTM(CGContextRef c, CGFloat sx, CGFloat sy);
void CGContextTranslateCTM(CGContextRef c, CGFloat tx, CGFloat ty);
void CGContextRotateCTM(CGContextRef c, CGFloat angle);
void CGContextConcatCTM(CGContextRef c, CGAffineTransform transform);
void CGContextSetCTM(CGContextRef c, CGAffineTransform transform);
void CGContextSetBaseCTM(CGContextRef c, CGAffineTransform transform);
CGContextRef CGBitmapContextCreateWithData(void *data, size_t width, size_t height, size_t bitsPerComponent,
                                           size_t bytesPerRow, CGColorSpaceRef space, uint32_t bitmapInfo,
                                           void (*releaseCallback)(void *releaseInfo, void *data), void *releaseInfo);
CGAffineTransform CGContextGetCTM(CGContextRef c);
CGAffineTransform CGContextGetUserSpaceToDeviceSpaceTransform(CGContextRef c);
CGPoint CGContextConvertPointToDeviceSpace(CGContextRef c, CGPoint point);
CGPoint CGContextConvertPointToUserSpace(CGContextRef c, CGPoint point);
CGSize CGContextConvertSizeToDeviceSpace(CGContextRef c, CGSize size);
CGSize CGContextConvertSizeToUserSpace(CGContextRef c, CGSize size);
CGRect CGContextConvertRectToDeviceSpace(CGContextRef c, CGRect rect);
CGRect CGContextConvertRectToUserSpace(CGContextRef c, CGRect rect);

void CGContextSetLineWidth(CGContextRef c, CGFloat width);
void CGContextSetLineCap(CGContextRef c, CGLineCap cap);
void CGContextSetLineJoin(CGContextRef c, CGLineJoin join);
void CGContextSetMiterLimit(CGContextRef c, CGFloat limit);
void CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat *lengths, size_t count);
void CGContextSetFlatness(CGContextRef c, CGFloat flatness);
void CGContextSetAlpha(CGContextRef c, CGFloat alpha);
void CGContextSetBlendMode(CGContextRef c, CGBlendMode mode);
void CGContextSetShouldAntialias(CGContextRef c, bool shouldAntialias);
void CGContextSetAllowsAntialiasing(CGContextRef c, bool allowsAntialiasing);
void CGContextSetShouldSmoothFonts(CGContextRef c, bool shouldSmoothFonts);
void CGContextSetAllowsFontSmoothing(CGContextRef c, bool allows);
void CGContextSetShouldSubpixelPositionFonts(CGContextRef c, bool should);
void CGContextSetAllowsFontSubpixelPositioning(CGContextRef c, bool allows);
void CGContextSetInterpolationQuality(CGContextRef c, CGInterpolationQuality quality);
CGInterpolationQuality CGContextGetInterpolationQuality(CGContextRef c);
void CGContextSetShadow(CGContextRef c, CGSize offset, CGFloat blur);
void CGContextSetShadowWithColor(CGContextRef c, CGSize offset, CGFloat blur, CGColorRef color);
void CGContextBeginTransparencyLayer(CGContextRef c, CFDictionaryRef auxiliaryInfo);
void CGContextBeginTransparencyLayerWithRect(CGContextRef c, CGRect rect, CFDictionaryRef auxiliaryInfo);
void CGContextEndTransparencyLayer(CGContextRef c);

void CGContextBeginPath(CGContextRef c);
void CGContextMoveToPoint(CGContextRef c, CGFloat x, CGFloat y);
void CGContextAddLineToPoint(CGContextRef c, CGFloat x, CGFloat y);
void CGContextAddCurveToPoint(CGContextRef c, CGFloat cp1x, CGFloat cp1y, CGFloat cp2x, CGFloat cp2y, CGFloat x,
                              CGFloat y);
void CGContextAddQuadCurveToPoint(CGContextRef c, CGFloat cpx, CGFloat cpy, CGFloat x, CGFloat y);
void CGContextClosePath(CGContextRef c);
void CGContextAddRect(CGContextRef c, CGRect rect);
void CGContextAddRects(CGContextRef c, const CGRect *rects, size_t count);
void CGContextAddLines(CGContextRef c, const CGPoint *points, size_t count);
void CGContextAddEllipseInRect(CGContextRef c, CGRect rect);
void CGContextAddArc(CGContextRef c, CGFloat x, CGFloat y, CGFloat radius, CGFloat startAngle, CGFloat endAngle,
                     int clockwise);
void CGContextAddArcToPoint(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat radius);
void CGContextAddPath(CGContextRef c, CGPathRef path);
bool CGContextIsPathEmpty(CGContextRef c);
CGPoint CGContextGetPathCurrentPoint(CGContextRef c);
CGRect CGContextGetPathBoundingBox(CGContextRef c);
void CGContextReplacePathWithStrokedPath(CGContextRef c);
void CGContextSetPatternPhase(CGContextRef c, CGSize phase);
CGPathRef CGContextCopyPath(CGContextRef c);
bool CGContextPathContainsPoint(CGContextRef c, CGPoint point, CGPathDrawingMode mode);

void CGContextDrawPath(CGContextRef c, CGPathDrawingMode mode);
void CGContextFillPath(CGContextRef c);
void CGContextEOFillPath(CGContextRef c);
void CGContextStrokePath(CGContextRef c);
void CGContextFillRect(CGContextRef c, CGRect rect);
void CGContextFillRects(CGContextRef c, const CGRect *rects, size_t count);
void CGContextStrokeRect(CGContextRef c, CGRect rect);
void CGContextStrokeRectWithWidth(CGContextRef c, CGRect rect, CGFloat width);
void CGContextClearRect(CGContextRef c, CGRect rect);
void CGContextFillEllipseInRect(CGContextRef c, CGRect rect);
void CGContextStrokeEllipseInRect(CGContextRef c, CGRect rect);
void CGContextStrokeLineSegments(CGContextRef c, const CGPoint *points, size_t count);

void CGContextClip(CGContextRef c);
void CGContextEOClip(CGContextRef c);
void CGContextClipToRect(CGContextRef c, CGRect rect);
void CGContextClipToRects(CGContextRef c, const CGRect *rects, size_t count);
CGRect CGContextGetClipBoundingBox(CGContextRef c);

void CGContextSetFillColorWithColor(CGContextRef c, CGColorRef color);
void CGContextSetStrokeColorWithColor(CGContextRef c, CGColorRef color);
void CGContextSetFillColorSpace(CGContextRef c, CGColorSpaceRef space);
void CGContextSetStrokeColorSpace(CGContextRef c, CGColorSpaceRef space);
void CGContextSetFillColor(CGContextRef c, const CGFloat *components);
void CGContextSetStrokeColor(CGContextRef c, const CGFloat *components);
void CGContextSetGrayFillColor(CGContextRef c, CGFloat gray, CGFloat alpha);
void CGContextSetGrayStrokeColor(CGContextRef c, CGFloat gray, CGFloat alpha);
void CGContextSetRGBFillColor(CGContextRef c, CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha);
void CGContextSetRGBStrokeColor(CGContextRef c, CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha);
void CGContextSetCMYKFillColor(CGContextRef c, CGFloat cyan, CGFloat magenta, CGFloat yellow, CGFloat black,
                               CGFloat alpha);
void CGContextSetCMYKStrokeColor(CGContextRef c, CGFloat cyan, CGFloat magenta, CGFloat yellow, CGFloat black,
                                 CGFloat alpha);

void CGContextDrawImage(CGContextRef c, CGRect rect, CGImageRef image);
void CGContextDrawTiledImage(CGContextRef c, CGRect rect, CGImageRef image);

/* ---- PDF documents (drawn by this system's Poppler) ------------------------------ */

typedef struct CGPDFDocument *CGPDFDocumentRef;
typedef struct CGPDFPage *CGPDFPageRef;
typedef enum { kCGPDFMediaBox = 0, kCGPDFCropBox = 1, kCGPDFBleedBox = 2, kCGPDFTrimBox = 3, kCGPDFArtBox = 4 } CGPDFBox;
CGPDFDocumentRef CGPDFDocumentCreateWithProvider(CGDataProviderRef provider);
CGPDFDocumentRef CGPDFDocumentCreateWithURL(CFURLRef url);
CGPDFDocumentRef CGPDFDocumentRetain(CGPDFDocumentRef document);
void CGPDFDocumentRelease(CGPDFDocumentRef document);
CFTypeID CGPDFDocumentGetTypeID(void);
size_t CGPDFDocumentGetNumberOfPages(CGPDFDocumentRef document);
CGPDFPageRef CGPDFDocumentGetPage(CGPDFDocumentRef document, size_t pageNumber);
bool CGPDFDocumentIsEncrypted(CGPDFDocumentRef document);
bool CGPDFDocumentIsUnlocked(CGPDFDocumentRef document);
bool CGPDFDocumentAllowsPrinting(CGPDFDocumentRef document);
bool CGPDFDocumentAllowsCopying(CGPDFDocumentRef document);
CGPDFPageRef CGPDFPageRetain(CGPDFPageRef page);
void CGPDFPageRelease(CGPDFPageRef page);
CFTypeID CGPDFPageGetTypeID(void);
size_t CGPDFPageGetPageNumber(CGPDFPageRef page);
int CGPDFPageGetRotationAngle(CGPDFPageRef page);
CGRect CGPDFPageGetBoxRect(CGPDFPageRef page, CGPDFBox box);
CGAffineTransform CGPDFPageGetDrawingTransform(CGPDFPageRef page, CGPDFBox box, CGRect rect, int rotate,
                                               bool preserveAspectRatio);
void CGContextDrawPDFPage(CGContextRef c, CGPDFPageRef page);
/* A document's own objects (freemac 1.NEXT): the catalog and the file's ID
 * aren't read here, so a program walking them finds none and every lookup
 * comes back empty. */
typedef struct CGPDFDictionary *CGPDFDictionaryRef;
typedef struct CGPDFArray *CGPDFArrayRef;
typedef struct CGPDFString *CGPDFStringRef;
typedef struct CGPDFStream *CGPDFStreamRef;
typedef struct CGPDFObject *CGPDFObjectRef;
typedef bool CGPDFBoolean;
typedef long CGPDFInteger;
typedef CGFloat CGPDFReal;
CGPDFDictionaryRef CGPDFDocumentGetCatalog(CGPDFDocumentRef document);
CGPDFDictionaryRef CGPDFDocumentGetInfo(CGPDFDocumentRef document);
CGPDFArrayRef CGPDFDocumentGetID(CGPDFDocumentRef document);
CGPDFDictionaryRef CGPDFPageGetDictionary(CGPDFPageRef page);
size_t CGPDFDictionaryGetCount(CGPDFDictionaryRef dict);
bool CGPDFDictionaryGetObject(CGPDFDictionaryRef dict, const char *key, CGPDFObjectRef *value);
bool CGPDFDictionaryGetBoolean(CGPDFDictionaryRef dict, const char *key, CGPDFBoolean *value);
bool CGPDFDictionaryGetInteger(CGPDFDictionaryRef dict, const char *key, CGPDFInteger *value);
bool CGPDFDictionaryGetNumber(CGPDFDictionaryRef dict, const char *key, CGPDFReal *value);
bool CGPDFDictionaryGetName(CGPDFDictionaryRef dict, const char *key, const char **value);
bool CGPDFDictionaryGetString(CGPDFDictionaryRef dict, const char *key, CGPDFStringRef *value);
bool CGPDFDictionaryGetArray(CGPDFDictionaryRef dict, const char *key, CGPDFArrayRef *value);
bool CGPDFDictionaryGetDictionary(CGPDFDictionaryRef dict, const char *key, CGPDFDictionaryRef *value);
bool CGPDFDictionaryGetStream(CGPDFDictionaryRef dict, const char *key, CGPDFStreamRef *value);
size_t CGPDFArrayGetCount(CGPDFArrayRef array);
bool CGPDFArrayGetObject(CGPDFArrayRef array, size_t index, CGPDFObjectRef *value);
bool CGPDFArrayGetBoolean(CGPDFArrayRef array, size_t index, CGPDFBoolean *value);
bool CGPDFArrayGetInteger(CGPDFArrayRef array, size_t index, CGPDFInteger *value);
bool CGPDFArrayGetNumber(CGPDFArrayRef array, size_t index, CGPDFReal *value);
bool CGPDFArrayGetName(CGPDFArrayRef array, size_t index, const char **value);
bool CGPDFArrayGetString(CGPDFArrayRef array, size_t index, CGPDFStringRef *value);
bool CGPDFArrayGetArray(CGPDFArrayRef array, size_t index, CGPDFArrayRef *value);
bool CGPDFArrayGetDictionary(CGPDFArrayRef array, size_t index, CGPDFDictionaryRef *value);
bool CGPDFArrayGetStream(CGPDFArrayRef array, size_t index, CGPDFStreamRef *value);
size_t CGPDFStringGetLength(CGPDFStringRef string);
const unsigned char *CGPDFStringGetBytePtr(CGPDFStringRef string);
CFStringRef CGPDFStringCopyTextString(CGPDFStringRef string);
CFDateRef CGPDFStringCopyDate(CGPDFStringRef string);
void CGContextDrawLinearGradient(CGContextRef c, CGGradientRef gradient, CGPoint startPoint, CGPoint endPoint,
                                 CGGradientDrawingOptions options);
void CGContextDrawShading(CGContextRef c, CGShadingRef shading);
void CGContextDrawRadialGradient(CGContextRef c, CGGradientRef gradient, CGPoint startCenter, CGFloat startRadius,
                                 CGPoint endCenter, CGFloat endRadius, CGGradientDrawingOptions options);

void CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t);
CGAffineTransform CGContextGetTextMatrix(CGContextRef c);
void CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y);
CGPoint CGContextGetTextPosition(CGContextRef c);
void CGContextSetTextDrawingMode(CGContextRef c, CGTextDrawingMode mode);
void CGContextSetCharacterSpacing(CGContextRef c, CGFloat spacing);
void CGContextSetFontSize(CGContextRef c, CGFloat size);

/* freemac 1.266: fonts, glyphs, masks, data consumers and PDF contexts */
void CGContextSetFont(CGContextRef c, CGFontRef font);
void CGContextShowGlyphsAtPositions(CGContextRef c, const CGGlyph glyphs[], const CGPoint positions[], size_t count);
void CGContextShowGlyphsWithAdvances(CGContextRef c, const CGGlyph glyphs[], const CGSize advances[], size_t count);
void CGContextShowGlyphs(CGContextRef c, const CGGlyph glyphs[], size_t count);
void CGContextShowGlyphsAtPoint(CGContextRef c, CGFloat x, CGFloat y, const CGGlyph glyphs[], size_t count);

/* patterns (freemac 1.NEXT): a fill with one is drawn in the cell's average colour */
typedef struct CGPattern *CGPatternRef;
typedef void (*CGPatternDrawPatternCallback)(void *info, CGContextRef c);
typedef void (*CGPatternReleaseInfoCallback)(void *info);
typedef struct {
    unsigned int version;
    CGPatternDrawPatternCallback drawPattern;
    CGPatternReleaseInfoCallback releaseInfo;
} CGPatternCallbacks;
typedef enum {
    kCGPatternTilingNoDistortion, kCGPatternTilingConstantSpacingMinimalDistortion, kCGPatternTilingConstantSpacing,
} CGPatternTiling;
CGPatternRef CGPatternCreate(void *info, CGRect bounds, CGAffineTransform matrix, CGFloat xStep, CGFloat yStep,
                             CGPatternTiling tiling, bool isColored, const CGPatternCallbacks *callbacks);
CGPatternRef CGPatternRetain(CGPatternRef pattern);
void CGPatternRelease(CGPatternRef pattern);
CGColorSpaceRef CGColorSpaceCreatePattern(CGColorSpaceRef baseSpace);
void CGContextSetFillPattern(CGContextRef c, CGPatternRef pattern, const CGFloat components[]);
void CGContextSetStrokePattern(CGContextRef c, CGPatternRef pattern, const CGFloat components[]);
void CGContextClipToMask(CGContextRef c, CGRect rect, CGImageRef mask);
/* layers (freemac 1.NEXT, BibDesk): an offscreen bitmap drawn once and
 * stamped into a context as often as wanted */
typedef struct CGLayer *CGLayerRef;
CFTypeID CGLayerGetTypeID(void);
CGLayerRef CGLayerCreateWithContext(CGContextRef context, CGSize size, CFDictionaryRef auxiliaryInfo);
CGLayerRef CGLayerRetain(CGLayerRef layer);
void CGLayerRelease(CGLayerRef layer);
CGSize CGLayerGetSize(CGLayerRef layer);
CGContextRef CGLayerGetContext(CGLayerRef layer);
void CGContextDrawLayerInRect(CGContextRef context, CGRect rect, CGLayerRef layer);
void CGContextDrawLayerAtPoint(CGContextRef context, CGPoint point, CGLayerRef layer);
void CGContextSetShouldSubpixelQuantizeFonts(CGContextRef c, bool should);
void CGContextSetAllowsFontSubpixelQuantization(CGContextRef c, bool allows);
typedef struct CGDataConsumer *CGDataConsumerRef;
typedef size_t (*CGDataConsumerPutBytesCallback)(void *info, const void *buffer, size_t count);
typedef void (*CGDataConsumerReleaseInfoCallback)(void *info);
typedef struct CGDataConsumerCallbacks {
    CGDataConsumerPutBytesCallback putBytes;
    CGDataConsumerReleaseInfoCallback releaseConsumer;
} CGDataConsumerCallbacks;
CGDataConsumerRef CGDataConsumerCreate(void *info, const CGDataConsumerCallbacks *callbacks);
CGDataConsumerRef CGDataConsumerCreateWithCFData(CFMutableDataRef data);
CGDataConsumerRef CGDataConsumerCreateWithURL(CFURLRef url);
CGDataConsumerRef CGDataConsumerRetain(CGDataConsumerRef consumer);
void CGDataConsumerRelease(CGDataConsumerRef consumer);
CFTypeID CGDataConsumerGetTypeID(void);
CGContextRef CGPDFContextCreate(CGDataConsumerRef consumer, const CGRect *mediaBox, CFDictionaryRef auxiliaryInfo);
CGContextRef CGPDFContextCreateWithURL(CFURLRef url, const CGRect *mediaBox, CFDictionaryRef auxiliaryInfo);
void CGPDFContextClose(CGContextRef c);
void CGPDFContextBeginPage(CGContextRef c, CFDictionaryRef pageInfo);
void CGPDFContextEndPage(CGContextRef c);
/* PDF context keys (freemac 1.NEXT): a page's box is a CFData holding a CGRect */
extern const CFStringRef kCGPDFContextMediaBox, kCGPDFContextCropBox, kCGPDFContextBleedBox, kCGPDFContextTrimBox,
    kCGPDFContextArtBox, kCGPDFContextTitle, kCGPDFContextAuthor, kCGPDFContextSubject, kCGPDFContextKeywords,
    kCGPDFContextCreator, kCGPDFContextOwnerPassword, kCGPDFContextUserPassword, kCGPDFContextAllowsPrinting,
    kCGPDFContextAllowsCopying, kCGPDFContextOutputIntent, kCGPDFContextOutputIntents;
void CGContextBeginPage(CGContextRef c, const CGRect *mediaBox);
void CGContextEndPage(CGContextRef c);

__FERRY_END

/* Quartz Event Services and Window Services (freemac 1.220, Ferry 0.44.0),
 * served from AppKit's file. */
#include <CoreGraphics/CGEvent.h>
#include <CoreGraphics/CGWindow.h>
#include <CoreGraphics/CGDirectDisplay.h>
#include <CoreGraphics/CGDisplayStream.h> /* freemac 1.238 */

#endif
