/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * Image Capture's devices (freemac 1.391, OpenToonz): a browser for the
 * cameras and scanners attached to the computer. Ferry has none to offer,
 * so a browser that starts finds no devices and says it has looked, and the
 * program carries on without a camera. Written for Ferry from what a
 * program asks of these calls. */
#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, ICDeviceTypeMask) {
    ICDeviceTypeMaskCamera = 0x00000001,
    ICDeviceTypeMaskScanner = 0x00000002,
};

typedef NS_OPTIONS(NSUInteger, ICDeviceLocationTypeMask) {
    ICDeviceLocationTypeMaskLocal = 0x00000100,
    ICDeviceLocationTypeMaskShared = 0x00000200,
    ICDeviceLocationTypeMaskBonjour = 0x00000400,
    ICDeviceLocationTypeMaskBluetooth = 0x00000800,
    ICDeviceLocationTypeMaskRemote = 0x0000FE00,
};

typedef NS_ENUM(NSUInteger, ICDeviceType) {
    ICDeviceTypeCamera = 0x00000001,
    ICDeviceTypeScanner = 0x00000002,
};

/* how a device is attached, and what a camera can do */
extern NSString *const ICTransportTypeUSB;
extern NSString *const ICTransportTypeFireWire;
extern NSString *const ICTransportTypeBluetooth;
extern NSString *const ICTransportTypeTCPIP;
extern NSString *const ICTransportTypeMassStorage;
extern NSString *const ICDeviceLocationDescriptionUSB;
extern NSString *const ICCameraDeviceCanTakePicture;
extern NSString *const ICCameraDeviceCanTakePictureUsingShutterReleaseOnCamera;
extern NSString *const ICCameraDeviceCanDeleteOneFile;
extern NSString *const ICCameraDeviceCanDeleteAllFiles;
extern NSString *const ICCameraDeviceCanSyncClock;
extern NSString *const ICCameraDeviceCanReceiveFile;
extern NSString *const ICCameraDeviceCanAcceptPTPCommands;
extern NSString *const ICErrorDomain;

@class ICDeviceBrowser;

@interface ICDevice : NSObject
@property (readonly) ICDeviceType type;
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSString *transportType;
@property (readonly, copy) NSString *UUIDString;
@property (readonly, copy) NSArray<NSString *> *capabilities;
@property (readonly) BOOL hasOpenSession;
@property (assign) id delegate;
- (void)requestOpenSession;
- (void)requestCloseSession;
@end

@interface ICCameraDevice : ICDevice
@property (readonly) NSArray *contents;
@property (readonly) NSArray *mediaFiles;
@end

@protocol ICDeviceBrowserDelegate <NSObject>
- (void)deviceBrowser:(ICDeviceBrowser *)browser didAddDevice:(ICDevice *)device moreComing:(BOOL)moreComing;
- (void)deviceBrowser:(ICDeviceBrowser *)browser didRemoveDevice:(ICDevice *)device moreGoing:(BOOL)moreGoing;
@optional
- (void)deviceBrowserDidEnumerateLocalDevices:(ICDeviceBrowser *)browser;
@end

@interface ICDeviceBrowser : NSObject
@property (assign) id<ICDeviceBrowserDelegate> delegate;
@property (readonly, getter=isBrowsing) BOOL browsing;
@property ICDeviceTypeMask browsedDeviceTypeMask;
@property (readonly) NSArray<ICDevice *> *devices;
@property (readonly) BOOL suspended;
- (void)start;
- (void)stop;
@end
