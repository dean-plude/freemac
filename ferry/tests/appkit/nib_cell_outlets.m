/* SPDX-License-Identifier: GPL-3.0-or-later
 * A control read from a nib keeps the cell the nib gave it, and a program
 * that holds that cell by an outlet sets the control through it: its text,
 * state and value (freemac 1.306: MonitorControl names its displays through
 * their text fields' cells). */
#import <Cocoa/Cocoa.h>

static id round_trip(id object)
{
    NSData *d = [NSKeyedArchiver archivedDataWithRootObject:object requiringSecureCoding:NO error:NULL];
    NSKeyedUnarchiver *un = [[NSKeyedUnarchiver alloc] initForReadingFromData:d error:NULL];
    un.requiresSecureCoding = NO;
    return [un decodeObjectForKey:NSKeyedArchiveRootObjectKey];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextField *field = [NSTextField labelWithString:@"placeholder"];
        [field setCell:[[NSTextFieldCell alloc] initTextCell:@"placeholder"]];
        NSTextField *f = round_trip(field);
        [[f cell] setStringValue:@"Built-in Display"];
        printf("field: %s\n", [[f stringValue] UTF8String]);

        NSButton *check = [NSButton checkboxWithTitle:@"Enable" target:nil action:nil];
        [check setCell:[[NSButtonCell alloc] initTextCell:@"Enable"]];
        [[check cell] setButtonType:NSButtonTypeSwitch];
        NSButton *b = round_trip(check);
        [[b cell] setState:NSControlStateValueOn];
        printf("check box on: %d\n", (int)[b state]);
        [b setState:NSControlStateValueOff];
        printf("its cell hears the button: %d\n", (int)[[b cell] state]);

        NSSlider *slider = [NSSlider sliderWithValue:0 minValue:0 maxValue:100 target:nil action:nil];
        [slider setCell:[[NSSliderCell alloc] init]];
        NSSlider *s = round_trip(slider);
        [s setMaxValue:100];
        [[s cell] setDoubleValue:40];
        printf("slider: %g of %g\n", [s doubleValue], [s maxValue]);

        /* a control made in code keeps its own cell as before */
        NSTextField *plain = [NSTextField labelWithString:@"one"];
        [plain setStringValue:@"two"];
        printf("plain field: %s, its cell %s\n", [[plain stringValue] UTF8String], [[[plain cell] stringValue] UTF8String]);
    }
    return 0;
}
