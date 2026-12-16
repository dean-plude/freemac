/* SPDX-License-Identifier: GPL-3.0-or-later
 * Core Text on Pango and HarfBuzz. Fonts are this system's: a Mac font name
 * is matched to the nearest family that is installed (Helvetica, SF and
 * Lucida Grande become the system's sans-serif font, which on freemac is
 * Inter; Menlo, Monaco and Courier its monospace font; Times its serif one),
 * and the font reports its real name. Lines and frames are laid out by
 * Pango, which shapes text with HarfBuzz and falls back to other fonts for
 * characters the chosen font lacks. Sizes are in points, one point being
 * one unit of user space, as on a Mac. */
#import "GInternal.h"
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>

const CFStringRef kCTFontAttributeName = (CFStringRef)@"NSFont";
const CFStringRef kCTForegroundColorAttributeName = (CFStringRef)@"CTForegroundColor";
const CFStringRef kCTForegroundColorFromContextAttributeName = (CFStringRef)@"CTForegroundColorFromContext";
const CFStringRef kCTKernAttributeName = (CFStringRef)@"NSKern";
const CFStringRef kCTUnderlineStyleAttributeName = (CFStringRef)@"NSUnderline";
const CFStringRef kCTUnderlineColorAttributeName = (CFStringRef)@"CTUnderlineColor";
const CFStringRef kCTStrokeWidthAttributeName = (CFStringRef)@"NSStrokeWidth";
const CFStringRef kCTStrokeColorAttributeName = (CFStringRef)@"CTStrokeColor";
const CFStringRef kCTParagraphStyleAttributeName = (CFStringRef)@"NSParagraphStyle";
const CFStringRef kCTLigatureAttributeName = (CFStringRef)@"NSLigature";
/* keys that are only read, which Pango and HarfBuzz pass along (freemac 1.329) */
const CFStringRef kCTLanguageAttributeName = (CFStringRef)@"NSLanguage";
const CFStringRef kCTVerticalFormsAttributeName = (CFStringRef)@"CTVerticalForms";
const CFStringRef kCTTypesetterOptionForcedEmbeddingLevel = (CFStringRef)@"kCTTypesetterOptionForcedEmbeddingLevel";

/* AppKit's text attributes that Core Text draws too: a shadow (NSShadow,
 * under the run's glyphs) and an attachment (NSTextAttachment, an image in
 * the place of its U+FFFC character). AppKit's classes answer these. */
static NSString *const shadow_key = @"NSShadow", *const attachment_key = @"NSAttachment";
@interface NSObject (FerryTextDrawing)
- (CGSize)shadowOffset;
- (CGFloat)shadowBlurRadius;
- (id)shadowColor;
/* an attachment's box: x 0, y from the baseline (up), width and height */
- (CGRect)_ferryAttachmentBounds;
- (void)_ferryDrawAttachmentInRect:(CGRect)rect context:(CGContextRef)context;
@end

/* The Pango context everything is laid out in: 72 dots per inch, so a size
 * in points is a size in user-space units, and no hinting of metrics, so
 * widths scale exactly with the size. */
static pthread_mutex_t pango_lock;
static pthread_once_t pango_lock_once = PTHREAD_ONCE_INIT;
static void pango_lock_init(void)
{
    pthread_mutexattr_t a;
    pthread_mutexattr_init(&a);
    pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&pango_lock, &a);
    pthread_mutexattr_destroy(&a);
}
void GPangoLock(void)
{
    pthread_once(&pango_lock_once, pango_lock_init);
    pthread_mutex_lock(&pango_lock);
}
void GPangoUnlock(void) { pthread_mutex_unlock(&pango_lock); }

/* (with the Pango lock held) */
static PangoContext *pango_context(void)
{
    static PangoContext *context;
    if (!context) {
        context = pango_font_map_create_context(pango_cairo_font_map_get_default());
        pango_cairo_context_set_resolution(context, 72);
        cairo_font_options_t *options = cairo_font_options_create();
        cairo_font_options_set_hint_metrics(options, CAIRO_HINT_METRICS_OFF);
        cairo_font_options_set_hint_style(options, CAIRO_HINT_STYLE_NONE);
        pango_cairo_context_set_font_options(context, options);
        cairo_font_options_destroy(options);
        pango_context_set_round_glyph_positions(context, 0);
    }
    return context;
}

PangoFontMap *GPangoFontMap(void)
{
    GPangoLock();
    PangoFontMap *map = pango_context_get_font_map(pango_context());
    GPangoUnlock();
    return map;
}

/* ---- fonts ------------------------------------------------------------------------ */

@implementation GFont

- (id)copyWithZone:(NSZone *)zone { return [self retain]; }

/* An NSFont is a CTFont (toll-free bridged): CFGetTypeID gives every font
 * CTFontGetTypeID, whichever class made it. */
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[GFont class]; }

- (void)dealloc
{
    if (hb)
        hb_font_destroy(hb);
    if (font)
        g_object_unref(font);
    if (desc)
        pango_font_description_free(desc);
    [family release];
    [loadAs release];
    [super dealloc];
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[GFont class]])
        return NO;
    GFont *o = other;
    return o->size == size && o->weight == weight && o->style == style && [o->family isEqual:family] &&
           (o->loadAs == loadAs || [o->loadAs isEqual:loadAs]);
}

- (NSUInteger)hash { return [family hash] ^ (NSUInteger)(size * 64) ^ (NSUInteger)weight; }

- (NSString *)description
{
    return [NSString stringWithFormat:@"<CTFont %p> %@ %g pt", self, (NSString *)CTFontCopyPostScriptName((CTFontRef)self), size];
}

@end

static const struct { const char *mac, *family; } families[] = {
    {"helvetica", "sans-serif"},      {"helveticaneue", "sans-serif"}, {"arial", "sans-serif"},
    {"sfns", "sans-serif"},           {"sfnsdisplay", "sans-serif"},   {"sfnstext", "sans-serif"},
    {"sfpro", "sans-serif"},          {"sfprodisplay", "sans-serif"},  {"sfprotext", "sans-serif"},
    {"applesystemuifont", "sans-serif"}, {"systemfont", "sans-serif"}, {"lucidagrande", "sans-serif"},
    {"geneva", "sans-serif"},         {"verdana", "sans-serif"},       {"tahoma", "sans-serif"},
    {"menlo", "monospace"},           {"monaco", "monospace"},         {"courier", "monospace"},
    {"couriernew", "monospace"},      {"sfmono", "monospace"},         {"andalemono", "monospace"},
    {"times", "serif"},               {"timesnewroman", "serif"},      {"georgia", "serif"},
    {"palatino", "serif"},            {"newyork", "serif"},
    {"applecoloremoji", "emoji"},
};

static const struct { const char *word; int weight; } weights[] = {
    {"ultralight", PANGO_WEIGHT_THIN + 100}, {"thin", PANGO_WEIGHT_THIN}, {"semibold", PANGO_WEIGHT_SEMIBOLD},
    {"demibold", PANGO_WEIGHT_SEMIBOLD}, {"bold", PANGO_WEIGHT_BOLD},     {"light", PANGO_WEIGHT_LIGHT},
    {"medium", PANGO_WEIGHT_MEDIUM},       {"heavy", 800},                {"black", PANGO_WEIGHT_HEAVY},
};

/* "Helvetica-BoldOblique" -> sans-serif, bold, oblique. */
static void parse_name(NSString *name, NSString **family, int *weight, int *style)
{
    *weight = PANGO_WEIGHT_NORMAL;
    *style = PANGO_STYLE_NORMAL;
    const char *s = name.UTF8String;
    while (*s == '.')
        s++;
    char base[128], key[128];
    snprintf(base, sizeof base, "%s", s);
    char *dash = strchr(base, '-');
    const char *suffix = dash ? dash + 1 : "";
    if (dash)
        *dash = 0;
    /* the lower-case base name, without spaces, for matching */
    size_t k = 0;
    for (const char *p = base; *p && k + 1 < sizeof key; p++)
        if (*p != ' ')
            key[k++] = (char)tolower((unsigned char)*p);
    key[k] = 0;
    char style_words[128];
    snprintf(style_words, sizeof style_words, "%s", suffix);
    for (char *p = style_words; *p; p++)
        *p = (char)tolower((unsigned char)*p);
    *family = nil;
    for (size_t i = 0; i < sizeof families / sizeof families[0]; i++) {
        size_t n = strlen(families[i].mac);
        if (!strncmp(key, families[i].mac, n)) {
            /* "HelveticaNeue" also matches "helvetica"; take the rest as style words */
            if (key[n] && !*style_words)
                snprintf(style_words, sizeof style_words, "%s", key + n);
            *family = @(families[i].family);
        }
    }
    if (!*family)
        *family = [NSString stringWithUTF8String:base];
    for (size_t i = 0; i < sizeof weights / sizeof weights[0]; i++)
        if (strstr(style_words, weights[i].word)) {
            *weight = weights[i].weight;
            break;
        }
    if (strstr(style_words, "italic"))
        *style = PANGO_STYLE_ITALIC;
    else if (strstr(style_words, "oblique"))
        *style = PANGO_STYLE_OBLIQUE;
}

static GFont *load_font(NSString *family, int weight, int style, CGFloat size, const CGAffineTransform *matrix)
{
    if (size <= 0)
        size = 12;
    /* AppKit's NSFont is a Core Text font, as on a Mac (where the two are
     * toll-free bridged): when AppKit is loaded, fonts are made as NSFonts. */
    static Class cls;
    if (!cls)
        cls = objc_getClass("NSFont") ?: [GFont class];
    GFont *f = [[cls alloc] init];
    f->size = size;
    f->matrix = matrix ? *matrix : CGAffineTransformIdentity;
    f->desc = pango_font_description_new();
    pango_font_description_set_family(f->desc, family.UTF8String);
    pango_font_description_set_weight(f->desc, weight);
    pango_font_description_set_style(f->desc, style);
    pango_font_description_set_absolute_size(f->desc, size * PANGO_SCALE);
    GPangoLock();
    f->font = pango_context_load_font(pango_context(), f->desc);
    if (!f->font) {
        GPangoUnlock();
        [f release];
        return nil;
    }
    PangoFontDescription *real = pango_font_describe(f->font);
    GPangoUnlock();
    const char *name = pango_font_description_get_family(real);
    /* a family no installed font has, but a program's own font data does:
     * the face of that data nearest the weight and style asked for */
    if (name && [family caseInsensitiveCompare:@(name)] != NSOrderedSame && ![family hasPrefix:@"FerryFile "]) {
        NSArray *own = GFontFilesOfFamily(family);
        GFont *best = nil;
        for (NSString *n in own) {
            GFont *g = load_font(n, weight, style, size, matrix);
            if (g && (!best || abs(g->weight - weight) + (g->style != style) * 1000 <
                                   abs(best->weight - weight) + (best->style != style) * 1000)) {
                [best release];
                best = g;
            } else
                [g release];
        }
        if (best) {
            pango_font_description_free(real);
            [f release];
            return best;
        }
    }
    f->family = [[NSString alloc] initWithUTF8String:name ? name : "Unknown"];
    /* a face of a program's own font file, listed under a name of its own:
     * it shows its own family, and is loaded again by that name */
    NSString *shown = GFontFileFamily(f->family);
    if (shown) {
        f->loadAs = f->family;
        f->family = [shown copy];
    }
    f->weight = pango_font_description_get_weight(real);
    f->style = pango_font_description_get_style(real);
    pango_font_description_free(real);
    hb_face_t *face = hb_font_get_face(pango_font_get_hb_font(f->font));
    f->hb = hb_font_create(face);  /* scaled in font units */
    f->upem = hb_face_get_upem(face);
    hb_codepoint_t gi, gm;
    if (hb_font_get_nominal_glyph(f->hb, 'i', &gi) && hb_font_get_nominal_glyph(f->hb, 'M', &gm))
        f->monospace = hb_font_get_glyph_h_advance(f->hb, gi) == hb_font_get_glyph_h_advance(f->hb, gm);
    return f;
}

