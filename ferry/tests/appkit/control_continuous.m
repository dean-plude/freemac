/* SPDX-License-Identifier: GPL-3.0-or-later
 * Whether a control from a nib is continuous (freemac 1.447, Ferry 0.262.0).
 *
 * Nibs compiled by Xcode 9 and later keep "continuous" on the control
 * (NSControlContinuous) and leave the bit in the cell's flags clear. Ferry
 * read the cell only, so a slider from such a nib sent its action once, as
 * the mouse came up. VLC's position slider ignores that one (it acts on
 * the press and the drags, as a continuous slider's action comes with
 * each), and a click on it did nothing. */
#import <Cocoa/Cocoa.h>

static int actions;
@interface Target : NSObject
- (void)moved:(id)sender;
@end
@implementation Target
- (void)moved:(id)sender { actions++; }
@end

static NSEvent *mouse(NSEventType type, NSWindow *w, NSPoint p)
{
    return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:0 windowNumber:[w windowNumber]
                               context:nil eventNumber:0 clickCount:1 pressure:1];
}

/* A slider archived with the control's word and the cell's word given, read back. */
static NSSlider *through_an_archive(BOOL control, BOOL cell)
{
    NSSlider *s = [[NSSlider alloc] initWithFrame:NSMakeRect(20, 20, 200, 24)];
    [s setMinValue:0];
    [s setMaxValue:100];
    [s setContinuous:control];
    [[s cell] setContinuous:cell];
    NSData *d = [NSKeyedArchiver archivedDataWithRootObject:s];
    return [NSKeyedUnarchiver unarchiveObjectWithData:d];
}

static int actions_for_a_drag(NSSlider *s, NSWindow *w, Target *t)
{
    [[w contentView] addSubview:s];
    [s setTarget:t];
    [s setAction:@selector(moved:)];
    actions = 0;
    [s mouseDown:mouse(NSEventTypeLeftMouseDown, w, NSMakePoint(180, 32))];
    [s mouseDragged:mouse(NSEventTypeLeftMouseDragged, w, NSMakePoint(150, 32))];
    [s mouseDragged:mouse(NSEventTypeLeftMouseDragged, w, NSMakePoint(120, 32))];
    [s mouseUp:mouse(NSEventTypeLeftMouseUp, w, NSMakePoint(120, 32))];
    [s removeFromSuperview];
    return actions;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 240, 64)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:YES];
        Target *t = [Target new];
        NSSlider *a = through_an_archive(YES, NO);  /* as Xcode 9 and later write it */
        printf("continuous on the control only: %d, its cell: %d\n", [a isContinuous], [[a cell] isContinuous]);
        printf("  actions for a press, two drags and a release: %d\n", actions_for_a_drag(a, w, t));
        NSSlider *b = through_an_archive(NO, NO);
        printf("not continuous: %d\n", [b isContinuous]);
        printf("  actions for a press, two drags and a release: %d\n", actions_for_a_drag(b, w, t));
        NSSlider *c = [[NSSlider alloc] initWithFrame:NSMakeRect(20, 20, 200, 24)];
        printf("a slider made in code is continuous: %d\n", [c isContinuous]);
    }
    return 0;
}
