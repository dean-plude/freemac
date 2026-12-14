/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSSharingService and NSSharingServicePicker (freemac 1.400, Ferry
 * 0.216.0): sharing by email, through the desktop's xdg-email, and the
 * picker's menu of services. Since freemac 1.402 (Ferry 0.218.0) also
 * Copy, onto the clipboard, and Set Desktop Picture for one picture file,
 * which need no other program, so the menu is never empty. What each does
 * is in NSSharingService.h. */
#import "AInternal.h"
#import <AppKit/NSSharingService.h>
#include <stdlib.h>

/* the names are Ferry's own words: an app compares them, never spells them */
NSSharingServiceName const NSSharingServiceNameComposeEmail = @"freemac.share.email";
NSSharingServiceName const NSSharingServiceNameComposeMessage = @"freemac.share.message";
NSSharingServiceName const NSSharingServiceNameSendViaAirDrop = @"freemac.share.airdrop";
NSSharingServiceName const NSSharingServiceNameAddToSafariReadingList = @"freemac.share.reading-list";
NSSharingServiceName const NSSharingServiceNameAddToIPhoto = @"freemac.share.photo-library";
NSSharingServiceName const NSSharingServiceNameAddToAperture = @"freemac.share.photo-library-pro";
NSSharingServiceName const NSSharingServiceNameUseAsDesktopPicture = @"freemac.share.desktop-picture";
NSSharingServiceName const NSSharingServiceNamePostOnFacebook = @"freemac.share.facebook";
NSSharingServiceName const NSSharingServiceNamePostOnTwitter = @"freemac.share.twitter";
NSSharingServiceName const NSSharingServiceNamePostOnSinaWeibo = @"freemac.share.sina-weibo";
NSSharingServiceName const NSSharingServiceNamePostOnTencentWeibo = @"freemac.share.tencent-weibo";
NSSharingServiceName const NSSharingServiceNamePostOnLinkedIn = @"freemac.share.linkedin";
NSSharingServiceName const NSSharingServiceNameUseAsTwitterProfileImage = @"freemac.share.twitter-picture";
NSSharingServiceName const NSSharingServiceNameUseAsFacebookProfileImage = @"freemac.share.facebook-picture";
NSSharingServiceName const NSSharingServiceNameUseAsLinkedInProfileImage = @"freemac.share.linkedin-picture";
NSSharingServiceName const NSSharingServiceNamePostImageOnFlickr = @"freemac.share.flickr";
NSSharingServiceName const NSSharingServiceNamePostVideoOnVimeo = @"freemac.share.vimeo";
NSSharingServiceName const NSSharingServiceNamePostVideoOnYouku = @"freemac.share.youku";
NSSharingServiceName const NSSharingServiceNamePostVideoOnTudou = @"freemac.share.tudou";
NSSharingServiceName const NSSharingServiceNameCloudSharing = @"freemac.share.cloud";

/* Copy has no public name on a Mac; Ferry's own, for its menu */
static NSString *const AShareCopy = @"freemac.share.copy";

/* the mail program: $FERRY_SHARE_EMAIL, else xdg-email on the PATH */
static NSString *email_program(void)
{
    const char *forced = getenv("FERRY_SHARE_EMAIL");
    if (forced && *forced)
        return @(forced);
    char *found = g_find_program_in_path("xdg-email");
    NSString *s = found ? @(found) : nil;
    g_free(found);
    return s;
}

/* an envelope, drawn here */
static NSImage *envelope(void)
{
    NSImage *im = [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) {
      [[NSColor colorWithCalibratedRed:0.2 green:0.5 blue:0.95 alpha:1] setFill];
      [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 3, 14, 10) xRadius:2 yRadius:2] fill];
      NSBezierPath *flap = [NSBezierPath bezierPath];
      [flap moveToPoint:NSMakePoint(2, 12)];
      [flap lineToPoint:NSMakePoint(8, 7.5)];
      [flap lineToPoint:NSMakePoint(14, 12)];
      [flap setLineWidth:1.2];
      [[NSColor whiteColor] setStroke];
      [flap stroke];
      return YES;
    }];
    return im;
}

