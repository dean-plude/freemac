/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Core Text's font descriptors, a font's traits, names and tables, the font
 * manager's lists, and Core Graphics' CGFont, written from Apple's public
 * Core Text and Core Graphics documentation. Qt's font database on a Mac is
 * built on these (OBS's window draws its text through Qt).
 *
 * A descriptor is a dictionary of attributes, with the same keys as
 * AppKit's NSFontDescriptor. Matching one finds the faces Pango lists for
 * its family: an installed family by any case of its name, or, for a Mac
 * family that isn't installed (Helvetica, Menlo...), its stand-in, as
 * CTFontCreateWithName chooses one. A font's tables and names come from its
 * file through HarfBuzz.
 *
 * Ferry draws only installed fonts. A font made from a file's data (an
 * application's own font) describes itself from that data, and is drawn
 * with the installed family of its name, or Pango's nearest. Fonts are
 * drawn at their default variation, so no font reports variation axes.
 */
#import "GInternal.h"
#include <pthread.h>
#include <unistd.h>

/* ---- the keys ----------------------------------------------------------------------- */

const CFStringRef kCTFontURLAttribute = (CFStringRef)@"NSCTFontFileURLAttribute";
const CFStringRef kCTFontNameAttribute = (CFStringRef)@"NSFontNameAttribute";
const CFStringRef kCTFontDisplayNameAttribute = (CFStringRef)@"NSFontVisibleNameAttribute";
const CFStringRef kCTFontFamilyNameAttribute = (CFStringRef)@"NSFontFamilyAttribute";
const CFStringRef kCTFontStyleNameAttribute = (CFStringRef)@"NSFontFaceAttribute";
const CFStringRef kCTFontTraitsAttribute = (CFStringRef)@"NSCTFontTraitsAttribute";
const CFStringRef kCTFontVariationAttribute = (CFStringRef)@"NSCTFontVariationAttribute";
const CFStringRef kCTFontSizeAttribute = (CFStringRef)@"NSFontSizeAttribute";
const CFStringRef kCTFontMatrixAttribute = (CFStringRef)@"NSFontMatrixAttribute";
const CFStringRef kCTFontCascadeListAttribute = (CFStringRef)@"NSCTFontCascadeListAttribute";
const CFStringRef kCTFontCharacterSetAttribute = (CFStringRef)@"NSCTFontCharacterSetAttribute";
const CFStringRef kCTFontFormatAttribute = (CFStringRef)@"NSCTFontFormatAttribute";
/* whether the font is turned on (a Mac's Font Book can turn one off): every
 * font here is (LibreOffice's font list, freemac 1.444) */
const CFStringRef kCTFontEnabledAttribute = (CFStringRef)@"NSCTFontEnabledAttribute";
const CFStringRef kCTFontVariationAxesAttribute = (CFStringRef)@"NSCTFontVariationAxesAttribute";
const CFStringRef kCTFontLanguagesAttribute = (CFStringRef)@"NSCTFontLanguagesAttribute";
const CFStringRef kCTFontFixedAdvanceAttribute = (CFStringRef)@"NSCTFontFixedAdvanceAttribute";
const CFStringRef kCTFontFeatureSettingsAttribute = (CFStringRef)@"NSCTFontFeatureSettingsAttribute";
const CFStringRef kCTFontFeaturesAttribute = (CFStringRef)@"NSCTFontFeaturesAttribute";
const CFStringRef kCTFontOpenTypeFeatureTag = (CFStringRef)@"CTFeatureOpenTypeTag";
const CFStringRef kCTFontOpenTypeFeatureValue = (CFStringRef)@"CTFeatureOpenTypeValue";
const CFStringRef kCTFontFeatureTypeIdentifierKey = (CFStringRef)@"CTFeatureTypeIdentifier";
const CFStringRef kCTFontFeatureSelectorIdentifierKey = (CFStringRef)@"CTFeatureSelectorIdentifier";
const CFStringRef kCTFontCollectionRemoveDuplicatesOption = (CFStringRef)@"NSFontCollectionRemoveDuplicatesOption";

const CFStringRef kCTFontSymbolicTrait = (CFStringRef)@"NSCTFontSymbolicTrait";
const CFStringRef kCTFontWeightTrait = (CFStringRef)@"NSCTFontWeightTrait";
const CFStringRef kCTFontWidthTrait = (CFStringRef)@"NSCTFontProportionTrait";
const CFStringRef kCTFontSlantTrait = (CFStringRef)@"NSCTFontSlantTrait";

const CGFloat kCTFontWeightUltraLight = -0.8, kCTFontWeightThin = -0.6, kCTFontWeightLight = -0.4,
              kCTFontWeightRegular = 0, kCTFontWeightMedium = 0.23, kCTFontWeightSemibold = 0.3,
              kCTFontWeightBold = 0.4, kCTFontWeightHeavy = 0.56, kCTFontWeightBlack = 0.62;

const CFStringRef kCTFontCopyrightNameKey = (CFStringRef)@"Copyright";
const CFStringRef kCTFontFamilyNameKey = (CFStringRef)@"Family";
const CFStringRef kCTFontSubFamilyNameKey = (CFStringRef)@"Subfamily";
const CFStringRef kCTFontStyleNameKey = (CFStringRef)@"Style";
const CFStringRef kCTFontUniqueNameKey = (CFStringRef)@"UniqueID";
const CFStringRef kCTFontFullNameKey = (CFStringRef)@"Full";
const CFStringRef kCTFontVersionNameKey = (CFStringRef)@"Version";
const CFStringRef kCTFontPostScriptNameKey = (CFStringRef)@"PostScript";
const CFStringRef kCTFontTrademarkNameKey = (CFStringRef)@"Trademark";
const CFStringRef kCTFontManufacturerNameKey = (CFStringRef)@"Manufacturer";
const CFStringRef kCTFontDesignerNameKey = (CFStringRef)@"Designer";
const CFStringRef kCTFontDescriptionNameKey = (CFStringRef)@"Description";
const CFStringRef kCTFontVendorURLNameKey = (CFStringRef)@"VendorURL";
const CFStringRef kCTFontDesignerURLNameKey = (CFStringRef)@"DesignerURL";
const CFStringRef kCTFontLicenseNameKey = (CFStringRef)@"License";
const CFStringRef kCTFontLicenseURLNameKey = (CFStringRef)@"LicenseURL";
const CFStringRef kCTFontSampleTextNameKey = (CFStringRef)@"SampleText";
const CFStringRef kCTFontPostScriptCIDNameKey = (CFStringRef)@"CIDFontName";

const CFStringRef kCTFontVariationAxisIdentifierKey = (CFStringRef)@"NSCTVariationAxisIdentifier";
const CFStringRef kCTFontVariationAxisMinimumValueKey = (CFStringRef)@"NSCTVariationAxisMinimumValue";
const CFStringRef kCTFontVariationAxisMaximumValueKey = (CFStringRef)@"NSCTVariationAxisMaximumValue";
const CFStringRef kCTFontVariationAxisDefaultValueKey = (CFStringRef)@"NSCTVariationAxisDefaultValue";
const CFStringRef kCTFontVariationAxisNameKey = (CFStringRef)@"NSCTVariationAxisName";
const CFStringRef kCTFontVariationAxisHiddenKey = (CFStringRef)@"NSCTVariationAxisHidden";

#define FONT ((GFont *)font)

/* ---- weights, widths and slants ---------------------------------------------------------- */

/* Core Text's weights (-1 to 1) for CSS's (100 to 900), as a Mac pairs them. */
static const struct { int css; CGFloat ct; } weight_steps[] = {
    {100, -0.8}, {200, -0.6}, {300, -0.4}, {400, 0}, {500, 0.23}, {600, 0.3}, {700, 0.4}, {800, 0.56}, {900, 0.62},
};
enum { N_WEIGHTS = sizeof weight_steps / sizeof weight_steps[0] };

static CGFloat ct_weight(int css)
{
    if (css <= weight_steps[0].css)
        return weight_steps[0].ct;
    for (int i = 1; i < N_WEIGHTS; i++)
        if (css <= weight_steps[i].css) {
            double t = (double)(css - weight_steps[i - 1].css) / (weight_steps[i].css - weight_steps[i - 1].css);
            return weight_steps[i - 1].ct + t * (weight_steps[i].ct - weight_steps[i - 1].ct);
        }
    return weight_steps[N_WEIGHTS - 1].ct;
}

static int css_weight(CGFloat ct)
{
    if (ct <= weight_steps[0].ct)
        return weight_steps[0].css;
    for (int i = 1; i < N_WEIGHTS; i++)
        if (ct <= weight_steps[i].ct) {
            double t = (ct - weight_steps[i - 1].ct) / (weight_steps[i].ct - weight_steps[i - 1].ct);
            return (int)lround(weight_steps[i - 1].css + t * (weight_steps[i].css - weight_steps[i - 1].css));
        }
    return weight_steps[N_WEIGHTS - 1].css;
}

/* Pango's widths run from 0 (ultra-condensed) to 8 (ultra-expanded), 4 being normal. */
enum { STRETCH_NORMAL = 4 };
/* An italic face's slant trait: small and positive, as a Mac's italic faces report. */
static const CGFloat italic_slant = 0.07;

static NSDictionary *traits_dict(int weight, int style, int stretch, BOOL monospace)
{
    uint32_t symbolic = 0;
    if (weight >= PANGO_WEIGHT_SEMIBOLD)
        symbolic |= kCTFontTraitBold;
    if (style != PANGO_STYLE_NORMAL)
        symbolic |= kCTFontTraitItalic;
    if (monospace)
        symbolic |= kCTFontTraitMonoSpace;
    if (stretch < STRETCH_NORMAL)
        symbolic |= kCTFontTraitCondensed;
    else if (stretch > STRETCH_NORMAL)
        symbolic |= kCTFontTraitExpanded;
    return @{
        (id)kCTFontSymbolicTrait : @(symbolic),
        (id)kCTFontWeightTrait : @(ct_weight(weight)),
        (id)kCTFontWidthTrait : @((stretch - STRETCH_NORMAL) / 4.0),
        (id)kCTFontSlantTrait : @(style != PANGO_STYLE_NORMAL ? italic_slant : 0.0),
    };
}

static NSString *squeeze(NSString *s) { return [s stringByReplacingOccurrencesOfString:@" " withString:@""]; }

static NSString *full_name(NSString *family, NSString *style)
{
    if (!style.length || [style caseInsensitiveCompare:@"Regular"] == NSOrderedSame)
        return family;
    return [NSString stringWithFormat:@"%@ %@", family, style];
}

/* ---- descriptors ------------------------------------------------------------------------- */

@interface GFontDescriptor : NSObject <NSCopying> {
@public
    NSDictionary *attrs;
}
@end

@implementation GFontDescriptor
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (void)dealloc
{
    [attrs release];
    [super dealloc];
}
- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[GFontDescriptor class]] && [attrs isEqual:((GFontDescriptor *)other)->attrs];
}
- (NSUInteger)hash { return attrs.hash; }
- (NSDictionary *)fontAttributes { return attrs; }
- (NSString *)description { return [NSString stringWithFormat:@"<CTFontDescriptor %p> %@", self, attrs]; }
@end

