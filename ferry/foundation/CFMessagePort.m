/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * CFMessagePort, written for freemac from Apple's public Core Foundation
 * documentation (sdk/include/CoreFoundation/CFMessagePort.h) (freemac
 * 1.273). A local port is a named service of this process; a remote port
 * reaches the process that holds that name, which may be this one. Firefox
 * asks for its own name when it starts: if another Firefox has the profile
 * open, it hands that one the command line and quits.
 *
 * A Mac carries the messages through Mach ports. Here each name is a Unix
 * socket in a folder of this user's, /tmp/ferry-cfmessageport-UID, and a
 * request is one connection: the message's id and data out, the reply's
 * data back.
 */
#import "FInternal.h"
#include <CoreFoundation/CFMessagePort.h>
#include <CoreFoundation/CFSocket.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define FERRY_TYPE_MESSAGE_PORT 0x4652001d
#define NO_REPLY 0xffffffffu

@interface FCFMessagePort : NSObject {
@public
    NSString *_name;
    BOOL _remote, _valid;
    CFSocketRef _socket;   /* a local port's listening socket */
    CFMessagePortCallBack _callout;
    CFMessagePortContext _context;
    CFMessagePortInvalidationCallBack _invalidation;
    char _path[104];
}
@end

@implementation FCFMessagePort
- (CFTypeID)_ferryCFTypeID { return FERRY_TYPE_MESSAGE_PORT; }
- (void)dealloc
{
    if (_valid)
        CFMessagePortInvalidate((CFMessagePortRef)self);
    if (_context.release && _context.info)
        _context.release(_context.info);
    [_name release];
    [super dealloc];
}
@end

#define PORT(x) ((FCFMessagePort *)(x))

CFTypeID CFMessagePortGetTypeID(void) { return FERRY_TYPE_MESSAGE_PORT; }

/* The socket's path for a name: the name itself where it is plain and
 * short enough, otherwise a hash of it. */
static BOOL path_for(NSString *name, char *out, size_t size)
{
    char dir[64];
    snprintf(dir, sizeof dir, "/tmp/ferry-cfmessageport-%u", (unsigned)getuid());
    if (mkdir(dir, 0700) != 0 && errno != EEXIST)
        return NO;
    const char *n = [name UTF8String];
    if (!n || !*n)
        return NO;
    BOOL plain = strlen(dir) + 1 + strlen(n) < size;
    for (const char *c = n; *c && plain; c++)
        plain = *c != '/' && (unsigned char)*c >= 0x20;
    if (plain)
        snprintf(out, size, "%s/%s", dir, n);
    else {
        unsigned long long h = 1469598103934665603ull; /* FNV-1a */
        for (const char *c = n; *c; c++)
            h = (h ^ (unsigned char)*c) * 1099511628211ull;
        snprintf(out, size, "%s/%016llx", dir, h);
    }
    return YES;
}

static NSData *address_of(const char *path)
{
    struct sockaddr_un a;
    memset(&a, 0, sizeof a);
    a.sun_family = AF_UNIX;
    snprintf(a.sun_path, sizeof a.sun_path, "%s", path);
    a.sun_len = (unsigned char)sizeof a;
    return [NSData dataWithBytes:&a length:sizeof a];
}

static int connect_to(const char *path)
{
    int fd = socket(PF_UNIX, SOCK_STREAM, 0);
    if (fd < 0)
        return -1;
    NSData *a = address_of(path);
    if (connect(fd, [a bytes], (socklen_t)[a length]) != 0) {
        close(fd);
        return -1;
    }
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    return fd;
}

static BOOL wait_fd(int fd, short events, CFTimeInterval timeout)
{
    struct pollfd p = {fd, events, 0};
    int ms = timeout > 0 ? (int)(timeout * 1000 + 0.5) : timeout < 0 ? 0 : -1;
    int r;
    do
        r = poll(&p, 1, ms);
    while (r < 0 && errno == EINTR);
    return r > 0;
}

