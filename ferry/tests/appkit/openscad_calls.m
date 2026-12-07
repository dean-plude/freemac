/* What OpenSCAD asks of the system (freemac 1.383), through Qt 5: a
 * window's colour depth, cursor updates from a tracking area whose owner
 * is a helper and not a view (they go to the view under the pointer, as on
 * a Mac; Qt's helper sends cursorUpdate: to itself again, without end),
 * menu items whose key equivalent is a function key with no modifier
 * (Preview is F5, Render F6), and a window that can't be key, a list of
 * completions, shown and put away without costing the key window its key. */
#import <Cocoa/Cocoa.h>

static NSMutableString *trail;

@interface Canvas : NSView
@end
@implementation Canvas
- (BOOL)acceptsFirstResponder { return YES; }
- (void)cursorUpdate:(NSEvent *)e { [trail appendString:@"view cursor; "]; }
- (void)keyDown:(NSEvent *)e { [trail appendFormat:@"view key %04x; ", [[e charactersIgnoringModifiers] characterAtIndex:0]]; }
@end

@interface Helper : NSObject
@end
@implementation Helper
- (void)mouseEntered:(NSEvent *)e { [trail appendString:@"helper entered; "]; }
- (void)mouseExited:(NSEvent *)e { [trail appendString:@"helper exited; "]; }
- (void)cursorUpdate:(NSEvent *)e { [trail appendString:@"helper cursor; "]; }
@end

@interface Actions : NSObject
@end
@implementation Actions
- (void)preview:(id)sender { [trail appendString:@"menu Preview; "]; }
@end

static void show(const char *what)
{
    printf("%s: %s\n", what, [trail length] ? [trail UTF8String] : "nothing");
    [trail setString:@""];
}
static void spin(double s) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }

static void mouse(NSWindow *w, CGFloat x, CGFloat y)
{
    [w sendEvent:[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:NSMakePoint(x, y) modifierFlags:0
                                   timestamp:0 windowNumber:[w windowNumber] context:nil eventNumber:0
                                  clickCount:0 pressure:0]];
}

static void key(NSWindow *w, unichar c)
{
    NSString *s = [NSString stringWithCharacters:&c length:1];
    NSEventModifierFlags f = c >= 0xF700 ? NSEventModifierFlagFunction : 0;
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f timestamp:0
                                  windowNumber:[w windowNumber] context:nil characters:s
                   charactersIgnoringModifiers:s isARepeat:NO keyCode:0]];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        trail = [NSMutableString string];
        NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                    styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                        defer:NO];
        printf("depth limit at first: %d, dynamic %s\n", (int)[win depthLimit], [win hasDynamicDepthLimit] ? "yes" : "no");
        [win setDynamicDepthLimit:YES];
        [win setDepthLimit:NSWindowDepthTwentyfourBitRGB];
        printf("after setting: %d bits a pixel, dynamic %s\n", (int)NSBitsPerPixelFromDepth([win depthLimit]),
               [win hasDynamicDepthLimit] ? "yes" : "no");

        Canvas *view = [[Canvas alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        [win setContentView:view];
        Helper *helper = [Helper new];
        NSTrackingArea *area = [[NSTrackingArea alloc]
            initWithRect:NSZeroRect
                 options:NSTrackingMouseEnteredAndExited | NSTrackingCursorUpdate | NSTrackingActiveAlways |
                         NSTrackingInVisibleRect
                   owner:helper userInfo:nil];
        [view addTrackingArea:area];
        [win makeKeyAndOrderFront:nil];
        spin(0.2);
        mouse(win, 400, 400);
        [trail setString:@""];
        mouse(win, 50, 50);
        show("into a view whose area a helper owns");
        mouse(win, 400, 400);
        show("out again");

        NSMenu *main = [[NSMenu alloc] initWithTitle:@""];
        NSMenuItem *top = [main addItemWithTitle:@"Design" action:NULL keyEquivalent:@""];
        NSMenu *design = [[NSMenu alloc] initWithTitle:@"Design"];
        unichar f5 = NSF5FunctionKey;
        NSMenuItem *preview = [design addItemWithTitle:@"Preview" action:@selector(preview:)
                                         keyEquivalent:[NSString stringWithCharacters:&f5 length:1]];
        [preview setKeyEquivalentModifierMask:0];
        Actions *actions = [Actions new];
        [preview setTarget:actions];
        [top setSubmenu:design];
        [NSApp setMainMenu:main];
        [win makeFirstResponder:view];
        key(win, NSF5FunctionKey);
        show("F5 with a view that takes every key focused");
        key(win, NSF6FunctionKey);
        show("F6, which no menu item has");
        key(win, 'a');
        show("a letter");

        NSWindow *list = [[NSWindow alloc] initWithContentRect:NSMakeRect(130, 150, 200, 100)
                                                     styleMask:NSWindowStyleMaskBorderless
                                                       backing:NSBackingStoreBuffered defer:NO];
        [list setLevel:NSPopUpMenuWindowLevel];
        printf("the list can be key: %s\n", [list canBecomeKeyWindow] ? "yes" : "no");
        [list orderFront:nil];
        spin(0.3);
        printf("with the list shown, the editor's window is key: %s\n", [win isKeyWindow] ? "yes" : "no");
        [list orderOut:nil];
        spin(0.3);
        printf("with it put away: %s\n", [win isKeyWindow] ? "yes" : "no");
    }
    return 0;
}
