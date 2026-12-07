/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * What CotEditor's official download calls besides the rest of Foundation
 * (freemac 1.287, Ferry 0.110.0): see FoundationCotEditor.h. Written from
 * Apple's public documentation; no Apple code was read. Built without ARC.
 *
 * A metadata query here has no Spotlight index and no iCloud to search, so
 * it gathers nothing: it starts, says it started and finished on the next
 * turn of the run loop (or on its operation queue), and holds no results,
 * which is what a Mac says when nothing matches. A file has one version, the
 * one on disk. A Unix script task runs the script with the arguments given;
 * an AppleScript task answers that AppleScript doesn't run here. */
#import "FInternal.h"
#include <sys/stat.h>

NSString *const NSLocalizedFailureErrorKey = @"NSLocalizedFailure";

NSString *const NSMetadataQueryDidStartGatheringNotification = @"NSMetadataQueryDidStartGatheringNotification";
NSString *const NSMetadataQueryGatheringProgressNotification = @"NSMetadataQueryGatheringProgressNotification";
NSString *const NSMetadataQueryDidFinishGatheringNotification = @"NSMetadataQueryDidFinishGatheringNotification";
NSString *const NSMetadataQueryDidUpdateNotification = @"NSMetadataQueryDidUpdateNotification";
NSString *const NSMetadataQueryUpdateAddedItemsKey = @"kMDQueryUpdateAddedItems";
/* Spotlight's own names for the same keys (freemac 1.367: Clipy) */
const CFStringRef kMDQueryUpdateAddedItems = (CFStringRef)@"kMDQueryUpdateAddedItems";
const CFStringRef kMDQueryUpdateChangedItems = (CFStringRef)@"kMDQueryUpdateChangedItems";
const CFStringRef kMDQueryUpdateRemovedItems = (CFStringRef)@"kMDQueryUpdateRemovedItems";
NSString *const NSMetadataQueryUpdateChangedItemsKey = @"kMDQueryUpdateChangedItems";
NSString *const NSMetadataQueryUpdateRemovedItemsKey = @"kMDQueryUpdateRemovedItems";
NSString *const NSMetadataQueryUserHomeScope = @"kMDQueryScopeHome";
NSString *const NSMetadataQueryLocalComputerScope = @"kMDQueryScopeComputer";
NSString *const NSMetadataQueryNetworkScope = @"kMDQueryScopeNetwork";
NSString *const NSMetadataQueryUbiquitousDocumentsScope = @"NSMetadataQueryUbiquitousDocumentsScope";
NSString *const NSMetadataQueryUbiquitousDataScope = @"NSMetadataQueryUbiquitousDataScope";
NSString *const NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope =
    @"NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope";
NSString *const NSMetadataItemFSNameKey = @"kMDItemFSName";
NSString *const NSMetadataItemDisplayNameKey = @"kMDItemDisplayName";
NSString *const NSMetadataItemURLKey = @"kMDItemURL";
NSString *const NSMetadataItemPathKey = @"kMDItemPath";
NSString *const NSMetadataItemFSSizeKey = @"kMDItemFSSize";
NSString *const NSMetadataItemFSCreationDateKey = @"kMDItemFSCreationDate";
NSString *const NSMetadataItemFSContentChangeDateKey = @"kMDItemFSContentChangeDate";
NSString *const NSMetadataItemContentTypeKey = @"kMDItemContentType";

/* ---- metadata items -------------------------------------------------------------- */