CTFontDescriptorRef GFontDescriptorMake(NSDictionary *attrs);
NSDictionary *GFontDescriptorAttributes(CTFontDescriptorRef descriptor);
id GFontInstalledFaceAttribute(NSDictionary *attributes, NSString *attribute); /* CoreTextFonts.m */

static CTFontDescriptorRef make_descriptor(NSDictionary *attrs) { return GFontDescriptorMake(attrs); }
CTFontDescriptorRef GFontDescriptorMake(NSDictionary *attrs)
{
    GFontDescriptor *d = [[GFontDescriptor alloc] init];
    d->attrs = [attrs copy] ?: [[NSDictionary alloc] init];
    return (CTFontDescriptorRef)d;
}

/* A descriptor's attributes; AppKit's NSFontDescriptor passed as one answers too. */
static NSDictionary *attrs_of(CTFontDescriptorRef descriptor) { return GFontDescriptorAttributes(descriptor); }

/* The weight a descriptor asks for, from 100 to 900: a variable font's
 * weight axis ('wght', on the same scale), else its weight trait; 0 when it
 * asks for none (freemac 1.368: Ghostty sets its fonts' weight this way). */
int GDescriptorWeight(CTFontDescriptorRef descriptor)
{
    NSDictionary *a = attrs_of(descriptor);
    id v = [a[(id)kCTFontVariationAttribute] objectForKey:@(0x77676874)];
    if ([v respondsToSelector:@selector(doubleValue)] && [v doubleValue] >= 1)
        return (int)fmin(fmax(lround([v doubleValue]), 100), 900);
    id w = [a[(id)kCTFontTraitsAttribute] objectForKey:(id)kCTFontWeightTrait];
    if ([w respondsToSelector:@selector(doubleValue)])
        return css_weight([w doubleValue]);
    return 0;
}
NSDictionary *GFontDescriptorAttributes(CTFontDescriptorRef descriptor)
{
    id d = (id)descriptor;
    if ([d isKindOfClass:[GFontDescriptor class]])
        return ((GFontDescriptor *)d)->attrs;
    if ([d respondsToSelector:@selector(fontAttributes)])
        return [d fontAttributes];
    return nil;
}

CTFontDescriptorRef CTFontDescriptorCreateWithAttributes(CFDictionaryRef attributes)
{
    return make_descriptor((NSDictionary *)attributes);
}

CTFontDescriptorRef CTFontDescriptorCreateWithNameAndSize(CFStringRef name, CGFloat size)
{
    NSMutableDictionary *a = [NSMutableDictionary dictionary];
    if (name)
        a[(id)kCTFontNameAttribute] = (NSString *)name;
    if (size > 0)
        a[(id)kCTFontSizeAttribute] = @(size);
    return make_descriptor(a);
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithAttributes(CTFontDescriptorRef original, CFDictionaryRef attributes)
{
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:attrs_of(original) ?: @{}];
    [a addEntriesFromDictionary:(NSDictionary *)attributes ?: @{}];
    return make_descriptor(a);
}

/* A copy with one variation axis set (freemac 1.368: Ghostty asks for its
 * font's weight this way). The value is kept in the variation attribute, as
 * a Mac keeps it; fonts are drawn at their default variation (see the top of
 * this file), so the font found is the same. */
CTFontDescriptorRef CTFontDescriptorCreateCopyWithVariation(CTFontDescriptorRef original, CFNumberRef variationIdentifier,
                                                            CGFloat variationValue)
{
    if (!variationIdentifier)
        return original ? (CTFontDescriptorRef)CFRetain(original) : NULL;
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:attrs_of(original) ?: @{}];
    NSMutableDictionary *v = [NSMutableDictionary dictionaryWithDictionary:a[(id)kCTFontVariationAttribute] ?: @{}];
    v[(NSNumber *)variationIdentifier] = @(variationValue);
    a[(id)kCTFontVariationAttribute] = v;
    return make_descriptor(a);
}

/* A copy with one OpenType feature set, by its tag and value. */
CTFontDescriptorRef CTFontDescriptorCreateCopyWithFeature(CTFontDescriptorRef original, CFNumberRef featureTypeIdentifier,
                                                          CFNumberRef featureSelectorIdentifier)
{
    if (!featureTypeIdentifier || !featureSelectorIdentifier)
        return original ? (CTFontDescriptorRef)CFRetain(original) : NULL;
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:attrs_of(original) ?: @{}];
    NSMutableArray *f = [NSMutableArray arrayWithArray:a[(id)kCTFontFeatureSettingsAttribute] ?: @[]];
    [f addObject:@{(id)kCTFontFeatureTypeIdentifierKey: (NSNumber *)featureTypeIdentifier,
                   (id)kCTFontFeatureSelectorIdentifierKey: (NSNumber *)featureSelectorIdentifier}];
    a[(id)kCTFontFeatureSettingsAttribute] = f;
    return make_descriptor(a);
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithFamily(CTFontDescriptorRef original, CFStringRef family)
{
    if (!family)
        return NULL;
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:attrs_of(original) ?: @{}];
    [a removeObjectForKey:(id)kCTFontNameAttribute];
    [a removeObjectForKey:(id)kCTFontDisplayNameAttribute];
    a[(id)kCTFontFamilyNameAttribute] = (NSString *)family;
    return make_descriptor(a);
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorRef original,
                                                                 CTFontSymbolicTraits value, CTFontSymbolicTraits mask)
{
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:attrs_of(original) ?: @{}];
    NSMutableDictionary *t = [NSMutableDictionary dictionaryWithDictionary:a[(id)kCTFontTraitsAttribute] ?: @{}];
    uint32_t s = [t[(id)kCTFontSymbolicTrait] unsignedIntValue];
    s = (s & ~(uint32_t)mask) | ((uint32_t)value & (uint32_t)mask);
    t[(id)kCTFontSymbolicTrait] = @(s);
    /* the weight and slant follow the bold and italic bits */
    if (mask & kCTFontTraitBold)
        t[(id)kCTFontWeightTrait] = @((value & kCTFontTraitBold) ? kCTFontWeightBold : kCTFontWeightRegular);
    if (mask & kCTFontTraitItalic)
        t[(id)kCTFontSlantTrait] = @((value & kCTFontTraitItalic) ? italic_slant : 0.0);
    a[(id)kCTFontTraitsAttribute] = t;
    [a removeObjectForKey:(id)kCTFontNameAttribute];
    [a removeObjectForKey:(id)kCTFontStyleNameAttribute];
    [a removeObjectForKey:(id)kCTFontDisplayNameAttribute];
    return make_descriptor(a);
}

CFDictionaryRef CTFontDescriptorCopyAttributes(CTFontDescriptorRef descriptor)
{
    return (CFDictionaryRef)[attrs_of(descriptor) copy];
}

CFTypeRef CTFontDescriptorCopyAttribute(CTFontDescriptorRef descriptor, CFStringRef attribute)
{
    NSDictionary *a = attrs_of(descriptor);
    id v = attribute ? [a objectForKey:(id)attribute] : nil;
    if (!v && attribute)   /* one that names an installed font answers for it */
        v = GFontInstalledFaceAttribute(a, (NSString *)attribute);
    return (CFTypeRef)[v retain];
}

CFTypeID CTFontDescriptorGetTypeID(void) { return (CFTypeID)[GFontDescriptor class]; }

/* An attribute in the user's language, and which language that was: Ferry's
 * font names come in one language, so the attribute as it is, with no
 * language named (Apple's CTFontDescriptor documentation; freemac 1.266). */
CFTypeRef CTFontDescriptorCopyLocalizedAttribute(CTFontDescriptorRef descriptor, CFStringRef attribute,
                                                 CFStringRef *language)
{
    if (language)
        *language = NULL;
    return CTFontDescriptorCopyAttribute(descriptor, attribute);
}

