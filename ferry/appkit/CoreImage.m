/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's small Core Image (freemac 1.225, Ferry 0.49.0), written for Ferry
 * from Apple's public API documentation: images that are Core Graphics
 * images with an extent, the CIAffineTransform filter, a QR code generator
 * that gives an empty image (no QR encoder is written yet), detectors that
 * find nothing, and AppKit's NSCIImageRep. MacPass's TOTP setup uses it. */
#import "AInternal.h"
#import <CoreImage/CoreImage.h>

NSString *const kCIInputImageKey = @"inputImage";
NSString *const kCIInputTransformKey = @"inputTransform";
NSString *const kCIInputSaturationKey = @"inputSaturation";
NSString *const kCIInputBrightnessKey = @"inputBrightness";
NSString *const kCIInputContrastKey = @"inputContrast";
NSString *const kCIInputAngleKey = @"inputAngle";
NSString *const kCIOutputImageKey = @"outputImage";
NSString *const CIDetectorTypeQRCode = @"CIDetectorTypeQRCode";
NSString *const CIDetectorTypeFace = @"CIDetectorTypeFace";
NSString *const CIDetectorTypeRectangle = @"CIDetectorTypeRectangle";
NSString *const CIDetectorTypeText = @"CIDetectorTypeText";
NSString *const CIDetectorAccuracy = @"CIDetectorAccuracy";
NSString *const CIDetectorAccuracyLow = @"CIDetectorAccuracyLow";
NSString *const CIDetectorAccuracyHigh = @"CIDetectorAccuracyHigh";
NSString *const CIFeatureTypeQRCode = @"QRCode";
NSString *const CIFeatureTypeFace = @"Face";
NSString *const CIFeatureTypeRectangle = @"Rectangle";
NSString *const CIFeatureTypeText = @"Text";

/* ---- images ---------------------------------------------------------------------------- */

