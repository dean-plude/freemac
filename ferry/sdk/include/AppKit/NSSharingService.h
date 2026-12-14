/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: NSSharingService and NSSharingServicePicker (freemac 1.400,
 * Ferry 0.216.0). Written for freemac from Apple's public documentation;
 * not Apple's header. The desktop offers three services. Email: the
 * items become a new message in the user's mail app, opened by xdg-email
 * (from xdg-utils), with text and links in its body and files attached;
 * nothing is sent until the user sends it there. Set Desktop Picture
 * (NSSharingServiceNameUseAsDesktopPicture), for one picture file, which
 * becomes the desktop picture. Copy (since freemac 1.402), which puts the
 * items on the clipboard and has no public name. The others a Mac names
 * (AirDrop, Messages, the social networks, Notes, Reading List, photo
 * libraries, iCloud sharing) aren't here, so sharingServiceNamed: gives nil
 * for them. An app's own services (initWithTitle:image:alternateImage:
 * handler:) run their handler. The picker shows the services as a menu
 * beside the view it's given; its delegate can change the list, hear the
 * choice and be the chosen service's delegate. $FERRY_SHARE_EMAIL names
 * another program to run in place of xdg-email (the tests' stand-in). */
#import <AppKit/AppKit.h>

__FERRY_BEGIN
NS_ASSUME_NONNULL_BEGIN
@class NSSharingService, NSSharingServicePicker, NSImage, NSView, NSWindow, NSError;

typedef NSString *NSSharingServiceName NS_TYPED_EXTENSIBLE_ENUM;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameComposeEmail;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameComposeMessage;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameSendViaAirDrop;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameAddToSafariReadingList;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameAddToIPhoto;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameAddToAperture;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameUseAsDesktopPicture;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostOnFacebook;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostOnTwitter;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostOnSinaWeibo;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostOnTencentWeibo;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostOnLinkedIn;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameUseAsTwitterProfileImage;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameUseAsFacebookProfileImage;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameUseAsLinkedInProfileImage;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostImageOnFlickr;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostVideoOnVimeo;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostVideoOnYouku;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNamePostVideoOnTudou;
APPKIT_EXTERN NSSharingServiceName const NSSharingServiceNameCloudSharing;

typedef NS_ENUM(NSInteger, NSSharingContentScope) {
    NSSharingContentScopeItem = 0,
    NSSharingContentScopePartial = 1,
    NSSharingContentScopeFull = 2,
};
typedef NS_OPTIONS(NSUInteger, NSCloudKitSharingServiceOptions) {
    NSCloudKitSharingServiceStandard = 0,
    NSCloudKitSharingServiceAllowPublic = 1 << 0,
    NSCloudKitSharingServiceAllowPrivate = 1 << 1,
    NSCloudKitSharingServiceAllowReadOnly = 1 << 4,
    NSCloudKitSharingServiceAllowReadWrite = 1 << 5,
};

@protocol NSSharingServiceDelegate <NSObject>
@optional
- (void)sharingService:(NSSharingService *)service willShareItems:(NSArray *)items;
- (void)sharingService:(NSSharingService *)service didFailToShareItems:(NSArray *)items error:(NSError *)error;
- (void)sharingService:(NSSharingService *)service didShareItems:(NSArray *)items;
- (NSRect)sharingService:(NSSharingService *)service sourceFrameOnScreenForShareItem:(id)item;
- (nullable NSImage *)sharingService:(NSSharingService *)service transitionImageForShareItem:(id)item
                         contentRect:(NSRect *)contentRect;
- (nullable NSWindow *)sharingService:(NSSharingService *)service
            sourceWindowForShareItems:(NSArray *)items
                  sharingContentScope:(NSSharingContentScope *)scope;
- (nullable NSView *)anchoringViewForSharingService:(NSSharingService *)service
                                     showRelativeToRect:(NSRect *)positioningRect
                                          preferredEdge:(NSRectEdge *)preferredEdge;
@end

@interface NSSharingService : NSObject
+ (NSArray<NSSharingService *> *)sharingServicesForItems:(NSArray *)items;
+ (nullable NSSharingService *)sharingServiceNamed:(NSSharingServiceName)name;
- (instancetype)initWithTitle:(NSString *)title image:(NSImage *)image alternateImage:(nullable NSImage *)alternateImage
                      handler:(void (^)(void))block;
@property (nullable, weak) id<NSSharingServiceDelegate> delegate;
@property (readonly, copy) NSString *title;
@property (readonly, strong) NSImage *image;
@property (nullable, readonly, strong) NSImage *alternateImage;
@property (copy) NSString *menuItemTitle;
@property (nullable, copy) NSArray<NSString *> *recipients;
@property (nullable, copy) NSString *subject;
@property (nullable, readonly, copy) NSString *messageBody;
@property (nullable, readonly, copy) NSURL *permanentLink;
@property (nullable, readonly, copy) NSString *accountName;
@property (nullable, readonly, copy) NSArray<NSURL *> *attachmentFileURLs;
- (BOOL)canPerformWithItems:(nullable NSArray *)items;
- (void)performWithItems:(NSArray *)items;
@end

@protocol NSSharingServicePickerDelegate <NSObject>
@optional
- (NSArray<NSSharingService *> *)sharingServicePicker:(NSSharingServicePicker *)picker
                              sharingServicesForItems:(NSArray *)items
                              proposedSharingServices:(NSArray<NSSharingService *> *)proposed;
- (nullable id<NSSharingServiceDelegate>)sharingServicePicker:(NSSharingServicePicker *)picker
                                    delegateForSharingService:(NSSharingService *)service;
- (void)sharingServicePicker:(NSSharingServicePicker *)picker didChooseSharingService:(nullable NSSharingService *)service;
@end

@interface NSSharingServicePicker : NSObject
- (instancetype)initWithItems:(NSArray *)items;
@property (nullable, weak) id<NSSharingServicePickerDelegate> delegate;
- (void)showRelativeToRect:(NSRect)rect ofView:(NSView *)view preferredEdge:(NSRectEdge)preferredEdge;
- (void)close;
/* a "Share" item whose submenu lists the services (macOS 13) */
@property (readonly, strong) NSMenuItem *standardShareMenuItem;
@end

@protocol NSSharingServicePickerToolbarItemDelegate <NSSharingServicePickerDelegate>
- (NSArray *)itemsForSharingServicePickerToolbarItem:(NSSharingServicePickerToolbarItem *)item;
@end

/* things that can be shared (macOS 13): what an app returns for the picker */
@protocol NSPreviewRepresentableActivityItem <NSObject>
@property (nonatomic, readonly) id item;
@optional
@property (nullable, nonatomic, readonly, copy) NSString *title;
@end
@interface NSPreviewRepresentingActivityItem : NSObject <NSPreviewRepresentableActivityItem>
- (instancetype)initWithItem:(id)item title:(nullable NSString *)title image:(nullable NSImage *)image
                        icon:(nullable NSImage *)icon;
@property (nonatomic, readonly) id item;
@property (nullable, nonatomic, readonly, copy) NSString *title;
@end
NS_ASSUME_NONNULL_END
__FERRY_END
