/* SPDX-License-Identifier: GPL-3.0-or-later
 * Controls drawn the way Qt 6's Mac style draws a native-looking app's
 * widgets (qBittorrent): into Qt's own flipped context, through cells,
 * though the view passed is not flipped. A check box's tick points up on
 * the screen, a pop-up button's bezel has its coloured arrow box, an
 * editable combo box has a button and lends its button's cell under the
 * private key "_buttonCell", and the default push button is filled with
 * the accent colour so its white title shows. The application checks its
 * own menu items, as Qt's menu loader asks it to. */
#import <Cocoa/Cocoa.h>

enum { W = 60, H = 24 };

static NSBitmapImageRep *canvas(void)
{
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:W pixelsHigh:H bitsPerSample:8
                                              samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                               colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
}

/* clear, white, grey or coloured; x and y from the picture's top left */
static const char *kind(NSBitmapImageRep *rep, int x, int y)
{
    CGFloat r, g, b, a;
    [[[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]] getRed:&r green:&g blue:&b alpha:&a];
    if (a < 0.05)
        return "clear";
    CGFloat hi = fmax(r, fmax(g, b)), lo = fmin(r, fmin(g, b));
    if (hi - lo > 0.2)
        return "coloured";
    return hi > 0.95 ? "white" : "grey";
}