/* Whether a descriptor names the system's interface font. Chromium declares
 * this private call in its own source; the Mac's interface font names start
 * with a full stop (".AppleSystemUIFont"), as Ferry's stand-in does. */
bool CTFontDescriptorIsSystemUIFont(CTFontDescriptorRef descriptor)
{
    NSDictionary *a = attrs_of(descriptor);
    id name = a[(id)kCTFontNameAttribute] ?: a[(id)kCTFontFamilyNameAttribute];
    return [name isKindOfClass:[NSString class]] && [name hasPrefix:@"."];
}

/* ---- the installed families and their faces ---------------------------------------------- */

/* Generic names fontconfig answers to, which aren't families of their own. */
static BOOL generic_family(NSString *name)
{
    static NSSet *names;
    if (!names)
        names = [[NSSet setWithArray:@[ @"sans", @"sans-serif", @"serif", @"monospace", @"mono", @"system-ui",
                                        @"cursive", @"fantasy", @"emoji", @"math" ]] retain];
    return [names containsObject:[name lowercaseString]];
}

/* Pango's families by their lower-case names, read again once a program's
 * own font is added (all_families is then nil). Each family and its font
 * map are kept (a reference each, never let go): Pango's default font map
 * is the calling thread's, and goes when that thread ends, but the list is
 * shared by every thread (freemac 1.273: Firefox lists fonts on a thread
 * that then ends, and its main thread kept matching against the list). */
static NSDictionary *all_families;
static pthread_mutex_t families_lock = PTHREAD_MUTEX_INITIALIZER;
static NSDictionary *families(void)
{
    pthread_mutex_lock(&families_lock);
    NSDictionary *all = [[all_families retain] autorelease];
    pthread_mutex_unlock(&families_lock);
    if (all)
        return all;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    PangoFontFamily **list = NULL;
    int count = 0;
    GPangoLock();   /* not while a program's font is being added (below) */
    PangoFontMap *map = GPangoFontMap();
    g_object_ref(map);
    pango_font_map_list_families(map, &list, &count);
    GPangoUnlock();
    for (int i = 0; i < count; i++) {
        const char *name = pango_font_family_get_name(list[i]);
        /* not the names a program's own font files are also listed under */
        if (name && !generic_family(@(name)) && strncmp(name, "FerryFile ", 10))
            d[[@(name) lowercaseString]] = [NSValue valueWithPointer:g_object_ref(list[i])];
    }
    g_free(list);
    all = [[d copy] autorelease];
    pthread_mutex_lock(&families_lock);
    if (!all_families)
        all_families = [all retain];
    pthread_mutex_unlock(&families_lock);
    return all;
}

static PangoFontFamily *family_named(NSString *name)
{
    return name ? [families()[[name lowercaseString]] pointerValue] : NULL;
}

/* The installed family a family name stands for: itself, in any case, or a
 * Mac family's stand-in. */
static PangoFontFamily *resolve_family(NSString *name)
{
    PangoFontFamily *f = family_named(name);
    if (f || !name)
        return f;
    NSString *mac = GFontMacFamily(name);
    if (!mac)
        return NULL;
    GFont *font = GFontLoad(mac, PANGO_WEIGHT_NORMAL, PANGO_STYLE_NORMAL, 12, NULL);
    f = family_named(font ? font->family : nil);
    [font release];
    return f;
}

static NSString *family_name(PangoFontFamily *family) { return @(pango_font_family_get_name(family)); }

/* A face of an installed family, as a descriptor's attributes. */
static NSDictionary *face_attrs(PangoFontFamily *family, PangoFontFace *face)
{
    PangoFontDescription *pd = pango_font_face_describe(face);
    int weight = pango_font_description_get_weight(pd);
    int style = pango_font_description_get_style(pd);
    int stretch = pango_font_description_get_stretch(pd);
    pango_font_description_free(pd);
    NSString *fam = family_name(family);
    const char *fn = pango_font_face_get_face_name(face);
    NSString *styleName = fn ? @(fn) : @"Regular";
    return @{
        (id)kCTFontNameAttribute : [NSString stringWithFormat:@"%@-%@", squeeze(fam), squeeze(styleName)],
        (id)kCTFontFamilyNameAttribute : fam,
        (id)kCTFontStyleNameAttribute : styleName,
        (id)kCTFontDisplayNameAttribute : full_name(fam, styleName),
        (id)kCTFontTraitsAttribute : traits_dict(weight, style, stretch, pango_font_family_is_monospace(family)),
    };
}

/* A family's own faces (Pango's synthesized bold and italic left out: those
 * who draw a family make their own). */
static NSArray *family_faces(PangoFontFamily *family)
{
    NSMutableArray *out = [NSMutableArray array];
    PangoFontFace **faces = NULL;
    int count = 0;
    pango_font_family_list_faces(family, &faces, &count);
    for (int i = 0; i < count; i++)
        if (!pango_font_face_is_synthesized(faces[i]))
            [out addObject:face_attrs(family, faces[i])];
    g_free(faces);
    return out;
}

static NSInteger symbolic_of(NSDictionary *traits) { return [traits[(id)kCTFontSymbolicTrait] integerValue]; }

/* How far a face is from what was asked for: its weight, then its slant. */
static double distance(NSDictionary *face, NSDictionary *want)
{
    NSDictionary *ft = face[(id)kCTFontTraitsAttribute];
    double d = 0;
    id w = want[(id)kCTFontWeightTrait];
    NSInteger ws = symbolic_of(want);
    double target = w ? [w doubleValue] : (ws & kCTFontTraitBold) ? kCTFontWeightBold : kCTFontWeightRegular;
    d += fabs([ft[(id)kCTFontWeightTrait] doubleValue] - target);
    BOOL italic = [want[(id)kCTFontSlantTrait] doubleValue] > 0 || (ws & kCTFontTraitItalic);
    if (italic != (([ft[(id)kCTFontSlantTrait] doubleValue]) > 0))
        d += 2;
    d += fabs([ft[(id)kCTFontWidthTrait] doubleValue] - [want[(id)kCTFontWidthTrait] doubleValue]);
    return d;
}

static BOOL same_style(NSString *a, NSString *b)
{
    return [squeeze(a) caseInsensitiveCompare:squeeze(b)] == NSOrderedSame;
}

/* The faces a descriptor matches, best first, or nil. */
static NSArray *matching_faces(NSDictionary *a)
{
    NSString *family = a[(id)kCTFontFamilyNameAttribute];
    NSString *name = a[(id)kCTFontNameAttribute];
    NSString *style = a[(id)kCTFontStyleNameAttribute];
    NSDictionary *want = a[(id)kCTFontTraitsAttribute] ?: @{};
    if (!family && name) {
        /* a font name: the family and face CTFontCreateWithName gives it */
        GFont *f = (GFont *)CTFontCreateWithName((CFStringRef)name, 12, NULL);
        if (!f)
            return nil;
        family = [[f->family copy] autorelease];
        if (!style)
            style = GFontStyleName(f);
        [f release];
    }
    PangoFontFamily *fam = resolve_family(family);
    if (!fam)
        return nil;
    NSArray *faces = family_faces(fam);
    if (style) {
        NSArray *named = [faces filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id f, NSDictionary *b) {
                                    return same_style(f[(id)kCTFontStyleNameAttribute], style);
                                }]];
        if (named.count)
            return named;
    }
    /* no traits asked for: the regular face first, as a family's own font
     * is on a Mac (Helvetica's Regular, not Inter's Thin; freemac 1.395) */
    return [faces sortedArrayUsingComparator:^NSComparisonResult(id x, id y) {
        double dx = distance(x, want), dy = distance(y, want);
        return dx < dy ? NSOrderedAscending : dx > dy ? NSOrderedDescending : NSOrderedSame;
    }];
}

/* A face of the installed family standing in for a Mac one (DejaVu Sans
 * Mono for Menlo), named as the Mac family's: an app that asks for Menlo's
 * faces looks for that family in what it gets back, and asks for them again
 * by those names (freemac 1.272, Alacritty) */
static NSDictionary *named_for(NSDictionary *face, NSString *mac)
{
    NSMutableDictionary *f = [[face mutableCopy] autorelease];
    NSString *style = face[(id)kCTFontStyleNameAttribute];
    if (!style.length || [style caseInsensitiveCompare:@"Book"] == NSOrderedSame ||
        [style caseInsensitiveCompare:@"Roman"] == NSOrderedSame)
        style = @"Regular";
    BOOL regular = [style isEqualToString:@"Regular"];
    f[(id)kCTFontFamilyNameAttribute] = mac;
    f[(id)kCTFontStyleNameAttribute] = style;
    f[(id)kCTFontDisplayNameAttribute] = regular ? mac : [NSString stringWithFormat:@"%@ %@", mac, style];
    f[(id)kCTFontNameAttribute] = [NSString stringWithFormat:@"%@-%@",
        [mac stringByReplacingOccurrencesOfString:@" " withString:@""],
        [style stringByReplacingOccurrencesOfString:@" " withString:@""]];
    return f;
}