@implementation NSMetadataItem {
    NSURL *_url;
}
- (instancetype)initWithURL:(NSURL *)url
{
    if (!url || ![url isFileURL] || ![[NSFileManager defaultManager] fileExistsAtPath:[url path]]) {
        [self release];
        return nil;
    }
    if ((self = [super init])) _url = [url copy];
    return self;
}
- (void)dealloc
{
    [_url release];
    [super dealloc];
}
- (NSArray *)attributes
{
    return [NSArray arrayWithObjects:NSMetadataItemFSNameKey, NSMetadataItemDisplayNameKey, NSMetadataItemURLKey,
                                     NSMetadataItemPathKey, NSMetadataItemFSSizeKey, NSMetadataItemFSCreationDateKey,
                                     NSMetadataItemFSContentChangeDateKey, NSMetadataItemContentTypeKey, nil];
}
- (id)valueForAttribute:(NSString *)key
{
    if (!_url || !key) return nil;
    NSString *path = [_url path];
    if ([key isEqual:NSMetadataItemURLKey]) return _url;
    if ([key isEqual:NSMetadataItemPathKey]) return path;
    if ([key isEqual:NSMetadataItemFSNameKey]) return [path lastPathComponent];
    if ([key isEqual:NSMetadataItemDisplayNameKey]) return [[NSFileManager defaultManager] displayNameAtPath:path];
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    if ([key isEqual:NSMetadataItemFSSizeKey]) return [a objectForKey:NSFileSize];
    if ([key isEqual:NSMetadataItemFSCreationDateKey]) return [a objectForKey:NSFileCreationDate];
    if ([key isEqual:NSMetadataItemFSContentChangeDateKey]) return [a objectForKey:NSFileModificationDate];
    /* what an app list asks of each app (Pearcleaner, freemac 1.304): its
     * bundle id, and when it was put there and last opened, as near as the
     * file system knows (its creation and last access) */
    /* the file's type, and the kind a Finder shows for it, as its URL tells
     * them (Sloth, freemac 1.379) */
    if ([key isEqual:NSMetadataItemContentTypeKey] || [key isEqual:@"kMDItemKind"]) {
        id v = nil;
        [_url getResourceValue:&v
                        forKey:[key isEqual:@"kMDItemKind"] ? NSURLLocalizedTypeDescriptionKey : NSURLTypeIdentifierKey
                         error:NULL];
        return v;
    }
    if ([key isEqual:@"kMDItemCFBundleIdentifier"]) return [[NSBundle bundleWithPath:path] bundleIdentifier];
    if ([key isEqual:@"kMDItemDateAdded"]) return [a objectForKey:NSFileCreationDate];
    if ([key isEqual:@"kMDItemLastUsedDate"]) {
        struct stat st;
        if (stat([path fileSystemRepresentation], &st) != 0) return nil;
        return [NSDate dateWithTimeIntervalSince1970:(double)st.st_atime];
    }
    return nil;
}
- (NSDictionary *)valuesForAttributes:(NSArray *)keys
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in keys) {
        id v = [self valueForAttribute:k];
        if (v) [d setObject:v forKey:k];
    }
    return d;
}
@end

/* ---- metadata queries ------------------------------------------------------------ */

@implementation NSMetadataQuery {
    id<NSMetadataQueryDelegate> _delegate;
    NSPredicate *_predicate;
    NSArray *_sortDescriptors, *_valueListAttributes, *_groupingAttributes, *_searchScopes, *_searchItems;
    NSTimeInterval _notificationBatchingInterval;
    NSOperationQueue *_operationQueue;
    BOOL _started, _gathering, _stopped;
    NSInteger _disabled;
}
@synthesize delegate = _delegate, notificationBatchingInterval = _notificationBatchingInterval;

- (void)dealloc
{
    [_predicate release];
    [_sortDescriptors release];
    [_valueListAttributes release];
    [_groupingAttributes release];
    [_searchScopes release];
    [_searchItems release];
    [_operationQueue release];
    [super dealloc];
}

#define FCOPY(get, set, ivar) \
    - (id)get { return [[ivar retain] autorelease]; } \
    - (void)set:(id)v { if (v != ivar) { [ivar release]; ivar = [v copy]; } }
FCOPY(predicate, setPredicate, _predicate)
FCOPY(sortDescriptors, setSortDescriptors, _sortDescriptors)
FCOPY(valueListAttributes, setValueListAttributes, _valueListAttributes)
FCOPY(groupingAttributes, setGroupingAttributes, _groupingAttributes)
FCOPY(searchScopes, setSearchScopes, _searchScopes)
FCOPY(searchItems, setSearchItems, _searchItems)
#undef FCOPY

