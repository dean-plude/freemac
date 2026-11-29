/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSUserActivity: an activity keeps what the app says about it. Ferry has no
 * Handoff, so becoming current shares it nowhere. */
#import <Foundation/Foundation.h>

NSString *const NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";

@implementation NSUserActivity {
    NSString *_activityType;
    NSMutableDictionary *_userInfo;
}
@synthesize title = _title, requiredUserInfoKeys = _requiredUserInfoKeys, webpageURL = _webpageURL,
            referrerURL = _referrerURL, expirationDate = _expirationDate, keywords = _keywords,
            needsSave = _needsSave, supportsContinuationStreams = _supportsContinuationStreams,
            eligibleForHandoff = _eligibleForHandoff, eligibleForSearch = _eligibleForSearch,
            eligibleForPublicIndexing = _eligibleForPublicIndexing, delegate = _delegate,
            persistentIdentifier = _persistentIdentifier, targetContentIdentifier = _targetContentIdentifier,
            eligibleForPrediction = _eligibleForPrediction, contentAttributeSet = _contentAttributeSet;

- (instancetype)initWithActivityType:(NSString *)activityType
{
    if ((self = [super init])) {
        _activityType = [activityType copy];
        _userInfo = [[NSMutableDictionary alloc] init];
        _eligibleForHandoff = YES;
    }
    return self;
}
- (instancetype)init { return [self initWithActivityType:@""]; }

- (void)dealloc
{
    [_activityType release];
    [_userInfo release];
    [_title release];
    [_requiredUserInfoKeys release];
    [_webpageURL release];
    [_referrerURL release];
    [_expirationDate release];
    [_keywords release];
    [_persistentIdentifier release];
    [_targetContentIdentifier release];
    [_contentAttributeSet release];
    [super dealloc];
}

- (NSString *)activityType { return _activityType; }
- (NSDictionary *)userInfo { return [[_userInfo copy] autorelease]; }
- (void)setUserInfo:(NSDictionary *)userInfo
{
    [_userInfo removeAllObjects];
    if (userInfo)
        [_userInfo addEntriesFromDictionary:userInfo];
}
- (void)addUserInfoEntriesFromDictionary:(NSDictionary *)other
{
    if (other)
        [_userInfo addEntriesFromDictionary:other];
}
/* No activity is ever saved here, so there is nothing to delete; the
 * handler is still called, as the app may wait for it (1.278, NetNewsWire). */
+ (void)deleteSavedUserActivitiesWithPersistentIdentifiers:(NSArray<NSString *> *)ids
                                         completionHandler:(void (^)(void))handler
{
    if (handler)
        dispatch_async(dispatch_get_main_queue(), handler);
}
+ (void)deleteAllSavedUserActivitiesWithCompletionHandler:(void (^)(void))handler
{
    if (handler)
        dispatch_async(dispatch_get_main_queue(), handler);
}
- (void)becomeCurrent { }
- (void)resignCurrent { }
- (void)invalidate { }
@end