/* For Core Text's font descriptors (CTFontDescriptor.m). */
GFont *GFontLoad(NSString *family, int weight, int style, CGFloat size, const CGAffineTransform *matrix)
{
    return load_font(family, weight, style, size, matrix);
}

static CGFloat units(GFont *f, double v) { return v * f->size / f->upem; }

static GFont *default_font(void)
{
    static GFont *font;
    if (!font)
        font = load_font(@"sans-serif", PANGO_WEIGHT_NORMAL, PANGO_STYLE_NORMAL, 12, NULL);
    return font;
}

CTFontRef CTFontCreateWithName(CFStringRef name, CGFloat size, const CGAffineTransform *matrix)
{
    NSString *family;
    int weight, style;
    parse_name(name ? (NSString *)name : @"Helvetica", &family, &weight, &style);
    return (CTFontRef)load_font(family, weight, style, size, matrix);
}

/* For AppKit's font manager: a font of an installed family, as named
 * (not mapped from a Mac name), with a Pango weight and style. */
GFont *GFontCreate(NSString *family, int weight, int style, CGFloat size) __attribute__((visibility("default")));
GFont *GFontCreate(NSString *family, int weight, int style, CGFloat size)
{
    return load_font(family, weight, style, size, NULL);
}

/* For AppKit's font manager: the family that stands for a Mac family
 * (Helvetica, Times, Menlo...), or nil for a name that isn't one. */
NSString *GFontMacFamily(NSString *name) __attribute__((visibility("default")));
NSString *GFontMacFamily(NSString *name)
{
    char key[128];
    size_t k = 0;
    for (const char *p = name.UTF8String ?: ""; *p && k + 1 < sizeof key; p++)
        if (*p != ' ' && *p != '.')
            key[k++] = (char)tolower((unsigned char)*p);
    key[k] = 0;
    for (size_t i = 0; i < sizeof families / sizeof families[0]; i++)
        if (!strcmp(key, families[i].mac))
            return @(families[i].family);
    return nil;
}

CTFontRef CTFontCreateUIFontForLanguage(CTFontUIFontType type, CGFloat size, CFStringRef language)
{
    static const struct { CGFloat size; BOOL bold, mono; } ui[] = {
        [kCTFontUIFontUser] = {12, NO, NO},
        [kCTFontUIFontUserFixedPitch] = {10, NO, YES},
        [kCTFontUIFontSystem] = {13, NO, NO},
        [kCTFontUIFontEmphasizedSystem] = {13, YES, NO},
        [kCTFontUIFontSmallSystem] = {11, NO, NO},
        [kCTFontUIFontSmallEmphasizedSystem] = {11, YES, NO},
        [kCTFontUIFontMiniSystem] = {9, NO, NO},
        [kCTFontUIFontMiniEmphasizedSystem] = {9, YES, NO},
        [kCTFontUIFontViews] = {12, NO, NO},
        [kCTFontUIFontApplication] = {13, NO, NO},
        [kCTFontUIFontLabel] = {10, NO, NO},
        [kCTFontUIFontMenuTitle] = {14, NO, NO},
        [kCTFontUIFontMenuItem] = {14, NO, NO},
        [kCTFontUIFontMenuItemMark] = {14, NO, NO},
        [kCTFontUIFontMenuItemCmdKey] = {14, NO, NO},
        [kCTFontUIFontWindowTitle] = {13, NO, NO},
        [kCTFontUIFontPushButton] = {13, NO, NO},
        [kCTFontUIFontUtilityWindowTitle] = {11, NO, NO},
        [kCTFontUIFontAlertHeader] = {13, YES, NO},
        [kCTFontUIFontSystemDetail] = {12, NO, NO},
        [kCTFontUIFontEmphasizedSystemDetail] = {12, YES, NO},
        [kCTFontUIFontToolbar] = {11, NO, NO},
        [kCTFontUIFontSmallToolbar] = {10, NO, NO},
        [kCTFontUIFontMessage] = {13, NO, NO},
        [kCTFontUIFontPalette] = {11, NO, NO},
        [kCTFontUIFontToolTip] = {11, NO, NO},
        [kCTFontUIFontControlContent] = {13, NO, NO},
    };
    if ((unsigned)type >= sizeof ui / sizeof ui[0])
        return NULL;
    return (CTFontRef)load_font(ui[type].mono ? @"monospace" : @"sans-serif",
                                ui[type].bold ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL, PANGO_STYLE_NORMAL,
                                size > 0 ? size : ui[type].size, NULL);
}

#define FONT ((GFont *)font)

CTFontRef CTFontCreateCopyWithAttributes(CTFontRef font, CGFloat size, const CGAffineTransform *matrix,
                                         CTFontDescriptorRef attributes)
{
    /* the weight a descriptor asks for; its features change nothing here,
     * as shaping takes none */
    int weight = attributes ? GDescriptorWeight(attributes) : 0;
    return (CTFontRef)load_font(FONT->loadAs ?: FONT->family, weight ? weight : FONT->weight, FONT->style,
                                size > 0 ? size : FONT->size, matrix ? matrix : &FONT->matrix);
}

CTFontRef CTFontCreateCopyWithSymbolicTraits(CTFontRef font, CGFloat size, const CGAffineTransform *matrix,
                                             CTFontSymbolicTraits value, CTFontSymbolicTraits mask)
{
    int weight = FONT->weight, style = FONT->style;
    if (mask & kCTFontTraitBold)
        weight = (value & kCTFontTraitBold) ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL;
    if (mask & kCTFontTraitItalic)
        style = (value & kCTFontTraitItalic) ? PANGO_STYLE_ITALIC : PANGO_STYLE_NORMAL;
    return (CTFontRef)load_font(FONT->loadAs ?: FONT->family, weight, style, size > 0 ? size : FONT->size,
                                matrix ? matrix : &FONT->matrix);
}

CTFontRef CTFontCreateCopyWithFamily(CTFontRef font, CGFloat size, const CGAffineTransform *matrix,
                                     CFStringRef family)
{
    NSString *mapped;
    int w, s;
    parse_name((NSString *)family, &mapped, &w, &s);
    return (CTFontRef)load_font(mapped, FONT->weight, FONT->style, size > 0 ? size : FONT->size,
                                matrix ? matrix : &FONT->matrix);
}

NSString *GFontStyleName(GFont *f)
{
    const char *w = f->weight >= 800   ? "Black"
                    : f->weight >= 700 ? "Bold"
                    : f->weight >= 600 ? "SemiBold"
                    : f->weight >= 500 ? "Medium"
                    : f->weight <= 200 ? "Thin"
                    : f->weight <= 300 ? "Light"
                                       : "";
    BOOL italic = f->style != PANGO_STYLE_NORMAL;
    if (!*w && !italic)
        return @"Regular";
    return [NSString stringWithFormat:@"%s%s", w, italic ? "Italic" : ""];
}

CFStringRef CTFontCopyFamilyName(CTFontRef font) { return (CFStringRef)[FONT->family copy]; }

/* One string for each PostScript name Ferry gives, kept for good (there are
 * as many as installed faces). A Mac hands out the same name object for a
 * face whichever call asks, and apps lean on that: Java's AWT keeps the
 * interface font's name only through a dictionary that already held an equal
 * name from the font list, so its own copy was freed and every later font
 * lookup spun on it (freemac 1.396, Freeplane). */
NSString *GFontInternedName(NSString *name) __attribute__((visibility("default")));
NSString *GFontInternedName(NSString *name)
{
    static NSMutableSet *names;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    if (!name)
        return nil;
    pthread_mutex_lock(&lock);
    if (!names)
        names = [[NSMutableSet alloc] init];
    NSString *kept = [names member:name];
    if (!kept) {
        kept = [[name copy] autorelease];
        [names addObject:kept];
    }
    [[kept retain] autorelease];
    pthread_mutex_unlock(&lock);
    return kept;
}

CFStringRef CTFontCopyPostScriptName(CTFontRef font)
{
    NSString *family = [FONT->family stringByReplacingOccurrencesOfString:@" " withString:@""];
    return (CFStringRef)[GFontInternedName([NSString stringWithFormat:@"%@-%@", family, GFontStyleName(FONT)]) retain];
}

CFStringRef CTFontCopyFullName(CTFontRef font)
{
    NSString *style = GFontStyleName(FONT);
    if ([style isEqual:@"Regular"])
        return (CFStringRef)[FONT->family copy];
    return (CFStringRef)[[NSString alloc] initWithFormat:@"%@ %@", FONT->family, style];
}

CFStringRef CTFontCopyDisplayName(CTFontRef font) { return CTFontCopyFullName(font); }
CGFloat CTFontGetSize(CTFontRef font) { return FONT->size; }
CGAffineTransform CTFontGetMatrix(CTFontRef font) { return FONT->matrix; }

CTFontSymbolicTraits CTFontGetSymbolicTraits(CTFontRef font)
{
    CTFontSymbolicTraits t = 0;
    if (FONT->weight >= PANGO_WEIGHT_SEMIBOLD)
        t |= kCTFontTraitBold;
    if (FONT->style != PANGO_STYLE_NORMAL)
        t |= kCTFontTraitItalic;
    if (FONT->monospace)
        t |= kCTFontTraitMonoSpace;
    return t;
}

static hb_font_extents_t extents(GFont *f)
{
    hb_font_extents_t e;
    memset(&e, 0, sizeof e);
    hb_font_get_h_extents(f->hb, &e);
    return e;
}

CGFloat CTFontGetAscent(CTFontRef font) { return units(FONT, extents(FONT).ascender); }
CGFloat CTFontGetDescent(CTFontRef font) { return units(FONT, -extents(FONT).descender); }
CGFloat CTFontGetLeading(CTFontRef font) { return units(FONT, extents(FONT).line_gap); }
unsigned CTFontGetUnitsPerEm(CTFontRef font) { return FONT->upem; }
CFIndex CTFontGetGlyphCount(CTFontRef font) { return hb_face_get_glyph_count(hb_font_get_face(FONT->hb)); }

