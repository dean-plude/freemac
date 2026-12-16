/* SPDX-License-Identifier: GPL-3.0-or-later
 * Drawing contexts, drawn by Cairo. A Core Graphics context has its origin
 * at the bottom left with y going up; Cairo's goes down from the top left,
 * so each context keeps a base transform between the two, and
 * CGContextGetCTM reports the transform without it, as a Mac does.
 *
 * Bitmap contexts draw straight into the caller's memory when its layout
 * matches Cairo's (32-bit premultiplied ARGB in host order, which on Intel
 * is kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, or
 * the same with the alpha byte skipped, or 8-bit alpha only). Other
 * layouts, such as RGBA (kCGImageAlphaPremultipliedLast) and 8-bit grey,
 * are drawn in a Cairo copy and converted after each drawing call. */
#import "GInternal.h"
#include <pthread.h>
#include <objc/runtime.h>

static void forget_pending(GContext *c);
static int filter_for(GContext *c, GImage *im);

@implementation GContext

- (void)dealloc
{
    if (pending)
        forget_pending(self);   /* its memory goes with it: nothing to write out */
    if (pdfConsumer) {
        CGPDFContextClose((CGContextRef)self);   /* the file is written out whole */
        [pdfConsumer release];
    }
    if (cr)
        cairo_destroy(cr);
    if (surface)
        cairo_surface_destroy(surface);
    if (ownsData)
        free(data);
    else if (releaseData)
        releaseData(releaseInfo, data);
    if (states)
        GContextDropClipMasks(self);
    free(states);
    [space release];
    [cgFont release];
    [super dealloc];
}

- (NSString *)description { return [NSString stringWithFormat:@"<CGContext %p>", self]; }

@end

/* ---- making contexts ----------------------------------------------------------------- */

static void init_state(GContext *c, double height)
{
    c->cap = 8;
    c->states = calloc(c->cap, sizeof *c->states);
    struct gstate *s = GSTATE(c);
    s->fill[3] = s->stroke[3] = 1;
    s->fillSpace = s->strokeSpace = GSpaceRGB();
    s->alpha = 1;
    s->antialias = YES;
    s->fontSize = 0;
    c->allowsAntialias = YES;
    c->textMatrix = CGAffineTransformIdentity;
    cairo_matrix_t base = {1, 0, 0, -1, 0, height};
    c->base = base;
    cairo_set_matrix(c->cr, &base);
    cairo_set_line_width(c->cr, 1);
    cairo_set_miter_limit(c->cr, 10);
}

/* For other parts of Ferry (AppKit will draw windows this way): a context
 * drawing on a Cairo surface of the given height. */
GContext *GContextCreateWithSurface(cairo_surface_t *surface, double height) __attribute__((visibility("default")));
GContext *GContextCreateWithSurface(cairo_surface_t *surface, double height)
{
    GContext *c = [[GContext alloc] init];
    c->surface = cairo_surface_reference(surface); /* the caller keeps its own reference */
    c->cr = cairo_create(surface);
    init_state(c, height);
    return c;
}

static CGContextRef bitmap_failed(const char *why)
{
    fflush(stdout);
    fprintf(stderr, "CGBitmapContextCreate: unsupported parameter combination (%s)\n", why);
    return NULL;
}

CGContextRef CGBitmapContextCreate(void *data, size_t width, size_t height, size_t bpc, size_t bpr,
                                   CGColorSpaceRef cgspace, uint32_t info)
{
    GColorSpace *space = (GColorSpace *)cgspace;
    uint32_t alpha = info & kCGBitmapAlphaInfoMask;
    if (!width || !height)
        return bitmap_failed("empty size");
    if (alpha == kCGImageAlphaFirst || alpha == kCGImageAlphaLast)
        return bitmap_failed("alpha that isn't premultiplied");
    if (!space && alpha != kCGImageAlphaOnly)
        return bitmap_failed("no colour space");
    CGColorSpaceModel model = space ? space->model : kCGColorSpaceModelMonochrome;
    BOOL extra = alpha != kCGImageAlphaNone && alpha != kCGImageAlphaOnly;
    size_t bpp = alpha == kCGImageAlphaOnly ? bpc : bpc * ((space ? space->ncomp : 0) + (extra ? 1 : 0));
    struct gfmt fmt;
    if (model == kCGColorSpaceModelRGB && !extra)
        return bitmap_failed("RGB without an alpha or skipped byte");
    if (!GFormatFor(bpc, bpp, model, info, &fmt))
        return bitmap_failed("Ferry draws 8 bits per component in RGB, grey or alpha only");
    if (!bpr)
        bpr = (width * fmt.bytes + 3) & ~(size_t)3;
    if (bpr < width * fmt.bytes)
        return bitmap_failed("bytes per row too small");

    GContext *c = [[GContext alloc] init];
    c->width = width, c->height = height, c->bpc = bpc, c->bpp = bpp, c->bpr = bpr, c->info = info;
    c->space = [(space ? space : GSpaceGray()) retain];
    c->fmt = fmt;
    if (data) {
        c->data = data;
    } else {
        c->data = calloc(height, bpr);
        c->ownsData = YES;
    }
    int format = fmt.alphaOnly ? CAIRO_FORMAT_A8 : fmt.a >= 0 ? CAIRO_FORMAT_ARGB32 : CAIRO_FORMAT_RGB24;
    BOOL direct = (bpr % 4 == 0) && (fmt.alphaOnly || (!fmt.gray && fmt.bytes == 4 && fmt.r == 2 && fmt.g == 1 &&
                                                       fmt.b == 0 && (fmt.a == 3 || fmt.a < 0)));
    if (direct) {
        c->surface = cairo_image_surface_create_for_data(c->data, format, (int)width, (int)height, (int)bpr);
    } else {
        c->surface = cairo_image_surface_create(format, (int)width, (int)height);
        c->shadow = YES;
    }
    if (cairo_surface_status(c->surface)) {
        [c release];
        return bitmap_failed("Cairo couldn't make the surface");
    }
    c->cr = cairo_create(c->surface);
    init_state(c, height);
    return (CGContextRef)c;
}

/* the contexts whose drawing waits to be written out: main thread only */
static GContext **pending_list;
static size_t pending_count, pending_cap;
static __thread int on_main = -1;
static BOOL main_thread(void)
{
    if (on_main < 0)
        on_main = pthread_main_np() != 0;
    return on_main;
}

static void load_shadow(GContext *c)
{
    uint8_t *dst = cairo_image_surface_get_data(c->surface);
    int stride = cairo_image_surface_get_stride(c->surface);
    for (size_t y = 0; y < c->height; y++) {
        const uint8_t *src = (const uint8_t *)c->data + y * c->bpr;
        if (c->fmt.alphaOnly)
            memcpy(dst + y * stride, src, c->width);
        else
            GToCairo(&c->fmt, src, (uint32_t *)(dst + y * stride), c->width);
    }
}

static void write_shadow(GContext *c)
{
    const uint8_t *src = cairo_image_surface_get_data(c->surface);
    int stride = cairo_image_surface_get_stride(c->surface);
    BOOL opaque = c->fmt.a < 0;
    for (size_t y = 0; y < c->height; y++) {
        uint8_t *dst = (uint8_t *)c->data + y * c->bpr;
        if (c->fmt.alphaOnly)
            memcpy(dst, src + y * stride, c->width);
        else
            GFromCairo(&c->fmt, (const uint32_t *)(src + y * stride), dst, c->width, opaque);
    }
}

void GContextWillDraw(GContext *c)
{
    if (!c->data)
        return;
    if (c->shadow && c->shadowLoaded)
        return;   /* already holds the pixels, with the drawing since */
    cairo_surface_flush(c->surface);
    if (c->shadow)
        load_shadow(c);
    cairo_surface_mark_dirty(c->surface);
    c->shadowLoaded = YES;
}

/* Only after GContextWillDraw: otherwise the caller's pixels are already
 * current, and the shadow surface may not be. */
void GContextDidDraw(GContext *c)
{
    if (!c->data)
        return;
    cairo_surface_flush(c->surface);
    if (!c->shadow || !c->shadowLoaded)
        return;
    c->shadowDirty = YES;
    if (c->ownsData && main_thread()) {
        if (!c->pending) {
            if (pending_count == pending_cap) {
                pending_cap = pending_cap ? pending_cap * 2 : 16;
                pending_list = realloc(pending_list, pending_cap * sizeof *pending_list);
            }
            pending_list[pending_count++] = c;
            c->pending = YES;
        }
        return;
    }
    GContextSync(c);
}

void GContextSync(GContext *c)
{
    if (!c || !c->data || !c->shadow || !c->shadowLoaded)
        return;
    cairo_surface_flush(c->surface);
    if (c->shadowDirty)
        write_shadow(c);
    c->shadowDirty = NO;
    c->shadowLoaded = NO;
}

void GContextSyncAll(void)
{
    if (!pending_count || !main_thread())
        return;
    for (size_t i = 0; i < pending_count; i++) {
        GContextSync(pending_list[i]);
        pending_list[i]->pending = NO;
    }
    pending_count = 0;
}

static void forget_pending(GContext *c)
{
    for (size_t i = 0; i < pending_count; i++)
        if (pending_list[i] == c) {
            pending_list[i] = pending_list[--pending_count];
            break;
        }
    c->pending = NO;
}

/* Writes out the waiting drawing of each context whose memory overlaps
 * bytes: an image made on that memory is about to be read. */
void GContextSyncBytes(const void *bytes, size_t length)
{
    if (!pending_count || !bytes || !main_thread())
        return;
    for (size_t i = 0; i < pending_count;) {
        GContext *c = pending_list[i];
        const uint8_t *a = c->data, *b = bytes;
        if (a < b + length && b < a + c->bpr * c->height) {
            GContextSync(c);
            forget_pending(c);
        } else {
            i++;
        }
    }
}

#define CTX ((GContext *)c)
#define CR (CTX->cr)

void *CGBitmapContextGetData(CGContextRef c)
{
    if (!c)
        return NULL;
    GContextSync(CTX);   /* the caller is about to read or write the pixels */
    return CTX->data;
}
size_t CGBitmapContextGetWidth(CGContextRef c) { return c ? CTX->width : 0; }
size_t CGBitmapContextGetHeight(CGContextRef c) { return c ? CTX->height : 0; }
size_t CGBitmapContextGetBitsPerComponent(CGContextRef c) { return c ? CTX->bpc : 0; }
size_t CGBitmapContextGetBitsPerPixel(CGContextRef c) { return c ? CTX->bpp : 0; }
size_t CGBitmapContextGetBytesPerRow(CGContextRef c) { return c ? CTX->bpr : 0; }
CGColorSpaceRef CGBitmapContextGetColorSpace(CGContextRef c) { return c ? (CGColorSpaceRef)CTX->space : NULL; }
CGImageAlphaInfo CGBitmapContextGetAlphaInfo(CGContextRef c)
{
    return c ? (CGImageAlphaInfo)(CTX->info & kCGBitmapAlphaInfoMask) : kCGImageAlphaNone;
}
CGBitmapInfo CGBitmapContextGetBitmapInfo(CGContextRef c) { return c ? (CGBitmapInfo)CTX->info : 0; }

