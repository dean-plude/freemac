/* SPDX-License-Identifier: GPL-3.0-or-later
 * Plural forms from a bundle's .stringsdict tables (freemac 1.305), as
 * Apple's "Localizing strings that contain plurals" describes them: a key's
 * NSStringLocalizedFormatKey holds %#@name@ placeholders, and each name's
 * dictionary gives the text for the counts a language tells apart (zero,
 * one, two, few, many, other). The count is the argument the placeholder
 * stands in for, and the specifier in the chosen text writes that argument.
 *
 * NSBundle's localizedStringForKey:value:table: hands back such a format as
 * an FPluralFormat; string formatting (FFormat) then picks the text for each
 * count. The plural rules are those of the Unicode CLDR for whole numbers. */
#import "FInternal.h"

@interface FPluralFormat : NSString {
    NSString *_text;
    NSDictionary *_rule;
    NSString *_lang;
}
@end

@implementation FPluralFormat
- (instancetype)initWithText:(NSString *)text rule:(NSDictionary *)rule language:(NSString *)lang
{
    _text = [text copy];
    _rule = [rule retain];
    _lang = [lang copy];
    return self;
}
- (void)dealloc
{
    [_text release];
    [_rule release];
    [_lang release];
    [super dealloc];
}
- (NSUInteger)length { return [_text length]; }
- (unichar)characterAtIndex:(NSUInteger)i { return [_text characterAtIndex:i]; }
- (void)getCharacters:(unichar *)buf range:(NSRange)r { [_text getCharacters:buf range:r]; }
- (const char *)UTF8String { return [_text UTF8String]; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSDictionary *)_rule { return _rule; }
- (NSString *)_lang { return _lang; }
@end

NSString *FPluralFormatNew(NSString *text, NSDictionary *rule, NSString *lang)
{
    return [[[FPluralFormat alloc] initWithText:text rule:rule language:lang] autorelease];
}

BOOL FIsPluralFormat(NSString *s, NSDictionary **rule, NSString **lang)
{
    if (![s isKindOfClass:[FPluralFormat class]])
        return NO;
    *rule = [(FPluralFormat *)s _rule];
    *lang = [(FPluralFormat *)s _lang];
    return YES;
}

/* ---- the counts a language tells apart -------------------------------------------------------- */

static BOOL lang_is(const char *l, const char *list)
{
    size_t n = strcspn(l, "-_");
    for (const char *p = list; *p;) {
        size_t m = strcspn(p, " ");
        if (m == n && !strncasecmp(p, l, n))
            return YES;
        p += m;
        while (*p == ' ')
            p++;
    }
    return NO;
}

const char *FPluralCategory(NSString *language, double value)
{
    const char *l = [language UTF8String] ?: "en";
    double a = value < 0 ? -value : value;
    BOOL whole = a == (double)(long long)a;
    long long n = (long long)a, n10 = n % 10, n100 = n % 100;
    if (lang_is(l, "ja zh ko th vi id ms lo my km yue"))
        return "other";
    if (!whole) /* a fraction: "other" in nearly every language */
        return lang_is(l, "fr pt hi") && a < 2 ? "one" : "other";
    if (lang_is(l, "fr hi bn fa gu kn zu am") || (lang_is(l, "pt") && !strstr(l, "PT")))
        return n <= 1 ? "one" : "other";
    if (lang_is(l, "ru uk be"))
        return n10 == 1 && n100 != 11 ? "one"
            : n10 >= 2 && n10 <= 4 && (n100 < 12 || n100 > 14) ? "few" : "many";
    if (lang_is(l, "pl"))
        return n == 1 ? "one" : n10 >= 2 && n10 <= 4 && (n100 < 12 || n100 > 14) ? "few" : "many";
    if (lang_is(l, "cs sk"))
        return n == 1 ? "one" : n >= 2 && n <= 4 ? "few" : "other";
    if (lang_is(l, "hr sr bs"))
        return n10 == 1 && n100 != 11 ? "one"
            : n10 >= 2 && n10 <= 4 && (n100 < 12 || n100 > 14) ? "few" : "other";
    if (lang_is(l, "lt"))
        return n10 == 1 && (n100 < 11 || n100 > 19) ? "one"
            : n10 >= 2 && (n100 < 11 || n100 > 19) ? "few" : "other";
    if (lang_is(l, "lv"))
        return n10 == 0 || (n100 >= 11 && n100 <= 19) ? "zero" : n10 == 1 && n100 != 11 ? "one" : "other";
    if (lang_is(l, "ro"))
        return n == 1 ? "one" : n == 0 || (n100 >= 2 && n100 <= 19) ? "few" : "other";
    if (lang_is(l, "sl"))
        return n100 == 1 ? "one" : n100 == 2 ? "two" : n100 == 3 || n100 == 4 ? "few" : "other";
    if (lang_is(l, "he iw"))
        return n == 1 ? "one" : n == 2 ? "two" : "other";
    if (lang_is(l, "ga"))
        return n == 1 ? "one" : n == 2 ? "two" : n >= 3 && n <= 6 ? "few" : n >= 7 && n <= 10 ? "many" : "other";
    if (lang_is(l, "cy"))
        return n == 0 ? "zero" : n == 1 ? "one" : n == 2 ? "two" : n == 3 ? "few" : n == 6 ? "many" : "other";
    if (lang_is(l, "ar"))
        return n == 0 ? "zero" : n == 1 ? "one" : n == 2 ? "two"
            : n100 >= 3 && n100 <= 10 ? "few" : n100 >= 11 ? "many" : "other";
    return n == 1 ? "one" : "other";
}

/* ---- rewriting the format ------------------------------------------------------------------- */

struct pbuf {
    char *p;
    size_t n, cap;
};