static CGFloat metric(GFont *f, uint32_t tag, CGFloat fallback)
{
    hb_position_t v;
    return hb_ot_metrics_get_position(f->hb, tag, &v) ? units(f, v) : fallback;
}

CGFloat CTFontGetCapHeight(CTFontRef font) { return metric(FONT, HB_TAG('c', 'p', 'h', 't'), CTFontGetAscent(font) * 0.7); }
CGFloat CTFontGetXHeight(CTFontRef font) { return metric(FONT, HB_TAG('x', 'h', 'g', 't'), CTFontGetAscent(font) * 0.5); }
CGFloat CTFontGetUnderlinePosition(CTFontRef font) { return metric(FONT, HB_TAG('u', 'n', 'd', 'o'), -FONT->size / 10); }
CGFloat CTFontGetUnderlineThickness(CTFontRef font) { return metric(FONT, HB_TAG('u', 'n', 'd', 's'), FONT->size / 15); }
CGFloat CTFontGetSlantAngle(CTFontRef font) { return FONT->style == PANGO_STYLE_NORMAL ? 0 : -12; }

CGRect CTFontGetBoundingBox(CTFontRef font)
{
    /* HarfBuzz doesn't give the font's own box; this is its usual extent. */
    CGFloat a = CTFontGetAscent(font), d = CTFontGetDescent(font);
    return CGRectMake(-FONT->size * 0.2, -d, FONT->size * 1.4, a + d);
}

bool CTFontGetGlyphsForCharacters(CTFontRef font, const UniChar *chars, CGGlyph *glyphs, CFIndex count)
{
    bool all = true;
    for (CFIndex i = 0; i < count; i++) {
        uint32_t cp = chars[i];
        BOOL pair = cp >= 0xD800 && cp < 0xDC00 && i + 1 < count && chars[i + 1] >= 0xDC00 && chars[i + 1] < 0xE000;
        if (pair)
            cp = 0x10000 + ((cp - 0xD800) << 10) + (chars[i + 1] - 0xDC00);
        hb_codepoint_t g = 0;
        if (!hb_font_get_nominal_glyph(FONT->hb, cp, &g)) {
            g = 0;
            all = false;
        }
        glyphs[i] = (CGGlyph)g;
        if (pair)
            glyphs[++i] = 0;
    }
    return all;
}

/* The characters the font has glyphs for, from its character map
 * (freemac 1.266; Chromium asks to decide which font draws a character). */
/* The marks that only steer text: direction marks and embeddings, zero
 * width spaces and joiners, the byte order mark. They draw nothing whatever
 * the font. */
static const struct { unichar from, to; } invisible_marks[] = {
    {0x200B, 0x200F}, {0x202A, 0x202E}, {0x2060, 0x2064}, {0x2066, 0x2069}, {0xFEFF, 0xFEFF},
};

static BOOL is_invisible_mark(unichar c)
{
    for (size_t i = 0; i < sizeof invisible_marks / sizeof *invisible_marks; i++)
        if (c >= invisible_marks[i].from && c <= invisible_marks[i].to)
            return YES;
    return NO;
}

CFCharacterSetRef CTFontCopyCharacterSet(CTFontRef font)
{
    NSMutableCharacterSet *set = [[NSMutableCharacterSet alloc] init];
    hb_set_t *codes = hb_set_create();
    hb_face_collect_unicodes(hb_font_get_face(FONT->hb), codes);
    hb_codepoint_t first = (hb_codepoint_t)-1, last = 0;
    while (hb_set_next_range(codes, &first, &last))
        [set addCharactersInRange:NSMakeRange(first, (NSUInteger)last - first + 1)];
    hb_set_destroy(codes);
    /* every font counts as having them: a toolkit that checks the set before
     * it draws drew them as boxes, and GTK puts a left-to-right mark in every
     * time it shows (Synfig Studio's file dialog, freemac 1.395) */
    for (size_t i = 0; i < sizeof invisible_marks / sizeof *invisible_marks; i++)
        [set addCharactersInRange:NSMakeRange(invisible_marks[i].from,
                                              invisible_marks[i].to - invisible_marks[i].from + 1u)];
    return (CFCharacterSetRef)set;
}

double CTFontGetAdvancesForGlyphs(CTFontRef font, CTFontOrientation orientation, const CGGlyph *glyphs,
                                  CGSize *advances, CFIndex count)
{
    double total = 0;
    for (CFIndex i = 0; i < count; i++) {
        CGFloat a = units(FONT, hb_font_get_glyph_h_advance(FONT->hb, glyphs[i]));
        if (advances)
            advances[i] = CGSizeMake(a, 0);
        total += a;
    }
    return total;
}

/* Where each glyph's vertical origin sits from its horizontal one, for text
 * set top to bottom: half the advance to the left and the ascent up, as a
 * Mac gives for a font with no vertical metrics (HarfBuzz's Core Text
 * functions, Xournal++, freemac 1.329). */
void CTFontGetVerticalTranslationsForGlyphs(CTFontRef font, const CGGlyph *glyphs, CGSize *translations, CFIndex count)
{
    if (!font || !translations)
        return;
    CGFloat ascent = CTFontGetAscent(font);
    for (CFIndex i = 0; i < count; i++) {
        CGFloat a = units(FONT, hb_font_get_glyph_h_advance(FONT->hb, glyphs ? glyphs[i] : 0));
        translations[i] = CGSizeMake(-a / 2, -ascent);
    }
}

CGRect CTFontGetBoundingRectsForGlyphs(CTFontRef font, CTFontOrientation orientation, const CGGlyph *glyphs,
                                       CGRect *rects, CFIndex count)
{
    CGRect all = CGRectNull;
    for (CFIndex i = 0; i < count; i++) {
        hb_glyph_extents_t e;
        CGRect r = CGRectZero;
        if (hb_font_get_glyph_extents(FONT->hb, glyphs[i], &e))
            r = CGRectStandardize(CGRectMake(units(FONT, e.x_bearing), units(FONT, e.y_bearing + e.height),
                                             units(FONT, e.width), units(FONT, -e.height)));
        if (rects)
            rects[i] = r;
        if (!CGRectIsEmpty(r))
            all = CGRectUnion(all, r);
    }
    return CGRectIsNull(all) ? CGRectZero : all;
}

CGPathRef CTFontCreatePathForGlyph(CTFontRef font, CGGlyph glyph, const CGAffineTransform *matrix)
{
    cairo_surface_t *s = cairo_image_surface_create(CAIRO_FORMAT_A8, 1, 1);
    cairo_t *cr = cairo_create(s);
    /* Flip, so the outline comes out with y going up. */
    cairo_matrix_t flip = {1, 0, 0, -1, 0, 0};
    cairo_set_matrix(cr, &flip);
    GPangoLock();
    cairo_scaled_font_t *sf = pango_cairo_font_get_scaled_font(FONT->font);
    if (sf)
        cairo_scaled_font_reference(sf);
    GPangoUnlock();
    if (sf) {
        cairo_set_scaled_font(cr, sf);
        cairo_scaled_font_destroy(sf);
    }
    cairo_glyph_t g = {glyph, 0, 0};
    cairo_glyph_path(cr, &g, 1);
    /* Read back without the flip: the outline now has y going up. */
    cairo_identity_matrix(cr);
    GPath *p = GPathFromCairo(cr);
    cairo_destroy(cr);
    cairo_surface_destroy(s);
    CGPathRef out = CGPathCreateCopyByTransformingPath((CGPathRef)p, matrix);
    [p release];
    return out;
}

void CTFontDrawGlyphs(CTFontRef font, const CGGlyph glyphs[], const CGPoint positions[], size_t count,
                      CGContextRef context)
{
    if (!count)
        return;
    cairo_glyph_t *g = malloc(count * sizeof *g);
    for (size_t i = 0; i < count; i++)
        g[i] = (cairo_glyph_t){glyphs[i], positions[i].x, -positions[i].y};
    GContext *c = (GContext *)context;
    GPangoLock();
    cairo_scaled_font_t *sf = pango_cairo_font_get_scaled_font(FONT->font);
    if (sf)
        cairo_scaled_font_reference(sf);
    GPangoUnlock();
    if (sf) {
        GContextDrawText(c, 0, 0, ^(BOOL path) {
            cairo_set_scaled_font(c->cr, sf);
            (path ? cairo_glyph_path : cairo_show_glyphs)(c->cr, g, (int)count);
        });
        cairo_scaled_font_destroy(sf);
    }
    free(g);
}

CFTypeID CTFontGetTypeID(void) { return (CFTypeID)[GFont class]; }
/* Core Text's version: one past macOS 13's kCTVersionNumber13_0, as a newer
 * Mac's is (freemac 1.NEXT: Skia checks it before using newer calls) */
uint32_t CTGetCoreTextVersion(void) { return 0x00100000; }

/* ---- paragraph styles ---------------------------------------------------------------- */

@implementation GParagraphStyle
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
/* likewise an NSParagraphStyle is a CTParagraphStyle */
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[GParagraphStyle class]; }
@end

/* A tab stop: where it is, how text lines up on it, and its options
 * (freemac 1.NEXT, for TextMate). */
@interface GTextTab : NSObject <NSCopying> {
  @public
    CTTextAlignment alignment;
    double location;
    NSDictionary *options;
}
@end
@implementation GTextTab
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (void)dealloc
{
    [options release];
    [super dealloc];
}
- (BOOL)isEqual:(id)o
{
    if (![o isKindOfClass:[GTextTab class]])
        return NO;
    GTextTab *t = o;
    return t->alignment == alignment && t->location == location &&
           (t->options == options || [t->options isEqual:options]);
}
- (NSUInteger)hash { return (NSUInteger)location * 31 + alignment; }
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[GTextTab class]; }
@end
const CFStringRef kCTTabColumnTerminatorsAttributeName = CFSTR("NSTabColumnTerminatorsAttributeName");
CFTypeID CTTextTabGetTypeID(void) { return (CFTypeID)[GTextTab class]; }
CTTextTabRef CTTextTabCreate(CTTextAlignment alignment, double location, CFDictionaryRef options)
{
    GTextTab *t = [[GTextTab alloc] init];
    t->alignment = alignment;
    t->location = location;
    t->options = [(NSDictionary *)options copy];
    return (CTTextTabRef)t;
}
CTTextAlignment CTTextTabGetAlignment(CTTextTabRef tab) { return tab ? ((GTextTab *)tab)->alignment : 0; }
double CTTextTabGetLocation(CTTextTabRef tab) { return tab ? ((GTextTab *)tab)->location : 0; }
CFDictionaryRef CTTextTabGetOptions(CTTextTabRef tab) { return tab ? (CFDictionaryRef)((GTextTab *)tab)->options : NULL; }