CFArrayRef CTFontDescriptorCreateMatchingFontDescriptors(CTFontDescriptorRef descriptor, CFSetRef mandatoryAttributes)
{
    (void)mandatoryAttributes;
    NSDictionary *a = attrs_of(descriptor);
    NSArray *faces = matching_faces(a);
    if (!faces.count)
        return NULL;
    NSString *asked = a[(id)kCTFontFamilyNameAttribute];
    NSString *got = faces[0][(id)kCTFontFamilyNameAttribute];
    BOOL standin = [asked isKindOfClass:[NSString class]] && [got isKindOfClass:[NSString class]] &&
                   [squeeze(asked) caseInsensitiveCompare:squeeze(got)] != NSOrderedSame;
    NSMutableArray *out = [[NSMutableArray alloc] initWithCapacity:faces.count];
    for (NSDictionary *f in faces) {
        if (standin)
            f = named_for(f, asked);
        CTFontDescriptorRef d = make_descriptor(f);
        [out addObject:(id)d];
        CFRelease(d);
    }
    return (CFArrayRef)out;
}

CTFontDescriptorRef CTFontDescriptorCreateMatchingFontDescriptor(CTFontDescriptorRef descriptor,
                                                                 CFSetRef mandatoryAttributes)
{
    (void)mandatoryAttributes;
    NSDictionary *a = attrs_of(descriptor);
    NSArray *faces = matching_faces(a);
    if (!faces.count)
        return NULL;
    NSMutableDictionary *best = [NSMutableDictionary dictionaryWithDictionary:faces[0]];
    if (a[(id)kCTFontSizeAttribute])
        best[(id)kCTFontSizeAttribute] = a[(id)kCTFontSizeAttribute];
    return make_descriptor(best);
}

/* ---- fonts from descriptors ---------------------------------------------------------------- */

CTFontRef CTFontCreateWithFontDescriptor(CTFontDescriptorRef descriptor, CGFloat size, const CGAffineTransform *matrix)
{
    NSDictionary *a = attrs_of(descriptor);
    if (size <= 0)
        size = [a[(id)kCTFontSizeAttribute] doubleValue];
    if (size <= 0)
        size = 12;
    NSString *family = a[(id)kCTFontFamilyNameAttribute];
    NSString *name = a[(id)kCTFontNameAttribute];
    NSString *loadAs = a[GFontLoadAsAttribute];
    if (loadAs && GFontFileFamily(loadAs)) {
        /* a face of a program's own font file: that file's face, by its own name */
        NSDictionary *t = a[(id)kCTFontTraitsAttribute];
        NSInteger s = symbolic_of(t);
        id w = t[(id)kCTFontWeightTrait];
        int weight = w ? css_weight([w doubleValue]) : (s & kCTFontTraitBold) ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL;
        int style = (s & kCTFontTraitItalic) || [t[(id)kCTFontSlantTrait] doubleValue] > 0 ? PANGO_STYLE_ITALIC : PANGO_STYLE_NORMAL;
        CTFontRef f = (CTFontRef)GFontLoad(loadAs, weight, style, size, matrix);
        if (f)
            return f;
    }
    if (!family)
        return CTFontCreateWithName((CFStringRef)name, size, matrix);
    PangoFontFamily *fam = resolve_family(family);
    NSString *installed = fam ? family_name(fam) : family;
    int weight = PANGO_WEIGHT_NORMAL, style = PANGO_STYLE_NORMAL;
    NSArray *faces = fam ? matching_faces(a) : nil;
    NSDictionary *t = faces.count ? faces[0][(id)kCTFontTraitsAttribute] : a[(id)kCTFontTraitsAttribute];
    if (t) {
        NSInteger s = symbolic_of(t);
        id w = t[(id)kCTFontWeightTrait];
        weight = w ? css_weight([w doubleValue]) : (s & kCTFontTraitBold) ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL;
        if ((s & kCTFontTraitItalic) || [t[(id)kCTFontSlantTrait] doubleValue] > 0)
            style = PANGO_STYLE_ITALIC;
    }
    return (CTFontRef)GFontLoad(installed, weight, style, size, matrix);
}

/* The installed face a font is: the face of its family with its weight and style. */
static NSDictionary *font_face(GFont *f)
{
    PangoFontFamily *fam = family_named(f->family);
    if (!fam)
        return nil;
    NSDictionary *best = nil;
    double gap = INFINITY;
    for (NSDictionary *face in family_faces(fam)) {
        NSDictionary *t = face[(id)kCTFontTraitsAttribute];
        double d = fabs([t[(id)kCTFontWeightTrait] doubleValue] - ct_weight(f->weight));
        if ((symbolic_of(t) & kCTFontTraitItalic) != (f->style != PANGO_STYLE_NORMAL ? kCTFontTraitItalic : 0))
            d += 2;
        if (d < gap)
            gap = d, best = face;
    }
    return best;
}

CFDictionaryRef CTFontCopyTraits(CTFontRef font)
{
    if (!font)
        return NULL;
    NSDictionary *t = traits_dict(FONT->weight, FONT->style, STRETCH_NORMAL, FONT->monospace);
    return (CFDictionaryRef)[t copy];
}

CTFontDescriptorRef CTFontCopyFontDescriptor(CTFontRef font)
{
    if (!font)
        return NULL;
    NSDictionary *face = font_face(FONT);
    NSString *style = face ? face[(id)kCTFontStyleNameAttribute] : GFontStyleName(FONT);
    NSDictionary *t = [(NSDictionary *)CTFontCopyTraits(font) autorelease];
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:@{
        (id)kCTFontNameAttribute : [(NSString *)CTFontCopyPostScriptName(font) autorelease],
        (id)kCTFontFamilyNameAttribute : FONT->family,
        (id)kCTFontStyleNameAttribute : style,
        (id)kCTFontDisplayNameAttribute : full_name(FONT->family, style),
        (id)kCTFontSizeAttribute : @(FONT->size),
        (id)kCTFontTraitsAttribute : t,
    }];
    if (FONT->loadAs)
        a[GFontLoadAsAttribute] = FONT->loadAs;
    return make_descriptor(a);
}

CFTypeRef CTFontCopyAttribute(CTFontRef font, CFStringRef attribute)
{
    CTFontDescriptorRef d = CTFontCopyFontDescriptor(font);
    CFTypeRef v = CTFontDescriptorCopyAttribute(d, attribute);
    if (d)
        CFRelease(d);
    return v;
}

/* ---- names, tables and glyph names ------------------------------------------------------------ */

static hb_face_t *face_of(CTFontRef font) { return font ? hb_font_get_face(FONT->hb) : NULL; }

/* A name from a font file's name table, in English where it has one. */
static NSString *table_name(hb_face_t *face, unsigned id)
{
    if (!face)
        return nil;
    unsigned size = 0;
    unsigned len = hb_ot_name_get_utf8(face, id, hb_language_from_string("en", -1), &size, NULL);
    if (!len)
        return nil;
    char *buf = malloc(len + 1);
    size = len + 1;
    hb_ot_name_get_utf8(face, id, hb_language_from_string("en", -1), &size, buf);
    NSString *s = [NSString stringWithUTF8String:buf];
    free(buf);
    return s;
}

/* The OpenType name table's numbers for Core Text's name keys. */
static int name_id(NSString *key)
{
    static const struct { const char *key; int id; } ids[] = {
        {"Copyright", 0},    {"UniqueID", 3},      {"Version", 5},      {"Trademark", 7},
        {"Manufacturer", 8}, {"Designer", 9},      {"Description", 10}, {"VendorURL", 11},
        {"DesignerURL", 12}, {"License", 13},      {"LicenseURL", 14},  {"SampleText", 19},
        {"CIDFontName", 20},
    };
    for (size_t i = 0; i < sizeof ids / sizeof ids[0]; i++)
        if ([key isEqualToString:@(ids[i].key)])
            return ids[i].id;
    return -1;
}

CFStringRef CTFontCopyName(CTFontRef font, CFStringRef nameKey)
{
    if (!font || !nameKey)
        return NULL;
    NSString *key = (NSString *)nameKey;
    if ([key isEqualToString:(id)kCTFontFamilyNameKey])
        return CTFontCopyFamilyName(font);
    if ([key isEqualToString:(id)kCTFontPostScriptNameKey])
        return CTFontCopyPostScriptName(font);
    if ([key isEqualToString:(id)kCTFontFullNameKey])
        return CTFontCopyFullName(font);
    if ([key isEqualToString:(id)kCTFontStyleNameKey] || [key isEqualToString:(id)kCTFontSubFamilyNameKey]) {
        NSDictionary *face = font_face(FONT);
        return (CFStringRef)[(face ? face[(id)kCTFontStyleNameAttribute] : GFontStyleName(FONT)) copy];
    }
    int id = name_id(key);
    NSString *s = id >= 0 ? table_name(face_of(font), (unsigned)id) : nil;
    if (!s && id == 3) /* a font always has a unique name: its full name serves */
        return CTFontCopyFullName(font);
    return (CFStringRef)[s copy];
}

CFStringRef CTFontCopyLocalizedName(CTFontRef font, CFStringRef nameKey, CFStringRef *actualLanguage)
{
    CFStringRef s = CTFontCopyName(font, nameKey);
    if (actualLanguage)
        *actualLanguage = s ? (CFStringRef)[@"en" retain] : NULL;
    return s;
}

static CFDataRef copy_table(hb_face_t *face, uint32_t tag)
{
    if (!face)
        return NULL;
    hb_blob_t *blob = hb_face_reference_table(face, tag);
    unsigned len = 0;
    const char *bytes = hb_blob_get_data(blob, &len);
    CFDataRef data = len ? (CFDataRef)[[NSData alloc] initWithBytes:bytes length:len] : NULL;
    hb_blob_destroy(blob);
    return data;
}

CFDataRef CTFontCopyTable(CTFontRef font, CTFontTableTag table, CTFontTableOptions options)
{
    (void)options;
    return copy_table(face_of(font), table);
}

