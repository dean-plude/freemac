/* FTypedStream.m: reading archives written by a Mac's NSArchiver (freemac 1.NEXT).
 *
 * Before keyed archives, Cocoa programs archived with NSArchiver, whose
 * "typedstream" format is still everywhere: colours kept in user defaults
 * through the NSUnarchiveFromData transformer, old documents, pasteboard
 * data. This reader follows the format as published by people who
 * documented it from archives (a header, then typed groups: an encoding
 * string and its values, with shared tables for strings and objects).
 *
 * NSUnarchiver hands a typedstream to this reader. Common Foundation and
 * AppKit classes are rebuilt here from their archived contents; any other
 * class gets -initWithCoder: with the unarchiver, whose sequential decode
 * calls come back here.
 */
#import "FInternal.h"
#import "FTypedStream.h"
#include <objc/message.h>
#include <objc/runtime.h>
#include <string.h>

enum {
    TAG_INTEGER_2 = -127,
    TAG_INTEGER_4 = -126,
    TAG_FLOATING_POINT = -125,
    TAG_NEW = -124,
    TAG_NIL = -123,
    TAG_END_OF_OBJECT = -122,
    FIRST_TAG = -128,
    LAST_TAG = -111,
    FIRST_REFERENCE = -110,
};

@implementation FTypedStream {
    NSData *_data;
    const uint8_t *_bytes;
    NSUInteger _length, _pos;
    BOOL _big;               /* "typedstream": written big-endian */
    BOOL _failed;
    NSMutableArray *_strings; /* shared C strings, as NSData */
    NSMutableArray *_objects; /* shared objects and classes (NSNull until known) */
    NSMutableDictionary *_versions;
    NSMutableIndexSet *_classSlots; /* which shared entries are classes */
    NSMutableDictionary *_chains;   /* a class name and the names of its superclasses */
    NSMutableArray *_keep;    /* buffers handed out as char * */
    char *_group;             /* the typed group being read */
    const char *_next;        /* its next type */
    NSCoder *_coder;
    NSDictionary *(^_names)(void);
}

+ (BOOL)isTypedStream:(NSData *)data
{
    if ([data length] < 13)
        return NO;
    const uint8_t *b = [data bytes];
    return (b[1] == 11 && (!memcmp(b + 2, "streamtyped", 11) || !memcmp(b + 2, "typedstream", 11)));
}

- (instancetype)initWithData:(NSData *)data coder:(NSCoder *)coder
{
    if (!(self = [super init]))
        return nil;
    _data = [data copy];
    _bytes = [_data bytes];
    _length = [_data length];
    _coder = coder;
    _strings = [[NSMutableArray alloc] init];
    _objects = [[NSMutableArray alloc] init];
    _versions = [[NSMutableDictionary alloc] init];
    _classSlots = [[NSMutableIndexSet alloc] init];
    _chains = [[NSMutableDictionary alloc] init];
    _keep = [[NSMutableArray alloc] init];
    if (![FTypedStream isTypedStream:data]) {
        [self release];
        return nil;
    }
    _big = !memcmp(_bytes + 2, "typedstream", 11);
    _pos = 13;
    (void)[self readInteger:[self head]]; /* the system version */
    return self;
}
- (void)dealloc
{
    free(_group);
    [_data release];
    [_strings release];
    [_objects release];
    [_versions release];
    [_classSlots release];
    [_chains release];
    [_keep release];
    [super dealloc];
}

- (BOOL)atEnd { return _failed || _pos >= _length; }
- (BOOL)failed { return _failed; }
- (NSInteger)versionForClassName:(NSString *)name
{
    NSNumber *v = [_versions objectForKey:name];
    return v ? [v integerValue] : NSNotFound;
}

/* ---- the bytes --------------------------------------------------------------------- */

