/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * Cameras and scanners (freemac 1.391, Ferry 0.207.0, OpenToonz): Image
 * Capture's device browser and TWAIN's data source manager, see
 * ImageCaptureCore/ImageCaptureCore.h and TWAIN/TWAIN.h. Ferry offers no
 * devices through either: a browser that starts finds none and, as a Mac's
 * does once it has looked at what is plugged in, tells its delegate it has
 * finished; a TWAIN request fails. A camera maker's library (Canon's, in
 * OpenToonz) sets itself up through these and reports no camera, and the
 * program runs without one. Built without ARC. */
#import "AInternal.h"
#import <ImageCaptureCore/ImageCaptureCore.h>
#include <TWAIN/TWAIN.h>

NSString *const ICTransportTypeUSB = @"ICTransportTypeUSB";
NSString *const ICTransportTypeFireWire = @"ICTransportTypeFireWire";
NSString *const ICTransportTypeBluetooth = @"ICTransportTypeBluetooth";
NSString *const ICTransportTypeTCPIP = @"ICTransportTypeTCPIP";
NSString *const ICTransportTypeMassStorage = @"ICTransportTypeMassStorage";
NSString *const ICDeviceLocationDescriptionUSB = @"ICDeviceLocationDescriptionUSB";
NSString *const ICCameraDeviceCanTakePicture = @"ICCameraDeviceCanTakePicture";
NSString *const ICCameraDeviceCanTakePictureUsingShutterReleaseOnCamera = @"ICCameraDeviceCanTakePictureUsingShutterReleaseOnCamera";
NSString *const ICCameraDeviceCanDeleteOneFile = @"ICCameraDeviceCanDeleteOneFile";
NSString *const ICCameraDeviceCanDeleteAllFiles = @"ICCameraDeviceCanDeleteAllFiles";
NSString *const ICCameraDeviceCanSyncClock = @"ICCameraDeviceCanSyncClock";
NSString *const ICCameraDeviceCanReceiveFile = @"ICCameraDeviceCanReceiveFile";
NSString *const ICCameraDeviceCanAcceptPTPCommands = @"ICCameraDeviceCanAcceptPTPCommands";
NSString *const ICErrorDomain = @"com.apple.ImageCaptureCore";

/* Called once by a library that uses Image Capture before anything else;
 * there is nothing here to set up. */
int _ICInitialize(void) { return 0; }

@implementation ICDevice
@synthesize delegate = _delegate;
- (ICDeviceType)type { return ICDeviceTypeCamera; }
- (NSString *)name { return nil; }
- (NSString *)transportType { return nil; }
- (NSString *)UUIDString { return nil; }
- (NSArray *)capabilities { return @[]; }
- (BOOL)hasOpenSession { return NO; }
- (void)requestOpenSession {}
- (void)requestCloseSession {}
@end

@implementation ICCameraDevice
- (NSArray *)contents { return @[]; }
- (NSArray *)mediaFiles { return @[]; }
@end

@implementation ICDeviceBrowser {
    BOOL _browsing;
}
@synthesize delegate = _delegate, browsedDeviceTypeMask = _browsedDeviceTypeMask;

- (instancetype)init
{
    if ((self = [super init]))
        _browsedDeviceTypeMask = ICDeviceTypeMaskCamera | ICDeviceLocationTypeMaskLocal;
    return self;
}

- (BOOL)isBrowsing { return _browsing; }
- (BOOL)suspended { return NO; }
- (NSArray *)devices { return @[]; }

- (void)start
{
    if (_browsing)
        return;
    _browsing = YES;
    /* the look at what is attached ends at once, with nothing found; told
     * from the run loop, as a delegate expects, never inside -start */
    [self retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        id d = _delegate;
        if (_browsing && [d respondsToSelector:@selector(deviceBrowserDidEnumerateLocalDevices:)])
            [d deviceBrowserDidEnumerateLocalDevices:self];
        [self release];
    });
}

- (void)stop { _browsing = NO; }
@end

TW_UINT16 DSM_Entry(pTW_IDENTITY origin, pTW_IDENTITY dest, TW_UINT32 dg, TW_UINT16 dat, TW_UINT16 msg, TW_MEMREF data)
{
    (void)origin, (void)dest, (void)dg, (void)dat, (void)msg, (void)data;
    return TWRC_FAILURE;
}
