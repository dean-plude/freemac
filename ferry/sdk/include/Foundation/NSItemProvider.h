/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * NSItemProvider, from Apple's public documentation; not Apple's header.
 * Implemented in foundation/NSItemProvider.m (freemac 1.280). */
#ifndef _FERRY_NSITEMPROVIDER_H_
#define _FERRY_NSITEMPROVIDER_H_
typedef NS_ENUM(NSInteger, NSItemProviderRepresentationVisibility) {
    NSItemProviderRepresentationVisibilityAll = 0,
    NSItemProviderRepresentationVisibilityTeam = 1,
    NSItemProviderRepresentationVisibilityGroup = 2,
    NSItemProviderRepresentationVisibilityOwnProcess = 3,
};
typedef NS_OPTIONS(NSInteger, NSItemProviderFileOptions) {
    NSItemProviderFileOptionOpenInPlace = 1,
};
typedef void (^NSItemProviderCompletionHandler)(id item, NSError *error);
typedef void (^NSItemProviderLoadHandler)(NSItemProviderCompletionHandler completionHandler, Class expectedValueClass,
                                          NSDictionary *options);
FOUNDATION_EXPORT NSString *const NSItemProviderPreferredImageSizeKey;
FOUNDATION_EXPORT NSString *const NSItemProviderErrorDomain;
typedef NS_ENUM(NSInteger, NSItemProviderErrorCode) {
    NSItemProviderUnknownError = -1,
    NSItemProviderItemUnavailableError = -1000,
    NSItemProviderUnexpectedValueClassError = -1100,
    NSItemProviderUnavailableCoercionError = -1200,
};

/* What can be written into an item provider, and read back out. */
@protocol NSItemProviderWriting <NSObject>
@property (class, readonly, copy) NSArray<NSString *> *writableTypeIdentifiersForItemProvider;
- (NSProgress *)loadDataWithTypeIdentifier:(NSString *)typeIdentifier
                  forItemProviderCompletionHandler:(void (^)(NSData *data, NSError *error))completionHandler;
@end
@protocol NSItemProviderReading <NSObject>
@property (class, readonly, copy) NSArray<NSString *> *readableTypeIdentifiersForItemProvider;
+ (instancetype)objectWithItemProviderData:(NSData *)data typeIdentifier:(NSString *)typeIdentifier
                                     error:(NSError **)outError;
@end

@interface NSItemProvider : NSObject <NSCopying>
- (instancetype)init;
- (instancetype)initWithObject:(id<NSItemProviderWriting>)object;
- (instancetype)initWithItem:(id<NSSecureCoding>)item typeIdentifier:(NSString *)typeIdentifier;
- (instancetype)initWithContentsOfURL:(NSURL *)fileURL;
@property (readonly, copy) NSArray<NSString *> *registeredTypeIdentifiers;
@property (copy) NSString *suggestedName;
- (NSArray<NSString *> *)registeredTypeIdentifiersWithFileOptions:(NSItemProviderFileOptions)fileOptions;
- (BOOL)hasItemConformingToTypeIdentifier:(NSString *)typeIdentifier;
- (BOOL)hasRepresentationConformingToTypeIdentifier:(NSString *)typeIdentifier
                                         fileOptions:(NSItemProviderFileOptions)fileOptions;
- (void)registerObject:(id<NSItemProviderWriting>)object visibility:(NSItemProviderRepresentationVisibility)visibility;
- (void)registerItemForTypeIdentifier:(NSString *)typeIdentifier loadHandler:(NSItemProviderLoadHandler)loadHandler;
- (void)registerDataRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                         visibility:(NSItemProviderRepresentationVisibility)visibility
                                        loadHandler:(NSProgress * (^)(void (^completionHandler)(NSData *data, NSError *error)))loadHandler;
- (void)loadItemForTypeIdentifier:(NSString *)typeIdentifier options:(NSDictionary *)options
                completionHandler:(NSItemProviderCompletionHandler)completionHandler;
- (NSProgress *)loadDataRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                      completionHandler:(void (^)(NSData *data, NSError *error))completionHandler;
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                      completionHandler:(void (^)(NSURL *url, NSError *error))completionHandler;
- (BOOL)canLoadObjectOfClass:(Class)aClass;
- (NSProgress *)loadObjectOfClass:(Class)aClass completionHandler:(void (^)(id object, NSError *error))completionHandler;
@end
#endif
