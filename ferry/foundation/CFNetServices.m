/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * CFNetService (freemac 1.NEXT), written from Apple's public CFNetServices
 * documentation. A Mac program publishes a service on the local network
 * with it: SuperCollider's sound server announces its port this way once
 * it is ready. Ferry has no Bonjour responder yet, so a service is a
 * record of what it would publish, and registering or resolving one
 * reports that it couldn't, as a Mac without the responder would; the
 * program carries on without the announcement.
 */
#import <Foundation/Foundation.h>
#include <CFNetwork/CFNetwork.h>
#include <string.h>

@interface FNetService : NSObject {
@public
    NSString *domain, *type, *name;
    SInt32 port;
    NSData *txt;
    CFNetServiceClientCallBack callback;
    CFNetServiceClientContext context;
}
@end
@implementation FNetService
- (void)dealloc
{
    if (context.release && context.info)
        context.release(context.info);
    [domain release];
    [type release];
    [name release];
    [txt release];
    [super dealloc];
}
@end

static FNetService *as_service(CFNetServiceRef s) { return [(id)s isKindOfClass:[FNetService class]] ? (FNetService *)s : nil; }

CFTypeID CFNetServiceGetTypeID(void) { return (CFTypeID)[FNetService class]; }

CFNetServiceRef CFNetServiceCreate(CFAllocatorRef alloc, CFStringRef domain, CFStringRef serviceType, CFStringRef name,
                                   SInt32 port)
{
    (void)alloc;
    if (!domain || !serviceType || !name)
        return NULL;
    FNetService *s = [[FNetService alloc] init];
    s->domain = [(NSString *)domain copy];
    s->type = [(NSString *)serviceType copy];
    s->name = [(NSString *)name copy];
    s->port = port;
    return (CFNetServiceRef)s;
}

CFNetServiceRef CFNetServiceCreateCopy(CFAllocatorRef alloc, CFNetServiceRef service)
{
    FNetService *s = as_service(service);
    if (!s)
        return NULL;
    CFNetServiceRef copy = CFNetServiceCreate(alloc, (CFStringRef)s->domain, (CFStringRef)s->type,
                                              (CFStringRef)s->name, s->port);
    as_service(copy)->txt = [s->txt copy];
    return copy;
}

CFStringRef CFNetServiceGetDomain(CFNetServiceRef service) { return (CFStringRef)as_service(service)->domain; }
CFStringRef CFNetServiceGetType(CFNetServiceRef service) { return (CFStringRef)as_service(service)->type; }
CFStringRef CFNetServiceGetName(CFNetServiceRef service) { return (CFStringRef)as_service(service)->name; }
SInt32 CFNetServiceGetPortNumber(CFNetServiceRef service)
{
    FNetService *s = as_service(service);
    return s ? s->port : -1;
}

CFArrayRef CFNetServiceGetAddressing(CFNetServiceRef service)
{
    (void)service;
    return NULL; /* never resolved */
}

CFStringRef CFNetServiceGetTargetHost(CFNetServiceRef service)
{
    (void)service;
    return NULL;
}

CFDataRef CFNetServiceGetTXTData(CFNetServiceRef service)
{
    FNetService *s = as_service(service);
    return s ? (CFDataRef)s->txt : NULL;
}

Boolean CFNetServiceSetTXTData(CFNetServiceRef service, CFDataRef txtRecord)
{
    FNetService *s = as_service(service);
    if (!s)
        return false;
    [s->txt release];
    s->txt = [(NSData *)txtRecord copy];
    return true;
}

static Boolean no_responder(CFStreamError *error)
{
    if (error) {
        error->domain = kCFStreamErrorDomainNetServices;
        error->error = kCFNetServicesErrorUnknown;
    }
    return false;
}

Boolean CFNetServiceRegisterWithOptions(CFNetServiceRef service, CFOptionFlags options, CFStreamError *error)
{
    (void)service;
    (void)options;
    return no_responder(error);
}

Boolean CFNetServiceRegister(CFNetServiceRef service, CFStreamError *error)
{
    return CFNetServiceRegisterWithOptions(service, 0, error);
}

Boolean CFNetServiceResolveWithTimeout(CFNetServiceRef service, CFTimeInterval timeout, CFStreamError *error)
{
    (void)service;
    (void)timeout;
    return no_responder(error);
}

Boolean CFNetServiceResolve(CFNetServiceRef service, CFStreamError *error)
{
    return CFNetServiceResolveWithTimeout(service, 0, error);
}

void CFNetServiceCancel(CFNetServiceRef service) { (void)service; }

Boolean CFNetServiceSetClient(CFNetServiceRef service, CFNetServiceClientCallBack clientCB,
                              CFNetServiceClientContext *clientContext)
{
    FNetService *s = as_service(service);
    if (!s)
        return false;
    if (s->context.release && s->context.info)
        s->context.release(s->context.info);
    memset(&s->context, 0, sizeof s->context);
    s->callback = clientCB;
    if (clientCB && clientContext) {
        s->context = *clientContext;
        if (s->context.retain && s->context.info)
            s->context.info = (void *)s->context.retain(s->context.info);
    }
    return true;
}

void CFNetServiceScheduleWithRunLoop(CFNetServiceRef service, CFRunLoopRef runLoop, CFStringRef runLoopMode)
{
    (void)service;
    (void)runLoop;
    (void)runLoopMode;
}

void CFNetServiceUnscheduleFromRunLoop(CFNetServiceRef service, CFRunLoopRef runLoop, CFStringRef runLoopMode)
{
    (void)service;
    (void)runLoop;
    (void)runLoopMode;
}
