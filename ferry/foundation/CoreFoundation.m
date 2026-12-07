/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's CoreFoundation basics. In Ferry every CF object is the matching
 * Foundation object (a CFStringRef is an NSString, a CFRunLoopRef the
 * NSRunLoop, and so on), so these C functions are thin wrappers and
 * "toll-free bridging" holds by construction. The loader serves
 * CoreFoundation.framework from Foundation's file. */
#import "FInternal.h"
#include <sys/time.h>
#include <dlfcn.h>
#include <pthread.h>

const CFAllocatorRef kCFAllocatorDefault = NULL;
const CFAllocatorRef kCFAllocatorSystemDefault = NULL;
const CFAllocatorRef kCFAllocatorNull = NULL;
const CFRunLoopMode kCFRunLoopDefaultMode = (CFStringRef)@"kCFRunLoopDefaultMode";
const CFRunLoopMode kCFRunLoopCommonModes = (CFStringRef)@"kCFRunLoopCommonModes";
const CFTimeInterval kCFAbsoluteTimeIntervalSince1970 = 978307200.0;

#define OBJ(x) ((id)(x))

CFTypeRef CFRetain(CFTypeRef cf) { return [OBJ(cf) retain]; }
void CFRelease(CFTypeRef cf) { [OBJ(cf) release]; }
CFTypeRef CFAutorelease(CFTypeRef cf) { return [OBJ(cf) autorelease]; }
CFIndex CFGetRetainCount(CFTypeRef cf) { return (CFIndex)[OBJ(cf) retainCount]; }
Boolean CFEqual(CFTypeRef a, CFTypeRef b) { return a == b || [OBJ(a) isEqual:OBJ(b)]; }
CFHashCode CFHash(CFTypeRef cf) { return [OBJ(cf) hash]; }
/* A type's identifier, for the types whose ...GetTypeID answers it
 * (freemac 1.215, Ferry 0.41.0): an object that knows its own answers
 * _ferryCFTypeID, and any other object its class. */
CFTypeID CFGetTypeID(CFTypeRef cf)
{
    id o = OBJ(cf);
    if (!o)
        return 0;
    if ([o respondsToSelector:@selector(_ferryCFTypeID)])
        return ((CFTypeID(*)(id, SEL))objc_msgSend)(o, @selector(_ferryCFTypeID));
    return (CFTypeID)[o class];
}
CFStringRef CFCopyDescription(CFTypeRef cf) { return (CFStringRef)[[OBJ(cf) description] copy]; }
void CFShow(CFTypeRef obj)
{
    fflush(stdout);
    fprintf(stderr, "%s\n", obj ? [[OBJ(obj) description] UTF8String] : "(null)");
}

/* ---- strings ------------------------------------------------------------------------- */

static NSStringEncoding ns_encoding(CFStringEncoding enc) { return CFStringConvertEncodingToNSStringEncoding(enc); }