- (BOOL)need:(NSUInteger)n
{
    if (_failed || _pos + n > _length) {
        _failed = YES;
        return NO;
    }
    return YES;
}
- (int)head
{
    if (![self need:1])
        return TAG_NIL;
    return (int8_t)_bytes[_pos++];
}
- (int)peek { return _pos < _length && !_failed ? (int8_t)_bytes[_pos] : TAG_NIL; }
- (uint64_t)raw:(unsigned)n
{
    if (![self need:n])
        return 0;
    uint64_t v = 0;
    for (unsigned i = 0; i < n; i++)
        v |= (uint64_t)_bytes[_pos + (_big ? n - 1 - i : i)] << (8 * i);
    _pos += n;
    return v;
}
- (int64_t)readInteger:(int)head
{
    if (head == TAG_INTEGER_2)
        return (int16_t)[self raw:2];
    if (head == TAG_INTEGER_4)
        return (int32_t)[self raw:4];
    if (head >= FIRST_TAG && head <= LAST_TAG) {
        _failed = YES;
        return 0;
    }
    return head;
}
- (double)readReal:(int)head isDouble:(BOOL)dbl
{
    if (head != TAG_FLOATING_POINT)
        return (double)[self readInteger:head];
    if (dbl) {
        uint64_t u = [self raw:8];
        double d;
        memcpy(&d, &u, 8);
        return d;
    }
    uint32_t u = (uint32_t)[self raw:4];
    float f;
    memcpy(&f, &u, 4);
    return f;
}
/* Length-prefixed bytes, not shared. */
- (NSData *)unsharedString:(int)head
{
    if (head == TAG_NIL)
        return nil;
    int64_t n = [self readInteger:head];
    if (n < 0 || ![self need:(NSUInteger)n])
        return nil;
    NSData *d = [NSData dataWithBytes:_bytes + _pos length:(NSUInteger)n];
    _pos += (NSUInteger)n;
    return d;
}
- (NSData *)sharedString:(int)head
{
    if (head == TAG_NIL)
        return nil;
    if (head == TAG_NEW) {
        NSData *d = [self unsharedString:[self head]];
        [_strings addObject:d ?: [NSData data]];
        return d;
    }
    int64_t ref = [self readInteger:head] - FIRST_REFERENCE;
    if (ref < 0 || ref >= (int64_t)[_strings count]) {
        _failed = YES;
        return nil;
    }
    return [_strings objectAtIndex:(NSUInteger)ref];
}
- (const char *)cString:(NSData *)d
{
    if (!d)
        return NULL;
    NSMutableData *m = [NSMutableData dataWithData:d];
    [m appendBytes:"" length:1];
    [_keep addObject:m];
    return [m bytes];
}
static NSString *string_of(NSData *d)
{
    if (!d)
        return nil;
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    if (!s)
        s = [[NSString alloc] initWithData:d encoding:NSMacOSRomanStringEncoding];
    return [s autorelease];
}

/* ---- classes and objects ----------------------------------------------------------- */

/* The archived class chain, most derived first, as names; nil for none. */
- (NSArray *)readClassChain:(int)head
{
    NSMutableArray *names = [NSMutableArray array];
    while (head != TAG_NIL && !_failed) {
        if (head == TAG_NEW) {
            NSString *name = string_of([self sharedString:[self head]]) ?: @"";
            int64_t version = [self readInteger:[self head]];
            [_classSlots addIndex:[_objects count]];
            [_objects addObject:name];
            if (![_versions objectForKey:name])
                [_versions setObject:@(version) forKey:name];
            [names addObject:name];
        } else {
            /* A class read before: its name stands for the chain. */
            int64_t ref = [self readInteger:head] - FIRST_REFERENCE;
            if (ref >= 0 && ref < (int64_t)[_objects count] && [_classSlots containsIndex:(NSUInteger)ref]) {
                NSString *name = [_objects objectAtIndex:(NSUInteger)ref];
                [names addObjectsFromArray:[_chains objectForKey:name] ?: @[ name ]];
            } else
                _failed = YES;
            break;
        }
        head = [self head];
    }
    for (NSUInteger i = 0; i < [names count]; i++)
        if (![_chains objectForKey:[names objectAtIndex:i]])
            [_chains setObject:[names subarrayWithRange:NSMakeRange(i, [names count] - i)]
                        forKey:[names objectAtIndex:i]];
    return names;
}

- (Class)classNamed:(NSString *)archived
{
    NSString *name = archived;
    if ([_coder respondsToSelector:@selector(classNameDecodedForArchiveClassName:)])
        name = [(NSUnarchiver *)_coder classNameDecodedForArchiveClassName:archived] ?: archived;
    return NSClassFromString(name);
}