- (NSOperationQueue *)operationQueue { return [[_operationQueue retain] autorelease]; }
- (void)setOperationQueue:(NSOperationQueue *)q
{
    if (q != _operationQueue) {
        [_operationQueue release];
        _operationQueue = [q retain];
    }
}

- (BOOL)isStarted { return _started; }
- (BOOL)isGathering { return _gathering; }
- (BOOL)isStopped { return _stopped; }

- (void)_post:(NSString *)name
{
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}

- (void)_finishGathering
{
    if (!_gathering || _stopped) return;
    _gathering = NO;
    [self _post:NSMetadataQueryDidFinishGatheringNotification];
}

- (BOOL)startQuery
{
    if (_started && !_stopped) return NO;
    if (!_predicate) {
        [NSException raise:NSInternalInconsistencyException format:@"NSMetadataQuery started without a predicate"];
    }
    _started = YES;
    _stopped = NO;
    _gathering = YES;
    [self _post:NSMetadataQueryDidStartGatheringNotification];
    /* as on a Mac, the gathering ends after startQuery returns */
    if (_operationQueue) {
        [self retain];
        [_operationQueue addOperationWithBlock:^{
            [self _finishGathering];
            [self release];
        }];
    } else {
        [self performSelector:@selector(_finishGathering) withObject:nil afterDelay:0];
    }
    return YES;
}

- (void)stopQuery
{
    if (!_started) return;
    _stopped = YES;
    _gathering = NO;
}

- (void)disableUpdates { _disabled++; }
- (void)enableUpdates { if (_disabled > 0) _disabled--; }

- (NSUInteger)resultCount { return 0; }
- (id)resultAtIndex:(NSUInteger)idx
{
    [NSException raise:NSRangeException format:@"NSMetadataQuery: index %lu beyond bounds (no results)",
                                                (unsigned long)idx];
    return nil;
}
- (void)enumerateResultsUsingBlock:(void (^)(id, NSUInteger, BOOL *))block { (void)block; }
- (NSArray *)results { return [NSArray array]; }
- (NSUInteger)indexOfResult:(id)result { (void)result; return NSNotFound; }
- (NSDictionary *)valueLists { return [NSDictionary dictionary]; }
- (NSArray *)groupedResults { return [NSArray array]; }
- (id)valueOfAttribute:(NSString *)attrName forResultAtIndex:(NSUInteger)idx
{
    (void)attrName;
    return [self resultAtIndex:idx];
}
@end

/* ---- file versions --------------------------------------------------------------- */

