/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What CotEditor's official download calls besides the rest of Foundation
 * (freemac 1.287, Ferry 0.110.0), written from Apple's public
 * documentation; not Apple's header. Metadata queries (Spotlight and iCloud
 * searches, which find nothing here: there is no index and no iCloud), file
 * versions (only the current one), access intents for a file coordinator,
 * user script tasks, and the property specifiers of Cocoa scripting. */
#ifndef _FERRY_FOUNDATION_COTEDITOR_H_
#define _FERRY_FOUNDATION_COTEDITOR_H_

FOUNDATION_EXPORT NSString *const NSLocalizedFailureErrorKey;

/* ---- metadata queries ------------------------------------------------------------ */

FOUNDATION_EXPORT NSNotificationName const NSMetadataQueryDidStartGatheringNotification;
FOUNDATION_EXPORT NSNotificationName const NSMetadataQueryGatheringProgressNotification;
FOUNDATION_EXPORT NSNotificationName const NSMetadataQueryDidFinishGatheringNotification;
FOUNDATION_EXPORT NSNotificationName const NSMetadataQueryDidUpdateNotification;
FOUNDATION_EXPORT NSString *const NSMetadataQueryUpdateAddedItemsKey;
FOUNDATION_EXPORT NSString *const NSMetadataQueryUpdateChangedItemsKey;
FOUNDATION_EXPORT NSString *const NSMetadataQueryUpdateRemovedItemsKey;
FOUNDATION_EXPORT NSString *const NSMetadataQueryUserHomeScope;
FOUNDATION_EXPORT NSString *const NSMetadataQueryLocalComputerScope;
FOUNDATION_EXPORT NSString *const NSMetadataQueryNetworkScope;
FOUNDATION_EXPORT NSString *const NSMetadataQueryUbiquitousDocumentsScope;
FOUNDATION_EXPORT NSString *const NSMetadataQueryUbiquitousDataScope;
FOUNDATION_EXPORT NSString *const NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope;
FOUNDATION_EXPORT NSString *const NSMetadataItemFSNameKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemDisplayNameKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemURLKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemPathKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemFSSizeKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemFSCreationDateKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemFSContentChangeDateKey;
FOUNDATION_EXPORT NSString *const NSMetadataItemContentTypeKey;

@class NSPredicate, NSSortDescriptor, NSOperationQueue, NSMetadataQuery;

@interface NSMetadataItem : NSObject
- (instancetype)initWithURL:(NSURL *)url;
- (id)valueForAttribute:(NSString *)key;
- (NSDictionary<NSString *, id> *)valuesForAttributes:(NSArray<NSString *> *)keys;
@property (readonly, copy) NSArray<NSString *> *attributes;
@end

@protocol NSMetadataQueryDelegate <NSObject>
@optional
- (id)metadataQuery:(NSMetadataQuery *)query replacementObjectForResultObject:(NSMetadataItem *)result;
- (id)metadataQuery:(NSMetadataQuery *)query replacementValueForAttribute:(NSString *)attrName value:(id)attrValue;
@end

@interface NSMetadataQuery : NSObject
@property (assign) id<NSMetadataQueryDelegate> delegate;
@property (copy) NSPredicate *predicate;
@property (copy) NSArray<NSSortDescriptor *> *sortDescriptors;
@property (copy) NSArray<NSString *> *valueListAttributes;
@property (copy) NSArray<NSString *> *groupingAttributes;
@property NSTimeInterval notificationBatchingInterval;
@property (copy) NSArray *searchScopes;
@property (copy) NSArray *searchItems;
@property (retain) NSOperationQueue *operationQueue;
- (BOOL)startQuery;
- (void)stopQuery;
@property (readonly, getter=isStarted) BOOL started;
@property (readonly, getter=isGathering) BOOL gathering;
@property (readonly, getter=isStopped) BOOL stopped;
- (void)disableUpdates;
- (void)enableUpdates;
@property (readonly) NSUInteger resultCount;
- (id)resultAtIndex:(NSUInteger)idx;
- (void)enumerateResultsUsingBlock:(void (^)(id result, NSUInteger idx, BOOL *stop))block;
@property (readonly, copy) NSArray *results;
- (NSUInteger)indexOfResult:(id)result;
@property (readonly, copy) NSDictionary<NSString *, NSArray *> *valueLists;
@property (readonly, copy) NSArray *groupedResults;
- (id)valueOfAttribute:(NSString *)attrName forResultAtIndex:(NSUInteger)idx;
@end

/* ---- file versions --------------------------------------------------------------- */

typedef NS_OPTIONS(NSUInteger, NSFileVersionAddingOptions) { NSFileVersionAddingByMoving = 1 << 0 };
typedef NS_OPTIONS(NSUInteger, NSFileVersionReplacingOptions) { NSFileVersionReplacingByMoving = 1 << 0 };