/* two sheets, one over the other */
static NSImage *sheets(void)
{
    return [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) {
      [[NSColor colorWithWhite:0.35 alpha:1] setStroke];
      NSBezierPath *back = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(5.5, 5.5, 8, 9) xRadius:1.5 yRadius:1.5];
      [back setLineWidth:1.2];
      [back stroke];
      [[NSColor whiteColor] setFill];
      NSBezierPath *front = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(2.5, 1.5, 8, 9) xRadius:1.5 yRadius:1.5];
      [front fill];
      [front setLineWidth:1.2];
      [front stroke];
      return YES;
    }];
}

/* a framed picture: a hill under a sky */
static NSImage *framed_picture(void)
{
    return [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) {
      NSRect frame = NSMakeRect(1, 3, 14, 10);
      [[NSColor colorWithCalibratedRed:0.55 green:0.78 blue:0.98 alpha:1] setFill];
      [[NSBezierPath bezierPathWithRoundedRect:frame xRadius:1.5 yRadius:1.5] fill];
      NSBezierPath *hill = [NSBezierPath bezierPath];
      [hill moveToPoint:NSMakePoint(1, 4)];
      [hill lineToPoint:NSMakePoint(6, 9)];
      [hill lineToPoint:NSMakePoint(9, 6.5)];
      [hill lineToPoint:NSMakePoint(15, 10)];
      [hill lineToPoint:NSMakePoint(15, 4)];
      [hill closePath];
      [[NSColor colorWithCalibratedRed:0.25 green:0.62 blue:0.3 alpha:1] setFill];
      [hill fill];
      [[NSColor colorWithWhite:0.3 alpha:1] setStroke];
      NSBezierPath *edge = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(frame, 0.5, 0.5) xRadius:1.5 yRadius:1.5];
      [edge setLineWidth:1];
      [edge stroke];
      return YES;
    }];
}

/* what an item stands for: a preview item's own item */
static id unwrap(id item)
{
    return [item conformsToProtocol:@protocol(NSPreviewRepresentableActivityItem)]
               ? [(id<NSPreviewRepresentableActivityItem>)item item] : item;
}

/* the one picture file among the items, or nil */
static NSURL *single_picture_file(NSArray *items)
{
    if ([items count] != 1)
        return nil;
    id it = unwrap([items objectAtIndex:0]);
    if (![it isKindOfClass:[NSURL class]] || ![it isFileURL])
        return nil;
    static NSSet *kinds;
    if (!kinds)
        kinds = [[NSSet alloc] initWithObjects:@"png", @"jpg", @"jpeg", @"gif", @"tif", @"tiff", @"bmp", @"webp",
                                                @"heic", @"heif", @"avif", @"jxl", nil];
    if (![kinds containsObject:[[[it path] pathExtension] lowercaseString]])
        return nil;
    BOOL dir = NO;
    return [[NSFileManager defaultManager] fileExistsAtPath:[it path] isDirectory:&dir] && !dir ? it : nil;
}

@implementation NSSharingService {
    NSString *_name, *_title, *_menuTitle, *_subject, *_body, *_account;
    NSImage *_image, *_alternate;
    NSArray *_recipients, *_attachments;
    NSURL *_link;
    void (^_handler)(void);
    id _delegate;   /* not retained */
}

+ (NSSharingService *)sharingServiceNamed:(NSSharingServiceName)name
{
    NSString *title, *menuTitle;
    NSImage *image;
    if ([name isEqualToString:NSSharingServiceNameComposeEmail]) {
        if (!email_program())
            return nil;
        title = @"Email", menuTitle = @"Mail", image = envelope();
    } else if ([name isEqualToString:NSSharingServiceNameUseAsDesktopPicture]) {
        title = menuTitle = @"Set Desktop Picture", image = framed_picture();
    } else if ([name isEqualToString:AShareCopy]) {
        title = menuTitle = @"Copy", image = sheets();
    } else {
        return nil;
    }
    NSSharingService *s = [[[self alloc] init] autorelease];
    s->_name = [name copy];
    s->_title = [title copy];
    s->_menuTitle = [menuTitle copy];
    s->_image = [image retain];
    return s;
}

+ (NSArray *)sharingServicesForItems:(NSArray *)items
{
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *name in @[ NSSharingServiceNameComposeEmail, NSSharingServiceNameUseAsDesktopPicture, AShareCopy ]) {
        NSSharingService *s = [self sharingServiceNamed:name];
        if (s && [items count] && [s canPerformWithItems:items])
            [a addObject:s];
    }
    return a;
}