/* Reads a whole group of the given type, values discarded or stored into out. */
- (void)skipGroups
{
    while (!_failed && _pos < _length && [self peek] != TAG_END_OF_OBJECT) {
        char buf[64];
        free(_group);
        _group = NULL;
        _next = NULL;
        if (![self readNext:"?" into:buf])
            break;
    }
}

- (id)newObjectWithChain:(NSArray *)chain slot:(NSUInteger)slot
{
    NSString *known = nil;
    static NSSet *rebuilt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rebuilt = [[NSSet alloc] initWithObjects:@"NSString", @"NSMutableString", @"NSData", @"NSMutableData",
                                                 @"NSArray", @"NSMutableArray", @"NSSet", @"NSMutableSet",
                                                 @"NSDictionary", @"NSMutableDictionary", @"NSNumber", @"NSValue",
                                                 @"NSDate", @"NSColor", @"NSObject", nil];
    });
    /* The nearest class that is rebuilt here, or that this program has and reads itself. */
    Class cls = Nil;
    for (NSString *name in chain) {
        if ([rebuilt containsObject:name]) {
            known = name;
            break;
        }
        Class c = [self classNamed:name];
        if (c && ![NSStringFromClass(c) hasPrefix:@"NS"]) {
            cls = c;
            break;
        }
        if (c && !cls)
            cls = c;
    }
    if (cls && known && ![known isEqualToString:@"NSObject"])
        cls = Nil; /* an NS subclass of a class rebuilt here: rebuild it */
    id obj = nil;
    if ([known isEqualToString:@"NSString"] || [known isEqualToString:@"NSMutableString"]) {
        NSData *bytes = nil;
        [self decode:"+" at:&bytes];
        NSString *s = string_of(bytes) ?: @"";
        obj = [known isEqualToString:@"NSMutableString"] ? [s mutableCopy] : [s copy];
    } else if ([known isEqualToString:@"NSData"] || [known isEqualToString:@"NSMutableData"]) {
        int n = 0;
        [self decode:"i" at:&n];
        NSMutableData *d = [NSMutableData dataWithLength:n > 0 ? (NSUInteger)n : 0];
        if (n > 0) {
            char type[32];
            snprintf(type, sizeof type, "[%dc]", n);
            [self decode:type at:[d mutableBytes]];
        }
        obj = [known isEqualToString:@"NSMutableData"] ? [d retain] : [d copy];
    } else if ([known hasSuffix:@"Array"] || [known hasSuffix:@"Set"]) {
        int n = 0;
        [self decode:[known hasSuffix:@"Set"] ? "I" : "i" at:&n];
        NSMutableArray *items = [NSMutableArray array];
        for (int i = 0; i < n && !_failed; i++) {
            id o = nil;
            [self decode:"@" at:&o];
            if (o)
                [items addObject:o];
            [o release];
        }
        if ([known isEqualToString:@"NSArray"])
            obj = [items copy];
        else if ([known isEqualToString:@"NSMutableArray"])
            obj = [items mutableCopy];
        else if ([known isEqualToString:@"NSSet"])
            obj = [[NSSet alloc] initWithArray:items];
        else
            obj = [[NSMutableSet alloc] initWithArray:items];
    } else if ([known hasSuffix:@"Dictionary"]) {
        int n = 0;
        [self decode:"i" at:&n];
        NSMutableDictionary *d = [[NSMutableDictionary alloc] init];
        for (int i = 0; i < n && !_failed; i++) {
            id k = nil, v = nil;
            [self decode:"@" at:&k];
            [self decode:"@" at:&v];
            if (k && v)
                [d setObject:v forKey:k];
            [k release];
            [v release];
        }
        obj = [known isEqualToString:@"NSDictionary"] ? [d copy] : [d retain];
        [d release];
    } else if ([known isEqualToString:@"NSNumber"] || [known isEqualToString:@"NSValue"]) {
        char *type = NULL;
        [self decode:"*" at:&type];
        if (type && *type) {
            NSUInteger size = 0;
            NSGetSizeAndAlignment(type, &size, NULL);
            void *buf = calloc(1, size ? size : 1);
            [self decode:type at:buf];
            if ([known isEqualToString:@"NSNumber"] && strlen(type) == 1) {
                switch (*type) {
                case 'f': obj = [[NSNumber alloc] initWithFloat:*(float *)buf]; break;
                case 'd': obj = [[NSNumber alloc] initWithDouble:*(double *)buf]; break;
                case 'c': case 'B': obj = [[NSNumber alloc] initWithChar:*(char *)buf]; break;
                case 'C': obj = [[NSNumber alloc] initWithUnsignedChar:*(unsigned char *)buf]; break;
                case 's': obj = [[NSNumber alloc] initWithShort:*(short *)buf]; break;
                case 'S': obj = [[NSNumber alloc] initWithUnsignedShort:*(unsigned short *)buf]; break;
                case 'i': case 'l': obj = [[NSNumber alloc] initWithInt:*(int *)buf]; break;
                case 'I': case 'L': obj = [[NSNumber alloc] initWithUnsignedInt:*(unsigned *)buf]; break;
                case 'Q': obj = [[NSNumber alloc] initWithUnsignedLongLong:*(unsigned long long *)buf]; break;
                default: obj = [[NSNumber alloc] initWithLongLong:*(long long *)buf]; break;
                }
            } else {
                obj = [[NSValue alloc] initWithBytes:buf objCType:type];
            }
            free(buf);
        }
    } else if ([known isEqualToString:@"NSDate"]) {
        double t = 0;
        [self decode:"d" at:&t];
        obj = [[NSDate alloc] initWithTimeIntervalSinceReferenceDate:t];
    } else if ([known isEqualToString:@"NSColor"]) {
        obj = [[self readColor] retain];
    } else if (cls && class_getInstanceMethod(cls, @selector(initWithCoder:))) {
        id fresh = [cls alloc];
        [_objects replaceObjectAtIndex:slot withObject:fresh];
        obj = [fresh initWithCoder:_coder];
        if (obj && [obj respondsToSelector:@selector(awakeAfterUsingCoder:)]) {
            id swapped = [obj awakeAfterUsingCoder:_coder];
            if (swapped != obj) {
                [swapped retain];
                [obj release];
                obj = swapped;
            }
        }
    } else if (cls) {
        obj = [[cls alloc] init];
    } else if (chain.count) {
        static BOOL told;
        if (!told) {
            told = YES;
            fprintf(stderr, "ferry: an NSArchiver archive holds a %s, a class this program doesn't have; "
                            "it gets nil in its place\n", [[chain objectAtIndex:0] UTF8String]);
        }
    }
    /* Whatever the class didn't read, up to the end of the object. */
    [self skipGroups];
    if ([self peek] == TAG_END_OF_OBJECT)
        _pos++;
    else
        _failed = YES;
    return obj;
}