CFStringRef CFStringCreateWithCString(CFAllocatorRef alloc, const char *s, CFStringEncoding enc)
{
    return (CFStringRef)[[NSString alloc] initWithCString:s encoding:ns_encoding(enc)];
}
CFStringRef CFStringCreateWithCharacters(CFAllocatorRef alloc, const UniChar *chars, CFIndex len)
{
    return (CFStringRef)[[NSString alloc] initWithCharacters:chars length:len];
}
CFStringRef CFStringCreateWithFormat(CFAllocatorRef alloc, CFDictionaryRef options, CFStringRef format, ...)
{
    va_list ap;
    va_start(ap, format);
    NSString *s = FFormat((NSString *)format, ap);
    va_end(ap);
    return (CFStringRef)[s copy];
}
CFStringRef CFStringCreateCopy(CFAllocatorRef alloc, CFStringRef s) { return (CFStringRef)[OBJ(s) copy]; }
CFMutableStringRef CFStringCreateMutable(CFAllocatorRef alloc, CFIndex max)
{
    return (CFMutableStringRef)[[NSMutableString alloc] init];
}
void CFStringAppend(CFMutableStringRef s, CFStringRef appended) { [OBJ(s) appendString:OBJ(appended)]; }
void CFStringAppendCString(CFMutableStringRef s, const char *cstr, CFStringEncoding enc)
{
    [OBJ(s) appendString:[NSString stringWithCString:cstr encoding:ns_encoding(enc)]];
}
CFIndex CFStringGetLength(CFStringRef s) { return (CFIndex)[OBJ(s) length]; }
UniChar CFStringGetCharacterAtIndex(CFStringRef s, CFIndex i) { return [OBJ(s) characterAtIndex:i]; }
Boolean CFStringGetCString(CFStringRef s, char *buffer, CFIndex size, CFStringEncoding enc)
{
    return [OBJ(s) getCString:buffer maxLength:size encoding:ns_encoding(enc)];
}
const char *CFStringGetCStringPtr(CFStringRef s, CFStringEncoding enc)
{
    if (enc != kCFStringEncodingUTF8 && enc != kCFStringEncodingASCII)
        return NULL;
    const char *p = [OBJ(s) UTF8String];
    if (enc == kCFStringEncodingASCII)
        for (const char *q = p; *q; q++)
            if (*q & 0x80)
                return NULL;
    return p;
}
/* "May return NULL at any time", as the documentation says: callers then
 * copy the characters with CFStringGetCharacters. */
const UniChar *CFStringGetCharactersPtr(CFStringRef s) { return NULL; }
void CFStringGetCharacters(CFStringRef s, CFRange range, UniChar *buffer)
{
    [OBJ(s) getCharacters:buffer range:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)];
}
CFComparisonResult CFStringCompare(CFStringRef a, CFStringRef b, CFOptionFlags options)
{
    return (CFComparisonResult)[OBJ(a) compare:OBJ(b) options:options];
}
Boolean CFStringHasPrefix(CFStringRef s, CFStringRef prefix) { return [OBJ(s) hasPrefix:OBJ(prefix)]; }
Boolean CFStringHasSuffix(CFStringRef s, CFStringRef suffix) { return [OBJ(s) hasSuffix:OBJ(suffix)]; }
SInt32 CFStringGetIntValue(CFStringRef s) { return [OBJ(s) intValue]; }
double CFStringGetDoubleValue(CFStringRef s) { return [OBJ(s) doubleValue]; }

/* Arrays and dictionaries are in CFMore.m. */

/* ---- numbers, booleans, data, time ----------------------------------------------------------- */

CFNumberRef CFNumberCreate(CFAllocatorRef alloc, CFNumberType type, const void *value)
{
    NSNumber *n;
    switch (type) {
    case kCFNumberSInt8Type:
    case kCFNumberCharType: n = [NSNumber numberWithChar:*(const char *)value]; break;
    case kCFNumberSInt16Type:
    case kCFNumberShortType: n = [NSNumber numberWithShort:*(const short *)value]; break;
    case kCFNumberSInt32Type:
    case kCFNumberIntType: n = [NSNumber numberWithInt:*(const int *)value]; break;
    case kCFNumberFloat32Type:
    case kCFNumberFloatType: n = [NSNumber numberWithFloat:*(const float *)value]; break;
    case kCFNumberFloat64Type:
    case kCFNumberDoubleType:
    case kCFNumberCGFloatType: n = [NSNumber numberWithDouble:*(const double *)value]; break;
    default: n = [NSNumber numberWithLongLong:*(const long long *)value]; break;
    }
    return (CFNumberRef)[n retain];
}

