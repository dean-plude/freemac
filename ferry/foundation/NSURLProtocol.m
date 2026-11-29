/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSURLProtocol (freemac 1.NEXT, BibDesk), written from Apple's public API
 * documentation: classes a program registers to load URLs itself, mostly
 * URLs of schemes of its own. Before a request is loaded, the registered
 * classes are asked, the last registered first, whether they can load it;
 * one that can is made for the request and told to start, and tells its
 * client (NSURLSession.m's exchange) what it got. A session also asks the
 * classes in its configuration's protocolClasses, before the registered
 * ones. Properties a program sets on a request ride along with its copies. */
#import "FInternal.h"
#include <objc/runtime.h>
#include <pthread.h>

static pthread_mutex_t registry_lock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableArray *registered; /* last registered first */
static char properties_key;

/* the request's properties, carried to its copies (NSURLSession.m) */
void ferry_url_request_copy_properties(NSURLRequest *from, NSURLRequest *to)
{
    NSDictionary *p = objc_getAssociatedObject(from, &properties_key);
    if (p.count)
        objc_setAssociatedObject(to, &properties_key, [[p mutableCopy] autorelease], OBJC_ASSOCIATION_RETAIN);
}

/* the class to load this request, of those the session names or else those
 * registered; Nil when none can */
Class ferry_url_protocol_class_for(NSURLRequest *request, NSArray *sessionClasses)
{
    if (!request)
        return Nil;
    NSArray *registeredNow;
    pthread_mutex_lock(&registry_lock);
    registeredNow = [[registered copy] autorelease];
    pthread_mutex_unlock(&registry_lock);
    for (NSArray *list in @[ sessionClasses ?: @[], registeredNow ?: @[] ])
        for (Class c in list)
            if ([c isSubclassOfClass:[NSURLProtocol class]] && c != [NSURLProtocol class] &&
                [c canInitWithRequest:request])
                return c;
    return Nil;
}

@implementation NSURLProtocol {
    NSURLRequest *_request;
    NSCachedURLResponse *_cachedResponse;
    id<NSURLProtocolClient> _client;
    NSURLSessionTask *_task;
}

- (instancetype)initWithRequest:(NSURLRequest *)request cachedResponse:(NSCachedURLResponse *)cachedResponse
                         client:(id<NSURLProtocolClient>)client
{
    if ((self = [super init])) {
        _request = [request copy];
        _cachedResponse = [cachedResponse retain];
        _client = [client retain];
    }
    return self;
}

- (instancetype)initWithTask:(NSURLSessionTask *)task cachedResponse:(NSCachedURLResponse *)cachedResponse
                      client:(id<NSURLProtocolClient>)client
{
    if ((self = [self initWithRequest:[task currentRequest] ?: [task originalRequest] cachedResponse:cachedResponse
                               client:client]))
        _task = [task retain];
    return self;
}

- (void)dealloc
{
    [_request release];
    [_cachedResponse release];
    [_client release];
    [_task release];
    [super dealloc];
}

- (id<NSURLProtocolClient>)client { return _client; }
- (NSURLRequest *)request { return _request; }
- (NSCachedURLResponse *)cachedResponse { return _cachedResponse; }
- (NSURLSessionTask *)task { return _task; }

+ (BOOL)canInitWithRequest:(NSURLRequest *)request
{
    return NO;
}

+ (BOOL)canInitWithTask:(NSURLSessionTask *)task
{
    return [self canInitWithRequest:[task currentRequest] ?: [task originalRequest]];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request
{
    return request;
}

+ (BOOL)requestIsCacheEquivalent:(NSURLRequest *)a toRequest:(NSURLRequest *)b
{
    return [[[self canonicalRequestForRequest:a] URL] isEqual:[[self canonicalRequestForRequest:b] URL]];
}

/* a subclass's own work: Apple's raises when one doesn't make it */
- (void)startLoading
{
    [NSException raise:NSInternalInconsistencyException
                format:@"%@ must implement -startLoading", NSStringFromClass([self class])];
}

- (void)stopLoading
{
}

+ (id)propertyForKey:(NSString *)key inRequest:(NSURLRequest *)request
{
    if (!key || !request)
        return nil;
    return [[[objc_getAssociatedObject(request, &properties_key) objectForKey:key] retain] autorelease];
}

+ (void)setProperty:(id)value forKey:(NSString *)key inRequest:(NSMutableURLRequest *)request
{
    if (!key || !request)
        return;
    NSMutableDictionary *p = objc_getAssociatedObject(request, &properties_key);
    if (!p) {
        p = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(request, &properties_key, p, OBJC_ASSOCIATION_RETAIN);
    }
    if (value)
        [p setObject:value forKey:key];
    else
        [p removeObjectForKey:key];
}

+ (void)removePropertyForKey:(NSString *)key inRequest:(NSMutableURLRequest *)request
{
    [self setProperty:nil forKey:key inRequest:request];
}

+ (BOOL)registerClass:(Class)protocolClass
{
    if (![protocolClass isSubclassOfClass:[NSURLProtocol class]])
        return NO;
    pthread_mutex_lock(&registry_lock);
    if (!registered)
        registered = [[NSMutableArray alloc] init];
    [registered removeObject:protocolClass];
    [registered insertObject:protocolClass atIndex:0];
    pthread_mutex_unlock(&registry_lock);
    return YES;
}

+ (void)unregisterClass:(Class)protocolClass
{
    pthread_mutex_lock(&registry_lock);
    [registered removeObject:protocolClass];
    pthread_mutex_unlock(&registry_lock);
}
@end

/* a session's own protocol classes, asked before the registered ones */
static char session_classes_key;
@implementation NSURLSessionConfiguration (FerryProtocols)
- (NSArray<Class> *)protocolClasses
{
    return objc_getAssociatedObject(self, &session_classes_key) ?: @[];
}
- (void)setProtocolClasses:(NSArray<Class> *)classes
{
    objc_setAssociatedObject(self, &session_classes_key, [[classes copy] autorelease], OBJC_ASSOCIATION_RETAIN);
}
@end
