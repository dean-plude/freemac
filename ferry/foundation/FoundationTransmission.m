/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Transmission's official download calls in Foundation besides
 * (freemac 1.275, Ferry 0.98.0): NSNotificationQueue, which holds
 * notifications back to post them together, once, when the run loop is
 * next free. Transmission's torrents queue "UpdateQueue" this way, and its
 * window lists a new torrent only when that notification comes. Written
 * from Apple's public documentation of NSNotificationQueue; no Apple code
 * was read. Built without ARC. */
#import "FInternal.h"

@interface NSNotificationQueue ()
- (void)_ferryPost:(NSNumber *)style;
@end

@implementation NSNotificationQueue {
    NSNotificationCenter *_center;
    NSMutableArray *_asap, *_idle;    /* each entry: the notification, then its modes */
    BOOL _asapPending, _idlePending;
}

/* one queue for each thread, made the first time the thread asks */
+ (NSNotificationQueue *)defaultQueue
{
    NSMutableDictionary *d = [[NSThread currentThread] threadDictionary];
    NSNotificationQueue *q = [d objectForKey:@"FerryNotificationQueue"];
    if (!q) {
        q = [[[self alloc] initWithNotificationCenter:[NSNotificationCenter defaultCenter]] autorelease];
        [d setObject:q forKey:@"FerryNotificationQueue"];
    }
    return q;
}

- (instancetype)init { return [self initWithNotificationCenter:[NSNotificationCenter defaultCenter]]; }
- (instancetype)initWithNotificationCenter:(NSNotificationCenter *)center
{
    if ((self = [super init])) {
        _center = [center retain];
        _asap = [NSMutableArray new];
        _idle = [NSMutableArray new];
    }
    return self;
}
- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_center release];
    [_asap release];
    [_idle release];
    [super dealloc];
}

static BOOL coalesces(NSNotification *a, NSNotification *b, NSUInteger mask)
{
    if (mask == NSNotificationNoCoalescing)
        return NO;
    if ((mask & NSNotificationCoalescingOnName) && ![[a name] isEqualToString:[b name]])
        return NO;
    if ((mask & NSNotificationCoalescingOnSender) && [a object] != [b object])
        return NO;
    return YES;
}

/* Whether a queue holds one like it: then the new one is dropped, so the
 * one posted is the first, as on a Mac. */
static BOOL holds_like(NSArray *list, NSNotification *n, NSUInteger mask)
{
    for (NSArray *e in list)
        if (coalesces([e objectAtIndex:0], n, mask))
            return YES;
    return NO;
}

- (void)dequeueNotificationsMatching:(NSNotification *)n coalesceMask:(NSUInteger)mask
{
    for (NSMutableArray *list in @[ _asap, _idle ])
        for (NSInteger i = (NSInteger)[list count] - 1; i >= 0; i--)
            if (coalesces([[list objectAtIndex:i] objectAtIndex:0], n, mask))
                [list removeObjectAtIndex:i];
}

- (void)enqueueNotification:(NSNotification *)n postingStyle:(NSPostingStyle)style
{
    [self enqueueNotification:n
                 postingStyle:style
                 coalesceMask:NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender
                     forModes:nil];
}

- (void)enqueueNotification:(NSNotification *)n
               postingStyle:(NSPostingStyle)style
               coalesceMask:(NSNotificationCoalescing)mask
                   forModes:(NSArray *)modes
{
    if (!n)
        return;
    if (style == NSPostNow) {
        [self dequeueNotificationsMatching:n coalesceMask:mask];
        [_center postNotification:n];
        return;
    }
    NSMutableArray *list = style == NSPostASAP ? _asap : _idle;
    if (holds_like(_asap, n, mask) || holds_like(_idle, n, mask))
        return;
    NSArray *m = [modes count] ? modes : @[ NSDefaultRunLoopMode ];
    [list addObject:@[ n, m ]];
    BOOL *pending = style == NSPostASAP ? &_asapPending : &_idlePending;
    if (!*pending) {
        *pending = YES;
        /* As soon as the run loop comes round; when idle, a moment later,
         * after what is waiting has run. */
        NSMutableArray *all = [NSMutableArray arrayWithArray:m];
        if (![all containsObject:NSRunLoopCommonModes])
            [all addObject:NSRunLoopCommonModes];
        [self performSelector:@selector(_ferryPost:)
                   withObject:@(style)
                   afterDelay:style == NSPostASAP ? 0 : 0.01
                      inModes:all];
    }
}

- (void)_ferryPost:(NSNumber *)style
{
    BOOL asap = [style integerValue] == NSPostASAP;
    if (asap)
        _asapPending = NO;
    else
        _idlePending = NO;
    NSMutableArray *list = asap ? _asap : _idle;
    NSArray *now = [[list copy] autorelease];
    [list removeAllObjects];
    [self retain];
    for (NSArray *e in now)
        [_center postNotification:[e objectAtIndex:0]];
    [self release];
}
@end

/* ---- Time Machine's list of what to leave out ---------------------------------------- *
 * Transmission leaves its partly downloaded files out of backups. There is
 * no Time Machine here, so nothing is left out and nothing was. */

OSStatus CSBackupSetItemExcluded(CFURLRef item, Boolean exclude, Boolean excludeByPath)
{
    (void)item, (void)exclude, (void)excludeByPath;
    return 0;
}
Boolean CSBackupIsItemExcluded(CFURLRef item, Boolean *excludedByPath)
{
    (void)item;
    if (excludedByPath)
        *excludedByPath = 0;
    return 0;
}
