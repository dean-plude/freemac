/* What Java's AWT (OpenJDK 21, as Freeplane 1.13 bundles it) asks of AppKit
 * as it starts (freemac 1.396):
 * - blocks queued on the main run loop, one of which runs a loop of its own
 *   (AWT sends [NSApp run] from one): the blocks after it run inside that
 *   inner loop, not after it;
 * - [NSApp run] sent again while the app runs is a loop of its own, which a
 *   stop: ends; the app is then no longer running, and the first run
 *   returns after the block it was in (until freemac 1.445 Ferry returned
 *   from the second at once, which a Mac doesn't, and Qt's event loops
 *   spun: see nested_run.m);
 * - the font names from the font list are the same strings CoreText gives
 *   back for a font's PostScript name, so a name kept only by an earlier
 *   list still works when the font is looked up again;
 * - NSCursor answers the cursor names AWT asks for (its wait cursor among
 *   them) before it shows one. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Warc-performSelector-leaks"

static BOOL second_ran, inner_saw_second;
static int order;

static void stop_run(void)
{
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
                                   modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0
                                           data1:0 data2:0]
             atStart:NO];
}

@interface Delegate : NSObject <NSApplicationDelegate>
@end
@implementation Delegate
- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    /* AWT's start: a block that sends run again, then more blocks */
    [[NSRunLoop mainRunLoop] performBlock:^{
        [NSApp run];
        printf("the inner run ended at its stop, the app still running: %d\n", [NSApp isRunning]);
        order = order * 10 + 1;
        stop_run();
    }];
    [[NSRunLoop mainRunLoop] performBlock:^{
        order = order * 10 + 2;
        stop_run();
    }];
}
@end

static void nested_loop(void)
{
    /* a block that waits in a loop of its own for a block queued after it */
    [[NSRunLoop mainRunLoop] performBlock:^{
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!second_ran && [limit timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        inner_saw_second = second_ran;
    }];
    [[NSRunLoop mainRunLoop] performBlock:^{ second_ran = YES; }];
    [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    printf("inner loop ran the block queued after it: %d\n", inner_saw_second);
}

static void font_names(void)
{
    NSMutableDictionary *table = [[NSMutableDictionary alloc] init];
    NSString *kept = nil;
    @autoreleasepool {
        NSArray *names = [[NSFontManager sharedFontManager] availableFonts];
        for (NSString *n in names)
            [table setObject:@"listed" forKey:n];
        CTFontRef f = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
        CFStringRef ps = CTFontCopyPostScriptName(f);
        id key = [table objectForKey:(__bridge id)ps] ? [[table allKeys] objectAtIndex:
                                                          [[table allKeys] indexOfObject:(__bridge id)ps]] : nil;
        printf("interface font listed: %d\n", key != nil);
        printf("list and CoreText give one string: %d\n", key == (__bridge id)ps);
        kept = (__bridge id)ps;
        CFRelease(ps);
        CFRelease(f);
    }
    @autoreleasepool {
        CTFontRef again = CTFontCreateWithName((__bridge CFStringRef)kept, 12, NULL);
        CFStringRef ps = CTFontCopyPostScriptName(again);
        printf("looked up again by that name: %d\n", [(__bridge NSString *)ps isEqualToString:kept]);
        CFRelease(ps);
        CFRelease(again);
    }
}

static void cursors(void)
{
    const char *names[] = {"arrowCursor", "IBeamCursor", "crosshairCursor", "pointingHandCursor",
                           "resizeUpDownCursor", "resizeLeftRightCursor", "javaBusyButClickableCursor",
                           "javaMoveCursor", "javaResizeNECursor", "javaResizeNWCursor", "javaResizeSECursor",
                           "javaResizeSWCursor", "_genericDragCursor", "dragCopyCursor", "dragLinkCursor",
                           "operationNotAllowedCursor"};
    int answered = 0, all = sizeof names / sizeof *names;
    for (int i = 0; i < all; i++) {
        SEL s = sel_registerName(names[i]);
        if ([NSCursor respondsToSelector:s] && [[NSCursor class] performSelector:s])
            answered++;
        else
            printf("missing cursor %s\n", names[i]);
    }
    printf("cursors AWT asks for: %d of %d\n", answered, all);
    SEL bg = sel_registerName("javaSetAllowsCursorSetInBackground:");
    NSMethodSignature *sig = [[NSCursor class] methodSignatureForSelector:bg];
    printf("background cursor switch takes one argument: %d\n", sig && [sig numberOfArguments] == 3);
}

int main(void)
{
    @autoreleasepool {
        nested_loop();
        font_names();
        cursors();
        [NSApplication sharedApplication];
        Delegate *d = [[Delegate alloc] init];
        [NSApp setDelegate:d];
        [NSApp run];
        printf("blocks ran in order: %d\n", order);
    }
    return 0;
}
