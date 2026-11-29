/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * ExceptionHandling (freemac 1.NEXT), written from Apple's public
 * documentation of NSExceptionHandler. Ferry keeps the masks and the
 * delegate a program sets, and logs or hangs on nothing more. */
#import <Foundation/Foundation.h>

enum {
    NSLogUncaughtExceptionMask = 1 << 0,
    NSHandleUncaughtExceptionMask = 1 << 1,
    NSLogUncaughtSystemExceptionMask = 1 << 2,
    NSHandleUncaughtSystemExceptionMask = 1 << 3,
    NSLogUncaughtRuntimeErrorMask = 1 << 4,
    NSHandleUncaughtRuntimeErrorMask = 1 << 5,
    NSLogTopLevelExceptionMask = 1 << 6,
    NSHandleTopLevelExceptionMask = 1 << 7,
    NSLogOtherExceptionMask = 1 << 8,
    NSHandleOtherExceptionMask = 1 << 9,
    NSLogAndHandleEveryExceptionMask = 0x3ff,
    NSHangOnUncaughtExceptionMask = 1 << 0,
    NSHangOnUncaughtSystemExceptionMask = 1 << 1,
    NSHangOnUncaughtRuntimeErrorMask = 1 << 2,
    NSHangOnTopLevelExceptionMask = 1 << 3,
    NSHangOnOtherExceptionMask = 1 << 4,
    NSHangOnEveryExceptionMask = 0x1f,
};

FOUNDATION_EXPORT NSString *const NSUncaughtSystemExceptionException;
FOUNDATION_EXPORT NSString *const NSUncaughtRuntimeErrorException;

@interface NSExceptionHandler : NSObject
+ (NSExceptionHandler *)defaultExceptionHandler;
- (void)setExceptionHandlingMask:(NSUInteger)mask;
- (NSUInteger)exceptionHandlingMask;
- (void)setExceptionHangingMask:(NSUInteger)mask;
- (NSUInteger)exceptionHangingMask;
- (void)setDelegate:(id)delegate;
- (id)delegate;
@end