static void pput(struct pbuf *b, const char *s, size_t n)
{
    if (b->n + n + 1 > b->cap) {
        b->cap = (b->n + n + 1) * 2;
        b->p = realloc(b->p, b->cap);
    }
    memcpy(b->p + b->n, s, n);
    b->n += n;
    b->p[b->n] = 0;
}

/* A specifier's text after the % and its position: flags, width,
 * precision, length and the conversion, as far as the conversion. */
static const char *spec_end(const char *f)
{
    while (*f && strchr("-+ #0'123456789.*$hlqLzjt", *f))
        f++;
    return *f ? f + 1 : f;
}

/* One placeholder's text: the variant its count picks, with each
 * specifier in it numbered as the placeholder's argument. */
static void put_variant(struct pbuf *b, NSDictionary *var, NSString *lang, int pos,
                        BOOL (^value)(int pos, const char *type, double *out))
{
    NSString *type = [var objectForKey:@"NSStringFormatValueTypeKey"];
    const char *t = [type isKindOfClass:[NSString class]] ? [type UTF8String] : "d";
    double v = 0;
    NSString *text = nil;
    if (value && value(pos, t, &v)) {
        if (v == 0)
            text = [var objectForKey:@"zero"];
        if (![text isKindOfClass:[NSString class]])
            text = [var objectForKey:[NSString stringWithUTF8String:FPluralCategory(lang, v)]];
    }
    if (![text isKindOfClass:[NSString class]])
        text = [var objectForKey:@"other"];
    if (![text isKindOfClass:[NSString class]])
        text = @"";
    if (!value) { /* only finding each argument's type */
        char num[32];
        snprintf(num, sizeof num, "%%%d$%s", pos, t);
        pput(b, num, strlen(num));
        return;
    }
    for (const char *f = [text UTF8String]; *f;) {
        const char *pct = strchr(f, '%');
        if (!pct) {
            pput(b, f, strlen(f));
            break;
        }
        pput(b, f, pct - f);
        f = pct + 1;
        if (*f == '%') {
            pput(b, "%%", 2);
            f++;
            continue;
        }
        const char *d = f;
        while (*d >= '0' && *d <= '9')
            d++;
        if (*d == '$' && d > f) { /* numbered already */
            const char *e = spec_end(d + 1);
            pput(b, pct, e - pct);
            f = e;
            continue;
        }
        const char *e = spec_end(f);
        char num[16];
        snprintf(num, sizeof num, "%%%d$", pos);
        pput(b, num, strlen(num));
        pput(b, f, e - f);
        f = e;
    }
}

NSString *FPluralRewrite(NSString *format, NSDictionary *rule, NSString *lang,
                         BOOL (^value)(int pos, const char *type, double *out))
{
    struct pbuf b = {NULL, 0, 0};
    pput(&b, "", 0);
    int seq = 0;
    for (const char *f = [format UTF8String]; f && *f;) {
        const char *pct = strchr(f, '%');
        if (!pct) {
            pput(&b, f, strlen(f));
            break;
        }
        pput(&b, f, pct - f);
        f = pct + 1;
        if (*f == '%') {
            pput(&b, "%%", 2);
            f++;
            continue;
        }
        int pos = 0;
        const char *d = f;
        while (*d >= '0' && *d <= '9')
            pos = pos * 10 + (*d++ - '0');
        if (*d == '$' && d > f)
            f = d + 1;
        else
            pos = 0;
        if (!pos)
            pos = ++seq;
        if (f[0] == '#' && f[1] == '@') {
            const char *end = strchr(f + 2, '@');
            if (end) {
                NSString *name = [[[NSString alloc] initWithBytes:f + 2 length:end - (f + 2)
                                                         encoding:NSUTF8StringEncoding] autorelease];
                NSDictionary *var = [rule objectForKey:name];
                if ([var isKindOfClass:[NSDictionary class]])
                    put_variant(&b, var, lang, pos, value);
                f = end + 1;
                continue;
            }
        }
        const char *e = spec_end(f);
        char num[16];
        snprintf(num, sizeof num, "%%%d$", pos);
        pput(&b, num, strlen(num));
        pput(&b, f, e - f);
        f = e;
    }
    NSString *s = FStringFromUTF8(b.p, b.n);
    free(b.p);
    return s;
}

/* The language a table was read in: its .lproj folder's name. */
NSString *FPluralLanguage(NSString *path, NSString *fallback)
{
    NSString *dir = [[path stringByDeletingLastPathComponent] lastPathComponent];
    if (![[dir pathExtension] isEqualToString:@"lproj"])
        return fallback;
    NSString *l = [dir stringByDeletingPathExtension];
    NSDictionary *old = [NSDictionary dictionaryWithObjectsAndKeys:@"en", @"English", @"fr", @"French",
                                      @"de", @"German", @"es", @"Spanish", @"it", @"Italian", @"ja", @"Japanese",
                                      @"nl", @"Dutch", nil];
    if ([l isEqualToString:@"Base"])
        return fallback;
    return [old objectForKey:l] ?: l;
}

@implementation NSBundle (FerryPlural)
- (NSString *)_ferryPluralFormatForKey:(NSString *)key table:(NSString *)table values:(NSArray *)values
{
    NSString *format = [self localizedStringForKey:key value:nil table:table];
    NSDictionary *rule;
    NSString *lang;
    if (!FIsPluralFormat(format, &rule, &lang))
        return nil;
    return FPluralRewrite(format, rule, lang, ^BOOL(int pos, const char *type, double *out) {
      if (pos < 1 || (NSUInteger)pos > [values count])
          return NO;
      id v = [values objectAtIndex:pos - 1];
      if (![v respondsToSelector:@selector(doubleValue)])
          return NO;
      *out = [v doubleValue];
      return YES;
    });
}
@end
