/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * NSHost, from Apple's public documentation; not Apple's header.
 * Implemented in foundation/NSHost.m (freemac 1.274). */
#ifndef _FERRY_NSHOST_H_
#define _FERRY_NSHOST_H_
@interface NSHost : NSObject
+ (instancetype)currentHost;
+ (instancetype)hostWithName:(NSString *)name;
+ (instancetype)hostWithAddress:(NSString *)address;
+ (void)setHostCacheEnabled:(BOOL)flag;
+ (BOOL)isHostCacheEnabled;
+ (void)flushHostCache;
- (BOOL)isEqualToHost:(NSHost *)aHost;
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSArray<NSString *> *names;
@property (readonly, copy) NSString *address;
@property (readonly, copy) NSArray<NSString *> *addresses;
@property (readonly, copy) NSString *localizedName;
@end
#endif
