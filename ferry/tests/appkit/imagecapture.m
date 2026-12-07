/* SPDX-License-Identifier: GPL-3.0-or-later
 * Looking for cameras and scanners, as OpenToonz's capture code does
 * (freemac 1.391): ImageCaptureCore's device browser starts, finds no
 * devices and says it has looked, and the TWAIN manager answers that it
 * has no source. */
#import <Foundation/Foundation.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
#include <TWAIN/TWAIN.h>
#include <stdio.h>

@interface Watcher : NSObject <ICDeviceBrowserDelegate>
@property BOOL done;
@end
@implementation Watcher
- (void)deviceBrowser:(ICDeviceBrowser *)b didAddDevice:(ICDevice *)d moreComing:(BOOL)more
{
    printf("a device: %s\n", d.name.UTF8String);
}
- (void)deviceBrowser:(ICDeviceBrowser *)b didRemoveDevice:(ICDevice *)d moreGoing:(BOOL)more {}
- (void)deviceBrowserDidEnumerateLocalDevices:(ICDeviceBrowser *)b
{
    printf("looked: %lu devices, browsing %s\n", (unsigned long)b.devices.count, b.browsing ? "yes" : "no");
    self.done = YES;
}
@end

int main(void)
{
    @autoreleasepool {
        ICDeviceBrowser *b = [[ICDeviceBrowser alloc] init];
        Watcher *w = [[Watcher alloc] init];
        b.delegate = w;
        b.browsedDeviceTypeMask = ICDeviceTypeMaskCamera | ICDeviceLocationTypeMaskLocal;
        printf("mask kept: %s\n", b.browsedDeviceTypeMask == (ICDeviceTypeMaskCamera | ICDeviceLocationTypeMaskLocal) ? "yes" : "no");
        [b start];
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
        while (!w.done && [until timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        [b stop];
        printf("stopped: %s\n", b.browsing ? "no" : "yes");
        printf("TWAIN: %s\n", DSM_Entry(NULL, NULL, 1, 1, 1, NULL) == TWRC_FAILURE ? "no source" : "answered");
    }
    return 0;
}