CGImageRef CGBitmapContextCreateImage(CGContextRef c)
{
    if (!c || !CTX->data)
        return NULL;
    GContextSync(CTX);
    CFDataRef copy = (CFDataRef)[[NSData alloc] initWithBytes:CTX->data length:CTX->bpr * CTX->height];
    CGDataProviderRef p = CGDataProviderCreateWithCFData(copy);
    CFRelease(copy);
    CGImageRef im = CGImageCreate(CTX->width, CTX->height, CTX->bpc, CTX->bpp, CTX->bpr, (CGColorSpaceRef)CTX->space,
                                  CTX->info, p, NULL, true, kCGRenderingIntentDefault);
    CGDataProviderRelease(p);
    return im;
}

CGContextRef CGContextRetain(CGContextRef c) { return (CGContextRef)[OBJ(c) retain]; }
void CGContextRelease(CGContextRef c) { [OBJ(c) release]; }
CFTypeID CGContextGetTypeID(void) { return (CFTypeID)[GContext class]; }
void CGContextFlush(CGContextRef c) { NO_CONTEXT(c); GContextSync(CTX); }
void CGContextSynchronize(CGContextRef c) { NO_CONTEXT(c); }

/* ---- graphics state ------------------------------------------------------------------ */

void CGContextSaveGState(CGContextRef c)
{
    NO_CONTEXT(c);
    if (CTX->depth + 1 == CTX->cap) {
        CTX->cap *= 2;
        CTX->states = realloc(CTX->states, CTX->cap * sizeof *CTX->states);
    }
    CTX->states[CTX->depth + 1] = CTX->states[CTX->depth];
    CTX->depth++;
    for (int i = 0; i < GSTATE(CTX)->clipMaskCount; i++)
        cairo_pattern_reference(GSTATE(CTX)->clipMasks[i]);
    cairo_save(CR);
}

static void drop_clip_masks(struct gstate *s)
{
    for (int i = 0; i < s->clipMaskCount; i++)
        cairo_pattern_destroy(s->clipMasks[i]);
    s->clipMaskCount = 0;
}

void CGContextRestoreGState(CGContextRef c)
{
    NO_CONTEXT(c);
    if (!CTX->depth)
        return;
    drop_clip_masks(GSTATE(CTX));
    CTX->depth--;
    cairo_restore(CR);
}

void GContextDropClipMasks(GContext *c)
{
    for (int i = 0; i <= c->depth; i++)
        drop_clip_masks(&c->states[i]);
}

/* Sets the whole transform from user space, as CGContextGetCTM reports it
 * (freemac 1.273, Firefox). */
void CGContextSetCTM(CGContextRef c, CGAffineTransform t)
{
    NO_CONTEXT(c);
    cairo_matrix_t m = GMatrix(t), out;
    cairo_matrix_multiply(&out, &m, &CTX->base);
    cairo_set_matrix(CR, &out);
}

/* The transform that CGContextGetCTM counts from: kept, with what is drawn
 * still going to the same place. */
void CGContextSetBaseCTM(CGContextRef c, CGAffineTransform t)
{
    NO_CONTEXT(c);
    CGAffineTransform now = CGContextGetCTM(c);
    cairo_matrix_t old = CTX->base, m = GMatrix(t), b;
    cairo_matrix_multiply(&b, &m, &old);
    CTX->base = b;
    CGContextSetCTM(c, CGAffineTransformConcat(now, CGAffineTransformInvert(t)));
}

void CGContextConcatCTM(CGContextRef c, CGAffineTransform t)
{
    NO_CONTEXT(c);
    cairo_matrix_t m = GMatrix(t);
    cairo_transform(CR, &m);
}

void CGContextScaleCTM(CGContextRef c, CGFloat sx, CGFloat sy)
{
    NO_CONTEXT(c);
    CGContextConcatCTM(c, CGAffineTransformMakeScale(sx, sy));
}

void CGContextTranslateCTM(CGContextRef c, CGFloat tx, CGFloat ty)
{
    NO_CONTEXT(c);
    CGContextConcatCTM(c, CGAffineTransformMakeTranslation(tx, ty));
}

void CGContextRotateCTM(CGContextRef c, CGFloat angle) { NO_CONTEXT(c); CGContextConcatCTM(c, CGAffineTransformMakeRotation(angle)); }

CGAffineTransform CGContextGetCTM(CGContextRef c)
{
    NO_CONTEXT(c, CGAffineTransformIdentity);
    cairo_matrix_t m, inv = CTX->base, out;
    cairo_get_matrix(CR, &m);
    cairo_matrix_invert(&inv);
    cairo_matrix_multiply(&out, &m, &inv);
    return GTransform(out);
}

CGAffineTransform CGContextGetUserSpaceToDeviceSpaceTransform(CGContextRef c) { NO_CONTEXT(c, CGAffineTransformIdentity); return CGContextGetCTM(c); }

CGPoint CGContextConvertPointToDeviceSpace(CGContextRef c, CGPoint p)
{
    NO_CONTEXT(c, p);
    return CGPointApplyAffineTransform(p, CGContextGetCTM(c));
}

CGPoint CGContextConvertPointToUserSpace(CGContextRef c, CGPoint p)
{
    NO_CONTEXT(c, p);
    return CGPointApplyAffineTransform(p, CGAffineTransformInvert(CGContextGetCTM(c)));
}

/* A size has no direction, so a flip in the transform doesn't make it
 * negative: GTK 3.22 divides its scale by the size of one point in device
 * space, and a negative height turned all of Synfig Studio's drawing upside
 * down, off the window (freemac 1.395). */
static CGSize unsigned_size(CGSize s) { return CGSizeMake(fabs(s.width), fabs(s.height)); }

CGSize CGContextConvertSizeToDeviceSpace(CGContextRef c, CGSize s)
{
    NO_CONTEXT(c, s);
    return unsigned_size(CGSizeApplyAffineTransform(s, CGContextGetCTM(c)));
}

CGSize CGContextConvertSizeToUserSpace(CGContextRef c, CGSize s)
{
    NO_CONTEXT(c, s);
    return unsigned_size(CGSizeApplyAffineTransform(s, CGAffineTransformInvert(CGContextGetCTM(c))));
}

CGRect CGContextConvertRectToDeviceSpace(CGContextRef c, CGRect r)
{
    NO_CONTEXT(c, r);
    return CGRectApplyAffineTransform(r, CGContextGetCTM(c));
}

CGRect CGContextConvertRectToUserSpace(CGContextRef c, CGRect r)
{
    NO_CONTEXT(c, r);
    return CGRectApplyAffineTransform(r, CGAffineTransformInvert(CGContextGetCTM(c)));
}

void CGContextSetLineWidth(CGContextRef c, CGFloat width) { NO_CONTEXT(c); cairo_set_line_width(CR, width); }
void CGContextSetLineCap(CGContextRef c, CGLineCap cap) { NO_CONTEXT(c); cairo_set_line_cap(CR, cap); }
void CGContextSetLineJoin(CGContextRef c, CGLineJoin join) { NO_CONTEXT(c); cairo_set_line_join(CR, join); }
void CGContextSetMiterLimit(CGContextRef c, CGFloat limit) { NO_CONTEXT(c); cairo_set_miter_limit(CR, limit); }
void CGContextSetFlatness(CGContextRef c, CGFloat flatness) { NO_CONTEXT(c); }

void CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat *lengths, size_t count)
{
    NO_CONTEXT(c);
    cairo_set_dash(CR, lengths, lengths ? (int)count : 0, phase);
}

void CGContextSetAlpha(CGContextRef c, CGFloat alpha) { NO_CONTEXT(c); GSTATE(CTX)->alpha = fmax(0, fmin(1, alpha)); }

void CGContextSetBlendMode(CGContextRef c, CGBlendMode mode)
{
    NO_CONTEXT(c);
    static const int ops[] = {
        [kCGBlendModeNormal] = CAIRO_OPERATOR_OVER,
        [kCGBlendModeMultiply] = CAIRO_OPERATOR_MULTIPLY,
        [kCGBlendModeScreen] = CAIRO_OPERATOR_SCREEN,
        [kCGBlendModeOverlay] = CAIRO_OPERATOR_OVERLAY,
        [kCGBlendModeDarken] = CAIRO_OPERATOR_DARKEN,
        [kCGBlendModeLighten] = CAIRO_OPERATOR_LIGHTEN,
        [kCGBlendModeColorDodge] = CAIRO_OPERATOR_COLOR_DODGE,
        [kCGBlendModeColorBurn] = CAIRO_OPERATOR_COLOR_BURN,
        [kCGBlendModeSoftLight] = CAIRO_OPERATOR_SOFT_LIGHT,
        [kCGBlendModeHardLight] = CAIRO_OPERATOR_HARD_LIGHT,
        [kCGBlendModeDifference] = CAIRO_OPERATOR_DIFFERENCE,
        [kCGBlendModeExclusion] = CAIRO_OPERATOR_EXCLUSION,
        [kCGBlendModeHue] = CAIRO_OPERATOR_HSL_HUE,
        [kCGBlendModeSaturation] = CAIRO_OPERATOR_HSL_SATURATION,
        [kCGBlendModeColor] = CAIRO_OPERATOR_HSL_COLOR,
        [kCGBlendModeLuminosity] = CAIRO_OPERATOR_HSL_LUMINOSITY,
        [kCGBlendModeClear] = CAIRO_OPERATOR_CLEAR,
        [kCGBlendModeCopy] = CAIRO_OPERATOR_SOURCE,
        [kCGBlendModeSourceIn] = CAIRO_OPERATOR_IN,
        [kCGBlendModeSourceOut] = CAIRO_OPERATOR_OUT,
        [kCGBlendModeSourceAtop] = CAIRO_OPERATOR_ATOP,
        [kCGBlendModeDestinationOver] = CAIRO_OPERATOR_DEST_OVER,
        [kCGBlendModeDestinationIn] = CAIRO_OPERATOR_DEST_IN,
        [kCGBlendModeDestinationOut] = CAIRO_OPERATOR_DEST_OUT,
        [kCGBlendModeDestinationAtop] = CAIRO_OPERATOR_DEST_ATOP,
        [kCGBlendModeXOR] = CAIRO_OPERATOR_XOR,
        [kCGBlendModePlusDarker] = CAIRO_OPERATOR_OVER,
        [kCGBlendModePlusLighter] = CAIRO_OPERATOR_ADD,
    };
    if ((unsigned)mode >= sizeof ops / sizeof ops[0])
        return;
    if (mode == kCGBlendModePlusDarker)
        GWarnOnce("the plus-darker blend mode");
    cairo_set_operator(CR, ops[mode]);
}

/* The compositing operations of NSCompositingOperation, which Qt 4 sets on
 * a context directly (freemac 1.361, Natron): each is the blend mode of the
 * same name (Highlight is drawn as SourceOver, as on a Mac now). */
void CGContextSetCompositeOperation(CGContextRef c, int op)
{
    static const CGBlendMode modes[] = {
        kCGBlendModeClear, kCGBlendModeCopy, kCGBlendModeNormal, kCGBlendModeSourceIn, kCGBlendModeSourceOut,
        kCGBlendModeSourceAtop, kCGBlendModeDestinationOver, kCGBlendModeDestinationIn, kCGBlendModeDestinationOut,
        kCGBlendModeDestinationAtop, kCGBlendModeXOR, kCGBlendModePlusDarker, kCGBlendModeNormal,
        kCGBlendModePlusLighter,
    };
    if (op >= 0 && (size_t)op < sizeof modes / sizeof modes[0])
        CGContextSetBlendMode(c, modes[op]);
}

static void update_antialias(GContext *c)
{
    cairo_set_antialias(c->cr, GSTATE(c)->antialias && c->allowsAntialias ? CAIRO_ANTIALIAS_DEFAULT
                                                                          : CAIRO_ANTIALIAS_NONE);
}

