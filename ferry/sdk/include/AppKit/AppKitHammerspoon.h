/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What Hammerspoon's official download calls in AppKit besides (freemac
 * 1.274), written from Apple's public documentation; not Apple's header.
 * Implemented in appkit/AppKitHammerspoon.m. Imported by AppKit.h. */
#ifndef _FERRY_APPKIT_HAMMERSPOON_H_
#define _FERRY_APPKIT_HAMMERSPOON_H_
#include <CoreServices/LSSharedFileList.h>

@interface NSBezierPath (FerryFlattening)
- (NSBezierPath *)bezierPathByFlatteningPath;
@end
@interface NSColor (FerrySwatch)
- (void)drawSwatchInRect:(NSRect)rect;
@end
@interface NSFont (FerryPaletteFont)
+ (NSFont *)paletteFontOfSize:(CGFloat)fontSize;
@end
@interface NSMenu (FerryPopUpAppearance)
- (BOOL)popUpMenuPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view
                      appearance:(NSAppearance *)appearance;
@end
@interface NSApplication (FerryHammerspoon)
- (void)orderFrontColorPanel:(id)sender;
- (void)yieldActivationToApplication:(NSRunningApplication *)application;
- (void)yieldActivationToApplicationWithBundleIdentifier:(NSString *)bundleIdentifier;
@end
@interface NSImage (FerryIconRef)
- (instancetype)initWithIconRef:(IconRef)iconRef;
- (BOOL)hitTestRect:(NSRect)testRectDestSpace withImageDestinationRect:(NSRect)imageRectDestSpace
            context:(NSGraphicsContext *)context hints:(NSDictionary *)hints flipped:(BOOL)flipped;
@end
@interface NSResponder (FerryLineBreak)
- (void)insertLineBreak:(id)sender;
@end
@interface NSWorkspace (FerryDesktopImage)
- (NSURL *)desktopImageURLForScreen:(NSScreen *)screen;
- (NSDictionary *)desktopImageOptionsForScreen:(NSScreen *)screen;
- (BOOL)setDesktopImageURL:(NSURL *)url forScreen:(NSScreen *)screen options:(NSDictionary *)options
                     error:(NSError **)error;
- (BOOL)launchAppWithBundleIdentifier:(NSString *)bundleIdentifier options:(NSWorkspaceLaunchOptions)options
       additionalEventParamDescriptor:(NSAppleEventDescriptor *)descriptor
                     launchIdentifier:(NSNumber **)identifier;
- (BOOL)openURLs:(NSArray<NSURL *> *)urls withAppBundleIdentifier:(NSString *)bundleIdentifier
                                     options:(NSWorkspaceLaunchOptions)options
              additionalEventParamDescriptor:(NSAppleEventDescriptor *)descriptor
                           launchIdentifiers:(NSArray **)identifiers;
@end
#endif
