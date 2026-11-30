/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSItemProvider (freemac 1.280, Ferry 0.103.0), written from Apple's
 * public documentation: what a drag, a drop or a share carries, as a list
 * of representations by uniform type identifier, each loaded on demand as
 * an object, as data or as a file. A representation answers for its own
 * type and the types it conforms to (UTTypeConformsTo). Loading hands the
 * result to the completion handler on another queue, as on a Mac. Our own
 * code; no Apple code was used. Built without ARC. */
#import "FInternal.h"
#include <CoreServices/UTType.h>
#include <dispatch/dispatch.h>

NSString *const NSItemProviderPreferredImageSizeKey = @"NSItemProviderPreferredImageSizeKey";
NSString *const NSItemProviderErrorDomain = @"NSItemProviderErrorDomain";

/* One representation: its type, and how it is loaded. */
@interface FerryItemRepresentation : NSObject {
@public
    NSString *type;
    id item;                                  /* an item kept as it is */
    NSItemProviderLoadHandler itemLoader;     /* or loaded by a handler */
    NSProgress * (^dataLoader)(void (^)(NSData *, NSError *));
}
@end
@implementation FerryItemRepresentation
- (void)dealloc
{
    [type release];
    [item release];
    [itemLoader release];
    [dataLoader release];
    [super dealloc];
}
@end

static BOOL conforms(NSString *type, NSString *wanted)
{
    if ([type isEqualToString:wanted])
        return YES;
    return UTTypeConformsTo((CFStringRef)type, (CFStringRef)wanted) ? YES : NO;
}

static NSError *unavailable(NSString *type)
{
    NSDictionary *info = @{NSLocalizedDescriptionKey :
                               [NSString stringWithFormat:@"No item of type %@ could be loaded.", type]};
    return [NSError errorWithDomain:NSItemProviderErrorDomain code:NSItemProviderItemUnavailableError userInfo:info];
}

/* The item as data, if it is some. */
static NSData *asData(id item)
{
    if ([item isKindOfClass:[NSData class]])
        return item;
    if ([item isKindOfClass:[NSString class]])
        return [(NSString *)item dataUsingEncoding:NSUTF8StringEncoding];
    if ([item isKindOfClass:[NSURL class]]) {
        NSURL *url = item;
        if (url.isFileURL)
            return [NSData dataWithContentsOfURL:url];
        return [url.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
    }
    return nil;
}

static void later(void (^block)(void))
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), block);
}

@implementation NSItemProvider {
    NSMutableArray<FerryItemRepresentation *> *_reps;
    NSString *_suggestedName;
}

- (instancetype)init
{
    if ((self = [super init]))
        _reps = [[NSMutableArray alloc] init];
    return self;
}

- (instancetype)initWithItem:(id<NSSecureCoding>)item typeIdentifier:(NSString *)typeIdentifier
{
    if ((self = [self init]) && item) {
        FerryItemRepresentation *r = [[FerryItemRepresentation alloc] init];
        r->item = [(id)item retain];
        r->type = [(typeIdentifier ?: @"public.data") copy];
        [_reps addObject:r];
        [r release];
    }
    return self;
}

- (instancetype)initWithObject:(id<NSItemProviderWriting>)object
{
    if ((self = [self init]))
        [self registerObject:object visibility:NSItemProviderRepresentationVisibilityAll];
    return self;
}

- (instancetype)initWithContentsOfURL:(NSURL *)fileURL
{
    if (!fileURL) {
        [self release];
        return nil;
    }
    NSString *type = @"public.data";
    NSString *ext = fileURL.pathExtension;
    if (ext.length) {
        CFStringRef uti = UTTypeCreatePreferredIdentifierForTag(CFSTR("public.filename-extension"), (CFStringRef)ext, NULL);
        if (uti)
            type = [(NSString *)uti autorelease];
    }
    if ((self = [self initWithItem:(id)fileURL typeIdentifier:type])) {
        FerryItemRepresentation *r = [[FerryItemRepresentation alloc] init];
        r->item = [fileURL retain];
        r->type = [@"public.file-url" copy];
        [_reps addObject:r];
        [r release];
        self.suggestedName = fileURL.lastPathComponent.stringByDeletingPathExtension;
    }
    return self;
}