CFArrayRef CTFontCopyAvailableTables(CTFontRef font, CTFontTableOptions options)
{
    (void)options;
    hb_face_t *face = face_of(font);
    if (!face)
        return NULL;
    uint32_t tags[256];
    unsigned count = 256;
    hb_face_get_table_tags(face, 0, &count, tags);
    /* The tags themselves are the array's values, not numbers, as a Mac's are:
     * Skia and Chromium read each one back as (uintptr_t)CFArrayGetValueAtIndex,
     * and Neovide drew its text in other letters (freemac 1.NEXT). */
    const void *values[256];
    for (unsigned i = 0; i < count; i++)
        values[i] = (const void *)(uintptr_t)tags[i];
    return CFArrayCreate(NULL, values, (CFIndex)count, NULL);
}

/* A font's AAT feature types and selectors: Ferry shapes with HarfBuzz's
 * OpenType features, and reports none in Apple's form (freemac 1.273). */
CFArrayRef CTFontCopyFeatures(CTFontRef font)
{
    (void)font;
    return NULL;
}

CFArrayRef CTFontCopyVariationAxes(CTFontRef font)
{
    (void)font;
    return NULL;
}
/* The same, as Chromium asks for it in a private call it declares itself. */
CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef font) { return CTFontCopyVariationAxes(font); }

CFDictionaryRef CTFontCopyVariation(CTFontRef font)
{
    (void)font;
    return NULL;
}

CGGlyph CTFontGetGlyphWithName(CTFontRef font, CFStringRef glyphName)
{
    hb_codepoint_t g = 0;
    const char *name = glyphName ? ((NSString *)glyphName).UTF8String : NULL;
    if (!font || !name || !hb_font_get_glyph_from_name(FONT->hb, name, -1, &g))
        return 0;
    return (CGGlyph)g;
}

/* A glyph by its name in the font (Apple's CGFont documentation). */
CGGlyph CGFontGetGlyphWithGlyphName(CGFontRef cgfont, CFStringRef name)
{
    CTFontRef f = CTFontCreateWithGraphicsFont(cgfont, 12, NULL, NULL);
    CGGlyph g = f ? CTFontGetGlyphWithName(f, name) : 0;
    if (f)
        CFRelease(f);
    return g;
}

CFStringRef CTFontCopyNameForGlyph(CTFontRef font, CGGlyph glyph)
{
    char name[128];
    if (!font || !hb_font_get_glyph_name(FONT->hb, glyph, name, sizeof name) || !*name)
        return NULL;
    return (CFStringRef)[[NSString alloc] initWithUTF8String:name];
}

/* Families to fall back to for characters a font lacks, those installed of
 * them: wide-coverage families, then CJK, emoji and symbols. */
CFArrayRef CTFontCopyDefaultCascadeListForLanguages(CTFontRef font, CFArrayRef languagePrefList)
{
    (void)languagePrefList;
    static const char *const fallbacks[] = {
        "Noto Sans",         "DejaVu Sans",     "Liberation Sans",       "FreeSans",          "Noto Sans CJK SC",
        "Noto Sans CJK JP",  "Noto Sans CJK KR", "Noto Sans CJK TC",     "WenQuanYi Zen Hei", "IPAGothic",
        "Noto Sans Arabic",  "Noto Sans Hebrew", "Noto Sans Devanagari", "Noto Sans Thai",    "Loma",
        "Noto Color Emoji",  "Noto Sans Symbols", "Noto Sans Symbols 2", "OpenSymbol",        "Unifont",
    };
    NSString *own = font ? FONT->family : nil;
    NSMutableArray *out = [[NSMutableArray alloc] init];
    for (size_t i = 0; i < sizeof fallbacks / sizeof fallbacks[0]; i++) {
        PangoFontFamily *fam = family_named(@(fallbacks[i]));
        if (!fam)
            continue;
        NSString *name = family_name(fam);
        if (own && [name caseInsensitiveCompare:own] == NSOrderedSame)
            continue;
        /* each names its regular face too, as a Mac's do: Java reads the
           list by PostScript name (freemac 1.NEXT) */
        NSDictionary *regular = nil;
        for (NSDictionary *face in family_faces(fam))
            if (!regular || distance(face, @{}) < distance(regular, @{}))
                regular = face;
        NSString *ps = regular[(id)kCTFontNameAttribute];
        CTFontDescriptorRef d = make_descriptor(
            ps ? @{(id)kCTFontFamilyNameAttribute : name, (id)kCTFontNameAttribute : ps}
               : @{(id)kCTFontFamilyNameAttribute : name});
        [out addObject:(id)d];
        CFRelease(d);
    }
    return (CFArrayRef)out;
}

/* The older name of the same list, which Pango's Core Text backend asks for
 * (Xournal++, freemac 1.329) */
CFArrayRef CTFontCopyDefaultCascadeList(CTFontRef font) { return CTFontCopyDefaultCascadeListForLanguages(font, NULL); }

/* ---- the font manager ---------------------------------------------------------------------- */

/* The installed families, and the Mac families that stand-ins answer for,
 * as the available fonts list them: Chromium looks a CSS family up in this
 * list, and draws nothing when its last resort, Times, isn't there. */
CFArrayRef CTFontManagerCopyAvailableFontFamilyNames(void)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSValue *v in families().allValues)
        [names addObject:family_name(v.pointerValue)];
    for (NSString *mac in GFontStandInFamilyNames())
        if (!family_named(mac))
            [names addObject:mac];
    return (CFArrayRef)[[names sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)] copy];
}

CFArrayRef CTFontManagerCopyAvailablePostScriptNames(void)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSValue *v in families().allValues)
        for (NSDictionary *face in family_faces(v.pointerValue))
            [names addObject:face[(id)kCTFontNameAttribute]];
    return (CFArrayRef)[[names sortedArrayUsingSelector:@selector(compare:)] copy];
}

/* The files of every font there is, as file URLs, each once (freemac
 * 1.380, ONLYOFFICE, which lists the fonts its documents may use by their
 * files and reads each one itself). The fonts are fontconfig's, through
 * the configuration Pango's font map reads, with those an app added. */
CFArrayRef CTFontManagerCopyAvailableFontURLs(void)
{
    NSMutableArray *urls = [NSMutableArray array];
    FcConfig *config = pango_fc_font_map_get_config(GPangoFontMap());
    FcPattern *all = FcPatternCreate();
    FcObjectSet *want = FcObjectSetBuild("file", (char *)0);
    FcFontSet *set = FcFontList(config, all, want);
    NSMutableSet *seen = [NSMutableSet set];
    for (int i = 0; set && i < set->nfont; i++) {
        unsigned char *file = NULL;
        if (FcPatternGetString(set->fonts[i], "file", 0, &file) != 0 /* FcResultMatch */ || !file)
            continue;
        NSString *path = [NSString stringWithUTF8String:(const char *)file];
        if (!path || [seen containsObject:path])
            continue;
        [seen addObject:path];
        [urls addObject:[NSURL fileURLWithPath:path]];
    }
    if (set)
        FcFontSetDestroy(set);
    FcObjectSetDestroy(want);
    FcPatternDestroy(all);
    [urls sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [a.path compare:b.path]; }];
    return (CFArrayRef)[urls copy];
}

/* A font file's face as a descriptor's attributes, from its own tables:
 * names 16 and 17 (or 1 and 2) for the family and style, 6 for the
 * PostScript name; OS/2's weight class and selection bits; post's fixed
 * pitch flag. */
static NSDictionary *file_face_attrs(hb_face_t *face)
{
    NSString *family = table_name(face, 16) ?: table_name(face, 1);
    if (!family)
        return nil;
    NSString *style = table_name(face, 17) ?: table_name(face, 2) ?: @"Regular";
    NSString *ps = table_name(face, 6) ?: [NSString stringWithFormat:@"%@-%@", squeeze(family), squeeze(style)];
    int weight = PANGO_WEIGHT_NORMAL, slant = PANGO_STYLE_NORMAL, stretch = STRETCH_NORMAL;
    BOOL mono = NO;
    NSData *os2 = [(NSData *)copy_table(face, HB_TAG('O', 'S', '/', '2')) autorelease];
    if (os2.length >= 64) {
        const unsigned char *b = os2.bytes;
        weight = b[4] << 8 | b[5];
        int width = b[6] << 8 | b[7]; /* 1 to 9, 5 normal */
        if (width >= 1 && width <= 9)
            stretch = width - 1;
        if (b[63] & 1) /* fsSelection's italic bit */
            slant = PANGO_STYLE_ITALIC;
    }
    NSData *post = [(NSData *)copy_table(face, HB_TAG('p', 'o', 's', 't')) autorelease];
    if (post.length >= 16) {
        const unsigned char *b = post.bytes;
        mono = (b[12] | b[13] | b[14] | b[15]) != 0;
    }
    return @{
        (id)kCTFontNameAttribute : ps,
        (id)kCTFontFamilyNameAttribute : family,
        (id)kCTFontStyleNameAttribute : style,
        (id)kCTFontDisplayNameAttribute : table_name(face, 4) ?: full_name(family, style),
        (id)kCTFontTraitsAttribute : traits_dict(weight, slant, stretch, mono),
    };
}

/* ---- fonts a program brings ---------------------------------------------------------------- */

/* A Mac makes a font from a file or from data in memory without installing
 * it; Ferry's fonts are Pango's, which finds fonts through fontconfig, so the
 * file is made one of this process's own fonts there, and Pango and the
 * family list here look again. Neovide draws with a font it carries in
 * memory, and drew its glyphs from an installed font instead (freemac
 * 1.NEXT). */
