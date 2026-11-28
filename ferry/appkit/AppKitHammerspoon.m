/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Hammerspoon's official download (1.0.0) calls in AppKit besides
 * (freemac 1.274). Written from Apple's public documentation and from
 * Hammerspoon's own open-source code, which shows how it uses each call;
 * no Apple code was read. Built without ARC. */
#import "AInternal.h"
#include <stdio.h>

/* ---- a path with its curves made lines ------------------------------------------------ *
 * Each curve becomes straight segments no further from it than the path's flatness, as
 * stroking it would draw it. */

static NSPoint bezier_at(NSPoint p0, NSPoint p1, NSPoint p2, NSPoint p3, CGFloat t)
{
    CGFloat u = 1 - t;
    CGFloat a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
    return NSMakePoint(a * p0.x + b * p1.x + c * p2.x + d * p3.x, a * p0.y + b * p1.y + c * p2.y + d * p3.y);
}

@implementation NSBezierPath (FerryFlattening)
- (NSBezierPath *)bezierPathByFlatteningPath
{
    NSBezierPath *out = [[self copy] autorelease];
    [out removeAllPoints];
    CGFloat flatness = [self flatness] > 0.01 ? [self flatness] : 0.6;
    NSPoint current = NSZeroPoint, start = NSZeroPoint;
    NSInteger n = [self elementCount];
    for (NSInteger i = 0; i < n; i++) {
        NSPoint p[3];
        switch ([self elementAtIndex:i associatedPoints:p]) {
        case NSBezierPathElementMoveTo:
            [out moveToPoint:p[0]];
            current = start = p[0];
            break;
        case NSBezierPathElementLineTo:
            [out lineToPoint:p[0]];
            current = p[0];
            break;
        case NSBezierPathElementCurveTo: {
            /* how far the control points stray from the chord bounds the curve's; split it so
             * each piece strays no more than the flatness */
            CGFloat dx1 = 3 * p[0].x - 2 * current.x - p[2].x, dy1 = 3 * p[0].y - 2 * current.y - p[2].y;
            CGFloat dx2 = 3 * p[1].x - current.x - 2 * p[2].x, dy2 = 3 * p[1].y - current.y - 2 * p[2].y;
            CGFloat stray = MAX(dx1 * dx1, dx2 * dx2) + MAX(dy1 * dy1, dy2 * dy2);
            int pieces = (int)ceil(sqrt(sqrt(stray / (16 * flatness * flatness))));
            pieces = MAX(1, MIN(pieces, 1000));
            for (int k = 1; k <= pieces; k++)
                [out lineToPoint:bezier_at(current, p[0], p[1], p[2], (CGFloat)k / pieces)];
            current = p[2];
            break;
        }
        case NSBezierPathElementClosePath:
            [out closePath];
            current = start;
            break;
        default: /* quadratic curves come as cubic ones from elementAtIndex: */
            break;
        }
    }
    return out;
}
@end

/* ---- a colour's swatch: the rectangle filled with it ---------------------------------- */

@implementation NSColor (FerrySwatch)
- (void)drawSwatchInRect:(NSRect)rect
{
    [NSGraphicsContext saveGraphicsState];
    [self set];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
    [NSGraphicsContext restoreGraphicsState];
}
@end

/* ---- a font for palettes and inspectors: the system font at that size ------------------ */

@implementation NSFont (FerryPaletteFont)
+ (NSFont *)paletteFontOfSize:(CGFloat)size { return [NSFont systemFontOfSize:size]; }
@end

/* ---- a menu shown at a point with an appearance --------------------------------------- *
 * The appearance asks for the menu's colours; Ferry's menus follow the system's light or dark
 * look, so it is set on the menu and the menu is shown as without one. */

@implementation NSMenu (FerryPopUpAppearance)
- (BOOL)popUpMenuPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view
                      appearance:(NSAppearance *)appearance
{
    if (appearance && [self respondsToSelector:@selector(setAppearance:)])
        [(id)self setAppearance:appearance];
    return [self popUpMenuPositioningItem:item atLocation:location inView:view];
}
@end

/* ---- the colour panel, activation handed on --------------------------------------------- */

@implementation NSApplication (FerryHammerspoon)
- (void)orderFrontColorPanel:(id)sender { [[NSColorPanel sharedColorPanel] orderFront:sender]; }
/* macOS 14's cooperative activation: the program says another app may come forward next;
 * Wayfire lets the app the user picks come forward anyway, so there is nothing to hand on */
- (void)yieldActivationToApplication:(NSRunningApplication *)application {}
- (void)yieldActivationToApplicationWithBundleIdentifier:(NSString *)bundleIdentifier {}
@end

/* ---- an image from an icon reference ---------------------------------------------------- *
 * An icon reference here names a file (its path) or a system icon's type ('ques'), as
 * CoreServices' GetIconRef calls make it; the image is the desktop's icon for it. */