/* a paragraph style's tab stops, kept beside its numbers */
static char ct_tab_stops_key;
CFTypeID CTParagraphStyleGetTypeID(void) { return (CFTypeID)[GParagraphStyle class]; }
CTParagraphStyleRef CTParagraphStyleCreateCopy(CTParagraphStyleRef style)
{
    GParagraphStyle *s = (GParagraphStyle *)style, *p = [[GParagraphStyle alloc] init];
    if (s) {
        p->alignment = s->alignment;
        p->lineBreakMode = s->lineBreakMode;
        p->writingDirection = s->writingDirection;
        memcpy(p->values, s->values, sizeof p->values);
        objc_setAssociatedObject(p, &ct_tab_stops_key, objc_getAssociatedObject(s, &ct_tab_stops_key),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        p->alignment = kCTTextAlignmentNatural;
    }
    return (CTParagraphStyleRef)p;
}

CTParagraphStyleRef CTParagraphStyleCreate(const CTParagraphStyleSetting *settings, size_t count)
{
    GParagraphStyle *p = [[GParagraphStyle alloc] init];
    p->alignment = kCTTextAlignmentNatural;
    for (size_t i = 0; i < count; i++) {
        const CTParagraphStyleSetting *s = &settings[i];
        if (!s->value)
            continue;
        if (s->spec == kCTParagraphStyleSpecifierAlignment && s->valueSize >= 1)
            p->alignment = *(const uint8_t *)s->value;
        else if (s->spec == kCTParagraphStyleSpecifierLineBreakMode && s->valueSize >= 1)
            p->lineBreakMode = *(const uint8_t *)s->value;
        else if (s->spec == kCTParagraphStyleSpecifierBaseWritingDirection && s->valueSize >= 1)
            p->writingDirection = *(const uint8_t *)s->value;
        else if (s->spec == kCTParagraphStyleSpecifierTabStops && s->valueSize == sizeof(CFArrayRef))
            objc_setAssociatedObject(p, &ct_tab_stops_key, [[*(NSArray *const *)s->value copy] autorelease],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        else if ((unsigned)s->spec < 17 && s->valueSize == sizeof(CGFloat))
            p->values[s->spec] = *(const CGFloat *)s->value;
    }
    return (CTParagraphStyleRef)p;
}

bool CTParagraphStyleGetValueForSpecifier(CTParagraphStyleRef style, CTParagraphStyleSpecifier spec, size_t size,
                                          void *buffer)
{
    GParagraphStyle *p = (GParagraphStyle *)style;
    if (!buffer)
        return false;
    uint8_t byte;
    if (spec == kCTParagraphStyleSpecifierAlignment || spec == kCTParagraphStyleSpecifierLineBreakMode ||
        spec == kCTParagraphStyleSpecifierBaseWritingDirection) {
        byte = spec == kCTParagraphStyleSpecifierAlignment       ? (p ? p->alignment : kCTTextAlignmentNatural)
               : spec == kCTParagraphStyleSpecifierLineBreakMode ? (p ? p->lineBreakMode : 0)
                                                                 : (p ? p->writingDirection : 0);
        if (size < 1)
            return false;
        *(uint8_t *)buffer = byte;
        return true;
    }
    if (spec == kCTParagraphStyleSpecifierTabStops) {
        if (size < sizeof(CFArrayRef))
            return false;
        /* the style's own stops, or a Mac's default of twelve left stops 28 points apart */
        NSArray *tabs = p ? objc_getAssociatedObject(p, &ct_tab_stops_key) : nil;
        if (!tabs) {
            static NSArray *standard;
            @synchronized([GTextTab class]) {
                if (!standard) {
                    NSMutableArray *a = [NSMutableArray array];
                    for (int i = 1; i <= 12; i++)
                        [a addObject:[(id)CTTextTabCreate(kCTTextAlignmentLeft, 28.0 * i, NULL) autorelease]];
                    standard = [a copy];
                }
            }
            tabs = standard;
        }
        *(CFArrayRef *)buffer = (CFArrayRef)tabs;
        return true;
    }
    if ((unsigned)spec >= 17 || size < sizeof(CGFloat))
        return false;
    *(CGFloat *)buffer = p ? p->values[spec] : 0;
    return true;
}

/* ---- laying out attributed text ------------------------------------------------------- */

/* Text laid out by Pango, with the map from the string's UTF-16 indexes to
 * the UTF-8 byte offsets Pango works in. */
@interface GLayout : NSObject {
@public
    PangoLayout *layout;
    NSAttributedString *source;
    NSRange range;          /* of source */
    NSUInteger *offsets;    /* offsets[i] is the byte where UTF-16 unit i starts; offsets[len] the end */
    CGFloat leading;        /* largest font leading in the text */
}
@end

@implementation GLayout

- (void)dealloc
{
    if (layout)
        g_object_unref(layout);
    [source release];
    free(offsets);
    [super dealloc];
}

@end

static BOOL rgba_of(id value, double rgba[4])
{
    if (!value)
        return NO;
    if (![value isKindOfClass:[GColor class]] && [value respondsToSelector:@selector(CGColor)])
        value = ((id(*)(id, SEL))objc_msgSend)(value, @selector(CGColor));
    if (![value isKindOfClass:[GColor class]])
        return NO;
    memcpy(rgba, ((GColor *)value)->rgba, 4 * sizeof(double));
    return YES;
}

static void add_attr(PangoAttrList *list, PangoAttribute *a, unsigned start, unsigned end)
{
    a->start_index = start;
    a->end_index = end;
    pango_attr_list_insert(list, a);
}

static uint16_t c16(double v) { return (uint16_t)lround(v * 65535); }

static GLayout *make_layout(NSAttributedString *as, NSRange range, BOOL one_paragraph)
{
    GLayout *l = [[GLayout alloc] init];
    l->source = [as copy];
    l->range = range;
    NSString *text = [as.string substringWithRange:range];
    NSUInteger n = text.length;
    unichar *chars = malloc((n + 1) * sizeof *chars);
    [text getCharacters:chars range:NSMakeRange(0, n)];
    l->offsets = malloc((n + 1) * sizeof *l->offsets);
    char *utf8 = malloc(n * 3 + 1);
    size_t pos = 0;
    for (NSUInteger i = 0; i < n; i++) {
        l->offsets[i] = pos;
        uint32_t c = chars[i];
        if (c >= 0xD800 && c < 0xDC00 && i + 1 < n && chars[i + 1] >= 0xDC00 && chars[i + 1] < 0xE000) {
            c = 0x10000 + ((c - 0xD800) << 10) + (chars[i + 1] - 0xDC00);
            if (c >= 0x100000) {
                /* plane 16 is private use, for which no font here has a
                 * picture: an app's string with a symbol of its own there
                 * (Maccy's "Notifications and sounds") draws nothing for it,
                 * rather than a box of hex digits (freemac 1.283) */
                utf8[pos++] = (char)0xE2, utf8[pos++] = (char)0x80, utf8[pos++] = (char)0x8B;
                l->offsets[++i] = pos;
                continue;
            }
            utf8[pos++] = (char)(0xF0 | c >> 18);
            utf8[pos++] = (char)(0x80 | ((c >> 12) & 0x3F));
            utf8[pos++] = (char)(0x80 | ((c >> 6) & 0x3F));
            utf8[pos++] = (char)(0x80 | (c & 0x3F));
            l->offsets[++i] = pos;  /* the low half has no byte of its own */
            continue;
        }
        if (c >= 0xD800 && c < 0xE000)
            c = 0xFFFD;
        /* in a line, a line break draws nothing and takes no room, as on a
         * Mac; Pango's single-paragraph mode would draw a return-arrow symbol
         * (freemac 1.280: the end of every line in CodeEdit's editor) */
        if (one_paragraph && (c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0x85))
            c = 0x200B;
        if (c < 0x80) {
            utf8[pos++] = (char)c;
        } else if (c < 0x800) {
            utf8[pos++] = (char)(0xC0 | c >> 6);
            utf8[pos++] = (char)(0x80 | (c & 0x3F));
        } else {
            utf8[pos++] = (char)(0xE0 | c >> 12);
            utf8[pos++] = (char)(0x80 | ((c >> 6) & 0x3F));
            utf8[pos++] = (char)(0x80 | (c & 0x3F));
        }
    }
    l->offsets[n] = pos;
    utf8[pos] = 0;
    free(chars);

    GPangoLock();
    l->layout = pango_layout_new(pango_context());
    GPangoUnlock();
    pango_layout_set_text(l->layout, utf8, (int)pos);
    free(utf8);
    pango_layout_set_font_description(l->layout, default_font()->desc);

    PangoAttrList *list = pango_attr_list_new();
    /* A word too long for its line breaks between letters with no hyphen,
     * as Core Text does unless asked to hyphenate; Pango would add one
     * (Mos's title read "Mo-" over "s", freemac 1.321). */
    add_attr(list, pango_attr_insert_hyphens_new(0), 0, (unsigned)pos);
    __block CGFloat leading = 0;
    [as enumerateAttributesInRange:range
                           options:0
                        usingBlock:^(NSDictionary *attrs, NSRange r, BOOL *stop) {
                            unsigned s = (unsigned)l->offsets[r.location - range.location];
                            unsigned e = (unsigned)l->offsets[r.location + r.length - range.location];
                            GFont *font = attrs[(id)kCTFontAttributeName];
                            if (![font isKindOfClass:[GFont class]])
                                font = default_font();
                            add_attr(list, pango_attr_font_desc_new(font->desc), s, e);
                            leading = fmax(leading, CTFontGetLeading((CTFontRef)font));
                            double rgba[4] = {0, 0, 0, 1};
                            BOOL fromContext = [attrs[(id)kCTForegroundColorFromContextAttributeName] boolValue];
                            BOOL explicit = rgba_of(attrs[(id)kCTForegroundColorAttributeName], rgba) ||
                                            rgba_of(attrs[@"NSColor"], rgba);
                            if (explicit || !fromContext) {
                                add_attr(list, pango_attr_foreground_new(c16(rgba[0]), c16(rgba[1]), c16(rgba[2])), s, e);
                                /* an alpha of 0 is "not set" to Pango, so a clear colour
                                 * (a placeholder kept for its size, as Pika's) drew
                                 * opaque; 1 of 65535 is as good as clear (freemac 1.389) */
                                if (rgba[3] < 1)
                                    add_attr(list, pango_attr_foreground_alpha_new(MAX(c16(rgba[3]), 1)), s, e);
                            }
                            id kern = attrs[(id)kCTKernAttributeName];
                            if ([kern isKindOfClass:[NSNumber class]] && [kern doubleValue] != 0)
                                add_attr(list, pango_attr_letter_spacing_new((int)lround([kern doubleValue] * PANGO_SCALE)),
                                         s, e);
                            /* kCTLigatureAttributeName: 0 keeps only the ligatures the
                               script needs, 1 (the default) the usual ones, 2 adds the
                               rarer ones. JUCE asks for 0 and then counts on one glyph
                               per character. */
                            id lig = attrs[(id)kCTLigatureAttributeName];
                            if ([lig isKindOfClass:[NSNumber class]] && [lig integerValue] != 1)
                                add_attr(list, pango_attr_font_features_new([lig integerValue] == 0 ? "liga=0,clig=0,dlig=0"
                                                                                                     : "dlig=1"),
                                         s, e);
                            NSInteger underline = [attrs[(id)kCTUnderlineStyleAttributeName] integerValue];
                            if (underline & 0xff) {
                                add_attr(list, pango_attr_underline_new((underline & 0xff) == kCTUnderlineStyleDouble
                                                                            ? PANGO_UNDERLINE_DOUBLE
                                                                            : PANGO_UNDERLINE_SINGLE),
                                         s, e);
                                double u[4];
                                if (rgba_of(attrs[(id)kCTUnderlineColorAttributeName], u) ||
                                    rgba_of(attrs[@"NSUnderlineColor"], u))
                                    add_attr(list, pango_attr_underline_color_new(c16(u[0]), c16(u[1]), c16(u[2])), s, e);
                            }
                            /* AppKit's line through the text and its colour, which
                             * Ferry's AppKit draws through here: SwiftUI's
                             * strikethrough, a to-do list's done items (freemac 1.418) */
                            if ([attrs[@"NSStrikethrough"] integerValue] & 0xff) {
                                add_attr(list, pango_attr_strikethrough_new(TRUE), s, e);
                                double c[4];
                                if (rgba_of(attrs[@"NSStrikethroughColor"], c))
                                    add_attr(list, pango_attr_strikethrough_color_new(c16(c[0]), c16(c[1]), c16(c[2])), s, e);
                            }
                            /* raised (or lowered) text, in points up from the baseline */
                            id rise = attrs[@"NSBaselineOffset"];
                            if ([rise isKindOfClass:[NSNumber class]] && [rise doubleValue] != 0)
                                add_attr(list, pango_attr_rise_new((int)lround([rise doubleValue] * PANGO_SCALE)), s, e);
                            if ([attrs[(id)kCTStrokeWidthAttributeName] doubleValue] != 0)
                                GWarnOnce("outlined text (kCTStrokeWidthAttributeName)");
                            id att = attrs[attachment_key];
                            if ([att respondsToSelector:@selector(_ferryAttachmentBounds)]) {
                                CGRect b = [att _ferryAttachmentBounds];
                                PangoRectangle box = {0, (int)lround(-(b.origin.y + b.size.height) * PANGO_SCALE),
                                                      (int)lround(b.size.width * PANGO_SCALE),
                                                      (int)lround(b.size.height * PANGO_SCALE)};
                                /* the line keeps at least its font's ascent and descent */
                                double top = fmax(b.origin.y + b.size.height, CTFontGetAscent((CTFontRef)font));
                                double below = fmax(-b.origin.y, CTFontGetDescent((CTFontRef)font));
                                PangoRectangle room = {0, (int)lround(-top * PANGO_SCALE), box.width,
                                                       (int)lround((top + below) * PANGO_SCALE)};
                                for (NSUInteger i = r.location; i < NSMaxRange(r); i++)
                                    if ([as.string characterAtIndex:i] == 0xFFFC)
                                        add_attr(list, pango_attr_shape_new(&box, &room),
                                                 (unsigned)l->offsets[i - range.location],
                                                 (unsigned)l->offsets[i + 1 - range.location]);
                            }
                        }];
    pango_layout_set_attributes(l->layout, list);
    pango_attr_list_unref(list);
    l->leading = leading;
    return l;
}

/* The UTF-16 index (within the layout's text) at a byte offset. */
static NSUInteger index_for_byte(GLayout *l, int byte)
{
    NSUInteger lo = 0, hi = l->range.length;
    while (lo < hi) {
        NSUInteger mid = (lo + hi + 1) / 2;
        if (l->offsets[mid] <= (NSUInteger)byte)
            lo = mid;
        else
            hi = mid - 1;
    }
    return lo;
}

/* Whether the source character at a layout index is an invisible mark. */
static BOOL invisible_mark(GLayout *l, NSUInteger i)
{
    NSUInteger at = l->range.location + i;
    return i < l->range.length && at < l->source.length &&
           is_invisible_mark([l->source.string characterAtIndex:at]);
}

/* ---- lines ------------------------------------------------------------------------- */

@interface GLine : NSObject {
@public
    GLayout *layout;
    int index;          /* which of the layout's lines */
    NSArray *runs;      /* its glyph runs, made when first asked for */
}
@end

@implementation GLine

- (void)dealloc
{
    [runs release];
    [layout release];
    [super dealloc];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<CTLine %p>", self];
}

@end

static GLine *make_line(GLayout *layout, int index)
{
    GLine *line = [[GLine alloc] init];
    line->layout = [layout retain];
    line->index = index;
    return line;
}

#define LINE ((GLine *)line)

static PangoLayoutLine *pline(GLine *line) { return pango_layout_get_line_readonly(line->layout->layout, line->index); }

CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef string)
{
    NSAttributedString *as = (NSAttributedString *)string;
    GLayout *l = make_layout(as, NSMakeRange(0, as.length), YES);
    pango_layout_set_single_paragraph_mode(l->layout, 1);
    GLine *line = make_line(l, 0);
    [l release];
    return (CTLineRef)line;
}

CFRange CTLineGetStringRange(CTLineRef line)
{
    PangoLayoutLine *pl = pline(LINE);
    GLayout *l = LINE->layout;
    NSUInteger start = index_for_byte(l, pl->start_index), end = index_for_byte(l, pl->start_index + pl->length);
    if (LINE->index == pango_layout_get_line_count(l->layout) - 1)
        end = l->range.length;
    return CFRangeMake((CFIndex)(l->range.location + start), (CFIndex)(end - start));
}

static NSArray *line_runs(GLine *line);

/* as many as its runs hold, which leave out the marks that draw nothing */
CFIndex CTLineGetGlyphCount(CTLineRef line)
{
    CFIndex n = 0;
    for (id run in line_runs(LINE))
        n += CTRunGetGlyphCount((CTRunRef)run);
    return n;
}

double CTLineGetTypographicBounds(CTLineRef line, CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    PangoRectangle ink, logical;
    pango_layout_line_get_extents(pline(LINE), &ink, &logical);
    if (ascent)
        *ascent = -logical.y / (double)PANGO_SCALE;
    if (descent)
        *descent = (logical.height + logical.y) / (double)PANGO_SCALE;
    if (leading)
        *leading = LINE->layout->leading;
    return logical.width / (double)PANGO_SCALE;
}

CGRect CTLineGetImageBounds(CTLineRef line, CGContextRef context)
{
    PangoRectangle ink, logical;
    pango_layout_line_get_extents(pline(LINE), &ink, &logical);
    if (!ink.width || !ink.height)
        return CGRectNull;
    CGRect r = CGRectMake(ink.x / (double)PANGO_SCALE, -(ink.y + ink.height) / (double)PANGO_SCALE,
                          ink.width / (double)PANGO_SCALE, ink.height / (double)PANGO_SCALE);
    if (context)
        r = CGRectOffset(r, ((GContext *)context)->textMatrix.tx, ((GContext *)context)->textMatrix.ty);
    return r;
}

/* A line's bounds, as CTLineGetBoundsWithOptions describes them: from the
 * origin, down by the descent and up by the ascent, with the leading
 * unless it's excluded; the glyphs' own bounds when asked for those
 * (freemac 1.268, kitty). Hanging punctuation, optical bounds and language
 * extents change nothing for the scripts Pango lays out here. */
CGRect CTLineGetBoundsWithOptions(CTLineRef line, CTLineBoundsOptions options)
{
    if (!line)
        return CGRectZero;
    if (options & kCTLineBoundsUseGlyphPathBounds) {
        CGRect r = CTLineGetImageBounds(line, NULL);
        return CGRectIsNull(r) ? CGRectZero : r;
    }
    CGFloat ascent, descent, leading;
    double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    if (options & kCTLineBoundsExcludeTypographicLeading)
        leading = 0;
    return CGRectMake(0, -descent, width, ascent + descent + leading);
}

static double x_at(GLine *line, NSUInteger i)
{
    GLayout *l = line->layout;
    int x;
    pango_layout_line_index_to_x(pline(line), (int)l->offsets[i], 0, &x);
    return x / (double)PANGO_SCALE;
}

double CTLineGetTrailingWhitespaceWidth(CTLineRef line)
{
    CFRange r = CTLineGetStringRange(line);
    NSString *s = LINE->layout->source.string;
    CFIndex end = r.location + r.length, i = end;
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    while (i > r.location && [ws characterIsMember:[s characterAtIndex:i - 1]])
        i--;
    if (i == end)
        return 0;
    double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    return width - x_at(LINE, i - LINE->layout->range.location);
}

double CTLineGetPenOffsetForFlush(CTLineRef line, CGFloat flushFactor, double flushWidth)
{
    double used = CTLineGetTypographicBounds(line, NULL, NULL, NULL) - CTLineGetTrailingWhitespaceWidth(line);
    double offset = (flushWidth - used) * fmax(0, fmin(1, flushFactor));
    return offset > 0 ? offset : 0;
}

CGFloat CTLineGetOffsetForStringIndex(CTLineRef line, CFIndex charIndex, CGFloat *secondaryOffset)
{
    CFRange r = CTLineGetStringRange(line);
    GLayout *l = LINE->layout;
    CGFloat x;
    if (charIndex >= r.location + r.length)
        x = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    else if (charIndex <= r.location)
        x = x_at(LINE, r.location - l->range.location);
    else
        x = x_at(LINE, charIndex - l->range.location);
    if (secondaryOffset)
        *secondaryOffset = x;
    return x;
}

CFIndex CTLineGetStringIndexForPosition(CTLineRef line, CGPoint position)
{
    GLayout *l = LINE->layout;
    CFRange r = CTLineGetStringRange(line);
    if (position.x <= 0)
        return r.location;
    if (position.x >= CTLineGetTypographicBounds(line, NULL, NULL, NULL))
        return r.location + r.length;
    int index, trailing;
    pango_layout_line_x_to_index(pline(LINE), (int)lround(position.x * PANGO_SCALE), &index, &trailing);
    NSUInteger i = index_for_byte(l, index);
    if (trailing) {
        /* after the character: step over it (both halves of a surrogate pair) */
        NSUInteger next = i + 1;
        while (next < l->range.length && l->offsets[next] == l->offsets[i])
            next++;
        i = next;
    }
    return (CFIndex)(l->range.location + i);
}

/* Each run of the line with an NSShadow attribute: its glyphs alone (the
 * rest of the line made transparent in a copy of the layout) drawn for
 * their shadow only, so that every shadow lies under the whole line. */
static void draw_run_shadows(GLine *line, GContext *c, CGFloat x, CGFloat y)
{
    GLayout *l = line->layout;
    CFRange lr = CTLineGetStringRange((CTLineRef)line);
    if (lr.length <= 0)
        return;
    NSRange range = NSMakeRange((NSUInteger)lr.location, (NSUInteger)lr.length);
    [l->source enumerateAttribute:shadow_key
                          inRange:range
                          options:0
                       usingBlock:^(id shadow, NSRange r, BOOL *stop) {
                           double rgba[4];
                           if (![shadow respondsToSelector:@selector(shadowOffset)] ||
                               ![shadow respondsToSelector:@selector(shadowColor)] ||
                               !rgba_of([shadow shadowColor], rgba) || rgba[3] <= 0)
                               return;
                           unsigned s = (unsigned)l->offsets[r.location - l->range.location];
                           unsigned e = (unsigned)l->offsets[NSMaxRange(r) - l->range.location];
                           unsigned end = (unsigned)l->offsets[l->range.length];
                           PangoLayout *copy = pango_layout_copy(l->layout);
                           PangoAttrList *had = pango_layout_get_attributes(copy);
                           PangoAttrList *list = had ? pango_attr_list_copy(had) : pango_attr_list_new();
                           /* an alpha of 0 means "not set" to Pango; 1 is as good as clear */
                           if (s > 0)
                               add_attr(list, pango_attr_foreground_alpha_new(1), 0, s);
                           if (e < end)
                               add_attr(list, pango_attr_foreground_alpha_new(1), e, end);
                           pango_layout_set_attributes(copy, list);
                           pango_attr_list_unref(list);
                           PangoLayoutLine *pl = pango_layout_get_line_readonly(copy, line->index);
                           CGContextSaveGState((CGContextRef)c);
                           struct gstate *st = GSTATE(c);
                           st->shadowOffset = [shadow shadowOffset];
                           st->shadowBlur = [shadow respondsToSelector:@selector(shadowBlurRadius)]
                                                ? fmax(0, [shadow shadowBlurRadius])
                                                : 0;
                           memcpy(st->shadowColor, rgba, sizeof rgba);
                           c->shadowOnly = YES;
                           GContextDrawText(c, x, y, ^(BOOL path) {
                               (path ? pango_cairo_layout_line_path : pango_cairo_show_layout_line)(c->cr, pl);
                           });
                           c->shadowOnly = NO;
                           CGContextRestoreGState((CGContextRef)c);
                           g_object_unref(copy);
                       }];
}

/* The line's attachments, each drawn in the room its shape took. */
static void draw_attachments(GLine *line, GContext *c, CGFloat x, CGFloat y)
{
    GLayout *l = line->layout;
    CFRange lr = CTLineGetStringRange((CTLineRef)line);
    if (lr.length <= 0 || GSTATE(c)->textMode == kCGTextInvisible)
        return;
    PangoLayoutLine *pl = pline(line);
    NSString *string = l->source.string;
    [l->source enumerateAttribute:attachment_key
                          inRange:NSMakeRange((NSUInteger)lr.location, (NSUInteger)lr.length)
                          options:0
                       usingBlock:^(id att, NSRange r, BOOL *stop) {
                           if (![att respondsToSelector:@selector(_ferryDrawAttachmentInRect:context:)])
                               return;
                           CGRect b = [att _ferryAttachmentBounds];
                           for (NSUInteger i = r.location; i < NSMaxRange(r); i++) {
                               if ([string characterAtIndex:i] != 0xFFFC)
                                   continue;
                               int xpos = 0;
                               pango_layout_line_index_to_x(pl, (int)l->offsets[i - l->range.location], 0, &xpos);
                               CGContextSaveGState((CGContextRef)c);
                               CGContextConcatCTM((CGContextRef)c, c->textMatrix);
                               CGContextTranslateCTM((CGContextRef)c, x, y);
                               CGAffineTransform tm = c->textMatrix;
                               c->textMatrix = CGAffineTransformIdentity;
                               [att _ferryDrawAttachmentInRect:CGRectMake(xpos / (double)PANGO_SCALE, b.origin.y,
                                                                          b.size.width, b.size.height)
                                                       context:(CGContextRef)c];
                               c->textMatrix = tm;
                               CGContextRestoreGState((CGContextRef)c);
                           }
                       }];
}

static void draw_line(GLine *line, GContext *c, CGFloat x, CGFloat y)
{
    PangoLayoutLine *pl = pline(line);
    draw_run_shadows(line, c, x, y);
    GContextDrawText(c, x, y, ^(BOOL path) {
        (path ? pango_cairo_layout_line_path : pango_cairo_show_layout_line)(c->cr, pl);
    });
    draw_attachments(line, c, x, y);
}

void CTLineDraw(CTLineRef line, CGContextRef context)
{
    if (line && context)
        draw_line(LINE, (GContext *)context, 0, 0);
}

CTLineRef CTLineCreateTruncatedLine(CTLineRef line, double width, CTLineTruncationType type, CTLineRef token)
{
    if (CTLineGetTypographicBounds(line, NULL, NULL, NULL) <= width)
        return (CTLineRef)make_line(LINE->layout, LINE->index);
    if (token)
        GWarnOnce("a custom truncation token (Ferry always uses …)");
    CFRange r = CTLineGetStringRange(line);
    GLayout *l = make_layout(LINE->layout->source, NSMakeRange(r.location, r.length), YES);
    pango_layout_set_single_paragraph_mode(l->layout, 1);
    pango_layout_set_width(l->layout, (int)(width * PANGO_SCALE));
    pango_layout_set_ellipsize(l->layout, type == kCTLineTruncationStart    ? PANGO_ELLIPSIZE_START
                                          : type == kCTLineTruncationMiddle ? PANGO_ELLIPSIZE_MIDDLE
                                                                            : PANGO_ELLIPSIZE_END);
    GLine *out = make_line(l, 0);
    [l release];
    return (CTLineRef)out;
}

CFTypeID CTLineGetTypeID(void) { return (CFTypeID)[GLine class]; }

/* ---- framesetters and frames ---------------------------------------------------------- */

@interface GFramesetter : NSObject {
@public
    NSAttributedString *string;
}
@end

@implementation GFramesetter
- (void)dealloc
{
    [string release];
    [super dealloc];
}
@end

@interface GFrame : NSObject {
@public
    GLayout *layout;
    CGPathRef path;
    CGRect rect;
    NSArray *lines;
    CGPoint *origins;   /* relative to rect's origin, y going up */
    NSRange visible;
}
@end

@implementation GFrame
- (void)dealloc
{
    [layout release];
    CGPathRelease(path);
    [lines release];
    free(origins);
    [super dealloc];
}
@end

CTFramesetterRef CTFramesetterCreateWithAttributedString(CFAttributedStringRef string)
{
    GFramesetter *f = [[GFramesetter alloc] init];
    f->string = [(NSAttributedString *)string copy];
    return (CTFramesetterRef)f;
}

static NSRange full_range(GFramesetter *fs, CFRange r)
{
    NSUInteger len = fs->string.length;
    NSUInteger loc = r.location < 0 ? 0 : MIN((NSUInteger)r.location, len);
    NSUInteger n = r.length <= 0 ? len - loc : MIN((NSUInteger)r.length, len - loc);
    return NSMakeRange(loc, n);
}

/* Lays out range at the given width (or unbounded when width <= 0),
 * following the paragraph style at its start. */
static GLayout *frame_layout(GFramesetter *fs, NSRange range, CGFloat width)
{
    GLayout *l = make_layout(fs->string, range, NO);
    GParagraphStyle *style = range.length
                                 ? [fs->string attribute:(id)kCTParagraphStyleAttributeName atIndex:range.location
                                          effectiveRange:NULL]
                                 : nil;
    if (![style isKindOfClass:[GParagraphStyle class]])
        style = nil;
    int wrap = PANGO_WRAP_WORD_CHAR;
    if (style && style->lineBreakMode == kCTLineBreakByCharWrapping)
        wrap = PANGO_WRAP_CHAR;
    pango_layout_set_wrap(l->layout, wrap);
    if (width > 0 && width < 1e7 && !(style && style->lineBreakMode == kCTLineBreakByClipping))
        pango_layout_set_width(l->layout, (int)(width * PANGO_SCALE));
    if (style) {
        int align = style->alignment == kCTTextAlignmentRight    ? PANGO_ALIGN_RIGHT
                    : style->alignment == kCTTextAlignmentCenter ? PANGO_ALIGN_CENTER
                                                                 : PANGO_ALIGN_LEFT;
        if (style->alignment == kCTTextAlignmentJustified)
            GWarnOnce("justified text");
        pango_layout_set_alignment(l->layout, align);
        /* room added between lines, or lines a multiple of their height
         * apart (freemac 1.436: SwiftUI's lineSpacing, an NSTextView's
         * paragraph style) */
        CGFloat extra = style->values[kCTParagraphStyleSpecifierLineSpacingAdjustment];
        CGFloat multiple = style->values[kCTParagraphStyleSpecifierLineHeightMultiple];
        if (multiple > 0 && multiple != 1)
            pango_layout_set_line_spacing(l->layout, (float)multiple);
        else if (extra > 0)
            pango_layout_set_spacing(l->layout, (int)(extra * PANGO_SCALE));
    }
    return l;
}

/* The room after the paragraph that a line ending at index end closes, and
 * before the one that starts after its break, when the line ends one (freemac 1.438:
 * a paragraph style's paragraphSpacing and paragraphSpacingBefore). */
static CGFloat paragraph_gap(NSAttributedString *s, NSUInteger end)
{
    NSUInteger len = s.length;
    NSString *t = s.string;
#define BREAKS(c) ((c) == '\n' || (c) == '\r' || (c) == 0x2029 || (c) == 0x85)
    /* a line's range may stop before the paragraph's break or take it in */
    if (end > 0 && end <= len && BREAKS([t characterAtIndex:end - 1]))
        end--;
    if (end == 0 || end >= len || !BREAKS([t characterAtIndex:end]))
        return 0;
    NSUInteger next = end + 1;
    if ([t characterAtIndex:end] == '\r' && next < len && [t characterAtIndex:next] == '\n')
        next++;
#undef BREAKS
    if (next >= len)
        return 0;
    CGFloat gap = 0;
    GParagraphStyle *after = [s attribute:(id)kCTParagraphStyleAttributeName atIndex:end effectiveRange:NULL];
    if ([after isKindOfClass:[GParagraphStyle class]])
        gap += fmax(0, after->values[kCTParagraphStyleSpecifierParagraphSpacing]);
    GParagraphStyle *before = [s attribute:(id)kCTParagraphStyleAttributeName atIndex:next effectiveRange:NULL];
    if ([before isKindOfClass:[GParagraphStyle class]])
        gap += fmax(0, before->values[kCTParagraphStyleSpecifierParagraphSpacingBefore]);
    return gap;
}

CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef framesetter, CFRange stringRange, CGPathRef path,
                                    CFDictionaryRef frameAttributes)
{
    GFramesetter *fs = (GFramesetter *)framesetter;
    if (!fs || !path)
        return NULL;
    GFrame *f = [[GFrame alloc] init];
    f->path = CGPathRetain(path);
    CGRect rect;
    if (!CGPathIsRect(path, &rect)) {
        GWarnOnce("text frames that aren't rectangles (Ferry uses the bounding box)");
        rect = CGPathGetBoundingBox(path);
    }
    f->rect = rect;
    NSRange range = full_range(fs, stringRange);
    f->layout = frame_layout(fs, range, rect.size.width);
    int count = pango_layout_get_line_count(f->layout->layout);
    f->origins = calloc(count ? count : 1, sizeof *f->origins);
    NSMutableArray *lines = [NSMutableArray array];
    PangoLayoutIter *it = pango_layout_get_iter(f->layout->layout);
    NSUInteger end = range.location;
    double shift = 0;
    for (int i = 0; i < count; i++) {
        PangoRectangle ink, logical;
        pango_layout_iter_get_line_extents(it, &ink, &logical);
        double bottom = (logical.y + logical.height) / (double)PANGO_SCALE + shift;
        if (bottom > rect.size.height + 0.01 && i > 0)
            break;
        if (bottom > rect.size.height + 0.01) /* not even one line fits */
            break;
        double baseline = pango_layout_iter_get_baseline(it) / (double)PANGO_SCALE + shift;
        f->origins[i] = CGPointMake(logical.x / (double)PANGO_SCALE, rect.size.height - baseline);
        GLine *line = make_line(f->layout, i);
        [lines addObject:line];
        CFRange lr = CTLineGetStringRange((CTLineRef)line);
        end = (NSUInteger)(lr.location + lr.length);
        shift += paragraph_gap(fs->string, end);
        [line release];
        if (!pango_layout_iter_next_line(it))
            break;
    }
    pango_layout_iter_free(it);
    f->lines = [lines copy];
    f->visible = NSMakeRange(range.location, end - range.location);
    return (CTFrameRef)f;
}

CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef framesetter, CFRange stringRange,
                                                    CFDictionaryRef frameAttributes, CGSize constraints,
                                                    CFRange *fitRange)
{
    GFramesetter *fs = (GFramesetter *)framesetter;
    NSRange range = full_range(fs, stringRange);
    GLayout *l = frame_layout(fs, range, constraints.width);
    PangoLayoutIter *it = pango_layout_get_iter(l->layout);
    double width = 0, height = 0;
    NSUInteger end = range.location;
    int count = pango_layout_get_line_count(l->layout);
    double shift = 0;
    for (int i = 0; i < count; i++) {
        PangoRectangle ink, logical;
        pango_layout_iter_get_line_extents(it, &ink, &logical);
        double bottom = (logical.y + logical.height) / (double)PANGO_SCALE + shift;
        if (bottom > constraints.height + 0.01 && i > 0)
            break;
        height = bottom;
        width = fmax(width, (logical.x + logical.width) / (double)PANGO_SCALE);
        GLine *line = make_line(l, i);
        CFRange lr = CTLineGetStringRange((CTLineRef)line);
        end = (NSUInteger)(lr.location + lr.length);
        shift += paragraph_gap(fs->string, end);
        [line release];
        if (!pango_layout_iter_next_line(it))
            break;
    }
    pango_layout_iter_free(it);
    [l release];
    if (fitRange)
        *fitRange = CFRangeMake((CFIndex)range.location, (CFIndex)(end - range.location));
    return CGSizeMake(width, height);
}

