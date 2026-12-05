/* An app that swaps NSTextField's -initWithFrame: for its own at start-up, as
 * wxWidgets does. The swap must stay on NSTextField: other controls, tables and
 * outline views made afterwards must not run the app's method. */
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

static int swapped_calls;

@implementation NSTextField (Swapped)
+ (void)load
{
    Method m1 = class_getInstanceMethod(self, @selector(initWithFrame:));
    Method m2 = class_getInstanceMethod(self, @selector(initWithFrame2:));
    method_exchangeImplementations(m1, m2);
}
- (id)initWithFrame2:(NSRect)frame
{
    swapped_calls++;
    if ((self = [self initWithFrame2:frame]))
        [self setDrawsBackground:NO];
    return self;
}
@end

/* a class with a +load and no instance methods: its +load runs too */
@interface OnlyLoad : NSObject
@end
@implementation OnlyLoad
+ (void)load { printf("+load of a class with no instance methods ran\n"); }
@end

@interface MyOutline : NSOutlineView
@end
@implementation MyOutline
- (instancetype)initWithFrame:(NSRect)frame { return [super initWithFrame:frame]; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        printf("text field: %s, swapped method ran %d time(s), draws background %d\n",
               field ? "made" : "nil", swapped_calls, [field drawsBackground]);
        NSSecureTextField *secure = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        printf("secure field: %s, swapped method ran %d time(s)\n", secure ? "made" : "nil", swapped_calls);
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)];
        NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        MyOutline *outline = [[MyOutline alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        NSSlider *slider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        printf("button %d, table %d, outline %d, slider %d; swapped method ran %d time(s)\n", button != nil,
               table != nil, outline != nil, slider != nil, swapped_calls);
        printf("frame kept: %g x %g\n", [outline frame].size.width, [outline frame].size.height);
    }
    return 0;
}
