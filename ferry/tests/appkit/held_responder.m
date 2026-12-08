/* SPDX-License-Identifier: GPL-3.0-or-later
 * The responder a key event goes to is held while it handles the event
 * (freemac 1.392, Sigil): a view whose keyDown: takes it out of its window,
 * as Return in Qt's file dialog closed the dialog and dropped its view in
 * an autorelease pool drained inside that keyDown:, lives until it
 * returns, and goes after. The same for keyUp: and flagsChanged:. Built
 * without ARC, to drop the last hold on the view by hand. */
#import <Cocoa/Cocoa.h>

static int inside, freedInside, freed;

@interface KeyView : NSView
@end
@implementation KeyView
- (BOOL)acceptsFirstResponder { return YES; }
- (void)leave
{
    inside = 1;
    @autoreleasepool {
        NSView *other = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
        [[self window] setContentView:other];
    }
    inside = 0;
}
- (void)keyDown:(NSEvent *)e { [self leave]; }
- (void)keyUp:(NSEvent *)e { [self leave]; }
- (void)flagsChanged:(NSEvent *)e { [self leave]; }
- (void)dealloc
{
    freed++;
    if (inside)
        freedInside++;
    [super dealloc];
}
@end

static void try(NSWindow *w, NSEventType type, const char *what)
{
    KeyView *v = [[KeyView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    [w setContentView:v];
    [w makeFirstResponder:v];
    [v release];    /* the window holds it now */
    int before = freed;
    NSEvent *e = type == NSEventTypeFlagsChanged
                     ? [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:NSEventModifierFlagShift
                                       timestamp:0 windowNumber:[w windowNumber] context:nil characters:@""
                             charactersIgnoringModifiers:@"" isARepeat:NO keyCode:56]
                     : [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:[w windowNumber] context:nil characters:@"\r"
                             charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36];
    @autoreleasepool {
        [w sendEvent:e];
    }
    printf("%s: gone while handling it %d, gone after %d\n", what, freedInside, freed - before);
    freedInside = 0;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:YES];
        try(w, NSEventTypeKeyDown, "key down");
        try(w, NSEventTypeKeyUp, "key up");
        try(w, NSEventTypeFlagsChanged, "flags changed");
        [w release];
    }
    return 0;
}