void CGContextSetShouldAntialias(CGContextRef c, bool should)
{
    NO_CONTEXT(c);
    GSTATE(CTX)->antialias = should;
    update_antialias(CTX);
}

void CGContextSetAllowsAntialiasing(CGContextRef c, bool allows)
{
    NO_CONTEXT(c);
    CTX->allowsAntialias = allows;
    update_antialias(CTX);
}

void CGContextSetShouldSmoothFonts(CGContextRef c, bool should) { NO_CONTEXT(c); }

/* Whether the user turned font smoothing off for the whole system: a
 * private call that Chromium declares in its own open source and asks
 * before it draws text (freemac 1.266, Obsidian). freemac smooths fonts. */
bool CGFontRenderingGetFontSmoothingDisabled(void) { return false; }
void CGContextSetAllowsFontSmoothing(CGContextRef c, bool allows) { NO_CONTEXT(c); }
/* Cairo's Quartz backend asks this before it draws text (freemac 1.342) */
bool CGContextGetAllowsFontSmoothing(CGContextRef c) { return c != NULL; }
/* A context's font smoothing style, which programs such as MacVim set to a
 * lighter one while they draw text and set back after (freemac 1.NEXT).
 * freemac smooths fonts one way, so the style is kept and changes nothing. */
static char smoothing_key;
int CGContextGetFontSmoothingStyle(CGContextRef c)
{
    NO_CONTEXT(c, 0);
    return c ? [objc_getAssociatedObject((id)c, &smoothing_key) intValue] : 0;
}
void CGContextSetFontSmoothingStyle(CGContextRef c, int style)
{
    NO_CONTEXT(c);
    if (c)
        objc_setAssociatedObject((id)c, &smoothing_key, @(style), OBJC_ASSOCIATION_RETAIN);
}
void CGContextSetShouldSubpixelPositionFonts(CGContextRef c, bool should) { NO_CONTEXT(c); }
void CGContextSetAllowsFontSubpixelPositioning(CGContextRef c, bool allows) { NO_CONTEXT(c); }
/* Whether glyphs are drawn at whole fractions of a pixel only; Cairo places
 * them where they are asked to go (freemac 1.266, Obsidian). */
void CGContextSetShouldSubpixelQuantizeFonts(CGContextRef c, bool should) { NO_CONTEXT(c); }
void CGContextSetAllowsFontSubpixelQuantization(CGContextRef c, bool allows) { NO_CONTEXT(c); }

void CGContextSetInterpolationQuality(CGContextRef c, CGInterpolationQuality q) { NO_CONTEXT(c); GSTATE(CTX)->interpolation = q; }
CGInterpolationQuality CGContextGetInterpolationQuality(CGContextRef c) { NO_CONTEXT(c, kCGInterpolationDefault); return GSTATE(CTX)->interpolation; }

/* ---- shadows ---------------------------------------------------------------------------
 * A shadow is set in base space (its offset isn't changed by the current
 * transform, and a positive height moves it up) and is kept with the rest of
 * the graphics state. While one is set, each drawing call draws into a
 * group of its own; the group's coverage, moved by the offset and blurred,
 * is painted in the shadow's colour, then the group itself on top, and the
 * two go onto the context together with the blend mode in force. The blur
 * is close to a Gaussian whose standard deviation is half the blur value
 * (three box blurs). Groups that aren't images (a PDF being printed) are
 * painted without their shadow. */

void CGContextSetShadowWithColor(CGContextRef c, CGSize offset, CGFloat blur, CGColorRef color)
{
    NO_CONTEXT(c);
    struct gstate *s = GSTATE(CTX);
    s->shadowOffset = offset;
    s->shadowBlur = blur > 0 ? blur : 0;
    if (color)
        memcpy(s->shadowColor, ((GColor *)color)->rgba, sizeof s->shadowColor);
    else
        memset(s->shadowColor, 0, sizeof s->shadowColor);   /* NULL turns shadows off */
}

/* black at a third, as Apple documents */
void CGContextSetShadow(CGContextRef c, CGSize offset, CGFloat blur)
{
    NO_CONTEXT(c);
    GColor *black = GColorNew(GSpaceRGB(), (CGFloat[]){0, 0, 0, 1.0 / 3});
    CGContextSetShadowWithColor(c, offset, blur, (CGColorRef)black);
    [black release];
}

/* The sizes of three box blurs that together come close to a Gaussian of
 * standard deviation sigma (each an odd width). */
static void box_sizes(double sigma, int sizes[3])
{
    double ideal = sqrt(12 * sigma * sigma / 3 + 1);
    int wl = (int)floor(ideal);
    if (wl % 2 == 0)
        wl--;
    int wu = wl + 2;
    double m = (12 * sigma * sigma - 3 * wl * wl - 12 * wl - 9) / (-4.0 * wl - 4);
    int mm = (int)lround(m);
    for (int i = 0; i < 3; i++)
        sizes[i] = i < mm ? wl : wu;
}

/* One box blur of radius r along n values spaced step apart, from src to dst. */
static void box_pass(const float *src, float *dst, int n, int step, int r)
{
    double sum = 0, w = 2 * r + 1;
    for (int i = 0; i < r && i < n; i++)
        sum += src[i * step];
    for (int i = 0; i < n; i++) {
        if (i + r < n)
            sum += src[(i + r) * step];
        if (i - r - 1 >= 0)
            sum -= src[(i - r - 1) * step];
        dst[i * step] = (float)(sum / w);
    }
}

/* The shadow's coverage for a group's pixels: an alpha-only image of the
 * group's size and place, or NULL when nothing in the group casts one. */
static cairo_surface_t *shadow_mask(GContext *c, cairo_surface_t *group, const struct gstate *s)
{
    cairo_surface_flush(group);
    int w = cairo_image_surface_get_width(group), h = cairo_image_surface_get_height(group);
    int format = cairo_image_surface_get_format(group);
    if (w <= 0 || h <= 0 || (format != CAIRO_FORMAT_ARGB32 && format != CAIRO_FORMAT_A8))
        return NULL;
    const uint8_t *px = cairo_image_surface_get_data(group);
    int stride = cairo_image_surface_get_stride(group);
#define ALPHA(x, y) (format == CAIRO_FORMAT_A8 ? px[(y) * stride + (x)] : ((const uint32_t *)(px + (y) * stride))[x] >> 24)
    int x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++)
            if (ALPHA(x, y)) {
                if (x < x0) x0 = x;
                if (x > x1) x1 = x;
                if (y < y0) y0 = y;
                if (y > y1) y1 = y;
            }
    if (x1 < 0)
        return NULL;
    double sx = 1, sy = 1;
    cairo_surface_get_device_scale(group, &sx, &sy);
    /* the offset from base space to Cairo's device space, then to pixels */
    double dx = (c->base.xx * s->shadowOffset.width + c->base.xy * s->shadowOffset.height) * sx;
    double dy = (c->base.yx * s->shadowOffset.width + c->base.yy * s->shadowOffset.height) * sy;
    int ox = (int)lround(dx), oy = (int)lround(dy);
    int sizes[3] = {1, 1, 1};
    int reach = 0;
    double sigma = s->shadowBlur / 2 * fmax(sx, sy);
    if (sigma > 0.2) {
        box_sizes(sigma, sizes);
        for (int i = 0; i < 3; i++)
            reach += (sizes[i] - 1) / 2;
    }
    int tx0 = x0 + ox - reach, tx1 = x1 + ox + reach + 1, ty0 = y0 + oy - reach, ty1 = y1 + oy + reach + 1;
    if (tx0 < 0) tx0 = 0;
    if (ty0 < 0) ty0 = 0;
    if (tx1 > w) tx1 = w;
    if (ty1 > h) ty1 = h;
    if (tx1 <= tx0 || ty1 <= ty0)
        return NULL;
    /* the coverage, moved, over the part of the mask it can reach, with
     * room around it for the blur to spread into */
    int bw = tx1 - tx0 + 2 * reach, bh = ty1 - ty0 + 2 * reach;
    int bx0 = tx0 - reach, by0 = ty0 - reach;
    float *a = calloc((size_t)bw * bh, sizeof *a), *t = calloc((size_t)bw * bh, sizeof *t);
    for (int j = 0; j < bh; j++)
        for (int i = 0; i < bw; i++) {
            int gx = bx0 + i - ox, gy = by0 + j - oy;
            if (gx >= 0 && gx < w && gy >= 0 && gy < h)
                a[j * bw + i] = ALPHA(gx, gy) / 255.0f;
        }
#undef ALPHA
    if (reach) {
        for (int p = 0; p < 3; p++) {
            int r = (sizes[p] - 1) / 2;
            for (int j = 0; j < bh; j++)
                box_pass(a + j * bw, t + j * bw, bw, 1, r);
            for (int i = 0; i < bw; i++)
                box_pass(t + i, a + i, bh, bw, r);
        }
    }
    cairo_surface_t *mask = cairo_image_surface_create(CAIRO_FORMAT_A8, w, h);
    uint8_t *m = cairo_image_surface_get_data(mask);
    int mstride = cairo_image_surface_get_stride(mask);
    for (int y = ty0; y < ty1; y++)
        for (int x = tx0; x < tx1; x++) {
            float v = a[(y - by0) * bw + (x - bx0)];
            m[y * mstride + x] = (uint8_t)lrintf(fminf(fmaxf(v, 0), 1) * 255);
        }
    free(a);
    free(t);
    cairo_surface_mark_dirty(mask);
    double gox = 0, goy = 0;
    cairo_surface_get_device_offset(group, &gox, &goy);
    cairo_surface_set_device_scale(mask, sx, sy);
    cairo_surface_set_device_offset(mask, gox, goy);
    return mask;
}

/* Paints a group (a pattern made by cairo_pop_group) with shadow s under it,
 * both at alpha. */
static void paint_with_shadow(GContext *c, cairo_pattern_t *shape, const struct gstate *s, double alpha)
{
    cairo_t *cr = c->cr;
    cairo_surface_t *group = NULL;
    cairo_surface_t *mask = NULL;
    if (cairo_pattern_get_surface(shape, &group) == 0 && group &&
        cairo_surface_get_type(group) == CAIRO_SURFACE_TYPE_IMAGE)
        mask = shadow_mask(c, group, s);
    cairo_push_group(cr);
    cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
    if (mask) {
        cairo_pattern_t *mp = cairo_pattern_create_for_surface(mask);
        cairo_matrix_t m;
        cairo_pattern_get_matrix(shape, &m);
        cairo_pattern_set_matrix(mp, &m);
        cairo_set_source_rgba(cr, s->shadowColor[0], s->shadowColor[1], s->shadowColor[2], s->shadowColor[3] * alpha);
        cairo_mask(cr, mp);
        cairo_pattern_destroy(mp);
        cairo_surface_destroy(mask);
    }
    if (s->shadowOnly) {
        /* a focus ring: the shadow outside the shape, none under it */
        cairo_set_operator(cr, CAIRO_OPERATOR_DEST_OUT);
        cairo_set_source(cr, shape);
        cairo_paint(cr);
    } else if (!c->shadowOnly) {
        cairo_set_source(cr, shape);
        cairo_paint_with_alpha(cr, alpha);
    }
    cairo_pop_group_to_source(cr);
    cairo_paint(cr);
}