static BOOL write_all(int fd, const void *buf, size_t n, CFTimeInterval timeout)
{
    const char *p = buf;
    while (n) {
        if (!wait_fd(fd, POLLOUT, timeout))
            return NO;
        ssize_t w = write(fd, p, n);
        if (w < 0 && errno == EINTR)
            continue;
        if (w <= 0)
            return NO;
        p += w;
        n -= (size_t)w;
    }
    return YES;
}

static BOOL read_all(int fd, void *buf, size_t n, CFTimeInterval timeout)
{
    char *p = buf;
    while (n) {
        if (!wait_fd(fd, POLLIN, timeout))
            return NO;
        ssize_t r = read(fd, p, n);
        if (r < 0 && errno == EINTR)
            continue;
        if (r <= 0)
            return NO;
        p += r;
        n -= (size_t)r;
    }
    return YES;
}

/* A connection to a local port: one request, answered on the spot. */
static void accepted(CFSocketRef s, CFSocketCallBackType type, CFDataRef address, const void *data, void *info)
{
    (void)s;
    (void)address;
    if (type != kCFSocketAcceptCallBack || !data)
        return;
    int fd = *(const CFSocketNativeHandle *)data;
    FCFMessagePort *port = info;
    int32_t head[2];
    if (port && port->_valid && read_all(fd, head, sizeof head, 5)) {
        uint32_t len = (uint32_t)head[1];
        NSMutableData *msg = len <= (64u << 20) ? [NSMutableData dataWithLength:len] : nil;
        if (msg && (!len || read_all(fd, [msg mutableBytes], len, 5))) {
            CFDataRef reply = NULL;
            [port retain];
            @autoreleasepool {
                if (port->_callout)
                    reply = port->_callout((CFMessagePortRef)port, head[0], (CFDataRef)msg, port->_context.info);
                uint32_t rlen = reply ? (uint32_t)CFDataGetLength(reply) : NO_REPLY;
                if (write_all(fd, &rlen, sizeof rlen, 5) && reply && rlen)
                    write_all(fd, CFDataGetBytePtr(reply), rlen, 5);
                /* the callout's reply belongs to the port, which lets it go once sent */
                if (reply)
                    CFRelease(reply);
            }
            [port release];
        }
    }
    close(fd);
}

CFMessagePortRef CFMessagePortCreateLocal(CFAllocatorRef allocator, CFStringRef name, CFMessagePortCallBack callout,
                                          CFMessagePortContext *context, Boolean *shouldFreeInfo)
{
    (void)allocator;
    if (shouldFreeInfo)
        *shouldFreeInfo = false;
    FCFMessagePort *p = [[FCFMessagePort alloc] init];
    p->_callout = callout;
    if (context) {
        p->_context = *context;
        if (context->retain && context->info)
            p->_context.info = (void *)context->retain(context->info);
    }
    p->_valid = YES;
    if (name) {
        p->_name = [(NSString *)name copy];
        if (!path_for(p->_name, p->_path, sizeof p->_path)) {
            p->_valid = NO;
            [p release];
            return NULL;
        }
        /* a name in use by a live port elsewhere can't be taken; a socket
         * left behind by a process that has gone can */
        int other = connect_to(p->_path);
        if (other >= 0) {
            close(other);
            p->_valid = NO;
            p->_path[0] = 0;
            [p release];
            if (shouldFreeInfo)
                *shouldFreeInfo = true;
            return NULL;
        }
        unlink(p->_path);
        CFSocketContext sc = {0, p, NULL, NULL, NULL};
        p->_socket = CFSocketCreate(NULL, PF_UNIX, SOCK_STREAM, 0, kCFSocketAcceptCallBack, accepted, &sc);
        if (!p->_socket || CFSocketSetAddress(p->_socket, (CFDataRef)address_of(p->_path)) != kCFSocketSuccess) {
            p->_valid = NO;
            [p release];
            return NULL;
        }
    }
    return (CFMessagePortRef)p;
}