@implementation CIImage {
    CGImageRef _image;
    CGRect _extent;
}
+ (CIImage *)imageWithCGImage:(CGImageRef)image { return [[[self alloc] initWithCGImage:image] autorelease]; }
+ (CIImage *)emptyImage { return [[[self alloc] init] autorelease]; }
- (instancetype)initWithCGImage:(CGImageRef)image { return [self initWithCGImage:image options:nil]; }
- (instancetype)initWithCGImage:(CGImageRef)image options:(NSDictionary *)options
{
    if ((self = [super init])) {
        _image = image ? CGImageRetain(image) : NULL;
        _extent = image ? CGRectMake(0, 0, CGImageGetWidth(image), CGImageGetHeight(image)) : CGRectZero;
    }
    return self;
}
- (instancetype)initWithData:(NSData *)data
{
    NSBitmapImageRep *rep = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
    if (![rep CGImage]) {
        [self release];
        return nil;
    }
    return [self initWithCGImage:[rep CGImage]];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url
{
    return [self initWithData:[NSData dataWithContentsOfURL:url]];
}
- (instancetype)initWithBitmapImageRep:(NSBitmapImageRep *)rep
{
    if (![rep CGImage]) {
        [self release];
        return nil;
    }
    return [self initWithCGImage:[rep CGImage]];
}
- (void)dealloc
{
    if (_image)
        CGImageRelease(_image);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (CGRect)extent { return _extent; }
- (CGImageRef)CGImage { return _image; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<CIImage %p extent %gx%g>", self, _extent.size.width, _extent.size.height];
}

/* the pixels drawn through a transform into a bitmap that holds the result's bounds */
- (CIImage *)imageByApplyingTransform:(CGAffineTransform)m
{
    if (!_image)
        return self;
    CGRect to = CGRectIntegral(CGRectApplyAffineTransform(_extent, m));
    size_t w = (size_t)to.size.width, h = (size_t)to.size.height;
    if (!w || !h)
        return [CIImage emptyImage];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!cg)
        return [CIImage emptyImage];
    /* a scaled-up image keeps its pixels square: a QR code stays sharp */
    CGContextSetInterpolationQuality(cg, kCGInterpolationNone);
    CGContextTranslateCTM(cg, -to.origin.x, -to.origin.y);
    CGContextConcatCTM(cg, m);
    CGContextDrawImage(cg, _extent, _image);
    CGImageRef out = CGBitmapContextCreateImage(cg);
    CGContextRelease(cg);
    CIImage *result = [CIImage imageWithCGImage:out];
    CGImageRelease(out);
    return result;
}
- (CIImage *)imageByCroppingToRect:(CGRect)rect
{
    if (!_image)
        return self;
    CGRect r = CGRectIntegral(CGRectIntersection(rect, _extent));
    if (CGRectIsEmpty(r))
        return [CIImage emptyImage];
    /* the image's rows run top down */
    r.origin.y = _extent.size.height - CGRectGetMaxY(r);
    CGImageRef part = CGImageCreateWithImageInRect(_image, r);
    CIImage *result = [CIImage imageWithCGImage:part];
    CGImageRelease(part);
    return result;
}
@end

/* ---- filters --------------------------------------------------------------------------- */

static NSArray *filter_names(void)
{
    return @[ @"CIAffineTransform", @"CIQRCodeGenerator", @"CIColorControls", @"CIHueAdjust" ];
}

static double input_number(NSDictionary *inputs, NSString *key, double fallback)
{
    id v = inputs[key];
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : fallback;
}

/* CIColorControls and CIHueAdjust (freemac 1.285, Keka's progress window),
 * as Apple's filter reference describes them: saturation mixes each colour
 * with its luminance, brightness adds to each channel and contrast scales
 * each channel about the middle grey; the hue turns about the grey axis by
 * an angle in radians. Each pixel is worked on unpremultiplied. */
static CIImage *color_filtered(CIImage *image, NSString *name, NSDictionary *inputs)
{
    CGImageRef src = [image CGImage];
    if (!src)
        return image;
    size_t w = CGImageGetWidth(src), h = CGImageGetHeight(src);
    if (!w || !h)
        return image;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef cx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!cx)
        return image;
    CGContextDrawImage(cx, CGRectMake(0, 0, w, h), src);
    uint8_t *px = CGBitmapContextGetData(cx);
    double m[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
    double add = 0, contrast = 1;
    if ([name isEqual:@"CIColorControls"]) {
        double sat = input_number(inputs, @"inputSaturation", 1);
        static const double lum[3] = {0.2125, 0.7154, 0.0721};
        for (int r = 0; r < 3; r++)
            for (int c = 0; c < 3; c++)
                m[r][c] = (1 - sat) * lum[c] + (r == c ? sat : 0);
        add = input_number(inputs, @"inputBrightness", 0);
        contrast = input_number(inputs, @"inputContrast", 1);
    } else {
        /* a turn about (1,1,1)/sqrt(3), by Rodrigues' formula */
        double a = input_number(inputs, @"inputAngle", 0), c = cos(a), s = sin(a), k = (1 - c) / 3, q = s / sqrt(3);
        double t[3][3] = {{c + k, k - q, k + q}, {k + q, c + k, k - q}, {k - q, k + q, c + k}};
        memcpy(m, t, sizeof m);
    }
    for (size_t i = 0; i < w * h; i++, px += 4) {
        double alpha = px[3] / 255.0;
        if (alpha <= 0)
            continue;
        double in[3] = {px[0] / 255.0 / alpha, px[1] / 255.0 / alpha, px[2] / 255.0 / alpha};
        for (int r = 0; r < 3; r++) {
            double v = m[r][0] * in[0] + m[r][1] * in[1] + m[r][2] * in[2];
            v = (v + add - 0.5) * contrast + 0.5;
            v = v < 0 ? 0 : v > 1 ? 1 : v;
            px[r] = (uint8_t)lround(v * alpha * 255);
        }
    }
    CGImageRef out = CGBitmapContextCreateImage(cx);
    CGContextRelease(cx);
    CIImage *result = [CIImage imageWithCGImage:out];
    CGImageRelease(out);
    return result;
}

@implementation CIFilter {
    NSString *_name;
    NSMutableDictionary *_inputs;
}
+ (CIFilter *)filterWithName:(NSString *)name { return [self filterWithName:name withInputParameters:nil]; }
+ (CIFilter *)filterWithName:(NSString *)name withInputParameters:(NSDictionary *)params
{
    if (![filter_names() containsObject:name])
        return nil;
    CIFilter *f = [[[self alloc] init] autorelease];
    f->_name = [name copy];
    f->_inputs = [[NSMutableDictionary alloc] init];
    [f setDefaults];
    if (params)
        [f->_inputs addEntriesFromDictionary:params];
    return f;
}
/* name, then keys and values, ending with nil */
+ (CIFilter *)filterWithName:(NSString *)name keysAndValues:(id)key0, ...
{
    CIFilter *f = [self filterWithName:name];
    va_list ap;
    va_start(ap, key0);
    for (id key = key0; key; key = va_arg(ap, id)) {
        id value = va_arg(ap, id);
        [f setValue:value forKey:key];
    }
    va_end(ap);
    return f;
}
+ (NSArray *)filterNamesInCategory:(NSString *)category { return filter_names(); }
- (void)dealloc
{
    [_name release];
    [_inputs release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    return [[CIFilter filterWithName:_name withInputParameters:_inputs] retain];
}
- (NSString *)name { return _name; }
- (NSArray *)inputKeys
{
    if ([_name isEqual:@"CIColorControls"])
        return @[ kCIInputImageKey, kCIInputSaturationKey, kCIInputBrightnessKey, kCIInputContrastKey ];
    if ([_name isEqual:@"CIHueAdjust"])
        return @[ kCIInputImageKey, kCIInputAngleKey ];
    return [_name isEqual:@"CIAffineTransform"] ? @[ kCIInputImageKey, kCIInputTransformKey ]
                                                : @[ @"inputMessage", @"inputCorrectionLevel" ];
}
- (void)setDefaults
{
    if ([_name isEqual:@"CIQRCodeGenerator"])
        _inputs[@"inputCorrectionLevel"] = @"M";
    else if ([_name isEqual:@"CIColorControls"]) {
        _inputs[@"inputSaturation"] = @1;
        _inputs[@"inputBrightness"] = @0;
        _inputs[@"inputContrast"] = @1;
    } else if ([_name isEqual:@"CIHueAdjust"])
        _inputs[@"inputAngle"] = @0;
    else
        _inputs[kCIInputTransformKey] = [NSAffineTransform transform];
}
- (void)setValue:(id)value forKey:(NSString *)key
{
    if ([key hasPrefix:@"input"]) {
        if (value)
            _inputs[key] = value;
        else
            [_inputs removeObjectForKey:key];
    } else
        [super setValue:value forKey:key];
}
- (id)valueForKey:(NSString *)key
{
    if ([key isEqual:kCIOutputImageKey])
        return [self outputImage];
    if ([key hasPrefix:@"input"])
        return _inputs[key];
    return [super valueForKey:key];
}
- (CIImage *)outputImage
{
    if ([_name isEqual:@"CIQRCodeGenerator"])
        return [CIImage emptyImage]; /* no QR encoder yet */
    CIImage *image = _inputs[kCIInputImageKey];
    if (!image)
        return nil;
    if ([_name isEqual:@"CIColorControls"] || [_name isEqual:@"CIHueAdjust"])
        return color_filtered(image, _name, _inputs);
    id t = _inputs[kCIInputTransformKey];
    CGAffineTransform m = CGAffineTransformIdentity;
    if ([t isKindOfClass:[NSAffineTransform class]]) {
        NSAffineTransformStruct s = [(NSAffineTransform *)t transformStruct];
        m = CGAffineTransformMake(s.m11, s.m12, s.m21, s.m22, s.tX, s.tY);
    } else if ([t isKindOfClass:[NSValue class]] && !strcmp([t objCType], @encode(CGAffineTransform)))
        [t getValue:&m];
    return [image imageByApplyingTransform:m];
}
@end

/* ---- colours (freemac 1.NEXT, Double Commander) --------------------------------------- */

@implementation CIColor {
    CGFloat _c[4];
}
+ (BOOL)supportsSecureCoding { return YES; }
+ (CIColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a
{
    return [[[self alloc] initWithRed:r green:g blue:b alpha:a] autorelease];
}
+ (CIColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b { return [self colorWithRed:r green:g blue:b alpha:1]; }
+ (CIColor *)colorWithCGColor:(CGColorRef)color { return [[[self alloc] initWithCGColor:color] autorelease]; }
/* "r g b a" or "[r g b a]", as stringRepresentation writes it */
+ (CIColor *)colorWithString:(NSString *)representation
{
    NSString *s = [representation stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[] "]];
    double v[4] = {0, 0, 0, 1};
    int n = sscanf(s.UTF8String ?: "", "%lf %lf %lf %lf", &v[0], &v[1], &v[2], &v[3]);
    if (n < 3)
        return [self blackColor];
    return [self colorWithRed:v[0] green:v[1] blue:v[2] alpha:v[3]];
}
+ (CIColor *)blackColor { return [self colorWithRed:0 green:0 blue:0 alpha:1]; }
+ (CIColor *)whiteColor { return [self colorWithRed:1 green:1 blue:1 alpha:1]; }
+ (CIColor *)clearColor { return [self colorWithRed:0 green:0 blue:0 alpha:0]; }
- (instancetype)initWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a
{
    if ((self = [super init])) {
        _c[0] = r;
        _c[1] = g;
        _c[2] = b;
        _c[3] = a;
    }
    return self;
}
- (instancetype)initWithCGColor:(CGColorRef)color
{
    CGFloat r = 0, g = 0, b = 0, a = 1;
    size_t n = color ? CGColorGetNumberOfComponents(color) : 0;
    const CGFloat *c = color ? CGColorGetComponents(color) : NULL;
    if (c && n >= 4)
        r = c[0], g = c[1], b = c[2], a = c[3];
    else if (c && n == 2)
        r = g = b = c[0], a = c[1];
    else if (c && n == 1)
        r = g = b = c[0];
    return [self initWithRed:r green:g blue:b alpha:a];
}
- (instancetype)initWithColor:(NSColor *)color
{
    NSColor *rgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!rgb)
        return [self initWithRed:0 green:0 blue:0 alpha:1];
    return [self initWithRed:rgb.redComponent green:rgb.greenComponent blue:rgb.blueComponent alpha:rgb.alphaComponent];
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    return [self initWithRed:[coder decodeDoubleForKey:@"red"] green:[coder decodeDoubleForKey:@"green"]
                        blue:[coder decodeDoubleForKey:@"blue"] alpha:[coder decodeDoubleForKey:@"alpha"]];
}
- (void)encodeWithCoder:(NSCoder *)coder
{
    [coder encodeDouble:_c[0] forKey:@"red"];
    [coder encodeDouble:_c[1] forKey:@"green"];
    [coder encodeDouble:_c[2] forKey:@"blue"];
    [coder encodeDouble:_c[3] forKey:@"alpha"];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (size_t)numberOfComponents { return 4; }
- (const CGFloat *)components { return _c; }
- (CGFloat)red { return _c[0]; }
- (CGFloat)green { return _c[1]; }
- (CGFloat)blue { return _c[2]; }
- (CGFloat)alpha { return _c[3]; }
- (CGColorSpaceRef)colorSpace
{
    static CGColorSpaceRef space;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    });
    return space;
}
- (NSString *)stringRepresentation { return [NSString stringWithFormat:@"%g %g %g %g", _c[0], _c[1], _c[2], _c[3]]; }
- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[CIColor class]])
        return NO;
    const CGFloat *o = [other components];
    return o[0] == _c[0] && o[1] == _c[1] && o[2] == _c[2] && o[3] == _c[3];
}
- (NSUInteger)hash { return (NSUInteger)(_c[0] * 255) << 16 ^ (NSUInteger)(_c[1] * 255) << 8 ^ (NSUInteger)(_c[2] * 255); }
- (NSString *)description { return [NSString stringWithFormat:@"<CIColor %p (%@)>", self, self.stringRepresentation]; }
@end