/* Each face of such a file is also listed under a family name of its own
 * ("FerryFile 1a2b...-0"), and a font made from the file's descriptors is
 * loaded by that name, so it is that file's face: Ferry loads fonts by family,
 * and a web page's font comes as several files that share one family name,
 * one for each alphabet, while an installed font of that name may be there
 * too. Bruno's pages drew ⌘ and Cyrillic letters blank, from the wrong file
 * (freemac 1.357). The face still shows its own family name. */
static NSMutableDictionary *file_names;   /* path -> its faces' own names */
static NSMutableDictionary *file_families; /* own name -> the face's family */
static NSMutableDictionary *family_files;  /* lower-case family -> own names */
static pthread_mutex_t file_names_lock = PTHREAD_MUTEX_INITIALIZER;

NSString *GFontFileFamily(NSString *loadName)
{
    if (![loadName hasPrefix:@"FerryFile "])
        return nil;
    pthread_mutex_lock(&file_names_lock);
    NSString *family = [[file_families[loadName] retain] autorelease];
    pthread_mutex_unlock(&file_names_lock);
    return family;
}

/* The own names of the faces of program font files of a family, which a
 * font of that name is made from when no installed family has the name. */
NSArray *GFontFilesOfFamily(NSString *family)
{
    if (!family.length)
        return nil;
    pthread_mutex_lock(&file_names_lock);
    NSArray *names = [[family_files[family.lowercaseString] copy] autorelease];
    pthread_mutex_unlock(&file_names_lock);
    return names;
}

/* the names a file's faces are listed under alone, by face index */
static NSArray *file_face_names(NSString *path)
{
    if (!path)
        return nil;
    pthread_mutex_lock(&file_names_lock);
    NSArray *names = [[file_names[path] retain] autorelease];
    pthread_mutex_unlock(&file_names_lock);
    return names;
}

/* A configuration's set of a program's own fonts is made with the first font
 * added to it; adding an empty folder makes it, for the faces listed alone. */
static void make_app_font_set(FcConfig *config)
{
    if (FcConfigGetFonts(config, 1 /* FcSetApplication */))
        return;
    NSString *empty = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                  [NSString stringWithFormat:@"ferry-fonts-%u-none", (unsigned)getuid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:empty withIntermediateDirectories:YES attributes:nil error:NULL];
    FcConfigAppFontAddDir(config, (const unsigned char *)empty.fileSystemRepresentation);
}

static void list_faces_alone(NSString *path, FcConfig *config)
{
    make_app_font_set(config);
    if (config && config != FcConfigGetCurrent())
        make_app_font_set(NULL);
    uint64_t h = 1469598103934665603ULL; /* FNV-1a of the path */
    for (const unsigned char *p = (const unsigned char *)path.fileSystemRepresentation; *p; p++)
        h = (h ^ *p) * 1099511628211ULL;
    NSMutableArray *names = [NSMutableArray array];
    int count = 1;
    for (int i = 0; i < count && i < 256; i++) {
        FcPattern *pat = FcFreeTypeQuery((const unsigned char *)path.fileSystemRepresentation, (unsigned)i, NULL, &count);
        if (!pat)
            break;
        unsigned char *fam = NULL;
        NSString *family = FcPatternGetString(pat, "family", 0, &fam) == 0 && fam ? @((const char *)fam) : nil;
        NSString *name = [NSString stringWithFormat:@"FerryFile %016llx-%d", (unsigned long long)h, i];
        FcPatternDel(pat, "family");
        FcPatternDel(pat, "familylang");
        FcPatternAddString(pat, "family", (const unsigned char *)name.UTF8String);
        FcFontSet *set = FcConfigGetFonts(config, 1 /* FcSetApplication */);
        FcFontSet *current = config && config != FcConfigGetCurrent() ? FcConfigGetFonts(NULL, 1) : NULL;
        if (current) {
            FcPattern *copy = FcPatternDuplicate(pat);
            if (copy && !FcFontSetAdd(current, copy))
                FcPatternDestroy(copy);
        }
        if (!set || !FcFontSetAdd(set, pat)) {
            FcPatternDestroy(pat);
            break;
        }
        [names addObject:name];
        pthread_mutex_lock(&file_names_lock);
        if (!file_families)
            file_families = [[NSMutableDictionary alloc] init];
        file_families[name] = family ?: name;
        if (family) {
            if (!family_files)
                family_files = [[NSMutableDictionary alloc] init];
            NSMutableArray *list = family_files[family.lowercaseString];
            if (!list)
                family_files[family.lowercaseString] = list = [NSMutableArray array];
            [list addObject:name];
        }
        pthread_mutex_unlock(&file_names_lock);
    }
    pthread_mutex_lock(&file_names_lock);
    if (!file_names)
        file_names = [[NSMutableDictionary alloc] init];
    file_names[path] = names;
    pthread_mutex_unlock(&file_names_lock);
}

/* A program's font file, listed alone (above) and, when byFamily, under its
 * own family name too, as a font a program registers is: that name is then
 * the file's. A web page's font (font data made into descriptors or a
 * graphics font) is listed alone, so an installed font of its name is still
 * the installed one: Bruno's pages drew Arial from its Inter files' letters. */
static BOOL register_font_file_as(NSString *path, BOOL byFamily)
{
    static NSMutableSet *done, *alone;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    if (!path.length)
        return NO;
    /* Fonts are loaded and laid out on other threads while this one adds to
     * the configuration and the font map starts again; both are done under
     * the Pango lock, which is taken first (freemac 1.357: Notesnook's page
     * quit as it loaded its web fonts, the map's tables cleared under it). */
    GPangoLock();
    pthread_mutex_lock(&lock);
    if (!done)
        done = [[NSMutableSet alloc] init];
    if (!alone)
        alone = [[NSMutableSet alloc] init];
    BOOL ok = [done containsObject:path] || (!byFamily && [alone containsObject:path]);
    /* into the font map fonts are loaded from, which is the map of the thread
     * that first loaded a font: Pango's default map is per thread (freemac
     * 1.277: Flutter adds its icon font on another thread, and the main
     * map never saw it), and into the configuration that map reads */
    PangoFontMap *map = GPangoFontMap();
    FcConfig *config = pango_fc_font_map_get_config(map);
    if (!ok && ![alone containsObject:path]) {
        list_faces_alone(path, config);
        if (file_face_names(path).count)
            [alone addObject:path], ok = !byFamily;
    }
    if (byFamily && ![done containsObject:path] &&
        FcConfigAppFontAddFile(config, (const unsigned char *)path.fileSystemRepresentation)) {
        if (config && config != FcConfigGetCurrent())
            FcConfigAppFontAddFile(NULL, (const unsigned char *)path.fileSystemRepresentation);
        [done addObject:path];
        ok = YES;
    }
    if (ok) {
        pango_fc_font_map_config_changed(map);
        pthread_mutex_lock(&families_lock);
        [all_families release];
        all_families = nil;
        pthread_mutex_unlock(&families_lock);
    }
    BOOL there = ok || [done containsObject:path] || [alone containsObject:path];
    pthread_mutex_unlock(&lock);
    GPangoUnlock();
    return there;
}
static BOOL register_font_file(NSString *path) { return register_font_file_as(path, YES); }

/* Font data in memory, kept in a file named by its contents, so each is added once. */
static NSString *register_font_data_as(NSData *data, BOOL byFamily)
{
    if (!data.length)
        return nil;
    uint64_t h = 1469598103934665603ULL; /* FNV-1a */
    const unsigned char *b = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++)
        h = (h ^ b[i]) * 1099511628211ULL;
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                [NSString stringWithFormat:@"ferry-fonts-%u", (unsigned)getuid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [dir stringByAppendingPathComponent:
                              [NSString stringWithFormat:@"%016llx-%lu.font", (unsigned long long)h,
                                                         (unsigned long)data.length]];
    NSData *there = [NSData dataWithContentsOfFile:path];
    if (![there isEqualToData:data] && ![data writeToFile:path atomically:YES])
        return nil;
    return register_font_file_as(path, byFamily) ? path : nil;
}
static NSString *register_font_data(NSData *data) { return register_font_data_as(data, NO); }

bool CTFontManagerRegisterFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef *error)
{
    (void)scope;
    if (error)
        *error = NULL;
    NSString *path = [(NSURL *)fontURL path];
    return path && [[NSFileManager defaultManager] fileExistsAtPath:path] && register_font_file(path);
}

bool CTFontManagerRegisterFontsForURLs(CFArrayRef fontURLs, CTFontManagerScope scope, CFArrayRef *errors)
{
    if (errors)
        *errors = NULL;
    bool all = true;
    for (NSURL *url in (NSArray *)fontURLs)
        all &= CTFontManagerRegisterFontsForURL((CFURLRef)url, scope, NULL);
    return all;
}

/* The block form (macOS 10.15): the fonts are registered at once, then the
 * handler hears that it is done, with no errors (freemac 1.273: Firefox
 * registers the fonts it brings this way). A Mac may call the handler on
 * another thread, so callers don't count on which. */
void CTFontManagerRegisterFontURLs(CFArrayRef fontURLs, CTFontManagerScope scope, bool enabled,
                                   bool (^handler)(CFArrayRef errors, bool done))
{
    (void)enabled;
    for (NSURL *url in (NSArray *)fontURLs)
        CTFontManagerRegisterFontsForURL((CFURLRef)url, scope, NULL);
    if (handler)
        handler((CFArrayRef)@[], true);
}

