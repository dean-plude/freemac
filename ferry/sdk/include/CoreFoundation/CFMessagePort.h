/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: message ports, named services that other processes send
 * requests to (freemac 1.273), written for freemac from Apple's public
 * CFMessagePort documentation; not Apple's header. Served from Foundation's
 * file (foundation/CFMessagePort.m), over Unix sockets. Included by
 * <CoreFoundation/CoreFoundation.h>. */
#ifndef _FERRY_CFMESSAGEPORT_H_
#define _FERRY_CFMESSAGEPORT_H_
#include <CoreFoundation/CoreFoundation.h>

__FERRY_BEGIN
typedef struct __CFMessagePort *CFMessagePortRef;
enum {
    kCFMessagePortSuccess = 0,
    kCFMessagePortSendTimeout = -1,
    kCFMessagePortReceiveTimeout = -2,
    kCFMessagePortIsInvalid = -3,
    kCFMessagePortTransportError = -4,
    kCFMessagePortBecameInvalidError = -5,
};
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *info);
    void (*release)(const void *info);
    CFStringRef (*copyDescription)(const void *info);
} CFMessagePortContext;
typedef CFDataRef (*CFMessagePortCallBack)(CFMessagePortRef local, SInt32 msgid, CFDataRef data, void *info);
typedef void (*CFMessagePortInvalidationCallBack)(CFMessagePortRef ms, void *info);

CFTypeID CFMessagePortGetTypeID(void);
CFMessagePortRef CFMessagePortCreateLocal(CFAllocatorRef allocator, CFStringRef name, CFMessagePortCallBack callout,
                                          CFMessagePortContext *context, Boolean *shouldFreeInfo);
CFMessagePortRef CFMessagePortCreateRemote(CFAllocatorRef allocator, CFStringRef name);
Boolean CFMessagePortIsRemote(CFMessagePortRef ms);
CFStringRef CFMessagePortGetName(CFMessagePortRef ms);
void CFMessagePortGetContext(CFMessagePortRef ms, CFMessagePortContext *context);
void CFMessagePortInvalidate(CFMessagePortRef ms);
Boolean CFMessagePortIsValid(CFMessagePortRef ms);
CFMessagePortInvalidationCallBack CFMessagePortGetInvalidationCallBack(CFMessagePortRef ms);
void CFMessagePortSetInvalidationCallBack(CFMessagePortRef ms, CFMessagePortInvalidationCallBack callout);
SInt32 CFMessagePortSendRequest(CFMessagePortRef remote, SInt32 msgid, CFDataRef data, CFTimeInterval sendTimeout,
                                CFTimeInterval rcvTimeout, CFStringRef replyMode, CFDataRef *returnData);
CFRunLoopSourceRef CFMessagePortCreateRunLoopSource(CFAllocatorRef allocator, CFMessagePortRef local, CFIndex order);
__FERRY_END
#endif