@implementation CIContext
+ (CIContext *)context { return [[[self alloc] init] autorelease]; }
+ (CIContext *)contextWithOptions:(NSDictionary *)options { return [self context]; }
- (CGImageRef)createCGImage:(CIImage *)image fromRect:(CGRect)rect
{
    CGImageRef cg = [[image imageByCroppingToRect:rect] CGImage];
    return cg ? CGImageRetain(cg) : NULL;
}
@end

/* ---- detectors ------------------------------------------------------------------------- */

@implementation CIFeature
- (NSString *)type { return @""; }
- (CGRect)bounds { return CGRectZero; }
@end
@implementation CIQRCodeFeature
- (NSString *)type { return CIFeatureTypeQRCode; }
- (NSString *)messageString { return nil; }
- (CGPoint)topLeft { return CGPointZero; }
- (CGPoint)topRight { return CGPointZero; }
- (CGPoint)bottomLeft { return CGPointZero; }
- (CGPoint)bottomRight { return CGPointZero; }
@end

@implementation CIDetector
+ (CIDetector *)detectorOfType:(NSString *)type context:(CIContext *)context options:(NSDictionary *)options
{
    return type ? [[[self alloc] init] autorelease] : nil;
}
- (NSArray *)featuresInImage:(CIImage *)image { return @[]; }
- (NSArray *)featuresInImage:(CIImage *)image options:(NSDictionary *)options { return @[]; }
@end