- (void)dealloc
{
    [_reps release];
    [_suggestedName release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
    NSItemProvider *p = [[NSItemProvider alloc] init];
    [p->_reps addObjectsFromArray:_reps];
    p.suggestedName = _suggestedName;
    return p;
}

- (NSString *)suggestedName { return _suggestedName; }
- (void)setSuggestedName:(NSString *)name
{
    if (name == _suggestedName)
        return;
    [_suggestedName release];
    _suggestedName = [name copy];
}

- (NSArray<NSString *> *)registeredTypeIdentifiers
{
    NSMutableArray *out = [NSMutableArray array];
    for (FerryItemRepresentation *r in _reps)
        if (![out containsObject:r->type])
            [out addObject:r->type];
    return out;
}

- (NSArray<NSString *> *)registeredTypeIdentifiersWithFileOptions:(NSItemProviderFileOptions)fileOptions
{
    return self.registeredTypeIdentifiers;
}

- (FerryItemRepresentation *)representationFor:(NSString *)typeIdentifier
{
    for (FerryItemRepresentation *r in _reps)
        if (conforms(r->type, typeIdentifier))
            return r;
    return nil;
}

- (BOOL)hasItemConformingToTypeIdentifier:(NSString *)typeIdentifier
{
    return [self representationFor:typeIdentifier] != nil;
}

- (BOOL)hasRepresentationConformingToTypeIdentifier:(NSString *)typeIdentifier
                                         fileOptions:(NSItemProviderFileOptions)fileOptions
{
    return [self hasItemConformingToTypeIdentifier:typeIdentifier];
}

- (void)registerObject:(id<NSItemProviderWriting>)object visibility:(NSItemProviderRepresentationVisibility)visibility
{
    if (!object)
        return;
    NSArray *types = nil;
    if ([[(id)object class] respondsToSelector:@selector(writableTypeIdentifiersForItemProvider)])
        types = [[(id)object class] writableTypeIdentifiersForItemProvider];
    if (!types.count) {
        if ([(id)object isKindOfClass:[NSString class]])
            types = @[ @"public.utf8-plain-text", @"public.plain-text" ];
        else if ([(id)object isKindOfClass:[NSURL class]])
            types = @[ [(NSURL *)object isFileURL] ? @"public.file-url" : @"public.url" ];
        else
            types = @[ @"public.data" ];
    }
    for (NSString *t in types) {
        FerryItemRepresentation *r = [[FerryItemRepresentation alloc] init];
        r->item = [(id)object retain];
        r->type = [t copy];
        [_reps addObject:r];
        [r release];
    }
}

- (void)registerItemForTypeIdentifier:(NSString *)typeIdentifier loadHandler:(NSItemProviderLoadHandler)loadHandler
{
    FerryItemRepresentation *r = [[FerryItemRepresentation alloc] init];
    r->type = [typeIdentifier copy];
    r->itemLoader = [loadHandler copy];
    [_reps addObject:r];
    [r release];
}

- (void)registerDataRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                         visibility:(NSItemProviderRepresentationVisibility)visibility
                                        loadHandler:(NSProgress * (^)(void (^)(NSData *, NSError *)))loadHandler
{
    FerryItemRepresentation *r = [[FerryItemRepresentation alloc] init];
    r->type = [typeIdentifier copy];
    r->dataLoader = [loadHandler copy];
    [_reps addObject:r];
    [r release];
}

/* Loads a representation's item, as it was given or as its handler makes it. */
- (void)load:(FerryItemRepresentation *)r type:(NSString *)type then:(void (^)(id, NSError *))done
{
    if (!r) {
        later(^{ done(nil, unavailable(type)); });
        return;
    }
    if (r->dataLoader) {
        r->dataLoader(^(NSData *data, NSError *error) { done(data, error); });
        return;
    }
    if (r->itemLoader) {
        r->itemLoader(^(id item, NSError *error) { done(item, error); }, Nil, nil);
        return;
    }
    id item = [[r->item retain] autorelease];
    if ([item respondsToSelector:@selector(loadDataWithTypeIdentifier:forItemProviderCompletionHandler:)] &&
        ![item isKindOfClass:[NSString class]] && ![item isKindOfClass:[NSURL class]] &&
        ![item isKindOfClass:[NSData class]]) {
        [item loadDataWithTypeIdentifier:r->type forItemProviderCompletionHandler:^(NSData *data, NSError *error) {
            done(data, error);
        }];
        return;
    }
    later(^{ done(item, nil); });
}

- (void)loadItemForTypeIdentifier:(NSString *)typeIdentifier options:(NSDictionary *)options
                completionHandler:(NSItemProviderCompletionHandler)completionHandler
{
    if (!completionHandler)
        return;
    NSItemProviderCompletionHandler done = [[completionHandler copy] autorelease];
    [self load:[self representationFor:typeIdentifier] type:typeIdentifier then:^(id item, NSError *error) {
        done(item, error);
    }];
}

- (NSProgress *)loadDataRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                      completionHandler:(void (^)(NSData *, NSError *))completionHandler
{
    void (^done)(NSData *, NSError *) = [[completionHandler copy] autorelease];
    [self load:[self representationFor:typeIdentifier] type:typeIdentifier then:^(id item, NSError *error) {
        NSData *data = item ? asData(item) : nil;
        if (done)
            done(data, data ? nil : (error ?: unavailable(typeIdentifier)));
    }];
    return [NSProgress progressWithTotalUnitCount:1];
}

- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                      completionHandler:(void (^)(NSURL *, NSError *))completionHandler
{
    void (^done)(NSURL *, NSError *) = [[completionHandler copy] autorelease];
    NSString *name = [[_suggestedName ?: @"item" copy] autorelease];
    [self load:[self representationFor:typeIdentifier] type:typeIdentifier then:^(id item, NSError *error) {
        NSURL *url = nil;
        if ([item isKindOfClass:[NSURL class]] && [(NSURL *)item isFileURL]) {
            url = item;
        } else if ((item = asData(item))) {
            NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
            if ([(NSData *)item writeToFile:path atomically:YES])
                url = [NSURL fileURLWithPath:path];
        }
        if (done)
            done(url, url ? nil : (error ?: unavailable(typeIdentifier)));
    }];
    return [NSProgress progressWithTotalUnitCount:1];
}

- (BOOL)canLoadObjectOfClass:(Class)aClass
{
    if (aClass == [NSString class])
        return [self hasItemConformingToTypeIdentifier:@"public.text"] ||
               [self hasItemConformingToTypeIdentifier:@"public.plain-text"];
    if (aClass == [NSURL class])
        return [self hasItemConformingToTypeIdentifier:@"public.url"] ||
               [self hasItemConformingToTypeIdentifier:@"public.file-url"];
    if ([aClass respondsToSelector:@selector(readableTypeIdentifiersForItemProvider)])
        for (NSString *t in [aClass readableTypeIdentifiersForItemProvider])
            if ([self hasItemConformingToTypeIdentifier:t])
                return YES;
    for (FerryItemRepresentation *r in _reps)
        if ([r->item isKindOfClass:aClass])
            return YES;
    return NO;
}

- (NSProgress *)loadObjectOfClass:(Class)aClass completionHandler:(void (^)(id, NSError *))completionHandler
{
    void (^done)(id, NSError *) = [[completionHandler copy] autorelease];
    for (FerryItemRepresentation *r in _reps)
        if ([r->item isKindOfClass:aClass]) {
            id item = [[r->item retain] autorelease];
            later(^{ if (done) done(item, nil); });
            return [NSProgress progressWithTotalUnitCount:1];
        }
    NSArray *types = @[];
    if (aClass == [NSString class])
        types = @[ @"public.plain-text", @"public.text" ];
    else if (aClass == [NSURL class])
        types = @[ @"public.file-url", @"public.url" ];
    else if ([aClass respondsToSelector:@selector(readableTypeIdentifiersForItemProvider)])
        types = [aClass readableTypeIdentifiersForItemProvider];
    for (NSString *t in types) {
        FerryItemRepresentation *r = [self representationFor:t];
        if (!r)
            continue;
        [self load:r type:t then:^(id item, NSError *error) {
            id object = nil;
            NSData *data = item ? asData(item) : nil;
            if ([item isKindOfClass:aClass])
                object = item;
            else if (data && aClass == [NSString class])
                object = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
            else if (data && aClass == [NSURL class]) {
                NSString *s = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
                object = s ? [NSURL URLWithString:s] : nil;
            } else if (data && [aClass respondsToSelector:@selector(objectWithItemProviderData:typeIdentifier:error:)])
                object = [aClass objectWithItemProviderData:data typeIdentifier:t error:&error];
            if (done)
                done(object, object ? nil : (error ?: unavailable(t)));
        }];
        return [NSProgress progressWithTotalUnitCount:1];
    }
    later(^{ if (done) done(nil, unavailable(NSStringFromClass(aClass))); });
    return [NSProgress progressWithTotalUnitCount:1];
}

@end