void GContextSetShadowOnly(CGContextRef c, BOOL only) { GSTATE(CTX)->shadowOnly = only; }
void GContextSetDrawsShadowsOnly(CGContextRef c, BOOL only) { CTX->shadowOnly = only; }

BOOL GContextBeginShadow(GContext *c)
{
    if (GSTATE(c)->shadowColor[3] <= 0 && !c->shadowOnly && !GSTATE(c)->shadowOnly && !GSTATE(c)->clipMaskCount)
        return NO;
    /* the path is carried into the group by hand, in user space */
    cairo_path_t *path = cairo_copy_path(c->cr);
    cairo_push_group(c->cr);
    cairo_set_operator(c->cr, CAIRO_OPERATOR_OVER);
    cairo_new_path(c->cr);
    if (path) {
        cairo_append_path(c->cr, path);
        cairo_path_destroy(path);
    }
    return YES;
}

void GContextEndShadow(GContext *c, BOOL began)
{
    if (!began)
        return;
    cairo_path_t *path = cairo_copy_path(c->cr);
    cairo_pattern_t *shape = cairo_pop_group(c->cr);
    int masks = GSTATE(c)->clipMaskCount;
    if (masks)
        cairo_push_group(c->cr);   /* what would be painted, then painted through the masks */
    if (GSTATE(c)->shadowColor[3] > 0)
        paint_with_shadow(c, shape, GSTATE(c), 1);
    else if (!c->shadowOnly && !GSTATE(c)->shadowOnly) {
        cairo_set_source(c->cr, shape);
        cairo_paint(c->cr);
    }
    cairo_pattern_destroy(shape);
    if (masks) {
        cairo_pattern_t *out = cairo_pop_group(c->cr);
        for (int i = 0; i < masks; i++) {
            BOOL last = i == masks - 1;
            if (!last)
                cairo_push_group(c->cr);
            cairo_set_source(c->cr, out);   /* locked to the user space in force */
            cairo_save(c->cr);
            cairo_identity_matrix(c->cr);   /* the masks are in device space */
            cairo_mask(c->cr, GSTATE(c)->clipMasks[i]);
            cairo_restore(c->cr);
            cairo_pattern_destroy(out);
            out = last ? NULL : cairo_pop_group(c->cr);
        }
    }
    cairo_new_path(c->cr);
    if (path) {
        cairo_append_path(c->cr, path);
        cairo_path_destroy(path);
    }
}

/* Transparency layers: what is drawn between the two calls is gathered on
 * its own (a Cairo group, which saves Cairo's state too) and composited as
 * one picture at the alpha in force when the layer began. Inside the layer
 * the alpha starts again at 1. */
void CGContextBeginTransparencyLayerWithRect(CGContextRef c, CGRect rect, CFDictionaryRef auxiliaryInfo)
{
    NO_CONTEXT(c);
    CGContextSaveGState(c);
    GSTATE(CTX)->alpha = 1;
    memset(GSTATE(CTX)->shadowColor, 0, sizeof GSTATE(CTX)->shadowColor);   /* the layer casts it, as a whole */
    cairo_push_group(CR);
}

void CGContextBeginTransparencyLayer(CGContextRef c, CFDictionaryRef auxiliaryInfo)
{
    NO_CONTEXT(c);
    CGContextBeginTransparencyLayerWithRect(c, CGRectInfinite, auxiliaryInfo);
}

void CGContextEndTransparencyLayer(CGContextRef c)
{
    NO_CONTEXT(c);
    if (!CTX->depth)
        return;
    const struct gstate *outer = &CTX->states[CTX->depth - 1];
    double alpha = outer->alpha;
    GContextWillDraw(CTX);
    if (outer->shadowColor[3] > 0) {
        cairo_pattern_t *layer = cairo_pop_group(CR);
        paint_with_shadow(CTX, layer, outer, alpha);
        cairo_pattern_destroy(layer);
    } else {
        cairo_pop_group_to_source(CR);
        cairo_paint_with_alpha(CR, alpha);
    }
    GContextDidDraw(CTX);
    CGContextRestoreGState(c);
}

/* Ferry's own: ends a transparency layer, as CGContextEndTransparencyLayer
 * does, with the layer's pixels first put through a colour matrix (four
 * rows of five: red, green, blue and alpha made from the pixel's own and
 * a constant, on colours not multiplied by alpha, as SVG's feColorMatrix)
 * and then blurred, blur being the Gaussian's deviation in points. NULL
 * leaves the colours as they are. AppKit draws a view filtered this way:
 * SwiftUI's grayscale, saturation, brightness, contrast, colorMultiply,
 * hueRotation, colorInvert and blur (freemac 1.425). */
void FerryContextEndTransparencyLayerFiltered(CGContextRef c, const double *matrix, double blur)
{
    NO_CONTEXT(c);
    if (!CTX->depth)
        return;
    const struct gstate *outer = &CTX->states[CTX->depth - 1];
    double alpha = outer->alpha;
    GContextWillDraw(CTX);
    cairo_pattern_t *layer = cairo_pop_group(CR);
    cairo_surface_t *group = NULL;
    if (cairo_pattern_get_surface(layer, &group) == 0 && group &&
        cairo_surface_get_type(group) == CAIRO_SURFACE_TYPE_IMAGE &&
        cairo_image_surface_get_format(group) == CAIRO_FORMAT_ARGB32) {
        cairo_surface_flush(group);
        int w = cairo_image_surface_get_width(group), h = cairo_image_surface_get_height(group);
        int stride = cairo_image_surface_get_stride(group);
        unsigned char *px = cairo_image_surface_get_data(group);
        if (px && matrix)
            for (int y = 0; y < h; y++) {
                uint32_t *row = (uint32_t *)(px + (size_t)y * stride);
                for (int x = 0; x < w; x++) {
                    uint32_t v = row[x];
                    double a = (v >> 24) / 255.0;
                    double k[4] = {0, 0, 0, a};
                    if (a > 0) {
                        k[0] = ((v >> 16) & 255) / 255.0 / a;
                        k[1] = ((v >> 8) & 255) / 255.0 / a;
                        k[2] = (v & 255) / 255.0 / a;
                    }
                    double o[4];
                    for (int i = 0; i < 4; i++) {
                        const double *m = matrix + i * 5;
                        double t = m[0] * k[0] + m[1] * k[1] + m[2] * k[2] + m[3] * k[3] + m[4];
                        o[i] = t < 0 ? 0 : t > 1 ? 1 : t;
                    }
                    row[x] = (uint32_t)lrint(o[3] * 255) << 24 | (uint32_t)lrint(o[0] * o[3] * 255) << 16 |
                             (uint32_t)lrint(o[1] * o[3] * 255) << 8 | (uint32_t)lrint(o[2] * o[3] * 255);
                }
            }
        double sx = 1, sy = 1;
        cairo_surface_get_device_scale(group, &sx, &sy);
        cairo_matrix_t ctm;
        cairo_get_matrix(CR, &ctm);
        double sigma = blur * sqrt(fabs(ctm.xx * ctm.yy - ctm.xy * ctm.yx)) * fmax(sx, sy);
        if (px && sigma > 0.2 && w > 0 && h > 0) {
            int sizes[3];
            box_sizes(sigma, sizes);
            float *a = malloc((size_t)w * h * sizeof *a), *t = malloc((size_t)w * h * sizeof *t);
            for (int ch = 0; ch < 4 && a && t; ch++) {
                int shift = ch * 8;
                for (int y = 0; y < h; y++) {
                    const uint32_t *row = (const uint32_t *)(px + (size_t)y * stride);
                    for (int x = 0; x < w; x++)
                        a[(size_t)y * w + x] = (row[x] >> shift) & 255;
                }
                for (int p = 0; p < 3; p++) {
                    int r = (sizes[p] - 1) / 2;
                    for (int y = 0; y < h; y++)
                        box_pass(a + (size_t)y * w, t + (size_t)y * w, w, 1, r);
                    for (int x = 0; x < w; x++)
                        box_pass(t + x, a + x, h, w, r);
                }
                for (int y = 0; y < h; y++) {
                    uint32_t *row = (uint32_t *)(px + (size_t)y * stride);
                    for (int x = 0; x < w; x++) {
                        float f = a[(size_t)y * w + x];
                        uint32_t b = f <= 0 ? 0 : f >= 255 ? 255 : (uint32_t)lrintf(f);
                        row[x] = (row[x] & ~(255u << shift)) | b << shift;
                    }
                }
            }
            free(a);
            free(t);
        }
        cairo_surface_mark_dirty(group);
    }
    if (outer->shadowColor[3] > 0) {
        paint_with_shadow(CTX, layer, outer, alpha);
    } else {
        cairo_set_source(CR, layer);
        cairo_paint_with_alpha(CR, alpha);
    }
    cairo_pattern_destroy(layer);
    GContextDidDraw(CTX);
    CGContextRestoreGState(c);
}

/* ---- colours ------------------------------------------------------------------------- */

void GContextSetSource(GContext *c, const double rgba[4])
{
    cairo_set_source_rgba(c->cr, rgba[0], rgba[1], rgba[2], rgba[3] * GSTATE(c)->alpha);
}

static void set_color(double out[4], GColor *color)
{
    if (color)
        memcpy(out, color->rgba, 4 * sizeof(double));
}

void CGContextSetFillColorWithColor(CGContextRef c, CGColorRef color)
{
    NO_CONTEXT(c);
    set_color(GSTATE(CTX)->fill, (GColor *)color);
    if (color)
        GSTATE(CTX)->fillSpace = ((GColor *)color)->space;
}

void CGContextSetStrokeColorWithColor(CGContextRef c, CGColorRef color)
{
    NO_CONTEXT(c);
    set_color(GSTATE(CTX)->stroke, (GColor *)color);
    if (color)
        GSTATE(CTX)->strokeSpace = ((GColor *)color)->space;
}

static void set_components(double out[4], GColorSpace *space, const CGFloat *k)
{
    GColor *color = GColorNew(space ? space : GSpaceRGB(), k);
    set_color(out, color);
    [color release];
}

void CGContextSetFillColorSpace(CGContextRef c, CGColorSpaceRef space)
{
    NO_CONTEXT(c);
    GSTATE(CTX)->fillSpace = (GColorSpace *)space;
    CGFloat k[5] = {0, 0, 0, 0, 0};
    k[((GColorSpace *)space)->ncomp] = 1;
    set_components(GSTATE(CTX)->fill, (GColorSpace *)space, k);
}

void CGContextSetStrokeColorSpace(CGContextRef c, CGColorSpaceRef space)
{
    NO_CONTEXT(c);
    GSTATE(CTX)->strokeSpace = (GColorSpace *)space;
    CGFloat k[5] = {0, 0, 0, 0, 0};
    k[((GColorSpace *)space)->ncomp] = 1;
    set_components(GSTATE(CTX)->stroke, (GColorSpace *)space, k);
}

void CGContextSetFillColor(CGContextRef c, const CGFloat *k) { NO_CONTEXT(c); set_components(GSTATE(CTX)->fill, GSTATE(CTX)->fillSpace, k); }
void CGContextSetStrokeColor(CGContextRef c, const CGFloat *k)
{
    NO_CONTEXT(c);
    set_components(GSTATE(CTX)->stroke, GSTATE(CTX)->strokeSpace, k);
}

void CGContextSetGrayFillColor(CGContextRef c, CGFloat gray, CGFloat alpha)
{
    NO_CONTEXT(c);
    CGContextSetRGBFillColor(c, gray, gray, gray, alpha);
}