/* ---- the typesetter (freemac 1.NEXT) ------------------------------------------------
 * CTTypesetter breaks a string into lines one at a time, the way Tk lays out its
 * text: ask how much fits at a width, then make a line of exactly that range.
 * It keeps the string as the framesetter does, so a framesetter is its own
 * typesetter. */

CTTypesetterRef CTTypesetterCreateWithAttributedString(CFAttributedStringRef string)
{
    return string ? (CTTypesetterRef)CTFramesetterCreateWithAttributedString(string) : NULL;
}

CTTypesetterRef CTTypesetterCreateWithAttributedStringAndOptions(CFAttributedStringRef string, CFDictionaryRef options)
{
    return CTTypesetterCreateWithAttributedString(string);
}

CTTypesetterRef CTFramesetterGetTypesetter(CTFramesetterRef framesetter) { return (CTTypesetterRef)framesetter; }

CFTypeID CTTypesetterGetTypeID(void) { return (CFTypeID)[GFramesetter class]; }

CTLineRef CTTypesetterCreateLine(CTTypesetterRef typesetter, CFRange stringRange)
{
    GFramesetter *fs = (GFramesetter *)typesetter;
    if (!fs)
        return NULL;
    GLayout *l = make_layout(fs->string, full_range(fs, stringRange), YES);
    pango_layout_set_single_paragraph_mode(l->layout, 1);
    GLine *line = make_line(l, 0);
    [l release];
    return (CTLineRef)line;
}

