/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSHost (freemac 1.274, for Hammerspoon's hs.host), written from Apple's
 * public documentation: a computer on the network, by its names and
 * addresses. The current host is this computer, named by its host name
 * and, as the Finder shows it, by its pretty name (hostnamectl's
 * PRETTY_HOSTNAME in /etc/machine-info) when it has one; its addresses are
 * its network interfaces'. Another host's names and addresses come from
 * the resolver (getaddrinfo, getnameinfo). Built without ARC. */
#import "FInternal.h"
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <sys/socket.h>
#include <unistd.h>


static NSString *numeric(const struct sockaddr *sa)
{
    char buf[NI_MAXHOST];
    socklen_t len = sa->sa_family == AF_INET6 ? sizeof(struct sockaddr_in6) : sizeof(struct sockaddr_in);
    if (getnameinfo(sa, len, buf, sizeof buf, NULL, 0, NI_NUMERICHOST))
        return nil;
    /* a link-local IPv6 address names its interface after a %, which a Mac's doesn't */
    char *pct = strchr(buf, '%');
    if (pct)
        *pct = 0;
    return [NSString stringWithUTF8String:buf];
}

/* names and addresses of a host by one of its names or addresses */
static void resolve(NSString *query, NSMutableArray *names, NSMutableArray *addresses)
{
    struct addrinfo hints = {0}, *res = NULL;
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_flags = AI_CANONNAME;
    if (getaddrinfo([query UTF8String], NULL, &hints, &res) || !res)
        return;
    if (res->ai_canonname && *res->ai_canonname) {
        NSString *c = [NSString stringWithUTF8String:res->ai_canonname];
        if (c && ![names containsObject:c])
            [names addObject:c];
    }
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        NSString *a = numeric(ai->ai_addr);
        if (a && ![addresses containsObject:a])
            [addresses addObject:a];
        char host[NI_MAXHOST];
        if (!getnameinfo(ai->ai_addr, ai->ai_addrlen, host, sizeof host, NULL, 0, NI_NAMEREQD)) {
            NSString *n = [NSString stringWithUTF8String:host];
            if (n && ![names containsObject:n])
                [names addObject:n];
        }
    }
    freeaddrinfo(res);
}

static NSString *pretty_name(void)
{
    NSString *info = [NSString stringWithContentsOfFile:@"/etc/machine-info" encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [info componentsSeparatedByString:@"\n"]) {
        if (![line hasPrefix:@"PRETTY_HOSTNAME="])
            continue;
        NSString *v = [line substringFromIndex:16];
        if ([v length] >= 2 && ([v hasPrefix:@"\""] || [v hasPrefix:@"'"]))
            v = [v substringWithRange:NSMakeRange(1, [v length] - 2)];
        if ([v length])
            return v;
    }
    return nil;
}

@implementation NSHost {
@public
    NSArray *_names, *_addresses;
    BOOL _current;
}
+ (NSHost *)currentHost
{
    NSHost *h = [[[NSHost alloc] init] autorelease];
    h->_current = YES;
    NSMutableArray *names = [NSMutableArray array], *addresses = [NSMutableArray array];
    char name[256] = "";
    gethostname(name, sizeof name - 1);
    if (*name)
        [names addObject:[NSString stringWithUTF8String:name]];
    if (*name && !strchr(name, '.'))
        [names addObject:[NSString stringWithFormat:@"%s.local", name]];
    [names addObject:@"localhost"];
    struct ifaddrs *ifs = NULL;
    if (!getifaddrs(&ifs)) {
        for (struct ifaddrs *i = ifs; i; i = i->ifa_next) {
            if (!i->ifa_addr || (i->ifa_addr->sa_family != AF_INET && i->ifa_addr->sa_family != AF_INET6) ||
                !(i->ifa_flags & IFF_UP))
                continue;
            NSString *a = numeric(i->ifa_addr);
            if (a && ![addresses containsObject:a])
                [addresses addObject:a];
        }
        freeifaddrs(ifs);
    }
    h->_names = [names copy];
    h->_addresses = [addresses copy];
    return h;
}
+ (NSHost *)hostWithName:(NSString *)name
{
    if (![name length])
        return nil;
    NSMutableArray *names = [NSMutableArray arrayWithObject:name], *addresses = [NSMutableArray array];
    resolve(name, names, addresses);
    if (![addresses count])
        return nil;
    NSHost *h = [[[NSHost alloc] init] autorelease];
    h->_names = [names copy];
    h->_addresses = [addresses copy];
    return h;
}
+ (NSHost *)hostWithAddress:(NSString *)address
{
    if (![address length])
        return nil;
    NSMutableArray *names = [NSMutableArray array], *addresses = [NSMutableArray arrayWithObject:address];
    resolve(address, names, addresses);
    NSHost *h = [[[NSHost alloc] init] autorelease];
    h->_names = [names copy];
    h->_addresses = [addresses copy];
    return h;
}
/* the resolver keeps no cache of its own here */
+ (void)setHostCacheEnabled:(BOOL)flag {}
+ (BOOL)isHostCacheEnabled { return NO; }
+ (void)flushHostCache {}
- (void)dealloc
{
    [_names release];
    [_addresses release];
    [super dealloc];
}
- (NSString *)name { return [_names firstObject]; }
- (NSArray *)names { return _names ?: @[]; }
- (NSString *)address { return [_addresses firstObject]; }
- (NSArray *)addresses { return _addresses ?: @[]; }
- (NSString *)localizedName
{
    if (!_current)
        return nil;
    NSString *pretty = pretty_name();
    if (pretty)
        return pretty;
    NSString *n = [self name];
    NSRange dot = [n rangeOfString:@"."];
    return dot.location == NSNotFound ? n : [n substringToIndex:dot.location];
}
- (BOOL)isEqualToHost:(NSHost *)other
{
    if (![other isKindOfClass:[NSHost class]])
        return NO;
    for (NSString *a in _addresses)
        if ([other->_addresses containsObject:a])
            return YES;
    return NO;
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<NSHost %p> Names = %@, Addresses = %@", self, [self names], [self addresses]];
}
@end
