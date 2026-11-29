/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * ExceptionHandling's one class (freemac 1.NEXT): see
 * ExceptionHandling/NSExceptionHandler.h. Java's runtime on a Mac links the
 * framework and sets its masks; nothing here acts on them yet. */
#import <Foundation/Foundation.h>
#import <ExceptionHandling/NSExceptionHandler.h>

NSString *const NSUncaughtSystemExceptionException = @"NSUncaughtSystemExceptionException";
NSString *const NSUncaughtRuntimeErrorException = @"NSUncaughtRuntimeErrorException";

@implementation NSExceptionHandler {
    NSUInteger _handling, _hanging;
    id _delegate;   /* not retained, as on a Mac */
}

+ (NSExceptionHandler *)defaultExceptionHandler
{
    static NSExceptionHandler *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[NSExceptionHandler alloc] init]; });
    return shared;
}

- (void)setExceptionHandlingMask:(NSUInteger)mask { _handling = mask; }
- (NSUInteger)exceptionHandlingMask { return _handling; }
- (void)setExceptionHangingMask:(NSUInteger)mask { _hanging = mask; }
- (NSUInteger)exceptionHangingMask { return _hanging; }
- (void)setDelegate:(id)delegate { _delegate = delegate; }
- (id)delegate { return _delegate; }
@end