- (instancetype)initWithTitle:(NSString *)title image:(NSImage *)image alternateImage:(NSImage *)alternateImage
                      handler:(void (^)(void))block
{
    if ((self = [super init])) {
        _title = [title copy];
        _menuTitle = [title copy];
        _image = [image retain];
        _alternate = [alternateImage retain];
        _handler = [block copy];
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_title release];
    [_menuTitle release];
    [_subject release];
    [_body release];
    [_account release];
    [_image release];
    [_alternate release];
    [_recipients release];
    [_attachments release];
    [_link release];
    [_handler release];
    [super dealloc];
}

- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d { _delegate = d; }
- (NSString *)title { return _title; }
- (NSImage *)image { return _image; }
- (NSImage *)alternateImage { return _alternate; }
- (NSString *)menuItemTitle { return _menuTitle ?: _title; }
- (void)setMenuItemTitle:(NSString *)t
{
    [_menuTitle release];
    _menuTitle = [t copy];
}
- (NSArray *)recipients { return _recipients; }
- (void)setRecipients:(NSArray *)r
{
    [_recipients release];
    _recipients = [r copy];
}
- (NSString *)subject { return _subject; }
- (void)setSubject:(NSString *)s
{
    [_subject release];
    _subject = [s copy];
}
- (NSString *)messageBody { return _body; }
- (NSURL *)permanentLink { return _link; }
- (NSString *)accountName { return _account; }
- (NSArray *)attachmentFileURLs { return _attachments; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %p: %@>", [self class], self, [self menuItemTitle]];
}

/* the items as an email: the text of the strings and links, and the files */
static BOOL email_parts(NSArray *items, NSMutableString *body, NSMutableArray *files)
{
    BOOL any = NO;
    NSUInteger pictures = 0;
    for (id item in items) {
        id it = [item conformsToProtocol:@protocol(NSPreviewRepresentableActivityItem)] ? [(id<NSPreviewRepresentableActivityItem>)item item] : item;
        if ([it isKindOfClass:[NSAttributedString class]])
            it = [it string];
        if ([it isKindOfClass:[NSString class]]) {
            if ([body length])
                [body appendString:@"\n\n"];
            [body appendString:it];
            any = YES;
        } else if ([it isKindOfClass:[NSURL class]] && [it isFileURL]) {
            [files addObject:it];
            any = YES;
        } else if ([it isKindOfClass:[NSURL class]]) {
            if ([body length])
                [body appendString:@"\n\n"];
            [body appendString:[it absoluteString]];
            any = YES;
        } else if ([it isKindOfClass:[NSImage class]]) {
            /* a picture goes as a PNG file in the temporary folder */
            NSData *png = nil;
            CGImageRef cg = [it CGImageForProposedRect:NULL context:nil hints:nil];
            if (cg)
                png = [[[[NSBitmapImageRep alloc] initWithCGImage:cg] autorelease]
                    representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSString *path = [NSTemporaryDirectory()
                stringByAppendingPathComponent:[NSString stringWithFormat:@"Picture %lu.png", (unsigned long)++pictures]];
            if (png && [png writeToFile:path atomically:YES]) {
                [files addObject:[NSURL fileURLWithPath:path]];
                any = YES;
            }
        }
    }
    return any;
}

- (BOOL)canPerformWithItems:(NSArray *)items
{
    if (_handler)
        return YES;
    if ([_name isEqualToString:NSSharingServiceNameUseAsDesktopPicture])
        return single_picture_file(items) != nil;
    if ([_name isEqualToString:AShareCopy]) {
        for (id item in items)
            if (![unwrap(item) respondsToSelector:@selector(writableTypesForPasteboard:)])
                return NO;
        return [items count] > 0;
    }
    if (![_name isEqualToString:NSSharingServiceNameComposeEmail])
        return NO;
    for (id item in items) {
        id it = [item conformsToProtocol:@protocol(NSPreviewRepresentableActivityItem)] ? [(id<NSPreviewRepresentableActivityItem>)item item] : item;
        if ([it isKindOfClass:[NSString class]] || [it isKindOfClass:[NSAttributedString class]] ||
            [it isKindOfClass:[NSURL class]] || [it isKindOfClass:[NSImage class]])
            return YES;
    }
    return ![items count];
}

- (void)_failWithItems:(NSArray *)items reason:(NSString *)reason
{
    NSError *e = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError
                                 userInfo:@{NSLocalizedDescriptionKey : reason}];
    if ([_delegate respondsToSelector:@selector(sharingService:didFailToShareItems:error:)])
        [_delegate sharingService:self didFailToShareItems:items error:e];
}