CFMessagePortRef CFMessagePortCreateRemote(CFAllocatorRef allocator, CFStringRef name)
{
    (void)allocator;
    char path[104];
    if (!name || !path_for((NSString *)name, path, sizeof path))
        return NULL;
    int fd = connect_to(path);
    if (fd < 0)
        return NULL; /* no one holds the name */
    close(fd);
    FCFMessagePort *p = [[FCFMessagePort alloc] init];
    p->_name = [(NSString *)name copy];
    p->_remote = YES;
    p->_valid = YES;
    memcpy(p->_path, path, sizeof path);
    return (CFMessagePortRef)p;
}

SInt32 CFMessagePortSendRequest(CFMessagePortRef remote, SInt32 msgid, CFDataRef data, CFTimeInterval sendTimeout,
                                CFTimeInterval rcvTimeout, CFStringRef replyMode, CFDataRef *returnData)
{
    (void)replyMode;
    if (returnData)
        *returnData = NULL;
    FCFMessagePort *p = PORT(remote);
    if (!p || !p->_valid)
        return kCFMessagePortIsInvalid;
    int fd = connect_to(p->_path);
    if (fd < 0)
        return kCFMessagePortIsInvalid;
    int32_t head[2] = {msgid, data ? (int32_t)CFDataGetLength(data) : 0};
    if (!write_all(fd, head, sizeof head, sendTimeout) ||
        (head[1] && !write_all(fd, CFDataGetBytePtr(data), (size_t)head[1], sendTimeout))) {
        close(fd);
        return kCFMessagePortSendTimeout;
    }
    /* no reply wanted: the request is sent */
    if (!returnData) {
        close(fd);
        return kCFMessagePortSuccess;
    }
    uint32_t rlen;
    if (!read_all(fd, &rlen, sizeof rlen, rcvTimeout)) {
        close(fd);
        return kCFMessagePortReceiveTimeout;
    }
    if (rlen != NO_REPLY) {
        NSMutableData *r = [NSMutableData dataWithLength:rlen];
        if (rlen && !read_all(fd, [r mutableBytes], rlen, rcvTimeout)) {
            close(fd);
            return kCFMessagePortReceiveTimeout;
        }
        *returnData = (CFDataRef)[r copy];
    }
    close(fd);
    return kCFMessagePortSuccess;
}

CFRunLoopSourceRef CFMessagePortCreateRunLoopSource(CFAllocatorRef allocator, CFMessagePortRef local, CFIndex order)
{
    FCFMessagePort *p = PORT(local);
    if (!p || p->_remote || !p->_socket)
        return NULL;
    return CFSocketCreateRunLoopSource(allocator, p->_socket, order);
}

void CFMessagePortInvalidate(CFMessagePortRef port)
{
    FCFMessagePort *p = PORT(port);
    if (!p || !p->_valid)
        return;
    p->_valid = NO;
    if (p->_socket) {
        CFSocketInvalidate(p->_socket);
        CFRelease(p->_socket);
        p->_socket = NULL;
        if (p->_path[0])
            unlink(p->_path);
    }
    if (p->_invalidation)
        p->_invalidation(port, p->_context.info);
}

Boolean CFMessagePortIsValid(CFMessagePortRef port) { return port && PORT(port)->_valid; }
Boolean CFMessagePortIsRemote(CFMessagePortRef port) { return port && PORT(port)->_remote; }
CFStringRef CFMessagePortGetName(CFMessagePortRef port) { return port ? (CFStringRef)PORT(port)->_name : NULL; }
void CFMessagePortGetContext(CFMessagePortRef port, CFMessagePortContext *context)
{
    if (port && context)
        *context = PORT(port)->_context;
}
CFMessagePortInvalidationCallBack CFMessagePortGetInvalidationCallBack(CFMessagePortRef port)
{
    return port ? PORT(port)->_invalidation : NULL;
}
void CFMessagePortSetInvalidationCallBack(CFMessagePortRef port, CFMessagePortInvalidationCallBack callout)
{
    if (port)
        PORT(port)->_invalidation = callout;
}
