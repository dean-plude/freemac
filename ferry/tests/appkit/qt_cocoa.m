/* SPDX-License-Identifier: GPL-3.0-or-later
 * Two things Qt 5's Mac support counts on, with no display (freemac 1.344,
 * Ferry 0.162.0). A window ordered front with no first responder chosen
 * starts at the first view in its content that takes one, as a Mac's does:
 * Qt never makes its own view first responder, and mGBA's keys went to the
 * window and no further. And a slider made in code has a cell, holding
 * what the slider holds, which draws the bar and the knob into the current
 * graphics context: Qt's Mac style draws every QSlider that way. */
#import <Cocoa/Cocoa.h>

@interface Taker : NSView
@end
@implementation Taker
- (BOOL)acceptsFirstResponder { return YES; }
@end

static NSString *who(NSWindow *w, NSDictionary *names)
{
    id r = [w firstResponder];
    return r == w ? @"the window" : names[[NSValue valueWithNonretainedObject:r]] ?: @"something else";
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* a window whose only view takes the first responder, as Qt's */
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        Taker *qt = [[Taker alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        [w setContentView:qt];
        NSDictionary *names = @{[NSValue valueWithNonretainedObject:qt] : @"its view"};
        printf("before it is shown: %s\n", [who(w, names) UTF8String]);
        [w makeKeyAndOrderFront:nil];
        printf("shown: %s\n", [who(w, names) UTF8String]);

        /* reading order picks the top one, and initialFirstResponder wins */
        NSWindow *w2 = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        Taker *top = [[Taker alloc] initWithFrame:NSMakeRect(10, 150, 100, 30)];
        Taker *bottom = [[Taker alloc] initWithFrame:NSMakeRect(10, 10, 100, 30)];
        [box addSubview:bottom];
        [box addSubview:top];
        [w2 setContentView:box];
        NSDictionary *names2 = @{[NSValue valueWithNonretainedObject:top] : @"the top view",
                                 [NSValue valueWithNonretainedObject:bottom] : @"the bottom view"};
        [w2 orderFront:nil];
        printf("two views: %s\n", [who(w2, names2) UTF8String]);
        [w2 orderOut:nil];
        [w2 makeFirstResponder:nil];
        [w2 setInitialFirstResponder:bottom];
        [w2 orderFront:nil];
        printf("with an initial first responder: %s\n", [who(w2, names2) UTF8String]);

        /* a window with nothing that takes it keeps it itself */
        NSWindow *w3 = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        [w3 orderFront:nil];
        printf("nothing to take it: %s\n", [who(w3, @{}) UTF8String]);
        /* and one the program set before showing it is kept */
        NSWindow *w4 = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        NSView *box4 = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        Taker *a = [[Taker alloc] initWithFrame:NSMakeRect(10, 150, 100, 30)];
        Taker *b = [[Taker alloc] initWithFrame:NSMakeRect(10, 10, 100, 30)];
        [box4 addSubview:a];
        [box4 addSubview:b];
        [w4 setContentView:box4];
        [w4 makeFirstResponder:b];
        [w4 orderFront:nil];
        printf("chosen before: %s\n",
               [who(w4, @{[NSValue valueWithNonretainedObject:a] : @"the top view",
                          [NSValue valueWithNonretainedObject:b] : @"the chosen view"}) UTF8String]);

        /* a slider made in code, drawn through its cell as Qt does */
        NSSlider *s = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 128, 22)];
        [s setMinValue:0];
        [s setMaxValue:256];
        [s setDoubleValue:64];
        NSSliderCell *cell = [s cell];
        printf("cell: %s, min %g max %g value %g\n", [NSStringFromClass([cell class]) UTF8String], [cell minValue],
               [cell maxValue], [cell doubleValue]);
        [s setDoubleValue:192];
        cell = [s cell];
        printf("value moved: %g\n", [cell doubleValue]);
        NSRect bar = [cell barRectFlipped:YES], knob = [cell knobRectFlipped:YES];
        printf("bar inside the slider: %s, knob three quarters along: %s\n",
               NSContainsRect([s bounds], bar) && bar.size.width > 64 ? "yes" : "no",
               fabs(NSMidX(knob) - (NSMinX(bar) + bar.size.width * 0.75)) < 2 ? "yes" : "no");

        int width = 128, height = 22;
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef g = CGBitmapContextCreate(NULL, width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:g flipped:YES]];
        [cell drawBarInside:bar flipped:YES];
        [cell drawKnob];
        [NSGraphicsContext restoreGraphicsState];
        const unsigned char *px = CGBitmapContextGetData(g);
        int coloured = 0, white = 0;
        for (int i = 0; i < width * height; i++) {
            const unsigned char *p = px + i * 4;
            if (p[3] > 200 && p[2] > p[0] + 60)
                coloured++;
            if (p[3] > 200 && p[0] > 240 && p[1] > 240 && p[2] > 240)
                white++;
        }
        printf("drawn: accent-filled bar %s, white knob %s\n", coloured > 50 ? "yes" : "no", white > 100 ? "yes" : "no");
        CGContextRelease(g);
        CGColorSpaceRelease(space);

        /* a slider's own cell, set by the program, is left as it is */
        NSSlider *own = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 128, 22)];
        NSSliderCell *mine = [[NSSliderCell alloc] init];
        [mine setMaxValue:10];
        [own setCell:mine];
        printf("the program's own cell: %s\n", [own cell] == mine ? "kept" : "replaced");
    }
    return 0;
}