@implementation NSImage (FerryIconRef)
- (instancetype)initWithIconRef:(IconRef)icon
{
    NSString *name = (NSString *)icon;
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    NSImage *image = ![name isKindOfClass:[NSString class]] ? nil
                     : [name hasPrefix:@"/"] ? [ws iconForFile:name] : [ws iconForFileType:name];
    [self release];
    return [image copy];
}
/* whether the drawn image is hit at a rectangle: any of its pixels under the rectangle (in the
 * destination's space) that isn't fully transparent */
- (BOOL)hitTestRect:(NSRect)testRect withImageDestinationRect:(NSRect)dest context:(NSGraphicsContext *)context
              hints:(NSDictionary *)hints flipped:(BOOL)flipped
{
    NSRect hit = NSIntersectionRect(testRect, dest);
    if (NSIsEmptyRect(hit) || NSIsEmptyRect(dest))
        return NO;
    NSSize size = [self size];
    if (size.width <= 0 || size.height <= 0)
        return NO;
    /* the hit rectangle in the image's own pixels */
    CGFloat sx = size.width / dest.size.width, sy = size.height / dest.size.height;
    NSRect inImage = NSMakeRect((hit.origin.x - dest.origin.x) * sx, (hit.origin.y - dest.origin.y) * sy,
                                hit.size.width * sx, hit.size.height * sy);
    if (flipped)
        inImage.origin.y = size.height - NSMaxY(inImage);
    NSRect proposed = NSMakeRect(0, 0, size.width, size.height);
    CGImageRef cg = [self CGImageForProposedRect:&proposed context:context hints:hints];
    if (!cg)
        return YES;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    CGFloat px = w / size.width, py = h / size.height;
    size_t x0 = (size_t)MAX(0, floor(inImage.origin.x * px)), x1 = (size_t)MIN((CGFloat)w, ceil(NSMaxX(inImage) * px));
    size_t y0 = (size_t)MAX(0, floor(inImage.origin.y * py)), y1 = (size_t)MIN((CGFloat)h, ceil(NSMaxY(inImage) * py));
    if (x1 <= x0 || y1 <= y0)
        return NO;
    size_t cw = x1 - x0, ch = y1 - y0;
    uint8_t *alpha = calloc(cw * ch, 1);
    CGContextRef ctx = alpha ? CGBitmapContextCreate(alpha, cw, ch, 8, cw, NULL, (CGBitmapInfo)kCGImageAlphaOnly) : NULL;
    BOOL found = NO;
    if (ctx) {
        /* the image's bottom-left row y0 lands on the context's bottom row */
        CGContextDrawImage(ctx, CGRectMake(-(CGFloat)x0, -(CGFloat)y0, w, h), cg);
        for (size_t i = 0; i < cw * ch && !found; i++)
            found = alpha[i] != 0;
        CGContextRelease(ctx);
    } else
        found = YES;
    free(alpha);
    return found;
}
@end

/* ---- a line break typed into text --------------------------------------------------------- *
 * Within a paragraph, U+2028 LINE SEPARATOR, as on a Mac (Shift-Return in a text view). */

@implementation NSResponder (FerryLineBreak)
- (void)insertLineBreak:(id)sender
{
    if ([self respondsToSelector:@selector(insertText:)])
        [(id)self insertText:@" "];
}
@end

/* ---- the desktop picture ------------------------------------------------------------------ *
 * The picture freemac's desktop draws on every screen: the image key of the [background]
 * section of the shell's wf-shell.ini, which the desktop watches and redraws from when it
 * changes. A Mac keeps one per screen; here every screen shows the same, so setting it for any
 * screen sets it for all, and the options (scaling, fill colour) are left to the desktop's own
 * settings. */

static NSString *shell_ini(void)
{
    const char *xdg = getenv("XDG_CONFIG_HOME");
    NSString *dir = xdg && *xdg ? [NSString stringWithUTF8String:xdg]
                                : [NSHomeDirectory() stringByAppendingPathComponent:@".config"];
    return [dir stringByAppendingPathComponent:@"wf-shell.ini"];
}