void CGContextSetGrayStrokeColor(CGContextRef c, CGFloat gray, CGFloat alpha)
{
    NO_CONTEXT(c);
    CGContextSetRGBStrokeColor(c, gray, gray, gray, alpha);
}

void CGContextSetRGBFillColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
    NO_CONTEXT(c);
    set_components(GSTATE(CTX)->fill, GSpaceRGB(), (CGFloat[]){r, g, b, a});
}

void CGContextSetRGBStrokeColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
    NO_CONTEXT(c);
    set_components(GSTATE(CTX)->stroke, GSpaceRGB(), (CGFloat[]){r, g, b, a});
}

void CGContextSetCMYKFillColor(CGContextRef c, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a)
{
    NO_CONTEXT(c);
    set_components(GSTATE(CTX)->fill, GSpaceCMYK(), (CGFloat[]){cy, m, y, k, a});
}

void CGContextSetCMYKStrokeColor(CGContextRef c, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a)
{
    NO_CONTEXT(c);
    set_components(GSTATE(CTX)->stroke, GSpaceCMYK(), (CGFloat[]){cy, m, y, k, a});
}

/* ---- the current path ------------------------------------------------------------------ */

static void cr_move(void *i, CGPoint p) { cairo_move_to(i, p.x, p.y); }
static void cr_line(void *i, CGPoint p) { cairo_line_to(i, p.x, p.y); }
static void cr_curve(void *i, CGPoint a, CGPoint b, CGPoint p) { cairo_curve_to(i, a.x, a.y, b.x, b.y, p.x, p.y); }
static void cr_close(void *i) { cairo_close_path(i); }
static BOOL cr_current(void *i, CGPoint *p)
{
    if (!cairo_has_current_point(i))
        return NO;
    cairo_get_current_point(i, &p->x, &p->y);
    return YES;
}

#define CR_SINK(name, c) struct gsink name = {cr_move, cr_line, cr_curve, cr_close, cr_current, (c)->cr}

void CGContextBeginPath(CGContextRef c) { NO_CONTEXT(c); cairo_new_path(CR); }
void CGContextMoveToPoint(CGContextRef c, CGFloat x, CGFloat y) { NO_CONTEXT(c); cairo_move_to(CR, x, y); }
void CGContextAddLineToPoint(CGContextRef c, CGFloat x, CGFloat y) { NO_CONTEXT(c); cairo_line_to(CR, x, y); }
void CGContextAddCurveToPoint(CGContextRef c, CGFloat c1x, CGFloat c1y, CGFloat c2x, CGFloat c2y, CGFloat x, CGFloat y)
{
    NO_CONTEXT(c);
    cairo_curve_to(CR, c1x, c1y, c2x, c2y, x, y);
}

void CGContextAddQuadCurveToPoint(CGContextRef c, CGFloat cpx, CGFloat cpy, CGFloat x, CGFloat y)
{
    NO_CONTEXT(c);
    CR_SINK(s, CTX);
    GSinkQuad(&s, CGPointMake(cpx, cpy), CGPointMake(x, y));
}

void CGContextClosePath(CGContextRef c) { NO_CONTEXT(c); cairo_close_path(CR); }

void CGContextAddRect(CGContextRef c, CGRect rect)
{
    NO_CONTEXT(c);
    CR_SINK(s, CTX);
    GSinkRect(&s, rect);
}

void CGContextAddRects(CGContextRef c, const CGRect *rects, size_t count)
{
    NO_CONTEXT(c);
    for (size_t i = 0; i < count; i++)
        CGContextAddRect(c, rects[i]);
}

void CGContextAddLines(CGContextRef c, const CGPoint *points, size_t count)
{
    NO_CONTEXT(c);
    for (size_t i = 0; i < count; i++)
        (i ? cairo_line_to : cairo_move_to)(CR, points[i].x, points[i].y);
}

void CGContextAddEllipseInRect(CGContextRef c, CGRect rect)
{
    NO_CONTEXT(c);
    CR_SINK(s, CTX);
    GSinkEllipse(&s, rect);
}

void CGContextAddArc(CGContextRef c, CGFloat x, CGFloat y, CGFloat radius, CGFloat startAngle, CGFloat endAngle,
                     int clockwise)
{
    NO_CONTEXT(c);
    CR_SINK(s, CTX);
    GSinkArc(&s, x, y, radius, startAngle, endAngle, clockwise != 0);
}

void CGContextAddArcToPoint(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat radius)
{
    NO_CONTEXT(c);
    CR_SINK(s, CTX);
    GSinkArcToPoint(&s, x1, y1, x2, y2, radius);
}

void CGContextAddPath(CGContextRef c, CGPathRef path)
{
    NO_CONTEXT(c);
    if (path)
        GPathToCairo((GPath *)path, CR);
}

bool CGContextIsPathEmpty(CGContextRef c)
{
    NO_CONTEXT(c, false);
    cairo_path_t *p = cairo_copy_path(CR);
    bool empty = !p || p->num_data == 0;
    if (p)
        cairo_path_destroy(p);
    return empty;
}

CGPoint CGContextGetPathCurrentPoint(CGContextRef c)
{
    NO_CONTEXT(c, CGPointZero);
    CGPoint p = CGPointZero;
    if (cairo_has_current_point(CR))
        cairo_get_current_point(CR, &p.x, &p.y);
    return p;
}

CGRect CGContextGetPathBoundingBox(CGContextRef c)
{
    NO_CONTEXT(c, CGRectNull);
    if (CGContextIsPathEmpty(c))
        return CGRectNull;
    double x0, y0, x1, y1;
    cairo_path_extents(CR, &x0, &y0, &x1, &y1);
    return CGRectMake(x0, y0, x1 - x0, y1 - y0);
}

CGPathRef CGContextCopyPath(CGContextRef c) { NO_CONTEXT(c, NULL); return (CGPathRef)GPathFromCairo(CR); }

/* The outline a stroke of the current path would paint, as a path to fill
 * (freemac 1.NEXT). Cairo can't give a stroke's outline, so the path is
 * flattened and each segment becomes a rectangle as wide as the line, with a
 * disc at every joint for a round join and square-cut ends; filled with the
 * nonzero rule they cover what the stroke covers. Dashes aren't followed. */
static void add_quad(cairo_t *cr, double x0, double y0, double x1, double y1, double half)
{
    double dx = x1 - x0, dy = y1 - y0, len = hypot(dx, dy);
    if (len <= 0)
        return;
    double nx = -dy / len * half, ny = dx / len * half;
    cairo_move_to(cr, x0 + nx, y0 + ny);
    cairo_line_to(cr, x0 - nx, y0 - ny);
    cairo_line_to(cr, x1 - nx, y1 - ny);
    cairo_line_to(cr, x1 + nx, y1 + ny);
    cairo_close_path(cr);
}

static void add_disc(cairo_t *cr, double x, double y, double half)
{
    cairo_new_sub_path(cr);
    cairo_arc(cr, x, y, half, 0, 2 * M_PI);
    cairo_close_path(cr);
}

void CGContextReplacePathWithStrokedPath(CGContextRef c)
{
    NO_CONTEXT(c);
    double half = cairo_get_line_width(CR) / 2;
    cairo_path_t *flat = cairo_copy_path_flat(CR);
    cairo_new_path(CR);
    if (!flat || half <= 0) {
        if (flat)
            cairo_path_destroy(flat);
        return;
    }
    double sx = 0, sy = 0, px = 0, py = 0;
    BOOL have = NO;
    int segs = 0;
    for (int i = 0; i < flat->num_data; i += flat->data[i].header.length) {
        cairo_path_data_t *d = &flat->data[i];
        switch (d->header.type) {
        case CAIRO_PATH_MOVE_TO:
            sx = px = d[1].point.x;
            sy = py = d[1].point.y;
            have = YES;
            segs = 0;
            break;
        case CAIRO_PATH_LINE_TO:
            if (have) {
                if (segs++)   /* a joint between two segments; the ends are butt */
                    add_disc(CR, px, py, half);
                add_quad(CR, px, py, d[1].point.x, d[1].point.y, half);
            }
            px = d[1].point.x;
            py = d[1].point.y;
            have = YES;
            break;
        case CAIRO_PATH_CLOSE_PATH:
            if (have && segs) {
                add_disc(CR, px, py, half);
                add_quad(CR, px, py, sx, sy, half);
                add_disc(CR, sx, sy, half);
            }
            segs = 0;
            px = sx;
            py = sy;
            break;
        default:
            break;
        }
    }
    cairo_path_destroy(flat);
}

/* Patterns aren't drawn by Ferry's contexts, so where one starts doesn't matter
 * (freemac 1.NEXT). */
void CGContextSetPatternPhase(CGContextRef c, CGSize phase) { NO_CONTEXT(c); }

bool CGContextPathContainsPoint(CGContextRef c, CGPoint p, CGPathDrawingMode mode)
{
    NO_CONTEXT(c, false);
    if (mode == kCGPathStroke)
        return cairo_in_stroke(CR, p.x, p.y);
    cairo_set_fill_rule(CR, mode == kCGPathEOFill || mode == kCGPathEOFillStroke ? CAIRO_FILL_RULE_EVEN_ODD
                                                                                  : CAIRO_FILL_RULE_WINDING);
    bool in = cairo_in_fill(CR, p.x, p.y);
    if (!in && mode != kCGPathFill && mode != kCGPathEOFill)
        in = cairo_in_stroke(CR, p.x, p.y);
    return in;
}

/* ---- painting ------------------------------------------------------------------------ */

void CGContextDrawPath(CGContextRef c, CGPathDrawingMode mode)
{
    NO_CONTEXT(c);
    GContextWillDraw(CTX);
    BOOL shadowed = GContextBeginShadow(CTX);
    BOOL fill = mode != kCGPathStroke, stroke = mode == kCGPathStroke || mode == kCGPathFillStroke ||
                                                mode == kCGPathEOFillStroke;
    if (fill) {
        cairo_set_fill_rule(CR, mode == kCGPathEOFill || mode == kCGPathEOFillStroke ? CAIRO_FILL_RULE_EVEN_ODD
                                                                                      : CAIRO_FILL_RULE_WINDING);
        GContextSetSource(CTX, GSTATE(CTX)->fill);
        (stroke ? cairo_fill_preserve : cairo_fill)(CR);
    }
    if (stroke) {
        GContextSetSource(CTX, GSTATE(CTX)->stroke);
        cairo_stroke(CR);
    }
    GContextEndShadow(CTX, shadowed);
    GContextDidDraw(CTX);
}

void CGContextFillPath(CGContextRef c) { NO_CONTEXT(c); CGContextDrawPath(c, kCGPathFill); }
void CGContextEOFillPath(CGContextRef c) { NO_CONTEXT(c); CGContextDrawPath(c, kCGPathEOFill); }
void CGContextStrokePath(CGContextRef c) { NO_CONTEXT(c); CGContextDrawPath(c, kCGPathStroke); }

/* Runs body with an empty path and puts the caller's path back afterwards, for
 * the calls that draw a shape of their own (CGContextFillRect and friends). */
static void with_own_path(GContext *c, void (^body)(void))
{
    cairo_path_t *saved = cairo_copy_path(c->cr);
    cairo_new_path(c->cr);
    body();
    cairo_new_path(c->cr);
    if (saved) {
        cairo_append_path(c->cr, saved);
        cairo_path_destroy(saved);
    }
}

void CGContextFillRects(CGContextRef c, const CGRect *rects, size_t count)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        CGContextAddRects(c, rects, count);
        CGContextDrawPath(c, kCGPathFill);
    });
}

