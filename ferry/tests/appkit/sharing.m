/* SPDX-License-Identifier: GPL-3.0-or-later
 * Sharing (freemac 1.400), with no display: email is the one service,
 * found by name and offered for text, links, files and pictures but not
 * for other things; the services a Mac has and freemac hasn't give nil;
 * sharing by email starts the mail program (here the stand-in
 * fake_email.sh) with the subject, the text and links as the body, the
 * files attached and the recipients, the delegate told before and after;
 * an app's own service runs its handler; the picker's Share item lists the
 * services its delegate keeps, and choosing one tells the delegate, gives
 * the service the delegate it names and shares the items; the toolbar's
 * sharing item does the same from a click. */
#import <Cocoa/Cocoa.h>

static NSString *log_path;

static NSString *wait_log(void)
{
    for (int i = 0; i < 100; i++) {
        NSString *s = [NSString stringWithContentsOfFile:log_path encoding:NSUTF8StringEncoding error:NULL];
        if (s) {
            [[NSFileManager defaultManager] removeItemAtPath:log_path error:NULL];
            NSString *dir = NSTemporaryDirectory();
            return [s stringByReplacingOccurrencesOfString:[dir stringByStandardizingPath] withString:@"<tmp>"];
        }
        usleep(50000);
    }
    return @"(nothing)\n";
}

@interface Watcher : NSObject <NSSharingServiceDelegate, NSSharingServicePickerDelegate,
                               NSSharingServicePickerToolbarItemDelegate>