CTLineRef CTTypesetterCreateLineWithOffset(CTTypesetterRef typesetter, CFRange stringRange, double offset)
{
    return CTTypesetterCreateLine(typesetter, stringRange);
}

static BOOL hard_break(unichar c) { return c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0x85; }

/* how many UTF-16 units from start fit in width, breaking where wrap allows;
 * a hard line break ends the line and belongs to it, and at least one
 * character is always taken so that a caller looping on this moves on */
static CFIndex suggest_break(CTTypesetterRef typesetter, CFIndex start, double width, int wrap)
{
    GFramesetter *fs = (GFramesetter *)typesetter;
    if (!fs || start < 0 || (NSUInteger)start >= fs->string.length)
        return 0;
    NSString *text = fs->string.string;
    NSUInteger len = text.length, end = (NSUInteger)start;
    while (end < len && !hard_break([text characterAtIndex:end]))
        end++;
    NSUInteger count = end - (NSUInteger)start;
    if (count > 0 && width > 0 && width < 1e7) {
        GLayout *l = make_layout(fs->string, NSMakeRange((NSUInteger)start, count), NO);
        pango_layout_set_wrap(l->layout, wrap);
        pango_layout_set_width(l->layout, (int)(width * PANGO_SCALE));
        BOOL wrapped = pango_layout_get_line_count(l->layout) > 1;
        if (wrapped) {
            PangoLayoutLine *first = pango_layout_get_line_readonly(l->layout, 0);
            NSUInteger fit = index_for_byte(l, first->start_index + first->length);
            count = fit > 0 ? fit : 1;
        }
        [l release];
        if (wrapped)
            return (CFIndex)count;
    }
    if (end < len) { /* the hard break, with \r\n as one */
        count++;
        if ([text characterAtIndex:end] == '\r' && end + 1 < len && [text characterAtIndex:end + 1] == '\n')
            count++;
    }
    return (CFIndex)(count ? count : 1);
}

CFIndex CTTypesetterSuggestLineBreak(CTTypesetterRef typesetter, CFIndex startIndex, double width)
{
    return suggest_break(typesetter, startIndex, width, PANGO_WRAP_WORD_CHAR);
}

CFIndex CTTypesetterSuggestLineBreakWithOffset(CTTypesetterRef typesetter, CFIndex startIndex, double width,
                                              double offset)
{
    return CTTypesetterSuggestLineBreak(typesetter, startIndex, width);
}

CFIndex CTTypesetterSuggestClusterBreak(CTTypesetterRef typesetter, CFIndex startIndex, double width)
{
    return suggest_break(typesetter, startIndex, width, PANGO_WRAP_CHAR);
}

CFIndex CTTypesetterSuggestClusterBreakWithOffset(CTTypesetterRef typesetter, CFIndex startIndex, double width,
                                                 double offset)
{
    return CTTypesetterSuggestClusterBreak(typesetter, startIndex, width);
}

#define FRAME ((GFrame *)frame)

CFArrayRef CTFrameGetLines(CTFrameRef frame) { return (CFArrayRef)FRAME->lines; }

void CTFrameGetLineOrigins(CTFrameRef frame, CFRange range, CGPoint origins[])
{
    NSUInteger n = FRAME->lines.count;
    NSUInteger loc = (NSUInteger)range.location, len = range.length ? (NSUInteger)range.length : n - loc;
    for (NSUInteger i = 0; i < len && loc + i < n; i++)
        origins[i] = FRAME->origins[loc + i];
}

CFRange CTFrameGetStringRange(CTFrameRef frame)
{
    return CFRangeMake((CFIndex)FRAME->layout->range.location, (CFIndex)FRAME->layout->range.length);
}

CFRange CTFrameGetVisibleStringRange(CTFrameRef frame)
{
    return CFRangeMake((CFIndex)FRAME->visible.location, (CFIndex)FRAME->visible.length);
}

CGPathRef CTFrameGetPath(CTFrameRef frame) { return FRAME->path; }

void CTFrameDraw(CTFrameRef frame, CGContextRef context)
{
    /* Each line goes at its origin in the frame, whatever the text position was. */
    GContext *c = (GContext *)context;
    CGAffineTransform saved = c->textMatrix;
    c->textMatrix.tx = c->textMatrix.ty = 0;
    for (NSUInteger i = 0; i < FRAME->lines.count; i++)
        draw_line(FRAME->lines[i], c, FRAME->rect.origin.x + FRAME->origins[i].x,
                  FRAME->rect.origin.y + FRAME->origins[i].y);
    c->textMatrix = saved;
}

/* ---- glyph runs ------------------------------------------------------------------------ */

/* A line's glyph runs (CTRun): each a stretch of glyphs in one font, with one
 * set of attributes, in the order they show from left to right. A run is one
 * of Pango's glyph items; its glyphs are the font's own glyph numbers, so
 * they draw with CTFontDrawGlyphs and measure with the CTFont glyph calls,
 * and its font is the one that actually has the characters (another font
 * where the one asked for lacks them, as on a Mac). Positions are from the
 * line's origin, y up (CTRun.h). */
@interface GRun : NSObject {
@public
    GLine *line;
    CFIndex count;
    CGGlyph *glyphs;
    CGPoint *positions;
    CGSize *advances;
    CFIndex *indices;
    CFRange range;
    NSDictionary *attributes;
    double width, ascent, descent, leading;
    BOOL rtl;
}
@end

@implementation GRun
- (void)dealloc
{
    free(glyphs);
    free(positions);
    free(advances);
    free(indices);
    [attributes release];
    [super dealloc];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<CTRun %p: %ld glyphs, string range %ld+%ld>", self, (long)count,
                                      (long)range.location, (long)range.length];
}
@end

