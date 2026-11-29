/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AppKit calls Tk's Aqua port makes (freemac 1.NEXT). */
#import <AppKit/AppKit.h>

@interface NSWindow (FerryTk)
@property (readonly) BOOL inLiveResize;
@property NSSize minFullScreenContentSize;
@property NSSize maxFullScreenContentSize;
- (void)mergeAllWindows:(id)sender;
- (void)moveTabToNewWindow:(id)sender;
- (void)selectNextTab:(id)sender;
- (void)selectPreviousTab:(id)sender;
@end

@interface NSFontManager (FerryTk)
- (NSDictionary *)convertAttributes:(NSDictionary *)attributes;
- (void)setSelectedAttributes:(NSDictionary *)attributes isMultiple:(BOOL)multiple;
@end

@interface NSApplication (FerryTk)
- (void)_setKeyWindow:(NSWindow *)window;
- (void)_setMainWindow:(NSWindow *)window;
- (void)_setUseModalAppearance:(BOOL)flag;
- (void)_modalSession:(NSModalSession)session sendEvent:(NSEvent *)event;
@end