- (void)performWithItems:(NSArray *)items
{
    [[self retain] autorelease];
    if ([_delegate respondsToSelector:@selector(sharingService:willShareItems:)])
        [_delegate sharingService:self willShareItems:items];
    if (_handler) {
        _handler();
        if ([_delegate respondsToSelector:@selector(sharingService:didShareItems:)])
            [_delegate sharingService:self didShareItems:items];
        return;
    }
    if (![self canPerformWithItems:items]) {
        [self _failWithItems:items reason:@"These items can't be shared this way."];
        return;
    }
    if ([_name isEqualToString:AShareCopy]) {
        NSMutableArray *objects = [NSMutableArray array];
        for (id item in items)
            [objects addObject:unwrap(item)];
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        if (![pb writeObjects:objects]) {
            [self _failWithItems:items reason:@"These items couldn't be copied."];
            return;
        }
        if ([_delegate respondsToSelector:@selector(sharingService:didShareItems:)])
            [_delegate sharingService:self didShareItems:items];
        return;
    }
    if ([_name isEqualToString:NSSharingServiceNameUseAsDesktopPicture]) {
        NSError *e = nil;
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        BOOL ok = YES;
        NSArray *screens = [NSScreen screens];
        for (NSScreen *screen in [screens count] ? screens : @[ [NSNull null] ])
            ok &= [ws setDesktopImageURL:single_picture_file(items)
                               forScreen:[screen isKindOfClass:[NSScreen class]] ? screen : nil
                                 options:@{}
                                   error:&e];
        if (!ok) {
            [self _failWithItems:items reason:@"The picture couldn't be set as the desktop picture."];
            return;
        }
        if ([_delegate respondsToSelector:@selector(sharingService:didShareItems:)])
            [_delegate sharingService:self didShareItems:items];
        return;
    }
    NSMutableString *body = [NSMutableString string];
    NSMutableArray *files = [NSMutableArray array];
    email_parts(items, body, files);
    NSString *program = email_program();
    if (!program) {
        [self _failWithItems:items reason:@"There's no mail program to write the message in."];
        return;
    }
    /* xdg-email --subject S --body B --attach F ... RECIPIENT ...: a new
     * message in the user's mail app, which sends nothing by itself */
    NSMutableArray *args = [NSMutableArray array];
    if ([_subject length])
        [args addObjectsFromArray:@[ @"--subject", _subject ]];
    if ([body length])
        [args addObjectsFromArray:@[ @"--body", body ]];
    for (NSURL *f in files)
        [args addObjectsFromArray:@[ @"--attach", [f path] ]];
    for (NSString *r in _recipients)
        if ([r length])
            [args addObject:r];
    char **argv = calloc([args count] + 2, sizeof *argv);
    argv[0] = (char *)[program fileSystemRepresentation];
    for (NSUInteger i = 0; i < [args count]; i++)
        argv[i + 1] = (char *)[[args objectAtIndex:i] UTF8String];
    GError *error = NULL;
    BOOL ok = g_spawn_async(NULL, argv, NULL, G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL, NULL, NULL,
                            NULL, &error) != 0;
    if (error)
        g_error_free(error);
    free(argv);
    [_body release];
    _body = [body copy];
    [_attachments release];
    _attachments = [files copy];
    if (!ok) {
        [self _failWithItems:items reason:@"The mail program couldn't be started."];
        return;
    }
    if ([_delegate respondsToSelector:@selector(sharingService:didShareItems:)])
        [_delegate sharingService:self didShareItems:items];
}
@end

/* ---- the picker ---------------------------------------------------------------------------- */

@implementation NSSharingServicePicker {
    NSArray *_items;
    id _delegate;   /* not retained */
    NSMenu *_open;
    BOOL _chose;
}