Boolean CFNumberGetValue(CFNumberRef number, CFNumberType type, void *value)
{
    NSNumber *n = OBJ(number);
    switch (type) {
    case kCFNumberSInt8Type:
    case kCFNumberCharType: *(char *)value = [n charValue]; break;
    case kCFNumberSInt16Type:
    case kCFNumberShortType: *(short *)value = [n shortValue]; break;
    case kCFNumberSInt32Type:
    case kCFNumberIntType: *(int *)value = [n intValue]; break;
    case kCFNumberFloat32Type:
    case kCFNumberFloatType: *(float *)value = [n floatValue]; break;
    case kCFNumberFloat64Type:
    case kCFNumberDoubleType:
    case kCFNumberCGFloatType: *(double *)value = [n doubleValue]; break;
    default: *(long long *)value = [n longLongValue]; break;
    }
    return YES;
}

Boolean CFBooleanGetValue(CFBooleanRef b) { return [OBJ(b) boolValue]; }

CFDataRef CFDataCreate(CFAllocatorRef alloc, const UInt8 *bytes, CFIndex length)
{
    return (CFDataRef)[[NSData alloc] initWithBytes:bytes length:length];
}
CFIndex CFDataGetLength(CFDataRef d) { return (CFIndex)[OBJ(d) length]; }
const UInt8 *CFDataGetBytePtr(CFDataRef d) { return [OBJ(d) bytes]; }
/* mutable data (freemac 1.225): an NSMutableData */
CFMutableDataRef CFDataCreateMutable(CFAllocatorRef alloc, CFIndex capacity)
{
    return (CFMutableDataRef)[[NSMutableData alloc] initWithCapacity:capacity];
}
CFMutableDataRef CFDataCreateMutableCopy(CFAllocatorRef alloc, CFIndex capacity, CFDataRef d)
{
    return (CFMutableDataRef)[OBJ(d) mutableCopy];
}
CFDataRef CFDataCreateCopy(CFAllocatorRef alloc, CFDataRef d) { return (CFDataRef)[OBJ(d) copy]; }
UInt8 *CFDataGetMutableBytePtr(CFMutableDataRef d) { return [OBJ(d) mutableBytes]; }
void CFDataGetBytes(CFDataRef d, CFRange range, UInt8 *buffer)
{
    [OBJ(d) getBytes:buffer range:NSMakeRange(range.location, range.length)];
}
void CFDataSetLength(CFMutableDataRef d, CFIndex length) { [OBJ(d) setLength:length]; }
void CFDataIncreaseLength(CFMutableDataRef d, CFIndex extraLength) { [OBJ(d) increaseLengthBy:extraLength]; }
void CFDataAppendBytes(CFMutableDataRef d, const UInt8 *bytes, CFIndex length) { [OBJ(d) appendBytes:bytes length:length]; }
void CFDataReplaceBytes(CFMutableDataRef d, CFRange range, const UInt8 *newBytes, CFIndex newLength)
{
    [OBJ(d) replaceBytesInRange:NSMakeRange(range.location, range.length) withBytes:newBytes length:newLength];
}
void CFDataDeleteBytes(CFMutableDataRef d, CFRange range)
{
    [OBJ(d) replaceBytesInRange:NSMakeRange(range.location, range.length) withBytes:NULL length:0];
}

CFAbsoluteTime CFAbsoluteTimeGetCurrent(void) { return [NSDate timeIntervalSinceReferenceDate]; }

/* Gregorian dates as fields (CFGregorianDate, deprecated but still used by
 * Free Pascal's Lazarus and older programs, freemac 1.NEXT, Double
 * Commander), from Apple's public CFDate documentation: the proleptic
 * Gregorian calendar, at a time zone's offset, GMT when none is given. */
