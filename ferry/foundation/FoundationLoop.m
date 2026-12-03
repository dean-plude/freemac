/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * iCloud's key-value store and a few names Loop's official download asks for
 * (freemac 1.305, Ferry 0.123.0): see FoundationLoop.h. Written from Apple's
 * public documentation; no Apple code was read. Built without ARC.
 *
 * There is no iCloud here. A Mac signed out of iCloud still keeps an app's
 * key-value store, on that computer only, and never says it changed from
 * elsewhere; so does this one, in the app's own file beside its saved
 * defaults. Libraries such as Defaults sync settings through it, and with no
 * class at all their sync crashed the app at start. */
#import "FInternal.h"

NSNotificationName const NSUbiquitousKeyValueStoreDidChangeExternallyNotification =
    @"NSUbiquitousKeyValueStoreDidChangeExternallyNotification";
NSString *const NSUbiquitousKeyValueStoreChangeReasonKey = @"NSUbiquitousKeyValueStoreChangeReasonKey";
NSString *const NSUbiquitousKeyValueStoreChangedKeysKey = @"NSUbiquitousKeyValueStoreChangedKeysKey";
NSNotificationName const NSProcessInfoPowerStateDidChangeNotification = @"NSProcessInfoPowerStateDidChangeNotification";
NSString *const NSMetadataItemCFBundleIdentifierKey = @"kMDItemCFBundleIdentifier";

@implementation NSUbiquitousKeyValueStore {
    NSMutableDictionary *_values;
    NSString *_file;
    BOOL _dirty;
}

static id default_store;

+ (NSUbiquitousKeyValueStore *)defaultStore
{
    return FSharedObject(&default_store, ^id { return [[NSUbiquitousKeyValueStore alloc] init]; });
}

- (instancetype)init
{
    if (!(self = [super init])) return nil;
    NSString *name = [[NSBundle mainBundle] bundleIdentifier] ?: [[NSProcessInfo processInfo] processName];
    NSString *dir = [[FConfigHome() stringByAppendingPathComponent:@"ferry"] stringByAppendingPathComponent:@"ubiquity"];
    _file = [[dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"plist"]] copy];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:_file];
    _values = saved ? [saved mutableCopy] : [[NSMutableDictionary alloc] init];
    return self;
}

- (void)dealloc
{
    [_values release];
    [_file release];
    [super dealloc];
}

- (id)objectForKey:(NSString *)aKey
{
    if (!aKey) return nil;
    @synchronized (self) { return [[[_values objectForKey:aKey] retain] autorelease]; }
}

- (void)setObject:(id)anObject forKey:(NSString *)aKey
{
    if (!aKey) return;
    if (!anObject) { [self removeObjectForKey:aKey]; return; }
    @synchronized (self) {
        id copy = [anObject copy];
        [_values setObject:copy forKey:aKey];
        [copy release];
        _dirty = YES;
    }
    [self synchronize];   /* a Mac keeps it without being asked */
}

- (void)removeObjectForKey:(NSString *)aKey
{
    if (!aKey) return;
    @synchronized (self) {
        [_values removeObjectForKey:aKey];
        _dirty = YES;
    }
    [self synchronize];
}

static id of_class(id value, Class cls) { return [value isKindOfClass:cls] ? value : nil; }

- (NSString *)stringForKey:(NSString *)aKey { return of_class([self objectForKey:aKey], [NSString class]); }
- (NSArray *)arrayForKey:(NSString *)aKey { return of_class([self objectForKey:aKey], [NSArray class]); }
- (NSDictionary *)dictionaryForKey:(NSString *)aKey { return of_class([self objectForKey:aKey], [NSDictionary class]); }
- (NSData *)dataForKey:(NSString *)aKey { return of_class([self objectForKey:aKey], [NSData class]); }
- (long long)longLongForKey:(NSString *)aKey
{
    id v = [self objectForKey:aKey];
    return [v respondsToSelector:@selector(longLongValue)] ? [v longLongValue] : 0;
}
- (double)doubleForKey:(NSString *)aKey
{
    id v = [self objectForKey:aKey];
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
}
- (BOOL)boolForKey:(NSString *)aKey
{
    id v = [self objectForKey:aKey];
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
}

- (void)setString:(NSString *)aString forKey:(NSString *)aKey { [self setObject:aString forKey:aKey]; }
- (void)setData:(NSData *)aData forKey:(NSString *)aKey { [self setObject:aData forKey:aKey]; }
- (void)setArray:(NSArray *)anArray forKey:(NSString *)aKey { [self setObject:anArray forKey:aKey]; }
- (void)setDictionary:(NSDictionary *)aDictionary forKey:(NSString *)aKey { [self setObject:aDictionary forKey:aKey]; }
- (void)setLongLong:(long long)value forKey:(NSString *)aKey { [self setObject:[NSNumber numberWithLongLong:value] forKey:aKey]; }
- (void)setDouble:(double)value forKey:(NSString *)aKey { [self setObject:[NSNumber numberWithDouble:value] forKey:aKey]; }
- (void)setBool:(BOOL)value forKey:(NSString *)aKey { [self setObject:[NSNumber numberWithBool:value] forKey:aKey]; }

- (NSDictionary *)dictionaryRepresentation
{
    @synchronized (self) { return [[_values copy] autorelease]; }
}

/* Saves to this computer; there is nothing to fetch from elsewhere. */
- (BOOL)synchronize
{
    @synchronized (self) {
        if (!_dirty) return YES;
        [[NSFileManager defaultManager] createDirectoryAtPath:[_file stringByDeletingLastPathComponent]
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        if (![_values writeToFile:_file atomically:YES]) return NO;
        _dirty = NO;
        return YES;
    }
}
@end