/* draws into a context flipped as Qt's is: y goes down from the top */
static NSBitmapImageRep *draw_flipped(void (^d)(NSRect r))
{
    NSBitmapImageRep *rep = canvas();
    NSGraphicsContext *plain = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    CGContextRef cg = [plain CGContext];
    CGContextTranslateCTM(cg, 0, H);
    CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    d(NSMakeRect(0, 0, W, H));
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

/* the topmost and bottommost rows with white in columns x0..x1 */
static void white_rows(NSBitmapImageRep *rep, int x0, int x1, int y0, int y1, int *top, int *bottom)
{
    *top = -1, *bottom = -1;
    for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++)
            if (!strcmp(kind(rep, x, y), "white")) {
                if (*top < 0)
                    *top = y;
                *bottom = y;
            }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* a check box, 14 points square, at the left of a 20-point frame */
        NSButton *check = [[NSButton alloc] init];
        [check setButtonType:NSButtonTypeSwitch];
        check.title = @"";
        check.alignment = NSTextAlignmentLeft;
        check.state = NSControlStateValueOn;
        printf("the button is not flipped: %s\n", [check isFlipped] ? "no" : "yes");
        NSBitmapImageRep *ticked = draw_flipped(^(NSRect r) {
            [check.cell drawInteriorWithFrame:NSMakeRect(0, 2, 20, 20) inView:check];
        });
        /* the tick's long arm rises to the right: at its right end the white
         * is high in the box, at its left end (the short arm) lower down */
        int ltop, lbottom, rtop, rbottom;
        white_rows(ticked, 4, 6, 5, 18, &ltop, &lbottom);
        white_rows(ticked, 11, 13, 5, 18, &rtop, &rbottom);
        printf("check box ticked: %s\n", kind(ticked, 3, 6));
        printf("the tick's right end is above its left end on the screen: %s\n",
               rtop >= 0 && ltop >= 0 && rtop < ltop ? "yes" : "no");

        /* a pop-up button's bezel: white, with the coloured arrow box at the right */
        NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, W, H) pullsDown:NO];
        [popUp addItemsWithTitles:@[ @"System", @"Fusion" ]];
        NSBitmapImageRep *pb = draw_flipped(^(NSRect r) { [popUp.cell drawBezelWithFrame:r inView:popUp]; });
        printf("pop-up bezel: left %s, arrow box %s\n", kind(pb, 12, 12), kind(pb, W - 8, 7));
        /* the arrows in the box are white: one above the middle, one below */
        int atop, abottom;
        white_rows(pb, W - 12, W - 8, 4, 20, &atop, &abottom);
        printf("pop-up arrows above and below the middle: %s\n", atop >= 0 && atop < 11 && abottom > 13 ? "yes" : "no");

        /* an editable combo box */
        NSComboBox *combo = [[NSComboBox alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
        NSButtonCell *button = [combo.cell valueForKey:@"_buttonCell"];
        printf("the combo box's cell lends its button's cell: %s\n",
               [button isKindOfClass:[NSButtonCell class]] ? "yes" : "no");
        printf("the same one each time: %s\n", [combo.cell valueForKey:@"_buttonCell"] == button ? "yes" : "no");
        NSBitmapImageRep *cb = draw_flipped(^(NSRect r) { [combo.cell drawWithFrame:r inView:combo]; });
        printf("combo box: field %s, button %s\n", kind(cb, 10, 12), kind(cb, W - 13, 7));
        /* the button's chevron points down: grey lower at its ends than its tip */
        int g_end = -1, g_mid = -1;
        for (int y = 4; y < 20; y++) {
            if (g_end < 0 && !strcmp(kind(cb, W - 12, y), "grey"))
                g_end = y;
            if (g_mid < 0 && !strcmp(kind(cb, W - 9, y), "grey"))
                g_mid = y;
        }
        printf("the combo box's chevron points down: %s\n", g_end >= 0 && g_mid > g_end ? "yes" : "no");
        button.highlighted = YES;
        NSBitmapImageRep *pressed = draw_flipped(^(NSRect r) { [combo.cell drawWithFrame:r inView:combo]; });
        printf("pressed, the button darkens: %s\n", !strcmp(kind(pressed, W - 13, 7), "grey") ? "yes" : "no");

        /* push buttons: a plain one white, the default one (Return) coloured */
        NSButton *push = [[NSButton alloc] init];
        push.title = @"Cancel";
        NSBitmapImageRep *plain = draw_flipped(^(NSRect r) { [push.cell drawBezelWithFrame:r inView:push]; });
        NSButton *ok = [[NSButton alloc] init];
        ok.title = @"OK";
        ok.keyEquivalent = @"\r";
        NSBitmapImageRep *def = draw_flipped(^(NSRect r) { [ok.cell drawBezelWithFrame:r inView:ok]; });
        printf("push button: %s, default button: %s\n", kind(plain, W / 2, H / 2), kind(def, W / 2, H / 2));
        /* Qt 5.15.12 draws every push button with one shared NSButton,
         * marking the default with Return and clearing it for the next */
        NSButton *shared = [[NSButton alloc] init];
        shared.buttonType = NSButtonTypeMomentaryPushIn;
        shared.bezelStyle = NSBezelStyleRounded;
        const char *seq[4];
        for (int i = 0; i < 4; i++) {
            BOOL isDefault = i == 1, pressed = i == 2;
            [shared highlight:pressed];
            shared.keyEquivalent = isDefault ? @"\r" : @"";
            NSBitmapImageRep *rep = draw_flipped(^(NSRect r) { [shared.cell drawBezelWithFrame:r inView:shared]; });
            [shared highlight:NO];
            seq[i] = kind(rep, W / 2, H / 2);
        }
        printf("one shared button: plain %s, default %s, pressed %s, plain again %s\n", seq[0], seq[1], seq[2], seq[3]);
        /* a selected tab drawn with it first leaves it push on/off and on */
        shared.buttonType = NSButtonTypePushOnPushOff;
        shared.state = NSControlStateValueOn;
        NSBitmapImageRep *tab = draw_flipped(^(NSRect r) { [shared.cell drawBezelWithFrame:r inView:shared]; });
        shared.keyEquivalent = @"";
        NSBitmapImageRep *after = draw_flipped(^(NSRect r) { [shared.cell drawBezelWithFrame:r inView:shared]; });
        printf("selected tab %s, then a plain push button %s\n", kind(tab, W / 2, H / 2), kind(after, W / 2, H / 2));

        /* Qt's menu loader asks the application itself about Hide */
        NSMenuItem *hide = [[NSMenuItem alloc] initWithTitle:@"Hide" action:@selector(hide:) keyEquivalent:@"h"];
        printf("the application checks its own menu items: %s\n",
               [NSApp respondsToSelector:@selector(validateMenuItem:)] && [NSApp validateMenuItem:hide] ? "yes" : "no");
    }
    return 0;
}