@implementation NSFileVersion {
    NSURL *_url;
    BOOL _resolved, _discardable;
}
- (instancetype)_initWithURL:(NSURL *)url
{
    if ((self = [super init])) {
        _url = [url copy];
        _resolved = YES;
    }
    return self;
}
- (void)dealloc
{
    [_url release];
    [super dealloc];
}
+ (NSFileVersion *)currentVersionOfItemAtURL:(NSURL *)url
{
    if (!url || ![[NSFileManager defaultManager] fileExistsAtPath:[url path]]) return nil;
    return [[[self alloc] _initWithURL:url] autorelease];
}
+ (NSArray *)otherVersionsOfItemAtURL:(NSURL *)url { (void)url; return [NSArray array]; }
+ (NSArray *)unresolvedConflictVersionsOfItemAtURL:(NSURL *)url { (void)url; return [NSArray array]; }
+ (NSFileVersion *)versionOfItemAtURL:(NSURL *)url forPersistentIdentifier:(id)persistentIdentifier
{
    if ([persistentIdentifier isEqual:[url path]]) return [self currentVersionOfItemAtURL:url];
    return nil;
}
+ (NSFileVersion *)addVersionOfItemAtURL:(NSURL *)url withContentsOfURL:(NSURL *)contentsURL
                                 options:(NSFileVersionAddingOptions)options error:(NSError **)outError
{
    (void)url; (void)contentsURL; (void)options;
    FSetError(outError, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
    return nil;
}
+ (NSURL *)temporaryDirectoryURLForNewVersionOfItemAtURL:(NSURL *)url
{
    (void)url;
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [NSURL fileURLWithPath:dir isDirectory:YES];
}
+ (BOOL)removeOtherVersionsOfItemAtURL:(NSURL *)url error:(NSError **)outError
{
    (void)url; (void)outError;
    return YES;
}
- (NSURL *)URL { return [[_url retain] autorelease]; }
- (NSString *)localizedName { return [[NSFileManager defaultManager] displayNameAtPath:[_url path]]; }
- (NSString *)localizedNameOfSavingComputer { return [[NSHost currentHost] localizedName]; }
- (NSDate *)modificationDate
{
    return [[[NSFileManager defaultManager] attributesOfItemAtPath:[_url path] error:NULL]
        objectForKey:NSFileModificationDate];
}
- (id<NSCoding>)persistentIdentifier { return [_url path]; }
- (BOOL)isConflict { return NO; }
- (BOOL)isResolved { return _resolved; }
- (void)setResolved:(BOOL)r { _resolved = r; }
- (BOOL)isDiscardable { return _discardable; }
- (void)setDiscardable:(BOOL)d { _discardable = d; }
- (BOOL)hasLocalContents { return YES; }
- (BOOL)hasThumbnail { return NO; }
- (NSURL *)replaceItemAtURL:(NSURL *)url options:(NSFileVersionReplacingOptions)options error:(NSError **)error
{
    if ([[url standardizedURL] isEqual:[_url standardizedURL]]) return url;
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtURL:url error:NULL];
    BOOL ok = (options & NSFileVersionReplacingByMoving) ? [fm moveItemAtURL:_url toURL:url error:error]
                                                         : [fm copyItemAtURL:_url toURL:url error:error];
    return ok ? url : nil;
}
- (BOOL)removeAndReturnError:(NSError **)outError
{
    /* the current version is the file itself, which a Mac won't remove this way */
    FSetError(outError, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
    return NO;
}
@end

/* ---- access intents -------------------------------------------------------------- */

@implementation NSFileAccessIntent {
    NSURL *_url;
    BOOL _writing;
    NSUInteger _options;
}
+ (instancetype)_intentWithURL:(NSURL *)url writing:(BOOL)writing options:(NSUInteger)options
{
    NSFileAccessIntent *i = [[[self alloc] init] autorelease];
    i->_url = [url copy];
    i->_writing = writing;
    i->_options = options;
    return i;
}
+ (instancetype)readingIntentWithURL:(NSURL *)url options:(NSFileCoordinatorReadingOptions)options
{
    return [self _intentWithURL:url writing:NO options:options];
}
+ (instancetype)writingIntentWithURL:(NSURL *)url options:(NSFileCoordinatorWritingOptions)options
{
    return [self _intentWithURL:url writing:YES options:options];
}
- (void)dealloc
{
    [_url release];
    [super dealloc];
}
- (NSURL *)URL { return [[_url retain] autorelease]; }
- (BOOL)_isWriting { return _writing; }
- (NSUInteger)_options { return _options; }
@end

@implementation NSFileCoordinator (FerryIntents)
/* Each intent is coordinated in turn, nested, and the accessor runs inside
 * them all on the queue it names, as on a Mac. */
- (void)_coordinate:(NSArray *)intents from:(NSUInteger)i then:(void (^)(NSError *))done
{
    if (i >= [intents count]) {
        done(nil);
        return;
    }
    NSFileAccessIntent *intent = [intents objectAtIndex:i];
    NSError *err = nil;
    __block BOOL ran = NO;
    void (^next)(NSURL *) = ^(NSURL *u) {
        (void)u;
        ran = YES;
        [self _coordinate:intents from:i + 1 then:done];
    };
    if ([intent _isWriting])
        [self coordinateWritingItemAtURL:[intent URL] options:[intent _options] error:&err byAccessor:next];
    else
        [self coordinateReadingItemAtURL:[intent URL] options:[intent _options] error:&err byAccessor:next];
    if (!ran) done(err ? err : [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil]);
}
- (void)coordinateAccessWithIntents:(NSArray *)intents queue:(NSOperationQueue *)queue
                         byAccessor:(void (^)(NSError *))accessor
{
    NSArray *all = [intents copy];
    void (^acc)(NSError *) = [accessor copy];
    [queue addOperationWithBlock:^{
        [self _coordinate:all from:0 then:acc];
        [all release];
        [acc release];
    }];
}
@end

/* ---- user script tasks ----------------------------------------------------------- */

@implementation NSUserScriptTask {
@protected
    NSURL *_scriptURL;
}
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error
{
    if (!url || ![url isFileURL] || ![[NSFileManager defaultManager] fileExistsAtPath:[url path]]) {
        FSetError(error, FPosixError(ENOENT, [url path]));
        [self release];
        return nil;
    }
    if ([self class] == [NSUserScriptTask class]) {
        /* the plain class picks the kind of task by the script's kind */
        NSString *ext = [[url pathExtension] lowercaseString];
        Class c = ([ext isEqual:@"scpt"] || [ext isEqual:@"applescript"] || [ext isEqual:@"scptd"])
                      ? [NSUserAppleScriptTask class]
                      : ([ext isEqual:@"workflow"] ? [NSUserAutomatorTask class] : [NSUserUnixTask class]);
        [self release];
        return [[c alloc] initWithURL:url error:error];
    }
    if ((self = [super init])) _scriptURL = [url copy];
    return self;
}
- (void)dealloc
{
    [_scriptURL release];
    [super dealloc];
}
- (NSURL *)scriptURL { return [[_scriptURL retain] autorelease]; }
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler
{
    if (handler)
        handler([NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
}
@end

@implementation NSUserUnixTask {
    NSFileHandle *_in, *_out, *_err;
}
- (void)dealloc
{
    [_in release];
    [_out release];
    [_err release];
    [super dealloc];
}
- (NSFileHandle *)standardInput { return [[_in retain] autorelease]; }
- (void)setStandardInput:(NSFileHandle *)h { [h retain]; [_in release]; _in = h; }
- (NSFileHandle *)standardOutput { return [[_out retain] autorelease]; }
- (void)setStandardOutput:(NSFileHandle *)h { [h retain]; [_out release]; _out = h; }
- (NSFileHandle *)standardError { return [[_err retain] autorelease]; }
- (void)setStandardError:(NSFileHandle *)h { [h retain]; [_err release]; _err = h; }

- (void)executeWithArguments:(NSArray *)arguments completionHandler:(NSUserUnixTaskCompletionHandler)handler
{
    NSTask *t = [[[NSTask alloc] init] autorelease];
    [t setExecutableURL:_scriptURL];
    [t setArguments:arguments ? arguments : [NSArray array]];
    if (_in) [t setStandardInput:_in];
    if (_out) [t setStandardOutput:_out];
    if (_err) [t setStandardError:_err];
    void (^h)(NSError *) = [[handler copy] autorelease];
    [t setTerminationHandler:^(NSTask *done) {
        if (!h) return;
        if ([done terminationStatus] == 0) {
            h(nil);
        } else {
            NSString *why = [NSString stringWithFormat:@"The script exited with status %d.", [done terminationStatus]];
            h([NSError errorWithDomain:NSPOSIXErrorDomain code:[done terminationStatus]
                              userInfo:[NSDictionary dictionaryWithObject:why forKey:NSLocalizedDescriptionKey]]);
        }
    }];
    NSError *err = nil;
    if (![t launchAndReturnError:&err] && h) h(err);
}
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler
{
    [self executeWithArguments:nil completionHandler:handler];
}
@end

@implementation NSUserAppleScriptTask
- (void)executeWithAppleEvent:(NSAppleEventDescriptor *)event
            completionHandler:(NSUserAppleScriptTaskCompletionHandler)handler
{
    (void)event;
    if (handler) {
        NSString *why = @"AppleScript scripts don't run on freemac.";
        handler(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError
                                     userInfo:[NSDictionary dictionaryWithObject:why forKey:NSLocalizedDescriptionKey]]);
    }
}
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler
{
    [self executeWithAppleEvent:nil completionHandler:^(NSAppleEventDescriptor *r, NSError *e) {
        (void)r;
        if (handler) handler(e);
    }];
}
@end

@implementation NSUserAutomatorTask {
    NSDictionary *_variables;
}
- (void)dealloc
{
    [_variables release];
    [super dealloc];
}
- (NSDictionary *)variables { return [[_variables retain] autorelease]; }
- (void)setVariables:(NSDictionary *)v { if (v != _variables) { [_variables release]; _variables = [v copy]; } }
@end

/* ---- scripting's object specifiers ----------------------------------------------- */

@implementation NSScriptClassDescription {
    NSString *_className;
}
+ (NSScriptClassDescription *)classDescriptionForClass:(Class)aClass
{
    if (!aClass) return nil;
    NSScriptClassDescription *d = [[[self alloc] init] autorelease];
    d->_className = [NSStringFromClass(aClass) copy];
    return d;
}
- (void)dealloc
{
    [_className release];
    [super dealloc];
}
- (NSString *)className { return [[_className retain] autorelease]; }
@end

@implementation NSScriptObjectSpecifier {
    NSScriptObjectSpecifier *_container;
    NSScriptClassDescription *_containerClass;
    NSString *_key;
    BOOL _tested, _rangeContainer;
    NSInteger _error;
}
@synthesize containerIsObjectBeingTested = _tested, containerIsRangeContainerObject = _rangeContainer,
            evaluationErrorNumber = _error;

- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
{
    if ((self = [super init])) {
        _containerClass = [classDesc retain];
        _container = [container retain];
        _key = [property copy];
    }
    return self;
}
- (instancetype)initWithContainerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
{
    return [self initWithContainerClassDescription:nil containerSpecifier:container key:property];
}
- (void)dealloc
{
    [_container release];
    [_containerClass release];
    [_key release];
    [super dealloc];
}
- (NSScriptObjectSpecifier *)containerSpecifier { return [[_container retain] autorelease]; }
- (void)setContainerSpecifier:(NSScriptObjectSpecifier *)c { [c retain]; [_container release]; _container = c; }
- (NSScriptClassDescription *)containerClassDescription { return [[_containerClass retain] autorelease]; }
- (void)setContainerClassDescription:(NSScriptClassDescription *)c
{
    [c retain];
    [_containerClass release];
    _containerClass = c;
}
- (NSString *)key { return [[_key retain] autorelease]; }
- (void)setKey:(NSString *)k { if (k != _key) { [_key release]; _key = [k copy]; } }

- (void)encodeWithCoder:(NSCoder *)coder
{
    [coder encodeObject:_container forKey:@"NSContainer"];
    [coder encodeObject:_key forKey:@"NSKey"];
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    return [self initWithContainerSpecifier:[coder decodeObjectForKey:@"NSContainer"]
                                        key:[coder decodeObjectForKey:@"NSKey"]];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %@ of %@>", [self class], _key, _container ? (id)_container : @"the application"];
}
@end

@implementation NSPropertySpecifier
@end

@implementation NSIndexSpecifier {
    NSInteger _index;
}
@synthesize index = _index;
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
                                            index:(NSInteger)index
{
    if ((self = [super initWithContainerClassDescription:classDesc containerSpecifier:container key:property]))
        _index = index;
    return self;
}
@end

@implementation NSNameSpecifier {
    NSString *_name;
}
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
                                             name:(NSString *)name
{
    if ((self = [super initWithContainerClassDescription:classDesc containerSpecifier:container key:property]))
        _name = [name copy];
    return self;
}
- (void)dealloc
{
    [_name release];
    [super dealloc];
}
- (NSString *)name { return [[_name retain] autorelease]; }
- (void)setName:(NSString *)n { if (n != _name) { [_name release]; _name = [n copy]; } }
@end

@implementation NSUniqueIDSpecifier {
    id _uniqueID;
}
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
                                         uniqueID:(id)uniqueID
{
    if ((self = [super initWithContainerClassDescription:classDesc containerSpecifier:container key:property]))
        _uniqueID = [uniqueID copy];
    return self;
}
- (void)dealloc
{
    [_uniqueID release];
    [super dealloc];
}
- (id)uniqueID { return [[_uniqueID retain] autorelease]; }
- (void)setUniqueID:(id)u { if (u != _uniqueID) { [_uniqueID release]; _uniqueID = [u copy]; } }
@end

@implementation NSObject (FerryScripting)
- (NSScriptObjectSpecifier *)objectSpecifier { return nil; }
@end

/* ---- Spotlight's C items (Pearcleaner, freemac 1.304) --------------------------------
 * An MDItem here is a metadata item for the file at a path, answering from
 * the file itself as NSMetadataItem does: nil for a path that isn't there. */

MDItemRef MDItemCreate(CFAllocatorRef allocator, CFStringRef path)
{
    (void)allocator;
    if (!path) return NULL;
    return (MDItemRef)[[NSMetadataItem alloc] initWithURL:[NSURL fileURLWithPath:(NSString *)path]];
}

CFTypeRef MDItemCopyAttribute(MDItemRef item, CFStringRef name)
{
    if (!item || !name) return NULL;
    return [[(NSMetadataItem *)item valueForAttribute:(NSString *)name] retain];
}

/* The item for a file URL, and several of its attributes at once, by
 * name, as a dictionary that leaves out the ones it has none of (Sloth,
 * freemac 1.379). */
MDItemRef MDItemCreateWithURL(CFAllocatorRef allocator, CFURLRef url)
{
    (void)allocator;
    if (!url) return NULL;
    return (MDItemRef)[[NSMetadataItem alloc] initWithURL:(NSURL *)url];
}

CFDictionaryRef MDItemCopyAttributes(MDItemRef item, CFArrayRef names)
{
    if (!item || !names) return NULL;
    return (CFDictionaryRef)[[(NSMetadataItem *)item valuesForAttributes:(NSArray *)names] retain];
}

CFArrayRef MDItemCopyAttributeNames(MDItemRef item)
{
    if (!item) return NULL;
    return (CFArrayRef)[[(NSMetadataItem *)item attributes] retain];
}

const CFStringRef kMDItemContentType = (CFStringRef)@"kMDItemContentType";
const CFStringRef kMDItemKind = (CFStringRef)@"kMDItemKind";
const CFStringRef kMDItemDisplayName = (CFStringRef)@"kMDItemDisplayName";
const CFStringRef kMDItemFSName = (CFStringRef)@"kMDItemFSName";
const CFStringRef kMDItemPath = (CFStringRef)@"kMDItemPath";
const CFStringRef kMDItemFSSize = (CFStringRef)@"kMDItemFSSize";
const CFStringRef kMDItemFSCreationDate = (CFStringRef)@"kMDItemFSCreationDate";
const CFStringRef kMDItemFSContentChangeDate = (CFStringRef)@"kMDItemFSContentChangeDate";
const CFStringRef kMDItemCFBundleIdentifier = (CFStringRef)@"kMDItemCFBundleIdentifier";
const CFStringRef kMDItemDateAdded = (CFStringRef)@"kMDItemDateAdded";
const CFStringRef kMDItemLastUsedDate = (CFStringRef)@"kMDItemLastUsedDate";
