/* A label shows the runs of an attributed value (a bold word in TextMate's
 * Find All results), and Escape in a panel's text field closes the panel
 * when no button takes it (TextMate's Find window), freemac 1.404. */
#import <Cocoa/Cocoa.h>

static long ink(NSView *v)
{
    NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect:[v bounds]];
    [v cacheDisplayInRect:[v bounds] toBitmapImageRep:r];
    long t = 0;
    for (int y = 0; y < [r pixelsHigh]; y++)
        for (int x = 0; x < [r pixelsWide]; x++) {
            NSColor *c = [r colorAtX:x y:y];
            t += (long)((1 - [c brightnessComponent]) * [c alphaComponent] * 100);
        }
    return t;
}

static NSTextField *label(NSAttributedString *s)
{
    NSTextField *f = [NSTextField labelWithString:@""];
    [f setFrame:NSMakeRect(0, 0, 160, 16)];
    [f setAttributedStringValue:s];
    return f;
}

@interface Controller : NSWindowController
@property int cancelled;
@end
@implementation Controller
- (void)cancelOperation:(id)sender { self.cancelled++; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFont *small = [NSFont systemFontOfSize:11];
        NSMutableAttributedString *plain =
            [[NSMutableAttributedString alloc] initWithString:@"int count = 0;"
                                                   attributes:@{NSFontAttributeName : small}];
        NSMutableAttributedString *bold = [plain mutableCopy];
        [bold addAttribute:NSFontAttributeName value:[NSFont boldSystemFontOfSize:11] range:NSMakeRange(4, 5)];
        long p = ink(label(plain)), b = ink(label(bold));
        printf("the bold word is drawn bold: %d\n", b > p);

        NSTextField *big = label(plain);
        [big setFont:[NSFont systemFontOfSize:20]];
        NSTextField *big20 = [NSTextField labelWithString:@"int count = 0;"];
        [big20 setFrame:NSMakeRect(0, 0, 160, 16)];
        [big20 setFont:[NSFont systemFontOfSize:20]];
        printf("the value's own font wins over the field's: %d\n", ink(big) * 3 < ink(big20) * 2);

        NSMutableAttributedString *red = [[NSMutableAttributedString alloc] initWithString:@"red"];
        [red addAttribute:NSForegroundColorAttributeName value:[NSColor redColor] range:NSMakeRange(0, 3)];
        NSTextField *rf = label(red);
        NSBitmapImageRep *r = [rf bitmapImageRepForCachingDisplayInRect:[rf bounds]];
        [rf cacheDisplayInRect:[rf bounds] toBitmapImageRep:r];
        int reddish = 0;
        for (int y = 0; y < [r pixelsHigh]; y++)
            for (int x = 0; x < [r pixelsWide]; x++) {
                NSColor *c = [[r colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
                if ([c alphaComponent] > 0.5 && [c redComponent] > 0.6 && [c greenComponent] < 0.4)
                    reddish++;
            }
        printf("a coloured run keeps its colour: %d\n", reddish > 0);

        NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 300, 100)
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                      backing:NSBackingStoreBuffered
                                                        defer:YES];
        [panel setReleasedWhenClosed:NO];
        NSTextField *field = [NSTextField textFieldWithString:@"count"];
        [[panel contentView] addSubview:field];
        [panel orderFront:nil];
        [field cancelOperation:nil];
        printf("Escape closes the panel: %d\n", ![panel isVisible]);

        NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 100)
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                      backing:NSBackingStoreBuffered
                                                        defer:YES];
        Controller *c = [[Controller alloc] initWithWindow:win];
        NSTextField *f2 = [NSTextField textFieldWithString:@"x"];
        [[win contentView] addSubview:f2];
        [win orderFront:nil];
        [f2 cancelOperation:nil];
        printf("Escape reaches the window controller: %d, window stays: %d\n", c.cancelled, [win isVisible]);
    }
    return 0;
}