static int64_t gregorian_days(int64_t y, int m, int d) /* days since 2001-01-01 */
{
    y -= m <= 2;
    int64_t era = (y >= 0 ? y : y - 399) / 400;
    int64_t yoe = y - era * 400;
    int64_t doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    int64_t doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468 - 11323; /* 1970-01-01 is day 0, 2001 is 11323 */
}
static CFGregorianDate gregorian_fields(double at)
{
    int64_t days = (int64_t)floor(at / 86400);
    double rest = at - (double)days * 86400;
    int64_t z = days + 11323 + 719468;
    int64_t era = (z >= 0 ? z : z - 146096) / 146097;
    int64_t doe = z - era * 146097;
    int64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    int64_t mp = (5 * doy + 2) / 153;
    int d = (int)(doy - (153 * mp + 2) / 5 + 1), m = (int)(mp < 10 ? mp + 3 : mp - 9);
    CFGregorianDate g = {(SInt32)(yoe + era * 400 + (m <= 2)), (SInt8)m, (SInt8)d, 0, 0, 0};
    int whole = (int)rest;
    g.hour = (SInt8)(whole / 3600);
    g.minute = (SInt8)(whole / 60 % 60);
    g.second = rest - (double)(whole / 60 * 60);
    return g;
}
static double zone_offset(CFTimeZoneRef tz, double at)
{
    return tz ? (double)[(NSTimeZone *)tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSinceReferenceDate:at]] : 0;
}
CFAbsoluteTime CFGregorianDateGetAbsoluteTime(CFGregorianDate g, CFTimeZoneRef tz)
{
    double local = (double)gregorian_days(g.year, g.month, g.day) * 86400 + g.hour * 3600.0 + g.minute * 60.0 + g.second;
    double at = local - zone_offset(tz, local);
    return local - zone_offset(tz, at);
}
CFGregorianDate CFAbsoluteTimeGetGregorianDate(CFAbsoluteTime at, CFTimeZoneRef tz)
{
    return gregorian_fields(at + zone_offset(tz, at));
}
Boolean CFGregorianDateIsValid(CFGregorianDate g, CFOptionFlags units)
{
    static const int month_days[] = {31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    if ((units & kCFGregorianUnitsMonths) && (g.month < 1 || g.month > 12))
        return false;
    if (units & kCFGregorianUnitsDays) {
        if (g.month < 1 || g.month > 12 || g.day < 1 || g.day > month_days[g.month - 1])
            return false;
        BOOL leap = (g.year % 4 == 0 && g.year % 100 != 0) || g.year % 400 == 0;
        if (g.month == 2 && g.day == 29 && !leap)
            return false;
    }
    if ((units & kCFGregorianUnitsHours) && (g.hour < 0 || g.hour > 23))
        return false;
    if ((units & kCFGregorianUnitsMinutes) && (g.minute < 0 || g.minute > 59))
        return false;
    if ((units & kCFGregorianUnitsSeconds) && (g.second < 0 || g.second >= 60))
        return false;
    return true;
}

/* CFRangeMake out of line, and the function CFSTR becomes when a compiler
 * doesn't build the string itself: one lasting string for each C string. */
CFRange __CFRangeMake(CFIndex location, CFIndex length) { return CFRangeMake(location, length); }
CFStringRef __CFStringMakeConstantString(const char *cstr)
{
    static NSMutableDictionary *made;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    if (!cstr)
        return NULL;
    NSString *key = [[NSString alloc] initWithUTF8String:cstr];
    if (!key)
        key = [[NSString alloc] initWithCString:cstr encoding:NSMacOSRomanStringEncoding];
    pthread_mutex_lock(&lock);
    if (!made)
        made = [[NSMutableDictionary alloc] init];
    NSString *s = made[key];
    if (!s) {
        s = key;
        made[key] = key;
    }
    pthread_mutex_unlock(&lock);
    [key release];
    return (CFStringRef)s;
}

/* ---- run loops and bundles ------------------------------------------------------------------- */

@interface NSRunLoop (Ferry)
- (void)stop;
- (void)_wakeUp;
- (BOOL)_isWaiting;
- (SInt32)runFor:(CFTimeInterval)seconds returnAfterSource:(BOOL)once;
- (SInt32)runMode:(NSString *)mode for:(CFTimeInterval)seconds returnAfterSource:(BOOL)once;
@end

CFRunLoopRef CFRunLoopGetCurrent(void) { return (CFRunLoopRef)[NSRunLoop currentRunLoop]; }
CFRunLoopRef CFRunLoopGetMain(void) { return (CFRunLoopRef)[NSRunLoop mainRunLoop]; }
/* On the main thread CFRunLoopRun runs until CFRunLoopStop even with
 * nothing to do, since a Mac counts the main queue as one of its sources
 * (NSRunLoop.m); CFRunLoopRunInMode still finishes then. */
extern __thread BOOL _FerryRunLoopRunForever;
void CFRunLoopRun(void)
{
    SInt32 r;
    BOOL was = _FerryRunLoopRunForever;
    _FerryRunLoopRunForever = YES;
    do
        r = [[NSRunLoop currentRunLoop] runFor:1e10 returnAfterSource:NO];
    while (r == kCFRunLoopRunTimedOut);
    _FerryRunLoopRunForever = was;
}
SInt32 CFRunLoopRunInMode(CFRunLoopMode mode, CFTimeInterval seconds, Boolean returnAfterSourceHandled)
{
    return [[NSRunLoop currentRunLoop] runMode:(NSString *)mode for:seconds returnAfterSource:returnAfterSourceHandled];
}
/* The mode the run loop is running in, or NULL when it isn't running
 * (Apple's CFRunLoop documentation; freemac 1.266, Chromium's message pump). */
CFRunLoopMode CFRunLoopCopyCurrentMode(CFRunLoopRef rl)
{
    NSString *m = [OBJ(rl) currentMode];
    return m ? (CFRunLoopMode)[m copy] : NULL;
}
void CFRunLoopStop(CFRunLoopRef rl) { [OBJ(rl) stop]; }
void CFRunLoopWakeUp(CFRunLoopRef rl) { [OBJ(rl) _wakeUp]; }
Boolean CFRunLoopIsWaiting(CFRunLoopRef rl) { return [OBJ(rl) _isWaiting]; }
void CFRunLoopPerformBlock(CFRunLoopRef rl, CFTypeRef mode, void (^block)(void)) { [OBJ(rl) performBlock:block]; }

CFBundleRef CFBundleGetMainBundle(void) { return (CFBundleRef)[NSBundle mainBundle]; }
CFTypeRef CFBundleGetValueForInfoDictionaryKey(CFBundleRef bundle, CFStringRef key)
{
    return [OBJ(bundle) objectForInfoDictionaryKey:OBJ(key)];
}
CFStringRef CFBundleGetIdentifier(CFBundleRef bundle) { return (CFStringRef)[OBJ(bundle) bundleIdentifier]; }

/* A CFBundle is the NSBundle for the same folder; its program is loaded
 * with dlopen and its functions found with dlsym (src/dyld.c). */
@interface NSBundle (FerryHandle)
- (void *)_ferryHandle;
@end
CFBundleRef CFBundleCreate(CFAllocatorRef alloc, CFURLRef url)
{
    return (CFBundleRef)[[NSBundle alloc] initWithURL:OBJ(url)];
}
/* A private call apps make after an app on disk changed, so the next
 * read of its Info.plist is fresh.  Ferry reads a bundle's details when
 * the bundle object is made, so there is nothing kept to throw away. */
void _CFBundleFlushBundleCaches(CFBundleRef bundle) { (void)bundle; }
CFBundleRef CFBundleGetBundleWithIdentifier(CFStringRef identifier)
{
    return (CFBundleRef)[NSBundle bundleWithIdentifier:OBJ(identifier)];
}
CFURLRef CFBundleCopyBundleURL(CFBundleRef bundle) { return (CFURLRef)[[OBJ(bundle) bundleURL] retain]; }
CFURLRef CFBundleCopyExecutableURL(CFBundleRef bundle) { return (CFURLRef)[[OBJ(bundle) executableURL] retain]; }
/* A helper program kept beside the bundle's own, as Hugin finds the tools
 * it runs to align and stitch photos (freemac 1.386); NULL when there is none. */
CFURLRef CFBundleCopyAuxiliaryExecutableURL(CFBundleRef bundle, CFStringRef name)
{
    if (!bundle || !name)
        return NULL;
    return (CFURLRef)[[OBJ(bundle) URLForAuxiliaryExecutable:OBJ(name)] retain];
}
/* A folder of a bundle as a URL relative to the bundle's URL, as Core
 * Foundation gives a bundle's resources, plug-ins, frameworks and shared
 * support folders (freemac 1.NEXT): "Contents/Resources/" against an app's
 * URL, "Resources/" against a framework's. Programs join the two (Qt
 * WebEngine finds its resources so); one that isn't inside the bundle
 * stays absolute. */
CFURLRef FerryBundleRelativeURL(CFBundleRef bundle, NSURL *folder)
{
    if (!bundle || !folder)
        return NULL;
    NSURL *base = [OBJ(bundle) bundleURL];
    NSString *b = [[base path] stringByStandardizingPath], *f = [[folder path] stringByStandardizingPath];
    if (![b length] || ![f hasPrefix:[b stringByAppendingString:@"/"]])
        return (CFURLRef)[folder retain];
    NSString *rel = [f substringFromIndex:[b length] + 1];
    NSMutableString *escaped = [NSMutableString string];
    for (NSString *c in [rel pathComponents])
        [escaped appendFormat:@"%@/", [c stringByAddingPercentEncodingWithAllowedCharacters:
                                              [NSCharacterSet URLPathAllowedCharacterSet]]];
    if (![[base absoluteString] hasSuffix:@"/"])
        base = [NSURL fileURLWithPath:[base path] isDirectory:YES];
    NSURL *u = [[NSURL alloc] initWithString:escaped relativeToURL:base];
    return u ? (CFURLRef)u : (CFURLRef)[folder retain];
}
CFURLRef CFBundleCopyResourcesDirectoryURL(CFBundleRef bundle)
{
    return bundle ? FerryBundleRelativeURL(bundle, [OBJ(bundle) resourceURL]) : NULL;
}
CFURLRef CFBundleCopyBuiltInPlugInsURL(CFBundleRef bundle)
{
    return bundle ? FerryBundleRelativeURL(bundle, [OBJ(bundle) builtInPlugInsURL]) : NULL;
}
CFDictionaryRef CFBundleGetInfoDictionary(CFBundleRef bundle) { return (CFDictionaryRef)[OBJ(bundle) infoDictionary]; }
/* (freemac 1.380) the info dictionary in the user's language, kept by the
 * bundle so the caller doesn't own it */
CFDictionaryRef CFBundleGetLocalInfoDictionary(CFBundleRef bundle)
{
    if (!bundle)
        return NULL;
    static const char key;
    NSDictionary *d = objc_getAssociatedObject(OBJ(bundle), &key);
    if (!d) {
        d = [OBJ(bundle) localizedInfoDictionary];
        objc_setAssociatedObject(OBJ(bundle), &key, d, OBJC_ASSOCIATION_RETAIN);
    }
    return (CFDictionaryRef)d;
}
CFDictionaryRef CFBundleCopyInfoDictionaryInDirectory(CFURLRef bundleURL)
{
    NSString *dir = [OBJ(bundleURL) path];
    if (!dir)
        return NULL;
    for (NSString *rel in @[ @"Contents/Info.plist", @"Resources/Info.plist", @"Info.plist" ]) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:rel]];
        id plist = d ? [NSPropertyListSerialization propertyListWithData:d options:0 format:NULL error:NULL] : nil;
        if ([plist isKindOfClass:[NSDictionary class]])
            return (CFDictionaryRef)[plist retain];
    }
    return NULL;
}
CFDictionaryRef CFBundleCopyInfoDictionaryForURL(CFURLRef url)
{
    BOOL isDir = NO;
    NSString *path = [OBJ(url) path];
    if (path && [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir] && isDir)
        return CFBundleCopyInfoDictionaryInDirectory(url);
    return NULL; /* a plain program's embedded __info_plist section isn't read */
}
Boolean CFBundleLoadExecutable(CFBundleRef bundle) { return [OBJ(bundle) load]; }
Boolean CFBundleLoadExecutableAndReturnError(CFBundleRef bundle, CFErrorRef *error)
{
    NSError *e = nil;
    BOOL ok = [OBJ(bundle) loadAndReturnError:error ? &e : NULL];
    if (error)
        *error = ok ? NULL : (CFErrorRef)[e retain];
    return ok;
}
Boolean CFBundleIsExecutableLoaded(CFBundleRef bundle) { return [OBJ(bundle) isLoaded]; }
void CFBundleUnloadExecutable(CFBundleRef bundle) {}
void *CFBundleGetFunctionPointerForName(CFBundleRef bundle, CFStringRef name)
{
    void *handle = [OBJ(bundle) _ferryHandle];
    if (!handle || !name)
        return NULL;
    void *fn = dlsym(handle, [OBJ(name) UTF8String]);
    /* A Mac's umbrella frameworks carry their parts' calls (CoreServices
     * has UCKeyTranslate and Launch Services), which Ferry keeps in other
     * frameworks of its own: a system framework's call is looked for in
     * every loaded one (freemac 1.NEXT, Eclipse's SWT). */
    if (!fn && [[OBJ(bundle) bundleIdentifier] hasPrefix:@"com.apple."])
        fn = dlsym(RTLD_DEFAULT, [OBJ(name) UTF8String]);
    return fn;
}
void *CFBundleGetDataPointerForName(CFBundleRef bundle, CFStringRef name)
{
    return CFBundleGetFunctionPointerForName(bundle, name);
}
void CFBundleGetFunctionPointersForNames(CFBundleRef bundle, CFArrayRef names, void *pointers[])
{
    CFIndex n = [OBJ(names) count];
    for (CFIndex i = 0; i < n; i++)
        pointers[i] = CFBundleGetFunctionPointerForName(bundle, (CFStringRef)[OBJ(names) objectAtIndex:i]);
}

