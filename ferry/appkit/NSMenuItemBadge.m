/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * NSMenuItemBadge (freemac 1.401): a count or a short text that a menu item
 * shows at its right, such as "3 updates". Apps written for macOS 14 and
 * later make one for their menus; with the class missing, a Swift app
 * stopped where it made one. The in-window menus draw it where they draw a
 * shortcut (AMenuShortcut in NSPopUpButton.m).
 */
#import "AInternal.h"
#import <objc/runtime.h>

@implementation NSMenuItemBadge {
    NSInteger _count;
    NSMenuItemBadgeType _type;
    NSString *_string;
}

+ (instancetype)updatesWithCount:(NSInteger)count
{
    return [[[self alloc] initWithCount:count type:NSMenuItemBadgeTypeUpdates] autorelease];
}
+ (instancetype)newItemsWithCount:(NSInteger)count
{
    return [[[self alloc] initWithCount:count type:NSMenuItemBadgeTypeNewItems] autorelease];
}
+ (instancetype)alertsWithCount:(NSInteger)count
{
    return [[[self alloc] initWithCount:count type:NSMenuItemBadgeTypeAlerts] autorelease];
}

- (instancetype)initWithCount:(NSInteger)count type:(NSMenuItemBadgeType)type
{
    if ((self = [super init])) {
        _count = count;
        _type = type;
    }
    return self;
}
- (instancetype)initWithCount:(NSInteger)count { return [self initWithCount:count type:NSMenuItemBadgeTypeNone]; }
- (instancetype)initWithString:(NSString *)string
{
    if ((self = [super init]))
        _string = [string copy];
    return self;
}
- (instancetype)init { return [self initWithCount:0]; }

- (void)dealloc
{
    [_string release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone { return [self retain]; }   /* it can't change */

- (NSInteger)itemCount { return _count; }
- (NSMenuItemBadgeType)type { return _type; }

- (NSString *)stringValue
{
    if (_string)
        return _string;
    switch (_type) {
    case NSMenuItemBadgeTypeUpdates:
        return [NSString stringWithFormat:_count == 1 ? @"%ld update" : @"%ld updates", (long)_count];
    case NSMenuItemBadgeTypeNewItems:
        return [NSString stringWithFormat:@"%ld new", (long)_count];
    case NSMenuItemBadgeTypeAlerts:
        return [NSString stringWithFormat:_count == 1 ? @"%ld alert" : @"%ld alerts", (long)_count];
    default:
        return [NSString stringWithFormat:@"%ld", (long)_count];
    }
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[NSMenuItemBadge class]])
        return NO;
    NSMenuItemBadge *b = other;
    return b->_count == _count && b->_type == _type && (b->_string == _string || [b->_string isEqual:_string]);
}
- (NSUInteger)hash { return (NSUInteger)_count * 31 + (NSUInteger)_type + [_string hash]; }
- (NSString *)description { return [NSString stringWithFormat:@"<NSMenuItemBadge %@>", [self stringValue]]; }
@end

static char badge_key;

@implementation NSMenuItem (FerryBadge)
- (NSMenuItemBadge *)badge { return objc_getAssociatedObject(self, &badge_key); }
- (void)setBadge:(NSMenuItemBadge *)badge
{
    objc_setAssociatedObject(self, &badge_key, badge, OBJC_ASSOCIATION_COPY);
}
@end