/* Fontconfig can't take a process's font back while it runs; it is simply kept. */
bool CTFontManagerUnregisterFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef *error)
{
    (void)fontURL;
    (void)scope;
    if (error)
        *error = NULL;
    return true;
}

static NSArray *descriptors_from_data(NSData *data, NSURL *url)
{
    if (!data.length)
        return nil;
    NSString *path = url ? (register_font_file(url.path) ? url.path : nil) : register_font_data(data);
    NSArray *names = path ? file_face_names(path) : nil;
    hb_blob_t *blob = hb_blob_create(data.bytes, (unsigned)data.length, HB_MEMORY_MODE_READONLY, NULL, NULL);
    unsigned n = hb_face_count(blob);
    NSMutableArray *out = [NSMutableArray array];
    for (unsigned i = 0; i < n; i++) {
        hb_face_t *face = hb_face_create(blob, i);
        NSDictionary *a = file_face_attrs(face);
        hb_face_destroy(face);
        if (!a)
            continue;
        if (url || i < names.count) {
            NSMutableDictionary *m = [NSMutableDictionary dictionaryWithDictionary:a];
            if (url)
                m[(id)kCTFontURLAttribute] = url;
            if (i < names.count)
                m[GFontLoadAsAttribute] = names[i];
            a = m;
        }
        CTFontDescriptorRef d = make_descriptor(a);
        [out addObject:(id)d];
        CFRelease(d);
    }
    hb_blob_destroy(blob);
    return out.count ? out : nil;
}

CFArrayRef CTFontManagerCreateFontDescriptorsFromData(CFDataRef data)
{
    return (CFArrayRef)[descriptors_from_data((NSData *)data, nil) copy];
}

CTFontDescriptorRef CTFontManagerCreateFontDescriptorFromData(CFDataRef data)
{
    NSArray *all = descriptors_from_data((NSData *)data, nil);
    return all.count ? (CTFontDescriptorRef)[all[0] retain] : NULL;
}

/* Matching finds installed fonts only, so there is nothing to turn on or off. */
void CTFontManagerEnableFontDescriptors(CFArrayRef descriptors, bool enable)
{
    (void)descriptors;
    (void)enable;
}

/* ---- CGFont ------------------------------------------------------------------------------------ */

@interface GCGFont : NSObject {
@public
    hb_blob_t *blob;   /* a font file's data, or NULL for a Core Text font's */
    hb_face_t *face;
    GFont *font;       /* the Core Text font it came from, if it did */
    NSDictionary *attrs;
    NSData *data;      /* the file's data, when it came from data */
    hb_font_t *units;  /* the face at one unit per font unit, for metrics */
}
@end

@implementation GCGFont
- (void)dealloc
{
    if (units)
        hb_font_destroy(units);
    if (face)
        hb_face_destroy(face);
    if (blob)
        hb_blob_destroy(blob);
    [font release];
    [attrs release];
    [data release];
    [super dealloc];
}
@end

#define CGF ((GCGFont *)cgfont)

CGFontRef CGFontCreateWithDataProvider(CGDataProviderRef provider)
{
    NSData *data = [(NSData *)CGDataProviderCopyData(provider) autorelease];
    if (!data.length)
        return NULL;
    GCGFont *g = [[GCGFont alloc] init];
    g->blob = hb_blob_create(data.bytes, (unsigned)data.length, HB_MEMORY_MODE_DUPLICATE, NULL, NULL);
    g->face = hb_face_create(g->blob, 0);
    g->attrs = [file_face_attrs(g->face) copy];
    if (!g->attrs) {
        [g release];
        return NULL;
    }
    g->data = [data retain];
    /* so a Core Text font made from it is this font, its first face */
    NSArray *names = file_face_names(register_font_data(data));
    if (names.count) {
        NSMutableDictionary *m = [NSMutableDictionary dictionaryWithDictionary:g->attrs];
        m[GFontLoadAsAttribute] = names[0];
        [g->attrs release];
        g->attrs = [m copy];
    }
    return (CGFontRef)g;
}

/* Registering a graphics font: its data is this process's font from then on. */
bool CTFontManagerRegisterGraphicsFont(CGFontRef cgfont, CFErrorRef *error)
{
    if (error)
        *error = NULL;
    return cgfont && (CGF->data ? register_font_data_as(CGF->data, YES) != nil : CGF->font != nil);
}
bool CTFontManagerUnregisterGraphicsFont(CGFontRef cgfont, CFErrorRef *error)
{
    (void)cgfont;
    if (error)
        *error = NULL;
    return true;
}

CGFontRef CTFontCopyGraphicsFont(CTFontRef font, CTFontDescriptorRef *attributes)
{
    if (attributes)
        *attributes = NULL;
    if (!font)
        return NULL;
    GCGFont *g = [[GCGFont alloc] init];
    g->font = [FONT retain];
    g->face = hb_face_reference(hb_font_get_face(FONT->hb));
    CTFontDescriptorRef d = CTFontCopyFontDescriptor(font);
    g->attrs = [attrs_of(d) copy];
    CFRelease(d);
    return (CGFontRef)g;
}

CGFontRef CGFontCreateWithFontName(CFStringRef name)
{
    CTFontRef f = CTFontCreateWithName(name, 12, NULL);
    CGFontRef g = CTFontCopyGraphicsFont(f, NULL);
    if (f)
        CFRelease(f);
    return g;
}

CTFontRef CTFontCreateWithGraphicsFont(CGFontRef cgfont, CGFloat size, const CGAffineTransform *matrix,
                                       CTFontDescriptorRef attributes)
{
    if (!cgfont)
        return NULL;
    if (size <= 0)
        size = 12;
    if (CGF->font)
        return (CTFontRef)GFontLoad(CGF->font->family, CGF->font->weight, CGF->font->style, size, matrix);
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary:CGF->attrs];
    [a addEntriesFromDictionary:attrs_of(attributes) ?: @{}];
    [a removeObjectForKey:(id)kCTFontStyleNameAttribute]; /* the file's style names needn't be the installed ones */
    CTFontDescriptorRef d = make_descriptor(a);
    CTFontRef f = CTFontCreateWithFontDescriptor(d, size, matrix);
    CFRelease(d);
    return f;
}

CGFontRef CGFontRetain(CGFontRef cgfont) { return (CGFontRef)[(id)cgfont retain]; }
void CGFontRelease(CGFontRef cgfont) { [(id)cgfont release]; }
CFStringRef CGFontCopyFullName(CGFontRef cgfont)
{
    return cgfont ? (CFStringRef)[CGF->attrs[(id)kCTFontDisplayNameAttribute] copy] : NULL;
}
CFStringRef CGFontCopyPostScriptName(CGFontRef cgfont)
{
    return cgfont ? (CFStringRef)[CGF->attrs[(id)kCTFontNameAttribute] copy] : NULL;
}
/* A glyph's name in the font's own table, as HarfBuzz's Core Text functions
 * ask (Xournal++, freemac 1.329) */
CFStringRef CGFontCopyGlyphNameForGlyph(CGFontRef cgfont, CGGlyph glyph)
{
    if (!cgfont)
        return NULL;
    hb_font_t *f = hb_font_create(CGF->face);
    char name[128];
    BOOL found = hb_font_get_glyph_name(f, glyph, name, sizeof name) && *name;
    hb_font_destroy(f);
    return found ? (CFStringRef)[[NSString alloc] initWithUTF8String:name] : NULL;
}
/* An old Carbon font reference: there are none on freemac, so no font, as a
 * Mac gives for a reference it doesn't know (cairo) */
CGFontRef CGFontCreateWithPlatformFont(void *platformFontReference)
{
    (void)platformFontReference;
    return NULL;
}
int CGFontGetUnitsPerEm(CGFontRef cgfont) { return cgfont ? (int)hb_face_get_upem(CGF->face) : 0; }
size_t CGFontGetNumberOfGlyphs(CGFontRef cgfont) { return cgfont ? hb_face_get_glyph_count(CGF->face) : 0; }
CFDataRef CGFontCopyTableForTag(CGFontRef cgfont, uint32_t tag) { return cgfont ? copy_table(CGF->face, tag) : NULL; }
CFTypeID CGFontGetTypeID(void) { return (CFTypeID)[GCGFont class]; }

/* ---- a CGFont's metrics, in font units (freemac 1.273: Firefox's font list
 * and text measure with these) ---- */

static hb_font_t *units_of(CGFontRef cgfont)
{
    if (!CGF->units)
        CGF->units = hb_font_create(CGF->face); /* scaled one unit per font unit */
    return CGF->units;
}

bool CGFontGetGlyphAdvances(CGFontRef cgfont, const CGGlyph *glyphs, size_t count, int *advances)
{
    if (!cgfont || (count && (!glyphs || !advances)))
        return false;
    hb_font_t *f = units_of(cgfont);
    for (size_t i = 0; i < count; i++)
        advances[i] = (int)hb_font_get_glyph_h_advance(f, glyphs[i]);
    return true;
}

bool CGFontGetGlyphBBoxes(CGFontRef cgfont, const CGGlyph *glyphs, size_t count, CGRect *bboxes)
{
    if (!cgfont || (count && (!glyphs || !bboxes)))
        return false;
    hb_font_t *f = units_of(cgfont);
    for (size_t i = 0; i < count; i++) {
        hb_glyph_extents_t e;
        if (!hb_font_get_glyph_extents(f, glyphs[i], &e)) {
            bboxes[i] = CGRectZero;
            continue;
        }
        /* HarfBuzz gives the top left corner and a downward height; the box's origin is its bottom left */
        bboxes[i] = CGRectMake(e.x_bearing, e.y_bearing + e.height, e.width, -e.height);
    }
    return true;
}