/* ---- preferences: the NSUserDefaults store, by application id -------------------------- */

const CFStringRef kCFPreferencesAnyApplication = (CFStringRef)@"kCFPreferencesAnyApplication";
const CFStringRef kCFPreferencesCurrentApplication = (CFStringRef)@"kCFPreferencesCurrentApplication";
const CFStringRef kCFPreferencesAnyHost = (CFStringRef)@"kCFPreferencesAnyHost";
const CFStringRef kCFPreferencesCurrentHost = (CFStringRef)@"kCFPreferencesCurrentHost";
const CFStringRef kCFPreferencesAnyUser = (CFStringRef)@"kCFPreferencesAnyUser";
const CFStringRef kCFPreferencesCurrentUser = (CFStringRef)@"kCFPreferencesCurrentUser";

static NSUserDefaults *prefs_for(CFStringRef app)
{
    static NSMutableDictionary *others;
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    NSString *name = OBJ(app);
    if (!name || [name isEqual:OBJ(kCFPreferencesCurrentApplication)] ||
        [name isEqual:[[NSBundle mainBundle] bundleIdentifier]])
        return [NSUserDefaults standardUserDefaults];
    os_unfair_lock_lock(&lock);
    if (!others)
        others = [[NSMutableDictionary alloc] init];
    NSUserDefaults *d = [others objectForKey:name];
    os_unfair_lock_unlock(&lock);
    if (!d) {
        NSUserDefaults *made = [[NSUserDefaults alloc] initWithSuiteName:name];
        os_unfair_lock_lock(&lock);
        d = [others objectForKey:name];
        if (!d) {
            [others setObject:made forKey:name];
            d = made;
        }
        os_unfair_lock_unlock(&lock);
        [made release];
    }
    return d;
}

