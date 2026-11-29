/* What Flutter's macOS embedder and its window_manager plugin ask of a
 * window (freemac 1.277, LocalSend):
 * - a subclass's -orderWindow:relativeTo: sees orderFront: and orderOut:,
 *   and may hide the window from there with setIsVisible: without going
 *   round again;
 * - the app's occlusion state follows its windows, and is announced;
 * - a text view keeps the content type it is given. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

@interface HidesAtLaunch : NSWindow
@property int orderings;
@property BOOL hideNext;
@end
@implementation HidesAtLaunch
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)other
{
    self.orderings++;
    [super orderWindow:place relativeTo:other];
    if (self.hideNext) {
        self.hideNext = NO;
        [self setIsVisible:NO];
    }
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        __block int announced = 0;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidChangeOcclusionStateNotification
                                                          object:NSApp
                                                           queue:nil
                                                      usingBlock:^(NSNotification *n) {
                                                        announced++;
                                                      }];
        HidesAtLaunch *w = [[HidesAtLaunch alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                            styleMask:NSWindowStyleMaskTitled
                                                              backing:NSBackingStoreBuffered
                                                                defer:NO];
        printf("app visible before: %d\n", ([NSApp occlusionState] & NSApplicationOcclusionStateVisible) != 0);
        w.hideNext = YES;
        [w orderFront:nil];
        printf("hidden from its own ordering: %d, ordered %d time(s)\n", !w.isVisible, w.orderings);
        [w setIsVisible:YES];
        printf("shown again: %d, app visible: %d\n", w.isVisible,
               ([NSApp occlusionState] & NSApplicationOcclusionStateVisible) != 0);
        [w orderOut:nil];
        printf("put away through its ordering: %d, %d time(s) in all\n", !w.isVisible, w.orderings);
        printf("app visible after: %d, changes announced: %d\n",
               ([NSApp occlusionState] & NSApplicationOcclusionStateVisible) != 0, announced >= 2);

        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        tv.contentType = NSTextContentTypePassword;
        printf("content type kept: %s\n", [tv.contentType isEqualToString:NSTextContentTypePassword] ? "yes" : "no");
    }
    return 0;
}
