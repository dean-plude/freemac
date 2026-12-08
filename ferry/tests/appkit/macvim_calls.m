/* SPDX-License-Identifier: GPL-3.0-or-later
 * What MacVim asks of AppKit (freemac 1.397), with no display:
 *  - an image drawn by a handler that tints a shape it drew with
 *    SourceAtop tints the shape only (its tab close and + buttons drew as
 *    black squares, the fill reaching the page under the image);
 *  - a window controller whose nib connects no window still hears
 *    windowDidLoad, once, and may make its own window there (MacVim's
 *    settings controller makes its own panel; Ferry showed nothing);
 *  - a nib may connect an NSMatrix's delegate;
 *  - Show Fonts sent to no one reaches the font manager (":set guifont=*").
 * The nib is written here with the keyed archiver, laid out the way compiled
 * nibs are described publicly. */
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <stdio.h>

/* ---- the tinted image -------------------------------------------------------------- */

static NSString *picture(NSImage *img)
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:15 pixelsHigh:15
                                                                  bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                       isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                    bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [[NSColor whiteColor] set];
    NSRectFill(NSMakeRect(0, 0, 15, 15));
    [img drawInRect:NSMakeRect(0, 0, 15, 15)];
    [NSGraphicsContext restoreGraphicsState];
    NSMutableString *s = [NSMutableString string];
    for (int y = 0; y < 15; y++)
        for (int x = 0; x < 15; x++) {
            NSUInteger p[4];
            [rep getPixel:p atX:x y:y];
            /* red where tinted, white where untouched */
            [s appendString:(p[0] > 200 && p[1] < 120) ? @"r" : (p[1] > 235 ? @"." : @"?")];
        }
    return s;
}
static NSUInteger count(NSString *s, unichar c)
{
    NSUInteger n = 0;
    for (NSUInteger i = 0; i < [s length]; i++)
        n += [s characterAtIndex:i] == c;
    return n;
}

/* ---- a nib written here ------------------------------------------------------------ */

@interface NibObj : NSObject <NSCoding> {
@public
    NSString *cls;
    NSArray *pairs;
}
@end
@implementation NibObj
- (Class)classForKeyedArchiver
{
    static NSMutableDictionary *made;
    if (!made)
        made = [NSMutableDictionary dictionary];
    Class c = [[made objectForKey:cls] pointerValue];
    if (!c) {
        c = objc_allocateClassPair([NSObject class], [[@"MacVimNibAs" stringByAppendingString:cls] UTF8String], 0);
        objc_registerClassPair(c);
        [NSKeyedArchiver setClassName:cls forClass:c];
        [made setObject:[NSValue valueWithPointer:(__bridge void *)c] forKey:cls];
    }
    return c;
}
- (void)encodeWithCoder:(NSCoder *)c
{
    for (NSUInteger i = 0; i + 1 < [pairs count]; i += 2) {
        id v = pairs[i + 1];
        if ([v isKindOfClass:[NSNumber class]])
            [c encodeInt64:[v longLongValue] forKey:pairs[i]];
        else if ([v isKindOfClass:[NSValue class]])
            [c encodeRect:[v rectValue] forKey:pairs[i]];
        else
            [c encodeObject:v forKey:pairs[i]];
    }
}
- (instancetype)initWithCoder:(NSCoder *)c { return nil; }
@end
static NibObj *O(NSString *cls, NSArray *kv)
{
    NibObj *o = [[NibObj alloc] init];
    o->cls = cls;
    o->pairs = kv;
    return o;
}
static NibObj *outlet(NibObj *src, NibObj *dst, NSString *label)
{
    return O(@"NSNibOutletConnector", @[ @"NSSource", src, @"NSDestination", dst, @"NSLabel", label ]);
}

/* The owner's class, as MacVim's settings controller: its nib holds only
 * panes, and windowDidLoad makes the window. */