CFPropertyListRef CFPreferencesCopyAppValue(CFStringRef key, CFStringRef app)
{
    return [[prefs_for(app) objectForKey:OBJ(key)] copy];
}
Boolean CFPreferencesGetAppBooleanValue(CFStringRef key, CFStringRef app, Boolean *valid)
{
    id v = [prefs_for(app) objectForKey:OBJ(key)];
    BOOL ok = [v respondsToSelector:@selector(boolValue)];
    if (valid)
        *valid = ok;
    return ok ? [prefs_for(app) boolForKey:OBJ(key)] : false;
}
CFIndex CFPreferencesGetAppIntegerValue(CFStringRef key, CFStringRef app, Boolean *valid)
{
    id v = [prefs_for(app) objectForKey:OBJ(key)];
    BOOL ok = [v respondsToSelector:@selector(integerValue)];
    if (valid)
        *valid = ok;
    return ok ? [v integerValue] : 0;
}
void CFPreferencesSetAppValue(CFStringRef key, CFPropertyListRef value, CFStringRef app)
{
    [prefs_for(app) setObject:OBJ(value) forKey:OBJ(key)];
}
Boolean CFPreferencesAppSynchronize(CFStringRef app) { return [prefs_for(app) synchronize]; }
Boolean CFPreferencesAppValueIsForced(CFStringRef key, CFStringRef app) { return false; }
/* A suite's values read through an app's (freemac 1.367: Clipy takes one
 * away as it starts) */