/* Three more calls Cairo's Quartz font backend looks up by name and needs
 * all of before it makes a font (GTK apps built for the Mac, such as
 * FontForge, draw their text through it; freemac 1.342): the box every
 * glyph fits in, from the font's head table; glyphs for UTF-16 text; and a
 * glyph's outline at a size of one, through the transform given. */
CGRect CGFontGetFontBBox(CGFontRef cgfont)
{
    if (!cgfont)
        return CGRectZero;
    hb_blob_t *head = hb_face_reference_table(CGF->face, HB_TAG('h', 'e', 'a', 'd'));
    unsigned int len = 0;
    const uint8_t *d = (const uint8_t *)hb_blob_get_data(head, &len);
    CGRect r = CGRectZero;
    if (d && len >= 44) {
        int16_t v[4];
        for (int i = 0; i < 4; i++)
            v[i] = (int16_t)((d[36 + 2 * i] << 8) | d[37 + 2 * i]);
        r = CGRectMake(v[0], v[1], v[2] - v[0], v[3] - v[1]);
    }
    hb_blob_destroy(head);
    return r;
}

bool CGFontGetGlyphsForUnichars(CGFontRef cgfont, const UniChar *chars, CGGlyph *glyphs, size_t count)
{
    if (!cgfont || (count && (!chars || !glyphs)))
        return false;
    hb_font_t *f = units_of(cgfont);
    bool all = true;
    for (size_t i = 0; i < count; i++) {
        hb_codepoint_t c = chars[i], g = 0;
        bool pair = c >= 0xD800 && c < 0xDC00 && i + 1 < count && chars[i + 1] >= 0xDC00 && chars[i + 1] < 0xE000;
        if (pair)
            c = 0x10000 + ((c - 0xD800) << 10) + (chars[i + 1] - 0xDC00);
        if (!hb_font_get_nominal_glyph(f, c, &g)) {
            g = 0;
            all = false;
        }
        glyphs[i] = (CGGlyph)g;
        if (pair)
            glyphs[++i] = 0; /* the second half of a pair has no glyph of its own, as in Core Text */
    }
    return all;
}

CGPathRef CGFontGetGlyphPath(CGFontRef cgfont, CGAffineTransform *transform, int unused, CGGlyph glyph)
{
    (void)unused;
    if (!cgfont)
        return NULL;
    CGFloat upem = CGFontGetUnitsPerEm(cgfont);
    if (upem <= 0)
        return NULL;
    /* made at a size of its units per em, so nothing is rounded, then brought to a size of one */
    CTFontRef font = CTFontCreateWithGraphicsFont(cgfont, upem, NULL, NULL);
    if (!font)
        return NULL;
    CGAffineTransform m = CGAffineTransformMakeScale(1 / upem, 1 / upem);
    if (transform)
        m = CGAffineTransformConcat(m, *transform);
    CGPathRef path = CTFontCreatePathForGlyph(font, glyph, &m);
    CFRelease(font);
    return path;
}

static int ot_metric(CGFontRef cgfont, uint32_t tag, int fallback)
{
    if (!cgfont)
        return 0;
    hb_position_t v;
    return hb_ot_metrics_get_position(units_of(cgfont), tag, &v) ? (int)v : fallback;
}
int CGFontGetXHeight(CGFontRef cgfont) { return ot_metric(cgfont, HB_TAG('x', 'h', 'g', 't'), cgfont ? (int)(CGFontGetUnitsPerEm(cgfont) / 2) : 0); }
int CGFontGetCapHeight(CGFontRef cgfont) { return ot_metric(cgfont, HB_TAG('c', 'p', 'h', 't'), cgfont ? (int)(CGFontGetUnitsPerEm(cgfont) * 7 / 10) : 0); }

/* the line metrics Java's text on a Mac measures with (freemac 1.NEXT) */
int CGFontGetAscent(CGFontRef cgfont)
{
    return ot_metric(cgfont, HB_TAG('h', 'a', 's', 'c'), cgfont ? (int)(CGFontGetUnitsPerEm(cgfont) * 8 / 10) : 0);
}
int CGFontGetDescent(CGFontRef cgfont)
{
    return ot_metric(cgfont, HB_TAG('h', 'd', 's', 'c'), cgfont ? -(int)(CGFontGetUnitsPerEm(cgfont) * 2 / 10) : 0);
}
int CGFontGetLeading(CGFontRef cgfont) { return ot_metric(cgfont, HB_TAG('h', 'l', 'g', 'p'), 0); }

CFArrayRef CGFontCopyTableTags(CGFontRef cgfont)
{
    if (!cgfont)
        return NULL;
    uint32_t tags[256];
    unsigned count = 256;
    hb_face_get_table_tags(CGF->face, 0, &count, tags);
    const void *values[256]; /* the tags themselves are the values, as on a Mac */
    for (unsigned i = 0; i < count; i++)
        values[i] = (const void *)(uintptr_t)tags[i];
    return CFArrayCreate(NULL, values, (CFIndex)count, NULL);
}

/* Fonts are drawn at their default variation (see the top of this file):
 * no axes, and a copy "with variations" is the same font. */
CFArrayRef CGFontCopyVariationAxes(CGFontRef cgfont)
{
    (void)cgfont;
    return NULL;
}
CFDictionaryRef CGFontCopyVariations(CGFontRef cgfont)
{
    (void)cgfont;
    return NULL;
}
CGFontRef CGFontCreateCopyWithVariations(CGFontRef cgfont, CFDictionaryRef variations)
{
    (void)variations;
    return CGFontRetain(cgfont);
}
const CFStringRef kCGFontVariationAxisName = (CFStringRef)@"kCGFontVariationAxisName";
const CFStringRef kCGFontVariationAxisMinValue = (CFStringRef)@"kCGFontVariationAxisMinValue";
const CFStringRef kCGFontVariationAxisMaxValue = (CFStringRef)@"kCGFontVariationAxisMaxValue";
const CFStringRef kCGFontVariationAxisDefaultValue = (CFStringRef)@"kCGFontVariationAxisDefaultValue";

/* ---- ATS font activation (freemac 1.361, Natron's Qt 4) ------------------------------------
 * The Apple Type Services calls that came before CTFontManager: a font
 * made active from memory or a file becomes a "container" holding one
 * graphics font, and its one font reference is the container's number.
 * Written from Apple's ATS documentation. */

#define ATS_MAX_CONTAINERS 256
static CGFontRef ats_fonts[ATS_MAX_CONTAINERS];

static uint32_t ats_keep(CGFontRef font)
{
    if (!font)
        return 0;
    @synchronized([GCGFont class]) {
        for (uint32_t i = 1; i < ATS_MAX_CONTAINERS; i++)
            if (!ats_fonts[i]) {
                ats_fonts[i] = font;
                return i;
            }
    }
    CGFontRelease(font);
    return 0;
}

static CGFontRef ats_font(uintptr_t container)
{
    return container > 0 && container < ATS_MAX_CONTAINERS ? ats_fonts[container] : NULL;
}

static int32_t ats_activate(CGDataProviderRef provider, uintptr_t *outContainer)
{
    CGFontRef font = provider ? CGFontCreateWithDataProvider(provider) : NULL;
    if (provider)
        CGDataProviderRelease(provider);
    uint32_t id = font && CTFontManagerRegisterGraphicsFont(font, NULL) ? ats_keep(font) : 0;
    if (!id && font)
        CGFontRelease(font);
    if (outContainer)
        *outContainer = id;
    return id ? 0 : -50; /* paramErr */
}

int32_t ATSFontActivateFromMemory(const void *data, size_t length, uint32_t context, uint32_t format, void *reserved,
                                  uint32_t options, uintptr_t *outContainer)
{
    return ats_activate(data && length ? CGDataProviderCreateWithData(NULL, data, length, NULL) : NULL, outContainer);
}


int32_t ATSFontActivateFromFileReference(const void *fileRef, uint32_t context, uint32_t format, void *reserved,
                                         uint32_t options, uintptr_t *outContainer)
{
    UInt8 path[4096];
    if (!fileRef || FSRefMakePath((const FSRef *)fileRef, path, sizeof path) != 0)
        return -43; /* fnfErr */
    return ats_activate(CGDataProviderCreateWithFilename((const char *)path), outContainer);
}

int32_t ATSFontDeactivate(uintptr_t container, void *reserved, uint32_t options)
{
    CGFontRef font = ats_font(container);
    if (!font)
        return -50;
    CTFontManagerUnregisterGraphicsFont(font, NULL);
    ats_fonts[container] = NULL;
    CGFontRelease(font);
    return 0;
}

/* the fonts a container holds: one, its reference the container's number */
int32_t ATSFontFindFromContainer(uintptr_t container, uint32_t options, size_t count, uint32_t *ioArray,
                                 size_t *outCount)
{
    if (!ats_font(container))
        return -50;
    if (outCount)
        *outCount = 1;
    if (ioArray && count >= 1)
        ioArray[0] = (uint32_t)container;
    return 0;
}

int32_t ATSFontGetPostScriptName(uint32_t font, uint32_t options, CFStringRef *outName)
{
    CGFontRef f = ats_font(font);
    if (!f || !outName)
        return -50;
    *outName = CGFontCopyPostScriptName(f);
    return *outName ? 0 : -50;
}
