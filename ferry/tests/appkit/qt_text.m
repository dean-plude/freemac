/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Qt 5 needs for its menu and its text on the clipboard (freemac 1.349,
 * Ferry 0.167.0), with no display. The application's own menu, set with
 * setMenu:, is its main menu, so an app whose only menu is the one Qt gives
 * it (About, Hide, Quit with Command-Q) still has one. Qt writes copied text
 * as UTF-16 and Mac Roman, often as promises kept when asked, and never as
 * UTF-8: AppKit's plain string type reads any of those forms, and the
 * pasteboard lists it. Ferry's own test, written from Apple's public
 * documentation. */
#import <Cocoa/Cocoa.h>
#include <ApplicationServices/ApplicationServices.h>
#include <Carbon/Carbon.h>

static int kept;

static OSStatus keeper(PasteboardRef pb, PasteboardItemID item, CFStringRef flavor, void *context)
{
    kept++;
    NSData *d = [@"kept text" dataUsingEncoding:NSUTF16LittleEndianStringEncoding];
    return PasteboardPutItemFlavor(pb, item, flavor, (CFDataRef)d, kPasteboardFlavorNoFlags);
}

static NSData *bytes(const void *p, size_t n) { return [NSData dataWithBytes:p length:n]; }

static void show(const char *what, NSPasteboardItem *item)
{
    NSString *s = [item stringForType:NSPasteboardTypeString];
    NSData *d = [item dataForType:NSPasteboardTypeString];
    printf("%-22s string \"%s\", data \"%s\"\n", what, s ? s.UTF8String : "(none)",
           d ? [[[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] UTF8String] : "(none)");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* the application's menu */
        NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Qt"] autorelease];
        NSMenuItem *app = [menu addItemWithTitle:@"Qt" action:NULL keyEquivalent:@""];
        NSMenu *sub = [[[NSMenu alloc] initWithTitle:@"Qt"] autorelease];
        [sub addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
        [app setSubmenu:sub];
        [NSApp setMenu:menu];
        printf("setMenu: is the main menu %d, menu reads it back %d\n", [NSApp mainMenu] == menu,
               [NSApp menu] == menu);

        /* one item for each form of plain text */
        NSPasteboardItem *u16 = [[[NSPasteboardItem alloc] init] autorelease];
        [u16 setData:[@"little-endian" dataUsingEncoding:NSUTF16LittleEndianStringEncoding]
             forType:@"public.utf16-plain-text"];
        show("UTF-16:", u16);
        printf("  types %s\n", [[[u16 types] componentsJoinedByString:@", "] UTF8String]);

        const unsigned char bom[] = { 0xfe, 0xff, 0, 'B', 0, 'O', 0, 'M' };
        NSPasteboardItem *marked = [[[NSPasteboardItem alloc] init] autorelease];
        [marked setData:bytes(bom, sizeof bom) forType:@"public.utf16-plain-text"];
        show("UTF-16 with a BOM:", marked);

        const unsigned char ext[] = { 0, 'b', 0, 'i', 0, 'g' };
        NSPasteboardItem *external = [[[NSPasteboardItem alloc] init] autorelease];
        [external setData:bytes(ext, sizeof ext) forType:@"public.utf16-external-plain-text"];
        show("UTF-16 external:", external);

        const unsigned char roman[] = { 'c', 'a', 'f', 0x8e };
        NSPasteboardItem *mac = [[[NSPasteboardItem alloc] init] autorelease];
        [mac setData:bytes(roman, sizeof roman) forType:@"com.apple.traditional-mac-plain-text"];
        show("Mac Roman:", mac);

        NSPasteboardItem *both = [[[NSPasteboardItem alloc] init] autorelease];
        [both setData:[@"roman" dataUsingEncoding:NSMacOSRomanStringEncoding]
              forType:@"com.apple.traditional-mac-plain-text"];
        [both setString:@"the string itself" forType:NSPasteboardTypeString];
        show("both:", both);

        NSPasteboardItem *png = [[[NSPasteboardItem alloc] init] autorelease];
        [png setData:bytes("x", 1) forType:@"public.png"];
        show("no text:", png);

        /* Qt's way: promises through the Pasteboard Manager, read through AppKit */
        PasteboardRef pb = NULL;
        PasteboardCreate(kPasteboardUniqueName, &pb);
        PasteboardClear(pb);
        PasteboardSetPromiseKeeper(pb, keeper, NULL);
        PasteboardPutItemFlavor(pb, (PasteboardItemID)1, CFSTR("com.apple.traditional-mac-plain-text"), NULL, 0);
        PasteboardPutItemFlavor(pb, (PasteboardItemID)1, CFSTR("public.utf16-plain-text"), NULL, 0);
        CFStringRef name = NULL;
        PasteboardCopyName(pb, &name);
        NSPasteboard *same = [NSPasteboard pasteboardWithName:(NSString *)name];
        printf("promised: lists the string type %d, can read it %d, kept %d\n",
               [[same types] containsObject:NSPasteboardTypeString],
               [same availableTypeFromArray:@[ NSPasteboardTypeString ]] != nil, kept);
        NSString *s = [same stringForType:NSPasteboardTypeString];
        printf("read \"%s\", kept %d\n", s ? s.UTF8String : "(none)", kept);
        CFRelease(name);
        CFRelease(pb);
    }
    return 0;
}