void CFPreferencesAddSuitePreferencesToApp(CFStringRef app, CFStringRef suite)
{
    [prefs_for(app) addSuiteNamed:OBJ(suite)];
}
void CFPreferencesRemoveSuitePreferencesFromApp(CFStringRef app, CFStringRef suite)
{
    [prefs_for(app) removeSuiteNamed:OBJ(suite)];
}
CFPropertyListRef CFPreferencesCopyValue(CFStringRef key, CFStringRef app, CFStringRef user, CFStringRef host)
{
    return CFPreferencesCopyAppValue(key, app);
}
void CFPreferencesSetValue(CFStringRef key, CFPropertyListRef value, CFStringRef app, CFStringRef user, CFStringRef host)
{
    CFPreferencesSetAppValue(key, value, app);
}
CFDictionaryRef CFPreferencesCopyMultiple(CFArrayRef keys, CFStringRef app, CFStringRef user, CFStringRef host)
{
    NSUserDefaults *d = prefs_for(app);
    NSMutableDictionary *out = [[NSMutableDictionary alloc] init];
    NSArray *want = keys ? OBJ(keys) : [[d dictionaryRepresentation] allKeys];
    for (NSString *k in want) {
        id v = [d objectForKey:k];
        if (v)
            [out setObject:v forKey:k];
    }
    return (CFDictionaryRef)out;
}
Boolean CFPreferencesSynchronize(CFStringRef app, CFStringRef user, CFStringRef host) { return true; }
CFArrayRef CFPreferencesCopyKeyList(CFStringRef app, CFStringRef user, CFStringRef host)
{
    NSUserDefaults *d = prefs_for(app);
    NSDictionary *saved = [d persistentDomainForName:[d _ferryDomain]];
    return [saved count] ? (CFArrayRef)[[saved allKeys] copy] : NULL;
}

/* The class a Mac gives Core Foundation objects that have no Foundation
 * class of their own. PyObjC looks it up as it loads and builds its
 * wrappers for CF types on it (Gaphor, freemac 1.330). */
@interface __NSCFType : NSObject
@end
@implementation __NSCFType
@end
/* ...and its older name, which PyObjC asks for when it wraps a CF type
 * whose GetTypeID function it can't find. */
@interface NSCFType : __NSCFType
@end
@implementation NSCFType
@end