@implementation NSWorkspace (FerryDesktopImage)
- (NSURL *)desktopImageURLForScreen:(NSScreen *)screen
{
    NSString *text = [NSString stringWithContentsOfFile:shell_ini() encoding:NSUTF8StringEncoding error:NULL];
    BOOL inBackground = NO;
    for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([line hasPrefix:@"["] && [line hasSuffix:@"]"])
            inBackground = [line isEqualToString:@"[background]"];
        else if (inBackground && ![line hasPrefix:@"#"]) {
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location == NSNotFound)
                continue;
            NSString *key = [[line substringToIndex:eq.location]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (![key isEqualToString:@"image"])
                continue;
            NSString *path = [[[line substringFromIndex:eq.location + 1]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                stringByReplacingOccurrencesOfString:@"\\#" withString:@"#"];
            return [path length] ? [NSURL fileURLWithPath:[path stringByExpandingTildeInPath]] : nil;
        }
    }
    return nil;
}
- (NSDictionary *)desktopImageOptionsForScreen:(NSScreen *)screen { return @{}; }
- (BOOL)setDesktopImageURL:(NSURL *)url forScreen:(NSScreen *)screen options:(NSDictionary *)options
                     error:(NSError **)error
{
    if (![url isFileURL] || ![[NSFileManager defaultManager] isReadableFileAtPath:[url path]]) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError
                                     userInfo:url ? @{NSURLErrorKey : url} : nil];
        return NO;
    }
    NSString *ini = shell_ini();
    NSString *text = [NSString stringWithContentsOfFile:ini encoding:NSUTF8StringEncoding error:NULL] ?: @"";
    NSString *value = [[url path] stringByReplacingOccurrencesOfString:@"#" withString:@"\\#"];
    NSMutableArray *lines = [[[text componentsSeparatedByString:@"\n"] mutableCopy] autorelease];
    if ([lines count] && ![[lines lastObject] length])
        [lines removeLastObject];
    NSInteger section = -1, end = -1;
    BOOL done = NO;
    for (NSUInteger i = 0; i < [lines count] && !done; i++) {
        NSString *line = [lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([line hasPrefix:@"["] && [line hasSuffix:@"]"]) {
            if (section >= 0 && end < 0)
                end = (NSInteger)i;
            if ([line isEqualToString:@"[background]"])
                section = (NSInteger)i;
        } else if (section >= 0 && end < 0) {
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location != NSNotFound && ![line hasPrefix:@"#"] &&
                [[[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]] isEqualToString:@"image"]) {
                lines[i] = [@"image = " stringByAppendingString:value];
                done = YES;
            }
        }
    }
    if (!done) {
        if (section < 0) {
            [lines addObject:@"[background]"];
            [lines addObject:[@"image = " stringByAppendingString:value]];
        } else
            [lines insertObject:[@"image = " stringByAppendingString:value]
                        atIndex:(NSUInteger)(end >= 0 ? end : (NSInteger)[lines count])];
    }
    NSString *out = [[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    [[NSFileManager defaultManager] createDirectoryAtPath:[ini stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    return [out writeToFile:ini atomically:YES encoding:NSUTF8StringEncoding error:error];
}

/* ---- opening and starting apps by their bundle identifier --------------------------------- *
 * The app is found by its identifier as URLForApplicationWithBundleIdentifier: finds it; with
 * no URLs it is started, with URLs they are opened (the desktop picks the program, as
 * openURLs:withApplicationAtURL: does). */
- (BOOL)launchAppWithBundleIdentifier:(NSString *)identifier options:(NSWorkspaceLaunchOptions)options
       additionalEventParamDescriptor:(NSAppleEventDescriptor *)descriptor
                     launchIdentifier:(NSNumber **)launchIdentifier
{
    if (launchIdentifier)
        *launchIdentifier = nil;
    NSURL *app = [self URLForApplicationWithBundleIdentifier:identifier];
    if (!app)
        return NO;
    return [self launchApplicationAtURL:app options:options configuration:@{} error:NULL] != nil ||
           [self openURL:app];
}
- (BOOL)openURLs:(NSArray<NSURL *> *)urls withAppBundleIdentifier:(NSString *)identifier
                                     options:(NSWorkspaceLaunchOptions)options
              additionalEventParamDescriptor:(NSAppleEventDescriptor *)descriptor
                           launchIdentifiers:(NSArray **)identifiers
{
    if (identifiers)
        *identifiers = nil;
    BOOL ok = YES;
    for (NSURL *url in urls)
        ok = [self openURL:url] && ok;
    return ok;
}
@end

/* ---- a few C calls: unresponsive apps, events for one app, the lock keys -------------- */

/* Whether an app has stopped answering. Ferry can't ask another app, and
 * its own answer: none of them has. */
bool CGSEventIsAppUnresponsive(int connection, const void *psn) { return false; }

/* An event for one app. Ferry posts it as the keyboard and mouse would, to
 * whichever app has the focus, which is the app the caller means when it
 * has just activated it. */
void CGEventPostToPSN(void *psn, CGEventRef event) { CGEventPost(kCGHIDEventTap, event); }

/* An event as data, for keeping or sending: Ferry keeps nothing a later
 * CGEventCreateFromData could rebuild, so there is none. */
CFDataRef CGEventCreateData(CFAllocatorRef allocator, CGEventRef event) { return NULL; }

/* Caps Lock and Num Lock: Ferry doesn't see or set the keyboard's lights. */
int IOHIDGetModifierLockState(unsigned int handle, int selector, bool *state)
{
    if (state)
        *state = false;
    return 0;
}
int IOHIDSetModifierLockState(unsigned int handle, int selector, bool state) { return (int)0xe00002c7; }

/* The Dock's private notification for Mission Control, Launchpad and
 * showing the desktop. Ferry's desktop has its own keys for these. */
void CoreDockSendNotification(CFStringRef notification, int unknown) {}