void CGContextFillRect(CGContextRef c, CGRect rect) { NO_CONTEXT(c); CGContextFillRects(c, &rect, 1); }

void CGContextStrokeRect(CGContextRef c, CGRect rect)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        CGContextAddRect(c, rect);
        CGContextDrawPath(c, kCGPathStroke);
    });
}

void CGContextStrokeRectWithWidth(CGContextRef c, CGRect rect, CGFloat width)
{
    NO_CONTEXT(c);
    cairo_save(CR);
    cairo_set_line_width(CR, width);
    CGContextStrokeRect(c, rect);
    cairo_restore(CR);
}

void CGContextClearRect(CGContextRef c, CGRect rect)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        GContextWillDraw(CTX);
        cairo_save(CR);
        cairo_set_operator(CR, CAIRO_OPERATOR_CLEAR);
        CGContextAddRect(c, rect);
        cairo_fill(CR);
        cairo_restore(CR);
        GContextDidDraw(CTX);
    });
}

void CGContextFillEllipseInRect(CGContextRef c, CGRect rect)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        CGContextAddEllipseInRect(c, rect);
        CGContextDrawPath(c, kCGPathFill);
    });
}

void CGContextStrokeEllipseInRect(CGContextRef c, CGRect rect)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        CGContextAddEllipseInRect(c, rect);
        CGContextDrawPath(c, kCGPathStroke);
    });
}

void CGContextStrokeLineSegments(CGContextRef c, const CGPoint *points, size_t count)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        for (size_t i = 0; i + 1 < count; i += 2) {
            cairo_move_to(CR, points[i].x, points[i].y);
            cairo_line_to(CR, points[i + 1].x, points[i + 1].y);
        }
        CGContextDrawPath(c, kCGPathStroke);
    });
}

/* ---- clipping ------------------------------------------------------------------------- */

void CGContextClip(CGContextRef c)
{
    NO_CONTEXT(c);
    cairo_set_fill_rule(CR, CAIRO_FILL_RULE_WINDING);
    cairo_clip(CR);
}

void CGContextEOClip(CGContextRef c)
{
    NO_CONTEXT(c);
    cairo_set_fill_rule(CR, CAIRO_FILL_RULE_EVEN_ODD);
    cairo_clip(CR);
}

void CGContextClipToRects(CGContextRef c, const CGRect *rects, size_t count)
{
    NO_CONTEXT(c);
    with_own_path(CTX, ^{
        CGContextAddRects(c, rects, count);
        CGContextClip(c);
    });
}

void CGContextClipToRect(CGContextRef c, CGRect rect) { NO_CONTEXT(c); CGContextClipToRects(c, &rect, 1); }

/* A mask image as coverage: an image mask's own (0 paints, unless its
 * decode array swaps them), an image with alpha its alpha, as a Mac uses
 * it, and any other image its grey level, white letting drawing through.
 * A new A8 surface, or NULL. */
static cairo_surface_t *mask_coverage_surface(GImage *im)
{
    if (im->mask) {
        cairo_surface_t *m = GMaskSurface(im);
        return m ? cairo_surface_reference(m) : NULL;
    }
    cairo_surface_t *s = GImageSurface(im);
    if (!s || cairo_image_surface_get_format(s) != CAIRO_FORMAT_ARGB32)
        return NULL;
    CGImageAlphaInfo a = (CGImageAlphaInfo)(im->info & kCGBitmapAlphaInfoMask);
    BOOL alpha = a != kCGImageAlphaNone && a != kCGImageAlphaNoneSkipFirst && a != kCGImageAlphaNoneSkipLast;
    int w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s);
    cairo_surface_flush(s);
    const uint8_t *src = cairo_image_surface_get_data(s);
    int sstride = cairo_image_surface_get_stride(s);
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_A8, w, h);
    cairo_surface_flush(out);
    uint8_t *d = cairo_image_surface_get_data(out);
    int dstride = cairo_image_surface_get_stride(out);
    for (int y = 0; y < h; y++) {
        const uint32_t *row = (const uint32_t *)(src + y * sstride);
        for (int x = 0; x < w; x++) {
            uint32_t px = row[x];
            d[y * dstride + x] = alpha ? px >> 24
                                       : (((px >> 16) & 0xff) * 77 + ((px >> 8) & 0xff) * 150 + (px & 0xff) * 29) >> 8;
        }
    }
    cairo_surface_mark_dirty(out);
    return out;
}

/* Clipping to a mask image (freemac 1.290; before, only to its rectangle):
 * drawing is clipped to the rectangle, and what is drawn afterwards is
 * painted through the mask stretched over it, as TextMate draws its
 * template pictures in the colour it wants. The mask is kept in device
 * space with the graphics state, so a later transform doesn't move it. */
void CGContextClipToMask(CGContextRef c, CGRect rect, CGImageRef mask)
{
    NO_CONTEXT(c);
    rect = CGRectStandardize(rect);
    CGContextClipToRect(c, rect);
    GImage *im = (GImage *)mask;
    if (!im || !im->width || !im->height || CGRectIsEmpty(rect))
        return;
    struct gstate *st = GSTATE(CTX);
    if (st->clipMaskCount == 4) {
        GWarnOnce("clipping to more than four mask images (the later ones only to their rectangles)");
        return;
    }
    cairo_surface_t *cov = mask_coverage_surface(im);
    if (!cov)
        return;
    cairo_pattern_t *p = cairo_pattern_create_for_surface(cov);
    cairo_surface_destroy(cov);
    cairo_pattern_set_filter(p, filter_for(CTX, im));
    /* user space to the image's pixels, its first row at the top of rect,
     * then device space to user space */
    double kx = im->width / rect.size.width, ky = -(double)im->height / rect.size.height;
    cairo_matrix_t toImage = {kx, 0, 0, ky, -rect.origin.x * kx, -(rect.origin.y + rect.size.height) * ky};
    cairo_matrix_t ctm, inv;
    cairo_get_matrix(CR, &ctm);
    inv = ctm;
    if (cairo_matrix_invert(&inv) != 0) {
        cairo_pattern_destroy(p);
        return;
    }
    cairo_matrix_t m;
    cairo_matrix_multiply(&m, &inv, &toImage);
    cairo_pattern_set_matrix(p, &m);
    st->clipMasks[st->clipMaskCount++] = p;
}

CGRect CGContextGetClipBoundingBox(CGContextRef c)
{
    NO_CONTEXT(c, CGRectNull);
    double x0, y0, x1, y1;
    cairo_clip_extents(CR, &x0, &y0, &x1, &y1);
    if (x1 <= x0 || y1 <= y0)
        return CGRectNull;
    return CGRectMake(x0, y0, x1 - x0, y1 - y0);
}

/* ---- images and gradients ---------------------------------------------------------------- */

static int filter_for(GContext *c, GImage *im)
{
    CGInterpolationQuality q = GSTATE(c)->interpolation;
    if (q == kCGInterpolationNone || !im->interpolate)
        return CAIRO_FILTER_NEAREST;
    return q == kCGInterpolationHigh ? CAIRO_FILTER_BEST : CAIRO_FILTER_GOOD;
}

void CGContextDrawImage(CGContextRef c, CGRect rect, CGImageRef image)
{
    NO_CONTEXT(c);
    GImage *im = (GImage *)image;
    cairo_surface_t *s = im ? GImageSurface(im) : NULL;
    if (!s || CGRectIsEmpty(rect))
        return;
    rect = CGRectStandardize(rect);
    with_own_path(CTX, ^{
        GContextWillDraw(CTX);
        BOOL shadowed = GContextBeginShadow(CTX);
        cairo_save(CR);
        /* The image's first row is its top, which goes at the top of rect. */
        CGContextTranslateCTM(c, rect.origin.x, rect.origin.y + rect.size.height);
        CGContextScaleCTM(c, rect.size.width / im->width, -rect.size.height / im->height);
        cairo_pattern_t *p = cairo_pattern_create_for_surface(s);
        cairo_pattern_set_extend(p, CAIRO_EXTEND_PAD);
        cairo_pattern_set_filter(p, filter_for(CTX, im));
        cairo_rectangle(CR, 0, 0, im->width, im->height);
        cairo_clip(CR);
        if (im->mask) {
            /* an image mask paints the fill colour through it (1.263) */
            cairo_push_group(CR);
            GContextSetSource(CTX, GSTATE(CTX)->fill);
            cairo_mask(CR, p);
            cairo_pop_group_to_source(CR);
        } else {
            cairo_set_source(CR, p);
        }
        cairo_paint_with_alpha(CR, GSTATE(CTX)->alpha);
        cairo_pattern_destroy(p);
        cairo_restore(CR);
        GContextEndShadow(CTX, shadowed);
        GContextDidDraw(CTX);
    });
}

void CGContextDrawTiledImage(CGContextRef c, CGRect rect, CGImageRef image)
{
    NO_CONTEXT(c);
    GImage *im = (GImage *)image;
    cairo_surface_t *s = im ? GImageSurface(im) : NULL;
    if (!s || CGRectIsEmpty(rect))
        return;
    rect = CGRectStandardize(rect);
    GContextWillDraw(CTX);
    BOOL shadowed = GContextBeginShadow(CTX);
    cairo_save(CR);
    CGContextTranslateCTM(c, rect.origin.x, rect.origin.y + rect.size.height);
    CGContextScaleCTM(c, rect.size.width / im->width, -rect.size.height / im->height);
    cairo_pattern_t *p = cairo_pattern_create_for_surface(s);
    cairo_pattern_set_extend(p, CAIRO_EXTEND_REPEAT);
    cairo_pattern_set_filter(p, filter_for(CTX, im));
    cairo_set_source(CR, p);
    cairo_paint_with_alpha(CR, GSTATE(CTX)->alpha);
    cairo_pattern_destroy(p);
    cairo_restore(CR);
    GContextEndShadow(CTX, shadowed);
    GContextDidDraw(CTX);
}

static void add_stops(cairo_pattern_t *p, GGradient *g)
{
    for (size_t i = 0; i < g->count; i++)
        cairo_pattern_add_color_stop_rgba(p, g->locations[i], g->rgba[i][0], g->rgba[i][1], g->rgba[i][2],
                                          g->rgba[i][3]);
}

void CGContextDrawLinearGradient(CGContextRef c, CGGradientRef gradient, CGPoint start, CGPoint end,
                                 CGGradientDrawingOptions options)
{
    NO_CONTEXT(c);
    GGradient *g = (GGradient *)gradient;
    if (!g)
        return;
    CGFloat dx = end.x - start.x, dy = end.y - start.y, len = hypot(dx, dy);
    if (len == 0)
        return;
    with_own_path(CTX, ^{
        GContextWillDraw(CTX);
        BOOL shadowed = GContextBeginShadow(CTX);
        cairo_save(CR);
        /* Work along the gradient: start at the origin, end at (len, 0). Areas
         * before the start or after the end are painted only if asked for. */
        CGContextTranslateCTM(c, start.x, start.y);
        CGContextRotateCTM(c, atan2(dy, dx));
        double cx0, cy0, cx1, cy1;   /* the area that can be painted, in these coordinates */
        cairo_clip_extents(CR, &cx0, &cy0, &cx1, &cy1);
        double x0 = (options & kCGGradientDrawsBeforeStartLocation) ? fmin(cx0, 0) : 0;
        double x1 = (options & kCGGradientDrawsAfterEndLocation) ? fmax(cx1, len) : len;
        cairo_rectangle(CR, x0, cy0, x1 - x0, cy1 - cy0);
        cairo_clip(CR);
        cairo_pattern_t *p = cairo_pattern_create_linear(0, 0, len, 0);
        add_stops(p, g);
        cairo_pattern_set_extend(p, CAIRO_EXTEND_PAD);
        cairo_set_source(CR, p);
        cairo_paint_with_alpha(CR, GSTATE(CTX)->alpha);
        cairo_pattern_destroy(p);
        cairo_restore(CR);
        GContextEndShadow(CTX, shadowed);
        GContextDidDraw(CTX);
    });
}