@interface NSFileVersion : NSObject
+ (NSFileVersion *)currentVersionOfItemAtURL:(NSURL *)url;
+ (NSArray<NSFileVersion *> *)otherVersionsOfItemAtURL:(NSURL *)url;
+ (NSArray<NSFileVersion *> *)unresolvedConflictVersionsOfItemAtURL:(NSURL *)url;
+ (NSFileVersion *)versionOfItemAtURL:(NSURL *)url forPersistentIdentifier:(id)persistentIdentifier;
+ (NSFileVersion *)addVersionOfItemAtURL:(NSURL *)url withContentsOfURL:(NSURL *)contentsURL
                                 options:(NSFileVersionAddingOptions)options error:(NSError **)outError;
+ (NSURL *)temporaryDirectoryURLForNewVersionOfItemAtURL:(NSURL *)url;
+ (BOOL)removeOtherVersionsOfItemAtURL:(NSURL *)url error:(NSError **)outError;
@property (readonly, copy) NSURL *URL;
@property (readonly, copy) NSString *localizedName;
@property (readonly, copy) NSString *localizedNameOfSavingComputer;
@property (readonly, copy) NSDate *modificationDate;
@property (readonly, retain) id<NSCoding> persistentIdentifier;
@property (readonly, getter=isConflict) BOOL conflict;
@property (getter=isResolved) BOOL resolved;
@property (getter=isDiscardable) BOOL discardable;
@property (readonly) BOOL hasLocalContents;
@property (readonly) BOOL hasThumbnail;
- (NSURL *)replaceItemAtURL:(NSURL *)url options:(NSFileVersionReplacingOptions)options error:(NSError **)error;
- (BOOL)removeAndReturnError:(NSError **)outError;
@end

/* ---- access intents -------------------------------------------------------------- */

@interface NSFileAccessIntent : NSObject
+ (instancetype)readingIntentWithURL:(NSURL *)url options:(NSFileCoordinatorReadingOptions)options;
+ (instancetype)writingIntentWithURL:(NSURL *)url options:(NSFileCoordinatorWritingOptions)options;
@property (readonly, copy) NSURL *URL;
@end

@interface NSFileCoordinator (FerryIntents)
- (void)coordinateAccessWithIntents:(NSArray<NSFileAccessIntent *> *)intents queue:(NSOperationQueue *)queue
                         byAccessor:(void (^)(NSError *error))accessor;
@end

/* ---- user script tasks ----------------------------------------------------------- */

@class NSAppleEventDescriptor, NSFileHandle;
typedef void (^NSUserScriptTaskCompletionHandler)(NSError *error);
typedef void (^NSUserUnixTaskCompletionHandler)(NSError *error);
typedef void (^NSUserAppleScriptTaskCompletionHandler)(NSAppleEventDescriptor *result, NSError *error);

@interface NSUserScriptTask : NSObject
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
@property (readonly, copy) NSURL *scriptURL;
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler;
@end

@interface NSUserUnixTask : NSUserScriptTask
@property (retain) NSFileHandle *standardInput;
@property (retain) NSFileHandle *standardOutput;
@property (retain) NSFileHandle *standardError;
- (void)executeWithArguments:(NSArray<NSString *> *)arguments completionHandler:(NSUserUnixTaskCompletionHandler)handler;
@end

@interface NSUserAppleScriptTask : NSUserScriptTask
- (void)executeWithAppleEvent:(NSAppleEventDescriptor *)event
            completionHandler:(NSUserAppleScriptTaskCompletionHandler)handler;
@end

@interface NSUserAutomatorTask : NSUserScriptTask
@property (copy) NSDictionary<NSString *, id> *variables;
@end

/* ---- scripting's object specifiers ----------------------------------------------- *
 * Ferry runs no AppleScript, so a specifier only names a scriptable object;
 * nothing evaluates it. */

@interface NSScriptClassDescription : NSObject
+ (NSScriptClassDescription *)classDescriptionForClass:(Class)aClass;
@property (readonly, copy) NSString *className;
@end

@interface NSScriptObjectSpecifier : NSObject <NSCoding>
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property;
- (instancetype)initWithContainerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property;
@property (retain) NSScriptObjectSpecifier *containerSpecifier;
@property (retain) NSScriptClassDescription *containerClassDescription;
@property (copy) NSString *key;
@property BOOL containerIsObjectBeingTested;
@property BOOL containerIsRangeContainerObject;
@property NSInteger evaluationErrorNumber;
@end

@interface NSPropertySpecifier : NSScriptObjectSpecifier
@end

@interface NSIndexSpecifier : NSScriptObjectSpecifier
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
                                            index:(NSInteger)index;
@property NSInteger index;
@end

@interface NSNameSpecifier : NSScriptObjectSpecifier
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
                                             name:(NSString *)name;
@property (copy) NSString *name;
@end

@interface NSUniqueIDSpecifier : NSScriptObjectSpecifier
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)classDesc
                               containerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)property
                                         uniqueID:(id)uniqueID;
@property (copy) id uniqueID;
@end

@interface NSObject (FerryScripting)
@property (readonly, retain) NSScriptObjectSpecifier *objectSpecifier;
@end

#endif