@property (retain) NSMutableArray *heard;
@property (retain) NSSharingService *own;
@end
@implementation Watcher
- (void)sharingService:(NSSharingService *)s willShareItems:(NSArray *)items
{
    [self.heard addObject:[NSString stringWithFormat:@"will share %lu with %@", (unsigned long)items.count, s.title]];
}
- (void)sharingService:(NSSharingService *)s didShareItems:(NSArray *)items
{
    [self.heard addObject:[NSString stringWithFormat:@"did share with %@", s.title]];
}
- (void)sharingService:(NSSharingService *)s didFailToShareItems:(NSArray *)items error:(NSError *)e
{
    [self.heard addObject:[NSString stringWithFormat:@"failed with %@: %@", s.title, e.localizedDescription]];
}
- (NSArray *)sharingServicePicker:(NSSharingServicePicker *)p sharingServicesForItems:(NSArray *)items
          proposedSharingServices:(NSArray *)proposed
{
    [self.heard addObject:[NSString stringWithFormat:@"proposed %lu", (unsigned long)proposed.count]];
    return [proposed arrayByAddingObject:self.own];
}
- (void)sharingServicePicker:(NSSharingServicePicker *)p didChooseSharingService:(NSSharingService *)s
{
    [self.heard addObject:[NSString stringWithFormat:@"chose %@", s ? s.title : @"nothing"]];
}
- (id<NSSharingServiceDelegate>)sharingServicePicker:(NSSharingServicePicker *)p delegateForSharingService:(NSSharingService *)s
{
    return self;
}
- (NSArray *)itemsForSharingServicePickerToolbarItem:(NSSharingServicePickerToolbarItem *)item
{
    return @[ @"from the toolbar" ];
}
- (void)say
{
    for (NSString *h in self.heard)
        printf("  %s\n", h.UTF8String);
    [self.heard removeAllObjects];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        log_path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"email.log"];
        setenv("FERRY_FAKE_EMAIL_LOG", log_path.fileSystemRepresentation, 1);
        Watcher *w = [[Watcher alloc] init];
        w.heard = [NSMutableArray array];

        NSSharingService *mail = [NSSharingService sharingServiceNamed:NSSharingServiceNameComposeEmail];
        printf("email: %s, title %s, menu title %s, image %d\n", mail ? "found" : "missing", mail.title.UTF8String,
               mail.menuItemTitle.UTF8String, mail.image != nil);
        printf("AirDrop %d, Messages %d, Facebook %d, Reading List %d\n",
               [NSSharingService sharingServiceNamed:NSSharingServiceNameSendViaAirDrop] != nil,
               [NSSharingService sharingServiceNamed:NSSharingServiceNameComposeMessage] != nil,
               [NSSharingService sharingServiceNamed:NSSharingServiceNamePostOnFacebook] != nil,
               [NSSharingService sharingServiceNamed:NSSharingServiceNameAddToSafariReadingList] != nil);
        printf("for text: %lu services; for a number: %lu\n",
               (unsigned long)[NSSharingService sharingServicesForItems:@[ @"hi" ]].count,
               (unsigned long)[NSSharingService sharingServicesForItems:@[ @42 ]].count);

        NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"notes.txt"];
        [@"notes" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        NSImage *pic = [NSImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
          [[NSColor redColor] setFill];
          NSRectFill(r);
          return YES;
        }];
        mail.delegate = w;
        mail.subject = @"Trip photos";
        mail.recipients = @[ @"sam@example.com", @"alex@example.com" ];
        NSArray *items = @[ @"Here they are.", [NSURL URLWithString:@"https://example.com/album"],
                            [NSURL fileURLWithPath:file], pic ];
        printf("can share them: %d\n", [mail canPerformWithItems:items]);
        [mail performWithItems:items];
        printf("shared by email:\n");
        [w say];
        printf("the mail program was given:\n%s", wait_log().UTF8String);
        printf("message body %s; %lu files attached\n",
               [[mail.messageBody stringByReplacingOccurrencesOfString:@"\n" withString:@"|"] UTF8String],
               (unsigned long)mail.attachmentFileURLs.count);

        __block int ran = 0;
        w.own = [[[NSSharingService alloc] initWithTitle:@"Save to Board" image:[NSImage imageNamed:NSImageNameShareTemplate]
                                          alternateImage:nil handler:^{ ran++; }] autorelease];
        w.own.delegate = w;
        printf("own service: can share a number %d\n", [w.own canPerformWithItems:@[ @42 ]]);
        [w.own performWithItems:@[ @42 ]];
        printf("  handler ran %d\n", ran);
        [w say];

        NSSharingServicePicker *picker = [[NSSharingServicePicker alloc] initWithItems:@[ @"A note" ]];
        picker.delegate = w;
        NSMenuItem *share = picker.standardShareMenuItem;
        printf("picker's item %s, with:", share.title.UTF8String);
        for (NSMenuItem *mi in share.submenu.itemArray)
            printf(" [%s]", mi.title.UTF8String);
        printf("\n");
        [w say];
        NSMenuItem *mailItem = [share.submenu itemAtIndex:0];
        [NSApp sendAction:mailItem.action to:mailItem.target from:mailItem];
        printf("chose Mail:\n");
        [w say];
        printf("the mail program was given:\n%s", wait_log().UTF8String);
        NSMenuItem *ownItem = [share.submenu itemAtIndex:share.submenu.numberOfItems - 1];
        [NSApp sendAction:ownItem.action to:ownItem.target from:ownItem];
        printf("chose Save to Board: handler ran %d\n", ran);
        [w say];
        [picker showRelativeToRect:NSZeroRect ofView:[[[NSView alloc] init] autorelease] preferredEdge:NSRectEdgeMinY];
        printf("shown beside a view in no window:\n");
        [w say];
        [picker release];

        NSSharingServicePickerToolbarItem *ti = [[NSSharingServicePickerToolbarItem alloc] initWithItemIdentifier:@"share"];
        ti.delegate = w;
        printf("toolbar item: label %s, action set %d\n", ti.label.UTF8String, ti.action != NULL);
        [NSApp sendAction:ti.action to:ti.target from:ti];
        [w say];
        [ti release];

        /* Copy: onto the clipboard, with no other program */
        NSArray *forWords = [NSSharingService sharingServicesForItems:@[ @"Copied words" ]];
        printf("for words:");
        for (NSSharingService *s in forWords)
            printf(" [%s]", s.menuItemTitle.UTF8String);
        printf("\n");
        NSSharingService *copy = forWords.lastObject;
        copy.delegate = w;
        [copy performWithItems:@[ @"Copied words" ]];
        [w say];
        printf("clipboard: %s\n", [[[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString] UTF8String]);
        [copy performWithItems:@[ [NSURL fileURLWithPath:file] ]];
        [w say];
        printf("clipboard's file: %s\n",
               [[[[NSURL URLFromPasteboard:[NSPasteboard generalPasteboard]] path] lastPathComponent] UTF8String]);

        /* Set Desktop Picture: for one picture file, written to the desktop's settings */
        NSString *png = [NSTemporaryDirectory() stringByAppendingPathComponent:@"beach.png"];
        CGImageRef cg = [pic CGImageForProposedRect:NULL context:nil hints:nil];
        [[[[[NSBitmapImageRep alloc] initWithCGImage:cg] autorelease]
            representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:png atomically:YES];
        NSURL *pngURL = [NSURL fileURLWithPath:png];
        NSArray *forPicture = [NSSharingService sharingServicesForItems:@[ pngURL ]];
        printf("for a picture file:");
        for (NSSharingService *s in forPicture)
            printf(" [%s]", s.menuItemTitle.UTF8String);
        printf("\n");
        printf("desktop picture for a text file %d, for two pictures %d\n",
               [[NSSharingService sharingServiceNamed:NSSharingServiceNameUseAsDesktopPicture]
                   canPerformWithItems:@[ [NSURL fileURLWithPath:file] ]],
               [[NSSharingService sharingServiceNamed:NSSharingServiceNameUseAsDesktopPicture]
                   canPerformWithItems:@[ pngURL, pngURL ]]);
        NSSharingService *desk = [NSSharingService sharingServiceNamed:NSSharingServiceNameUseAsDesktopPicture];
        desk.delegate = w;
        [desk performWithItems:@[ pngURL ]];
        [w say];
        NSString *ini = [NSString stringWithContentsOfFile:[NSHomeDirectory() stringByAppendingPathComponent:@".config/wf-shell.ini"]
                                                  encoding:NSUTF8StringEncoding error:NULL];
        printf("desktop settings name it: %d\n", [ini rangeOfString:png].location != NSNotFound);
        printf("desktop picture now %s\n",
               [[[[NSWorkspace sharedWorkspace] desktopImageURLForScreen:[NSScreen mainScreen]] lastPathComponent] UTF8String]);
        [w release];
    }
    return 0;
}