void CGContextDrawRadialGradient(CGContextRef c, CGGradientRef gradient, CGPoint startCenter, CGFloat startRadius,
                                 CGPoint endCenter, CGFloat endRadius, CGGradientDrawingOptions options)
{
    NO_CONTEXT(c);
    GGradient *g = (GGradient *)gradient;
    if (!g)
        return;
    GContextWillDraw(CTX);
    BOOL shadowed = GContextBeginShadow(CTX);
    cairo_pattern_t *p =
        cairo_pattern_create_radial(startCenter.x, startCenter.y, startRadius, endCenter.x, endCenter.y, endRadius);
    add_stops(p, g);
    /* Cairo can extend both ends or neither; one end alone is drawn as both. */
    cairo_pattern_set_extend(p, options ? CAIRO_EXTEND_PAD : CAIRO_EXTEND_NONE);
    cairo_save(CR);
    cairo_set_source(CR, p);
    cairo_paint_with_alpha(CR, GSTATE(CTX)->alpha);
    cairo_restore(CR);
    cairo_pattern_destroy(p);
    GContextEndShadow(CTX, shadowed);
    GContextDidDraw(CTX);
}

/* ---- text state (Core Text draws with it) ----------------------------------------------- */

/* The text position is the translation part of the text matrix. */
void CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t) { NO_CONTEXT(c); CTX->textMatrix = t; }
CGAffineTransform CGContextGetTextMatrix(CGContextRef c) { NO_CONTEXT(c, CGAffineTransformIdentity); return CTX->textMatrix; }
void CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y)
{
    NO_CONTEXT(c);
    CTX->textMatrix.tx = x;
    CTX->textMatrix.ty = y;
}
CGPoint CGContextGetTextPosition(CGContextRef c) { NO_CONTEXT(c, CGPointZero); return CGPointMake(CTX->textMatrix.tx, CTX->textMatrix.ty); }
void CGContextSetTextDrawingMode(CGContextRef c, CGTextDrawingMode mode) { NO_CONTEXT(c); GSTATE(CTX)->textMode = mode; }
void CGContextSetCharacterSpacing(CGContextRef c, CGFloat spacing) { NO_CONTEXT(c); GSTATE(CTX)->characterSpacing = spacing; }
void CGContextSetFontSize(CGContextRef c, CGFloat size) { NO_CONTEXT(c); GSTATE(CTX)->fontSize = size; }

/* The font CGContextShowGlyphsAtPositions draws with, at the font size set
 * (Apple's CGContext documentation). It is kept by the context, not saved
 * and restored with the graphics state (freemac 1.266). */
void CGContextSetFont(CGContextRef c, CGFontRef font)
{
    NO_CONTEXT(c);
    if (!c)
        return;
    id old = CTX->cgFont;
    CTX->cgFont = font ? [(id)font retain] : nil;
    [old release];
}

void CGContextShowGlyphsAtPositions(CGContextRef c, const CGGlyph glyphs[], const CGPoint positions[], size_t count)
{
    NO_CONTEXT(c);
    if (!c || !CTX->cgFont || !count)
        return;
    CTFontRef f = CTFontCreateWithGraphicsFont((CGFontRef)CTX->cgFont, GSTATE(CTX)->fontSize, NULL, NULL);
    if (!f)
        return;
    CTFontDrawGlyphs(f, glyphs, positions, count, c);
    CFRelease(f);
}

/* Glyphs from the current text position, each one advance after the last
 * (in text space); the text position moves on past them (Apple's CGContext
 * documentation; Hex Fiend draws its bytes this way, freemac 1.270). */
void CGContextShowGlyphsWithAdvances(CGContextRef c, const CGGlyph glyphs[], const CGSize advances[], size_t count)
{
    NO_CONTEXT(c);
    if (!c || !count)
        return;
    CGPoint *at = malloc(count * sizeof *at);
    if (!at)
        return;
    CGFloat x = 0, y = 0;
    for (size_t i = 0; i < count; i++) {
        at[i] = CGPointMake(x, y);
        x += advances[i].width;
        y += advances[i].height;
    }
    CGContextShowGlyphsAtPositions(c, glyphs, at, count);
    free(at);
    CGAffineTransform *tm = &CTX->textMatrix;
    tm->tx += tm->a * x + tm->c * y;
    tm->ty += tm->b * x + tm->d * y;
}

/* The same with the font's own advances. */
void CGContextShowGlyphs(CGContextRef c, const CGGlyph glyphs[], size_t count)
{
    NO_CONTEXT(c);
    if (!c || !CTX->cgFont || !count)
        return;
    CTFontRef f = CTFontCreateWithGraphicsFont((CGFontRef)CTX->cgFont, GSTATE(CTX)->fontSize, NULL, NULL);
    if (!f)
        return;
    CGSize *adv = malloc(count * sizeof *adv);
    if (adv) {
        CTFontGetAdvancesForGlyphs(f, kCTFontOrientationHorizontal, glyphs, adv, (CFIndex)count);
        CGContextShowGlyphsWithAdvances(c, glyphs, adv, count);
        free(adv);
    }
    CFRelease(f);
}

/* ---- PDF contexts and pages ---------------------------------------------------------- */

/* A PDF context (freemac 1.NEXT, Skim's toolbar and note images) draws on a
 * Cairo PDF surface whose bytes go to the data consumer as Cairo writes
 * them. Each page has its media box: the one the context was made with, or
 * one a page names (kCGPDFContextMediaBox); the base transform puts the
 * box's origin at the page's bottom left. Before CGPDFContextClose (or the
 * context's release) the file isn't complete. */
const CFStringRef kCGPDFContextMediaBox = (CFStringRef)@"MediaBox", kCGPDFContextCropBox = (CFStringRef)@"CropBox",
                 kCGPDFContextBleedBox = (CFStringRef)@"BleedBox", kCGPDFContextTrimBox = (CFStringRef)@"TrimBox",
                 kCGPDFContextArtBox = (CFStringRef)@"ArtBox", kCGPDFContextTitle = (CFStringRef)@"kCGPDFContextTitle",
                 kCGPDFContextAuthor = (CFStringRef)@"kCGPDFContextAuthor",
                 kCGPDFContextSubject = (CFStringRef)@"kCGPDFContextSubject",
                 kCGPDFContextKeywords = (CFStringRef)@"kCGPDFContextKeywords",
                 kCGPDFContextCreator = (CFStringRef)@"kCGPDFContextCreator",
                 kCGPDFContextOwnerPassword = (CFStringRef)@"kCGPDFContextOwnerPassword",
                 kCGPDFContextUserPassword = (CFStringRef)@"kCGPDFContextUserPassword",
                 kCGPDFContextAllowsPrinting = (CFStringRef)@"kCGPDFContextAllowsPrinting",
                 kCGPDFContextAllowsCopying = (CFStringRef)@"kCGPDFContextAllowsCopying",
                 kCGPDFContextOutputIntent = (CFStringRef)@"kCGPDFContextOutputIntent",
                 kCGPDFContextOutputIntents = (CFStringRef)@"kCGPDFContextOutputIntents";
static cairo_status_t pdf_write(void *closure, const unsigned char *bytes, unsigned int length)
{
    GDataConsumerPut((CGDataConsumerRef)closure, bytes, length);
    return 0;   /* CAIRO_STATUS_SUCCESS */
}
static void pdf_set_box(GContext *c, CGRect box)
{
    box = CGRectStandardize(box);
    if (box.size.width <= 0 || box.size.height <= 0)
        box = CGRectMake(0, 0, 612, 792);
    c->pdfBox = box;
    cairo_pdf_surface_set_size(c->surface, box.size.width, box.size.height);
    cairo_matrix_t base = {1, 0, 0, -1, -box.origin.x, box.size.height + box.origin.y};
    c->base = base;
    cairo_set_matrix(c->cr, &base);
}
static GContext *pdf_context(CGContextRef ref)
{
    GContext *c = (GContext *)ref;
    return c && c->pdfConsumer ? c : NULL;
}
CGContextRef CGPDFContextCreate(CGDataConsumerRef consumer, const CGRect *mediaBox, CFDictionaryRef auxiliaryInfo)
{
    if (!consumer)
        return NULL;
    CGRect box = mediaBox ? *mediaBox : CGRectMake(0, 0, 612, 792);
    if (CGRectIsEmpty(box))
        box = CGRectMake(0, 0, 612, 792);
    GContext *c = [[GContext alloc] init];
    c->pdfConsumer = [(id)consumer retain];
    c->surface = cairo_pdf_surface_create_for_stream(pdf_write, consumer, box.size.width, box.size.height);
    if (cairo_surface_status(c->surface)) {
        [c release];
        return NULL;
    }
    c->cr = cairo_create(c->surface);
    init_state(c, box.size.height);
    pdf_set_box(c, box);
    return (CGContextRef)c;
}
CGContextRef CGPDFContextCreateWithURL(CFURLRef url, const CGRect *mediaBox, CFDictionaryRef auxiliaryInfo)
{
    CGDataConsumerRef consumer = CGDataConsumerCreateWithURL(url);
    CGContextRef c = CGPDFContextCreate(consumer, mediaBox, auxiliaryInfo);
    CGDataConsumerRelease(consumer);
    return c;
}
void CGPDFContextBeginPage(CGContextRef ref, CFDictionaryRef pageInfo)
{
    GContext *c = pdf_context(ref);
    if (!c || c->pdfClosed)
        return;
    if (c->pdfPageOpen)
        CGPDFContextEndPage(ref);
    CGRect box = c->pdfBox;
    CFDataRef named = pageInfo ? CFDictionaryGetValue(pageInfo, kCGPDFContextMediaBox) : NULL;
    if (named && CFGetTypeID(named) == CFDataGetTypeID() && CFDataGetLength(named) >= (CFIndex)sizeof box)
        memcpy(&box, CFDataGetBytePtr(named), sizeof box);
    pdf_set_box(c, box);
    /* a page starts with the context's first state */
    while (c->depth > 0)
        CGContextRestoreGState(ref);
    c->pdfPageOpen = YES;
}
void CGPDFContextEndPage(CGContextRef ref)
{
    GContext *c = pdf_context(ref);
    if (!c || !c->pdfPageOpen)
        return;
    cairo_show_page(c->cr);
    c->pdfPageOpen = NO;
}
void CGPDFContextClose(CGContextRef ref)
{
    GContext *c = pdf_context(ref);
    if (!c || c->pdfClosed)
        return;
    if (c->pdfPageOpen)
        CGPDFContextEndPage(ref);
    cairo_destroy(c->cr);
    c->cr = cairo_create(c->surface);   /* drawing after closing goes nowhere */
    cairo_surface_finish(c->surface);
    c->pdfClosed = YES;
}
/* A page begun on any other context is that context (freemac 1.266). */
void CGContextBeginPage(CGContextRef c, const CGRect *mediaBox)
{
    NO_CONTEXT(c);
    if (!pdf_context(c))
        return;
    if (!mediaBox) {
        CGPDFContextBeginPage(c, NULL);
        return;
    }
    CFDataRef box = CFDataCreate(NULL, (const UInt8 *)mediaBox, sizeof *mediaBox);
    const void *key = kCGPDFContextMediaBox, *value = box;
    CFDictionaryRef info = CFDictionaryCreate(NULL, &key, &value, 1, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    CGPDFContextBeginPage(c, info);
    CFRelease(info);
    CFRelease(box);
}
void CGContextEndPage(CGContextRef c) { NO_CONTEXT(c); CGPDFContextEndPage(c); }

void GContextDrawText(GContext *c, CGFloat x, CGFloat y, void (^body)(BOOL path))
{
    CGTextDrawingMode mode = GSTATE(c)->textMode;
    if (mode == kCGTextInvisible)
        return;
    GContextWillDraw(c);
    BOOL shadowed = GContextBeginShadow(c);
    cairo_t *cr = c->cr;
    cairo_save(cr);
    CGAffineTransform tm = c->textMatrix;
    CGContextConcatCTM((CGContextRef)c, tm);
    CGContextConcatCTM((CGContextRef)c, CGAffineTransformMake(1, 0, 0, -1, x, y));
    /* That is: text space at (x, y), with y flipped so glyphs stand upright. */
    BOOL fill = mode == kCGTextFill || mode == kCGTextFillStroke || mode == kCGTextFillClip ||
                mode == kCGTextFillStrokeClip;
    BOOL stroke = mode == kCGTextStroke || mode == kCGTextFillStroke || mode == kCGTextStrokeClip ||
                  mode == kCGTextFillStrokeClip;
    BOOL clip = mode >= kCGTextFillClip;
    cairo_path_t *saved = cairo_copy_path(cr);
    cairo_new_path(cr);
    cairo_move_to(cr, 0, 0);
    if (mode == kCGTextFill) {
        /* Pango sets the colour of each run that has one at full alpha, so
         * a see-through context (a view's alphaValue, CGContextSetAlpha)
         * draws the text into a group and lays that down at its alpha
         * (freemac 1.282, Maccy's hidden shortcuts) */
        double alpha = GSTATE(c)->alpha;
        if (alpha < 1) {
            cairo_push_group(cr);
            const double *f = GSTATE(c)->fill;
            cairo_set_source_rgba(cr, f[0], f[1], f[2], f[3]);
            body(NO);
            cairo_pop_group_to_source(cr);
            cairo_paint_with_alpha(cr, alpha);
        } else {
            GContextSetSource(c, GSTATE(c)->fill);
            body(NO);
        }
    } else {
        body(YES);
        if (fill) {
            GContextSetSource(c, GSTATE(c)->fill);
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING);
            cairo_fill_preserve(cr);
        }
        if (stroke) {
            GContextSetSource(c, GSTATE(c)->stroke);
            cairo_stroke_preserve(cr);
        }
    }
    cairo_new_path(cr);
    cairo_restore(cr);
    if (clip)
        GWarnOnce("clipping to text");
    if (saved) {
        cairo_append_path(cr, saved);
        cairo_path_destroy(saved);
    }
    GContextEndShadow(c, shadowed);
    GContextDidDraw(c);
}