@interface Prefs : NSWindowController {
@public
    NSView *pane;
    NSMatrix *chooser;
    int loads;
}
@end
@implementation Prefs
- (void)windowDidLoad
{
    loads++;
    NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                              backing:NSBackingStoreBuffered
                                                defer:YES];
    [self setWindow:p];
    if (pane)
        [[p contentView] addSubview:pane];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* the tinted image */
        NSImage *shape = [NSImage imageWithSize:NSMakeSize(15, 15) flipped:NO drawingHandler:^BOOL(NSRect r) {
            NSBezierPath *p = [NSBezierPath bezierPath];
            [p moveToPoint:NSMakePoint(4.5, 4.5)];
            [p lineToPoint:NSMakePoint(10.5, 10.5)];
            [p moveToPoint:NSMakePoint(4.5, 10.5)];
            [p lineToPoint:NSMakePoint(10.5, 4.5)];
            [p setLineWidth:1.5];
            [p stroke];
            return YES;
        }];
        NSImage *tinted = [NSImage imageWithSize:[shape size] flipped:NO drawingHandler:^BOOL(NSRect r) {
            [shape drawInRect:r];
            [[NSColor redColor] set];
            NSRectFillUsingOperation(r, NSCompositingOperationSourceAtop);
            return YES;
        }];
        NSString *pic = picture(tinted);
        NSUInteger red = count(pic, 'r'), white = count(pic, '.');
        printf("tinted: some red=%d, mostly white=%d, corners white=%d\n", red > 5, white > 150,
               [pic characterAtIndex:0] == '.' && [pic characterAtIndex:14] == '.' &&
                   [pic characterAtIndex:210] == '.' && [pic characterAtIndex:224] == '.');

        /* the nib: File's Owner, a pane with a matrix in it */
        NibObj *owner = O(@"NSCustomObject", @[ @"NSClassName", @"Prefs" ]);
        NibObj *matrix = O(@"NSMatrix", @[ @"NSFrame", [NSValue valueWithRect:NSMakeRect(10, 10, 100, 40)],
                                           @"NSvFlags", @256, @"NSNumRows", @0, @"NSNumCols", @0 ]);
        NibObj *view = O(@"NSCustomView", @[ @"NSFrame", [NSValue valueWithRect:NSMakeRect(0, 0, 200, 100)],
                                             @"NSvFlags", @256, @"NSSubviews", @[ matrix ] ]);
        NSArray *objects = @[ owner, view, matrix ], *parents = @[ owner, owner, view ];
        NibObj *data = O(@"NSIBObjectData",
                         @[ @"NSRoot", owner, @"NSObjectsKeys", objects, @"NSObjectsValues", parents,
                            @"NSConnections", @[ outlet(owner, view, @"pane"), outlet(owner, matrix, @"chooser"),
                                                 outlet(matrix, owner, @"delegate") ],
                            @"NSNextOid", @4 ]);
        NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
        [a encodeObject:data forKey:@"IB.objectdata"];
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"macvim_calls_%d/Prefs.nib", getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        [[a encodedData] writeToFile:[dir stringByAppendingPathComponent:@"keyedobjects.nib"] atomically:YES];

        Prefs *c = [[Prefs alloc] initWithWindowNibPath:dir owner:nil];
        printf("loaded before asked=%d\n", [c isWindowLoaded]);
        NSWindow *w = [c window];
        printf("window made in windowDidLoad=%d panel=%d loads=%d\n", w != nil, [w isKindOfClass:[NSPanel class]], c->loads);
        printf("pane connected=%d, in the window=%d\n", c->pane != nil, [c->pane window] == w);
        printf("matrix connected=%d, its delegate the owner=%d\n", c->chooser != nil, [c->chooser delegate] == c);
        [c window];
        printf("asked again: loads=%d same window=%d\n", c->loads, [c window] == w);
        [[NSFileManager defaultManager] removeItemAtPath:[dir stringByDeletingLastPathComponent] error:NULL];

        /* Show Fonts */
        id t = [NSApp targetForAction:@selector(orderFrontFontPanel:) to:nil from:nil];
        printf("show fonts reaches the font manager=%d\n", t == [NSFontManager sharedFontManager]);
        printf("other actions still reach no one=%d\n", [NSApp targetForAction:@selector(ferryNoSuchAction:)] == nil);
    }
    return 0;
}