/* ---- AppKit's image rep ---------------------------------------------------------------- */

@implementation NSCIImageRep {
    CIImage *_ciImage;
}
+ (instancetype)imageRepWithCIImage:(CIImage *)image { return [[[self alloc] initWithCIImage:image] autorelease]; }
- (instancetype)initWithCIImage:(CIImage *)image
{
    if (!(self = [super init]))
        return nil;
    _ciImage = [image retain];
    CGRect e = [image extent];
    [self setSize:NSMakeSize(e.size.width, e.size.height)];
    [self setPixelsWide:(NSInteger)e.size.width];
    [self setPixelsHigh:(NSInteger)e.size.height];
    return self;
}
- (void)dealloc
{
    [_ciImage release];
    [super dealloc];
}
- (CIImage *)CIImage { return _ciImage; }
- (BOOL)drawInRect:(NSRect)rect
{
    CGImageRef cg = [_ciImage CGImage];
    CGContextRef c = [[NSGraphicsContext currentContext] CGContext];
    if (!cg || !c)
        return NO;
    CGContextSaveGState(c);
    CGContextSetInterpolationQuality(c, kCGInterpolationNone);
    CGContextDrawImage(c, NSRectToCGRect(rect), cg);
    CGContextRestoreGState(c);
    return YES;
}
- (CGImageRef)CGImageForProposedRect:(NSRect *)rect context:(NSGraphicsContext *)context hints:(NSDictionary *)hints
{
    return [_ciImage CGImage];
}
@end