/* A bitmap context over the caller's pixels that, when it goes, hands the
 * pixels back to releaseCallback (freemac 1.273, Firefox). */
CGContextRef CGBitmapContextCreateWithData(void *data, size_t width, size_t height, size_t bpc, size_t bpr,
                                           CGColorSpaceRef space, uint32_t info,
                                           void (*releaseCallback)(void *releaseInfo, void *data), void *releaseInfo)
{
    CGContextRef c = CGBitmapContextCreate(data, width, height, bpc, bpr, space, info);
    if (c && data) {
        CTX->releaseData = releaseCallback;
        CTX->releaseInfo = releaseInfo;
    }
    return c;
}

void CGContextShowGlyphsAtPoint(CGContextRef c, CGFloat x, CGFloat y, const CGGlyph glyphs[], size_t count)
{
    NO_CONTEXT(c);
    CGContextSetTextPosition(c, x, y);
    CGContextShowGlyphs(c, glyphs, count);
}

/* ---- patterns (freemac 1.NEXT) -------------------------------------------------------
 * Java fills a TexturePaint with one. Ferry's drawing has no tiled fill yet,
 * so a fill with a pattern is drawn in the colour its cell averages to: the
 * cell is drawn once into a small bitmap and its pixels averaged. */

/* An Objective-C object, so CFRetain and CFRelease work on it, as they do on
 * a Mac: wxWidgets keeps a hatched pen's pattern in its CFRef holder and
 * releases it with CFRelease, and Hugin stopped at start (freemac 1.386). */
@interface GPattern : NSObject {
@public
    void *info;
    CGRect bounds;
    bool colored;
    CGPatternCallbacks callbacks;
    double average[4];   /* worked out on first use */
    bool averaged;
}
@end

@implementation GPattern

- (void)dealloc
{
    if (callbacks.releaseInfo)
        callbacks.releaseInfo(info);
    [super dealloc];
}

@end

CGPatternRef CGPatternCreate(void *info, CGRect bounds, CGAffineTransform matrix, CGFloat xStep, CGFloat yStep,
                             CGPatternTiling tiling, bool isColored, const CGPatternCallbacks *callbacks)
{
    (void)matrix, (void)xStep, (void)yStep, (void)tiling;
    GPattern *p = [[GPattern alloc] init];
    p->info = info;
    p->bounds = bounds;
    p->colored = isColored;
    if (callbacks)
        p->callbacks = *callbacks;
    return (CGPatternRef)p;
}

CGPatternRef CGPatternRetain(CGPatternRef p) { return (CGPatternRef)[OBJ(p) retain]; }
void CGPatternRelease(CGPatternRef p) { [OBJ(p) release]; }

static void pattern_average(GPattern *p)
{
    if (p->averaged)
        return;
    p->averaged = true;
    p->average[0] = p->average[1] = p->average[2] = 0.5;
    p->average[3] = 1;
    CGFloat w = p->bounds.size.width, h = p->bounds.size.height;
    if (!p->callbacks.drawPattern || w <= 0 || h <= 0)
        return;
    size_t pw = (size_t)fmax(1, fmin(64, ceil(w))), ph = (size_t)fmax(1, fmin(64, ceil(h)));
    uint8_t *px = calloc(pw * ph, 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef g = CGBitmapContextCreate(px, pw, ph, 8, pw * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (g) {
        CGContextScaleCTM(g, pw / w, ph / h);
        CGContextTranslateCTM(g, -p->bounds.origin.x, -p->bounds.origin.y);
        p->callbacks.drawPattern(p->info, g);
        CGContextRelease(g);
        double sum[4] = {0, 0, 0, 0};
        for (size_t i = 0; i < pw * ph; i++)
            for (int k = 0; k < 4; k++)
                sum[k] += px[i * 4 + k];
        if (sum[3] > 0) {
            for (int k = 0; k < 3; k++)
                p->average[k] = sum[k] / sum[3];   /* the premultiplied colour, divided out */
            p->average[3] = sum[3] / (255.0 * pw * ph);
        } else {
            p->average[3] = 0;
        }
    }
    free(px);
}

static void set_pattern(double out[4], CGPatternRef pattern, const CGFloat components[], size_t ncomp)
{
    GPattern *p = (GPattern *)pattern;
    if (!p)
        return;
    pattern_average(p);
    memcpy(out, p->average, sizeof p->average);
    if (!components)
        return;
    if (p->colored) {
        out[3] *= components[0];   /* a coloured pattern's one component is its alpha */
    } else if (ncomp >= 3) {
        /* the fill's own colour, through the cell's coverage */
        out[0] = components[0], out[1] = components[1], out[2] = components[2];
        out[3] *= components[3];
    } else if (ncomp == 1) {
        out[0] = out[1] = out[2] = components[0];
        out[3] *= components[1];
    }
}

void CGContextSetFillPattern(CGContextRef c, CGPatternRef pattern, const CGFloat components[])
{
    NO_CONTEXT(c);
    if (c)
        set_pattern(GSTATE(CTX)->fill, pattern, components, GSTATE(CTX)->fillSpace ? GSTATE(CTX)->fillSpace->ncomp : 0);
}

void CGContextSetStrokePattern(CGContextRef c, CGPatternRef pattern, const CGFloat components[])
{
    NO_CONTEXT(c);
    if (c)
        set_pattern(GSTATE(CTX)->stroke, pattern, components,
                    GSTATE(CTX)->strokeSpace ? GSTATE(CTX)->strokeSpace->ncomp : 0);
}

/* ---- layers (freemac 1.NEXT, BibDesk) ------------------------------------------------
 * A layer is a premultiplied RGBA bitmap context, at the scale its reference
 * context draws at so it stays sharp there; drawing it makes an image of the
 * bitmap and draws that. An Objective-C object, so CFRetain and CFRelease
 * work on it as on any other Core Graphics type. */

@interface GLayer : NSObject {
  @public
    CGContextRef ctx;
    CGSize size;
}
@end
@implementation GLayer
- (void)dealloc
{
    CGContextRelease(ctx);
    [super dealloc];
}
- (NSString *)description { return [NSString stringWithFormat:@"<CGLayer %p %gx%g>", self, size.width, size.height]; }
@end

CFTypeID CGLayerGetTypeID(void) { return (CFTypeID)[GLayer class]; }

CGLayerRef CGLayerCreateWithContext(CGContextRef context, CGSize size, CFDictionaryRef auxiliaryInfo)
{
    (void)auxiliaryInfo;
    if (size.width <= 0 || size.height <= 0 || size.width > 32768 || size.height > 32768)
        return NULL;
    double scale = 1;
    if (context) {
        CGAffineTransform t = CGContextGetCTM(context);
        scale = fmin(4, fmax(1, round(hypot(t.a, t.b))));
    }
    size_t w = (size_t)ceil(size.width * scale), h = (size_t)ceil(size.height * scale);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef g = CGBitmapContextCreate(NULL, w, h, 8, 0, rgb,
                                           kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    if (!g)
        return NULL;
    if (scale != 1)
        CGContextScaleCTM(g, scale, scale);
    GLayer *l = [[GLayer alloc] init];
    l->ctx = g;
    l->size = size;
    return (CGLayerRef)l;
}

CGLayerRef CGLayerRetain(CGLayerRef layer) { return (CGLayerRef)[OBJ(layer) retain]; }
void CGLayerRelease(CGLayerRef layer) { [OBJ(layer) release]; }
CGSize CGLayerGetSize(CGLayerRef layer) { return layer ? ((GLayer *)layer)->size : CGSizeZero; }
CGContextRef CGLayerGetContext(CGLayerRef layer) { return layer ? ((GLayer *)layer)->ctx : NULL; }

void CGContextDrawLayerInRect(CGContextRef context, CGRect rect, CGLayerRef layer)
{
    NO_CONTEXT(context);
    if (!context || !layer)
        return;
    CGImageRef im = CGBitmapContextCreateImage(((GLayer *)layer)->ctx);
    if (!im)
        return;
    CGContextDrawImage(context, rect, im);
    CGImageRelease(im);
}

void CGContextDrawLayerAtPoint(CGContextRef context, CGPoint point, CGLayerRef layer)
{
    NO_CONTEXT(context);
    if (layer)
        CGContextDrawLayerInRect(context, (CGRect){point, ((GLayer *)layer)->size}, layer);
}