/* The CTFont that a Pango font is: the one the text asked for when it is
 * that font, else one loaded from the Pango font's own description. */
static GFont *font_of_item(PangoFont *pf, GFont *asked)
{
    if (!pf)
        return [asked retain];
    if (asked && asked->font == pf)
        return [asked retain];
    PangoFontDescription *d = pango_font_describe(pf);
    const char *family = pango_font_description_get_family(d);
    double size = pango_font_description_get_size(d) / (double)PANGO_SCALE;
    if (size <= 0 && asked)
        size = asked->size;
    GFont *f = load_font(family ? [NSString stringWithUTF8String:family] : @"sans-serif",
                         (int)pango_font_description_get_weight(d), (int)pango_font_description_get_style(d),
                         size > 0 ? size : 12, asked ? &asked->matrix : NULL);
    pango_font_description_free(d);
    return f;   /* load_font's fonts come retained */
}

static NSArray *line_runs(GLine *line)
{
    if (line->runs)
        return line->runs;
    GLayout *l = line->layout;
    NSMutableArray *runs = [NSMutableArray array];
    double pen = 0;
    for (GSList *r = pline(line)->runs; r; r = r->next) {
        PangoGlyphItem *gi = r->data;
        PangoGlyphString *gs = gi->glyphs;
        GRun *run = [[GRun alloc] init];
        run->line = line;   /* not retained: the line holds its runs */
        run->count = gs->num_glyphs;
        size_t n = (size_t)(run->count ? run->count : 1);
        run->glyphs = calloc(n, sizeof *run->glyphs);
        run->positions = calloc(n, sizeof *run->positions);
        run->advances = calloc(n, sizeof *run->advances);
        run->indices = calloc(n, sizeof *run->indices);
        run->rtl = gi->item->analysis.level & 1;

        NSUInteger first = index_for_byte(l, gi->item->offset);
        NSUInteger last = index_for_byte(l, gi->item->offset + gi->item->length);
        if (gi->item->offset + gi->item->length >= (int)l->offsets[l->range.length])
            last = l->range.length;
        run->range = CFRangeMake((CFIndex)(l->range.location + first), (CFIndex)(last - first));

        NSDictionary *attrs = l->source.length > (NSUInteger)run->range.location
                                  ? [l->source attributesAtIndex:(NSUInteger)run->range.location effectiveRange:NULL]
                                  : @{};
        GFont *asked = attrs[(id)kCTFontAttributeName];
        if (![asked isKindOfClass:[GFont class]])
            asked = default_font();
        GFont *font = font_of_item(gi->item->analysis.font, asked);
        NSMutableDictionary *a = [attrs mutableCopy];
        if (font)
            a[(id)kCTFontAttributeName] = font;
        run->attributes = a;

        hb_codepoint_t space = 0;
        if (font && font->hb)
            hb_font_get_nominal_glyph(font->hb, ' ', &space);
        double x = pen;
        CFIndex j = 0;
        for (int i = 0; i < gs->num_glyphs; i++) {
            PangoGlyphInfo *g = &gs->glyphs[i];
            PangoGlyph glyph = g->glyph;
            NSUInteger ci = index_for_byte(l, gi->item->offset + gs->log_clusters[i]);
            /* a mark that only steers text (a direction mark, a zero width
             * space or joiner) has no glyph in a Mac's run at all; Pango's
             * Mac backend counts on that, and measured the space we gave it
             * as a gap in every time GTK shows (Synfig Studio, freemac
             * 1.395) */
            if (g->geometry.width == 0 && invisible_mark(l, ci))
                continue;
            /* a character no font has, or one that draws nothing (a line
             * break or a control character): no glyph of the font's own */
            if (glyph == PANGO_GLYPH_EMPTY || glyph == PANGO_GLYPH_INVALID_INPUT)
                glyph = space;
            else if (glyph & PANGO_GLYPH_UNKNOWN_FLAG)
                glyph = 0;
            run->glyphs[j] = (CGGlyph)glyph;
            double w = g->geometry.width / (double)PANGO_SCALE;
            run->positions[j] = CGPointMake(x + g->geometry.x_offset / (double)PANGO_SCALE,
                                            -g->geometry.y_offset / (double)PANGO_SCALE);
            run->advances[j] = CGSizeMake(w, 0);
            x += w;
            run->indices[j] = (CFIndex)(l->range.location + ci);
            j++;
        }
        run->count = j;
        run->width = x - pen;
        pen = x;
        if (font) {
            run->ascent = CTFontGetAscent((CTFontRef)font);
            run->descent = CTFontGetDescent((CTFontRef)font);
            run->leading = CTFontGetLeading((CTFontRef)font);
        }
        [font release];
        [runs addObject:run];
        [run release];
    }
    line->runs = [runs copy];
    return line->runs;
}

CFArrayRef CTLineGetGlyphRuns(CTLineRef line) { return (CFArrayRef)line_runs(LINE); }

#define RUN ((GRun *)run)

/* A range of a run's glyphs: length 0 means to the end. */
static CFRange glyph_range(GRun *r, CFRange range)
{
    if (range.location < 0 || range.location > r->count)
        range.location = r->count;
    if (range.length <= 0 || range.location + range.length > r->count)
        range.length = r->count - range.location;
    return range;
}

CFTypeID CTRunGetTypeID(void) { return (CFTypeID)[GRun class]; }
CFIndex CTRunGetGlyphCount(CTRunRef run) { return run ? RUN->count : 0; }
CFDictionaryRef CTRunGetAttributes(CTRunRef run) { return (CFDictionaryRef)RUN->attributes; }
CTRunStatus CTRunGetStatus(CTRunRef run)
{
    CTRunStatus s = kCTRunStatusNoStatus;
    if (RUN->rtl)
        s |= kCTRunStatusRightToLeft;
    for (CFIndex i = 1; i < RUN->count; i++)
        if (RUN->rtl ? RUN->indices[i] > RUN->indices[i - 1] : RUN->indices[i] < RUN->indices[i - 1]) {
            s |= kCTRunStatusNonMonotonic;
            break;
        }
    return s;
}
CFRange CTRunGetStringRange(CTRunRef run) { return RUN->range; }
CGAffineTransform CTRunGetTextMatrix(CTRunRef run) { return CGAffineTransformIdentity; }

const CGGlyph *CTRunGetGlyphsPtr(CTRunRef run) { return RUN->glyphs; }
const CGPoint *CTRunGetPositionsPtr(CTRunRef run) { return RUN->positions; }
const CGSize *CTRunGetAdvancesPtr(CTRunRef run) { return RUN->advances; }
const CFIndex *CTRunGetStringIndicesPtr(CTRunRef run) { return RUN->indices; }

#define COPY_OUT(field)                                                    \
    CFRange r = glyph_range(RUN, range);                                   \
    if (buffer && r.length)                                                \
        memcpy(buffer, RUN->field + r.location, (size_t)r.length * sizeof *buffer)

void CTRunGetGlyphs(CTRunRef run, CFRange range, CGGlyph buffer[]) { COPY_OUT(glyphs); }
void CTRunGetPositions(CTRunRef run, CFRange range, CGPoint buffer[]) { COPY_OUT(positions); }
void CTRunGetAdvances(CTRunRef run, CFRange range, CGSize buffer[]) { COPY_OUT(advances); }
void CTRunGetStringIndices(CTRunRef run, CFRange range, CFIndex buffer[]) { COPY_OUT(indices); }

void CTRunGetBaseAdvancesAndOrigins(CTRunRef run, CFRange range, CGSize advancesBuffer[], CGPoint originsBuffer[])
{
    CFRange r = glyph_range(RUN, range);
    for (CFIndex i = 0; i < r.length; i++) {
        CFIndex k = r.location + i;
        if (advancesBuffer)
            advancesBuffer[i] = RUN->advances[k];
        if (originsBuffer) {
            /* where the glyph sits against where its advance starts */
            double start = k ? RUN->positions[k - 1].x + RUN->advances[k - 1].width
                             : (RUN->count ? RUN->positions[0].x : 0);
            originsBuffer[i] = CGPointMake(RUN->positions[k].x - start, RUN->positions[k].y);
        }
    }
}

double CTRunGetTypographicBounds(CTRunRef run, CFRange range, CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    if (ascent)
        *ascent = RUN->ascent;
    if (descent)
        *descent = RUN->descent;
    if (leading)
        *leading = RUN->leading;
    CFRange r = glyph_range(RUN, range);
    double w = 0;
    for (CFIndex i = 0; i < r.length; i++)
        w += RUN->advances[r.location + i].width;
    return w;
}

CGRect CTRunGetImageBounds(CTRunRef run, CGContextRef context, CFRange range)
{
    CFRange r = glyph_range(RUN, range);
    GFont *font = RUN->attributes[(id)kCTFontAttributeName];
    if (!r.length || ![font isKindOfClass:[GFont class]])
        return CGRectNull;
    CGRect *boxes = malloc((size_t)r.length * sizeof *boxes);
    CTFontGetBoundingRectsForGlyphs((CTFontRef)font, kCTFontOrientationHorizontal, RUN->glyphs + r.location, boxes,
                                    r.length);
    CGRect u = CGRectNull;
    for (CFIndex i = 0; i < r.length; i++)
        if (!CGRectIsEmpty(boxes[i]))
            u = CGRectUnion(u, CGRectOffset(boxes[i], RUN->positions[r.location + i].x,
                                            RUN->positions[r.location + i].y));
    free(boxes);
    if (context && !CGRectIsNull(u))
        u = CGRectOffset(u, ((GContext *)context)->textMatrix.tx, ((GContext *)context)->textMatrix.ty);
    return u;
}

void CTRunDraw(CTRunRef run, CGContextRef context, CFRange range)
{
    CFRange r = glyph_range(RUN, range);
    GFont *font = RUN->attributes[(id)kCTFontAttributeName];
    if (!r.length || !context || ![font isKindOfClass:[GFont class]])
        return;
    GContext *c = (GContext *)context;
    double rgba[4];
    BOOL fromContext = [RUN->attributes[(id)kCTForegroundColorFromContextAttributeName] boolValue];
    CGContextSaveGState(context);
    if (!fromContext && (rgba_of(RUN->attributes[(id)kCTForegroundColorAttributeName], rgba) ||
                         rgba_of(RUN->attributes[@"NSColor"], rgba)))
        CGContextSetRGBFillColor(context, rgba[0], rgba[1], rgba[2], rgba[3]);
    else if (!fromContext)
        CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    CGPoint *at = malloc((size_t)r.length * sizeof *at);
    for (CFIndex i = 0; i < r.length; i++)
        at[i] = CGPointMake(RUN->positions[r.location + i].x + c->textMatrix.tx,
                            RUN->positions[r.location + i].y + c->textMatrix.ty);
    CTFontDrawGlyphs((CTFontRef)font, RUN->glyphs + r.location, at, (size_t)r.length, context);
    free(at);
    CGContextRestoreGState(context);
}