- (id)readColor
{
    char kind = 0;
    [self decode:"c" at:&kind];
    Class color = NSClassFromString(@"NSColor");
    float v[5] = { 0, 0, 0, 0, 1 };
    switch (kind) {
    case 1: case 2: { /* calibrated or device RGB */
        [self decode:"f" at:&v[0]];
        [self decode:"f" at:&v[1]];
        [self decode:"f" at:&v[2]];
        [self decode:"f" at:&v[3]];
        SEL sel = kind == 1 ? sel_registerName("colorWithCalibratedRed:green:blue:alpha:")
                            : sel_registerName("colorWithDeviceRed:green:blue:alpha:");
        return color ? ((id(*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(color, sel, v[0], v[1], v[2], v[3]) : nil;
    }
    case 3: case 4: { /* calibrated or device white */
        [self decode:"f" at:&v[0]];
        [self decode:"f" at:&v[1]];
        SEL sel = kind == 3 ? sel_registerName("colorWithCalibratedWhite:alpha:")
                            : sel_registerName("colorWithDeviceWhite:alpha:");
        return color ? ((id(*)(id, SEL, CGFloat, CGFloat))objc_msgSend)(color, sel, v[0], v[1]) : nil;
    }
    case 5: { /* CMYK */
        for (int i = 0; i < 5; i++)
            [self decode:"f" at:&v[i]];
        SEL sel = sel_registerName("colorWithDeviceCyan:magenta:yellow:black:alpha:");
        return color ? ((id(*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
                           color, sel, v[0], v[1], v[2], v[3], v[4])
                     : nil;
    }
    case 6: { /* named: catalog, name and the colour itself */
        id catalog = nil, name = nil, actual = nil;
        [self decode:"@" at:&catalog];
        [self decode:"@" at:&name];
        [self decode:"@" at:&actual];
        id named = nil;
        if (color && catalog && name)
            named = ((id(*)(id, SEL, id, id))objc_msgSend)(color, sel_registerName("colorWithCatalogName:colorName:"),
                                                          catalog, name);
        id result = named ?: actual;
        [[result retain] autorelease];
        [catalog release];
        [name release];
        [actual release];
        return result;
    }
    default:
        return nil;
    }
}

- (id)readObject:(int)head
{
    if (head == TAG_NIL)
        return nil;
    if (head == TAG_NEW) {
        NSUInteger slot = [_objects count];
        [_objects addObject:[NSNull null]];
        NSArray *chain = [self readClassChain:[self head]];
        id obj = [self newObjectWithChain:chain slot:slot];
        [_objects replaceObjectAtIndex:slot withObject:obj ?: [NSNull null]];
        return obj;
    }
    int64_t ref = [self readInteger:head] - FIRST_REFERENCE;
    if (ref < 0 || ref >= (int64_t)[_objects count]) {
        _failed = YES;
        return nil;
    }
    id o = [_objects objectAtIndex:(NSUInteger)ref];
    return o == [NSNull null] || [_classSlots containsIndex:(NSUInteger)ref] ? nil : [o retain];
}

/* ---- typed values ------------------------------------------------------------------ */

static const char *skip_qualifiers(const char *t)
{
    while (t && strchr("rnNoORV", *t) && *t)
        t++;
    return t;
}
static const char *type_end(const char *t)
{
    t = skip_qualifiers(t);
    if (!t || !*t)
        return t;
    if (*t == '+' || *t == '%' || *t == '?')
        return t + 1; /* typedstream's own: unshared string, atom */
    return NSGetSizeAndAlignment(t, NULL, NULL);
}

static void store_number(const char *r, void *out, int64_t i, double d, BOOL real)
{
    if (!out || !r)
        return;
    r = skip_qualifiers(r);
    if (!real)
        d = (double)i;
    else
        i = (int64_t)d;
    switch (*r) {
    case 'c': case 'C': case 'B': *(int8_t *)out = (int8_t)i; break;
    case 's': case 'S': *(int16_t *)out = (int16_t)i; break;
    case 'i': case 'I': case 'l': case 'L': *(int32_t *)out = (int32_t)i; break;
    case 'q': case 'Q': *(int64_t *)out = i; break;
    case 'f': *(float *)out = (float)d; break;
    case 'd': *(double *)out = d; break;
    default: break;
    }
}

/* Reads one value archived as type s; stores it as type r into out (either may be NULL). */
- (void)read:(const char *)s as:(const char *)r into:(void *)out
{
    s = skip_qualifiers(s);
    r = skip_qualifiers(r);
    if (_failed || !s || !*s)
        return;
    switch (*s) {
    case '@': {
        id o = [self readObject:[self head]];
        if (out && r && (*r == '@' || *r == '#'))
            *(id *)out = o;
        else
            [o release];
        return;
    }
    case '#': {
        NSArray *chain = [self readClassChain:[self head]];
        if (out && r && (*r == '#' || *r == '@'))
            *(Class *)out = chain.count ? [self classNamed:[chain objectAtIndex:0]] : Nil;
        return;
    }
    case ':': {
        NSData *d = [self sharedString:[self head]];
        if (out && r && *r == ':')
            *(SEL *)out = d ? sel_registerName([self cString:d]) : NULL;
        return;
    }
    case '*': case '%': {
        NSData *d = [self sharedString:[self head]];
        if (out && r && (*r == '*' || *r == '%'))
            *(const char **)out = [self cString:d];
        return;
    }
    case '+': {
        NSData *d = [self unsharedString:[self head]];
        if (out && r && *r == '+')
            *(NSData **)out = d;
        else if (out && r && *r == '*')
            *(const char **)out = [self cString:d];
        return;
    }
    case 'c': case 'C': case 's': case 'S': case 'i': case 'I': case 'l': case 'L': case 'q': case 'Q': case 'B': {
        int64_t v = [self readInteger:[self head]];
        if (strchr("CSILQ", *s)) {
            if (*s == 'C')
                v = (uint8_t)v;
            else if (*s == 'S')
                v = (uint16_t)v;
            else if (*s == 'I' || *s == 'L')
                v = (uint32_t)v;
        }
        store_number(r, out, v, 0, NO);
        return;
    }
    case 'f': case 'd': {
        double v = [self readReal:[self head] isDouble:*s == 'd'];
        store_number(r, out, 0, v, YES);
        return;
    }
    case '{': {
        const char *sf = strchr(s, '=');
        const char *se = type_end(s) - 1;
        if (!sf || sf > se)
            return; /* an opaque struct holds nothing */
        sf++;
        const char *rf = r && *r == '{' ? strchr(r, '=') : NULL;
        const char *re = rf ? type_end(r) - 1 : NULL;
        if (rf)
            rf++;
        NSUInteger offset = 0;
        while (sf < se && !_failed) {
            const char *rt = rf && rf < re ? rf : NULL;
            NSUInteger size = 0, align = 1;
            if (rt) {
                NSGetSizeAndAlignment(rt, &size, &align);
                offset = align ? (offset + align - 1) / align * align : offset;
            }
            [self read:sf as:rt into:rt && out ? (char *)out + offset : NULL];
            if (rt) {
                offset += size;
                rf = type_end(rf);
            }
            sf = type_end(sf);
        }
        return;
    }
    case '[': {
        char *after;
        long n = strtol(s + 1, &after, 10);
        const char *elem = skip_qualifiers(after);
        const char *relem = NULL;
        if (r && *r == '[') {
            char *rafter;
            strtol(r + 1, &rafter, 10);
            relem = skip_qualifiers(rafter);
        }
        if (*elem == 'c' || *elem == 'C') {
            if (n > 0 && [self need:(NSUInteger)n]) {
                if (out && relem && (*relem == 'c' || *relem == 'C'))
                    memcpy(out, _bytes + _pos, (size_t)n);
                _pos += (NSUInteger)n;
            }
            return;
        }
        NSUInteger size = 0;
        if (relem)
            NSGetSizeAndAlignment(relem, &size, NULL);
        for (long i = 0; i < n && !_failed; i++)
            [self read:elem as:relem into:relem && out ? (char *)out + i * size : NULL];
        return;
    }
    default:
        _failed = YES;
        return;
    }
}

/* The next value, read as type r: from the open group if it has values left, else from a new group. */
- (BOOL)readNext:(const char *)r into:(void *)out
{
    if (!_next || !*_next) {
        free(_group);
        _group = NULL;
        _next = NULL;
        if (_failed || _pos >= _length || [self peek] == TAG_END_OF_OBJECT)
            return NO;
        NSData *enc = [self sharedString:[self head]];
        if (!enc || _failed)
            return NO;
        _group = strndup([enc bytes], [enc length]);
        _next = _group;
    }
    const char *s = _next;
    _next = type_end(_next);
    [self read:s as:(*r == '?' ? NULL : r) into:(*r == '?' ? NULL : out)];
    return !_failed;
}

- (void)decode:(const char *)type at:(void *)out
{
    if (!type)
        return;
    /* A type of several values, like "ffi", takes one value each. */
    for (const char *t = skip_qualifiers(type); t && *t;) {
        const char *end = type_end(t);
        char *one = strndup(t, (size_t)(end - t));
        NSUInteger size = sizeof(void *), align = 1;
        if (*one != '+' && *one != '%' && *one != '?')
            NSGetSizeAndAlignment(one, &size, &align);
        if (![self readNext:one into:out]) {
            free(one);
            return;
        }
        free(one);
        out = out ? (char *)out + size : NULL;
        t = skip_qualifiers(end);
    }
}
@end