- (instancetype)initWithItems:(NSArray *)items
{
    if ((self = [super init]))
        _items = [items copy] ?: [[NSArray alloc] init];
    return self;
}
- (void)dealloc
{
    [_items release];
    [_open release];
    [super dealloc];
}
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d { _delegate = d; }

- (NSArray *)_services
{
    NSArray *proposed = [NSSharingService sharingServicesForItems:_items];
    if ([_delegate respondsToSelector:@selector(sharingServicePicker:sharingServicesForItems:proposedSharingServices:)])
        return [_delegate sharingServicePicker:self sharingServicesForItems:_items proposedSharingServices:proposed]
            ?: @[];
    return proposed;
}

- (NSMenu *)_menu
{
    NSMenu *m = [[[NSMenu alloc] initWithTitle:@"Share"] autorelease];
    [m setAutoenablesItems:NO];
    NSArray *services = [self _services];
    for (NSSharingService *s in services) {
        NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:[s menuItemTitle] ?: @"" action:@selector(_choose:)
                                             keyEquivalent:@""];
        [mi setTarget:self];
        [mi setRepresentedObject:s];
        [mi setImage:[s image]];
        [m addItem:mi];
        [mi release];
    }
    if (![services count]) {
        NSMenuItem *none = [[NSMenuItem alloc] initWithTitle:@"Nothing to share with" action:NULL keyEquivalent:@""];
        [none setEnabled:NO];
        [m addItem:none];
        [none release];
    }
    return m;
}

- (void)_choose:(NSMenuItem *)item
{
    NSSharingService *s = [item representedObject];
    _chose = YES;
    [[self retain] autorelease];
    if ([_delegate respondsToSelector:@selector(sharingServicePicker:didChooseSharingService:)])
        [_delegate sharingServicePicker:self didChooseSharingService:s];
    if ([_delegate respondsToSelector:@selector(sharingServicePicker:delegateForSharingService:)])
        [s setDelegate:[_delegate sharingServicePicker:self delegateForSharingService:s]];
    [s performWithItems:_items];
}

- (void)showRelativeToRect:(NSRect)rect ofView:(NSView *)view preferredEdge:(NSRectEdge)edge
{
    [[self retain] autorelease];
    [_open release];
    _open = [[self _menu] retain];
    _chose = NO;
    NSRect r = NSIsEmptyRect(rect) && view ? [view bounds] : rect;
    NSPoint at = NSMakePoint(NSMinX(r), [view isFlipped] ? NSMaxY(r) : NSMinY(r));
    if (edge == NSRectEdgeMaxY && ![view isFlipped])
        at.y = NSMaxY(r);
    if (view && [view window])
        [_open popUpMenuPositioningItem:nil atLocation:at inView:view];
    [_open release];
    _open = nil;
    if (!_chose && [_delegate respondsToSelector:@selector(sharingServicePicker:didChooseSharingService:)])
        [_delegate sharingServicePicker:self didChooseSharingService:nil];
}

- (void)close
{
    [_open cancelTracking];
}

- (NSMenuItem *)standardShareMenuItem
{
    NSMenuItem *share = [[[NSMenuItem alloc] initWithTitle:@"Share" action:NULL keyEquivalent:@""] autorelease];
    [share setSubmenu:[self _menu]];
    /* the picker lives as long as its item does */
    static char key;
    objc_setAssociatedObject(share, &key, self, OBJC_ASSOCIATION_RETAIN);
    return share;
}
@end

@implementation NSPreviewRepresentingActivityItem {
    id _item;
    NSString *_title;
    NSImage *_image, *_icon;
}
- (instancetype)initWithItem:(id)item title:(NSString *)title image:(NSImage *)image icon:(NSImage *)icon
{
    if ((self = [super init])) {
        _item = [item retain];
        _title = [title copy];
        _image = [image retain];
        _icon = [icon retain];
    }
    return self;
}
- (void)dealloc
{
    [_item release];
    [_title release];
    [_image release];
    [_icon release];
    [super dealloc];
}
- (id)item { return _item; }
- (NSString *)title { return _title; }
- (NSImage *)imageProvider { return _image; }
- (NSImage *)iconProvider { return _icon; }
@end
