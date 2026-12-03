/* A Swift subclass of a cell that writes its own init() has no
 * init(textCell:): Swift answers initTextCell: with a trap. NSCell's other
 * initializers are designated on a Mac too, so they set the cell up
 * without that trap (MonitorControl's slider cell, freemac 1.306). The
 * test marks a class as Swift's the way Swift's compiler does, in the low
 * bits of its data word. */
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

static id trap(id self, SEL _cmd, NSString *s)
{
    printf("trap: unimplemented initializer\n");
    exit(1);
}

static Class swift_subclass(Class base, const char *name)
{
    Class c = objc_allocateClassPair(base, name, 0);
    class_addMethod(c, @selector(initTextCell:), (IMP)trap, "@@:@");
    objc_registerClassPair(c);
    ((uintptr_t *)(void *)c)[4] |= 2;
    return c;
}

int main(void)
{
    @autoreleasepool {
        Class slider = swift_subclass([NSSliderCell class], "MCSliderCell");
        NSSliderCell *cell = [[slider alloc] init];
        printf("slider: %s, max %g, enabled %d\n", class_getName([cell class]), [cell maxValue], [cell isEnabled]);
        NSSliderCell *copy = [cell copy];
        printf("copy: %s\n", class_getName([copy class]));
        Class button = swift_subclass([NSButtonCell class], "MyButtonCell");
        NSButtonCell *b = [[button alloc] initImageCell:nil];
        printf("button: %s, enabled %d\n", class_getName([b class]), [b isEnabled]);
        NSDatePickerCell *d = [[swift_subclass([NSDatePickerCell class], "MyDateCell") alloc] init];
        printf("date: %s, has date %d\n", class_getName([d class]), [d dateValue] != nil);
    }
    return 0;
}
