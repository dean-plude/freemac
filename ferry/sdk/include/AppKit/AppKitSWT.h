/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What Eclipse's SWT toolkit calls in AppKit besides, for DBeaver
 * (freemac 1.NEXT), written from Apple's public documentation; not Apple's
 * header. Implemented in appkit/AppKitSWT.m and NSComparisonPredicate.m.
 * Imported by AppKit.h. */
#ifndef _FERRY_APPKIT_SWT_H_
#define _FERRY_APPKIT_SWT_H_

typedef NS_ENUM(NSUInteger, NSImageInterpolation) {
    NSImageInterpolationDefault = 0,
    NSImageInterpolationNone = 1,
    NSImageInterpolationLow = 2,
    NSImageInterpolationMedium = 4,
    NSImageInterpolationHigh = 3,
};

typedef NS_ENUM(NSUInteger, NSGlyphInscription) {
    NSGlyphInscribeBase = 0,
    NSGlyphInscribeBelow = 1,
    NSGlyphInscribeAbove = 2,
    NSGlyphInscribeOverstrike = 3,
    NSGlyphInscribeOverBelow = 4,
};

typedef NS_ENUM(NSUInteger, NSApplicationDelegateReply) {
    NSApplicationDelegateReplySuccess = 0,
    NSApplicationDelegateReplyCancel = 1,
    NSApplicationDelegateReplyFailure = 2,
};

@interface NSImage (FerrySWT)
- (NSImageRep *)bestRepresentationForDevice:(NSDictionary *)device;
@end

@interface NSData (FerrySWT)
- (void)getBytes:(void *)buffer;
@end

@interface NSView (FerrySWT)
@property (readonly) BOOL mouseDownCanMoveWindow, needsPanelToBecomeKey;
@property BOOL acceptsTouchEvents;
@property CGFloat boundsRotation;
- (BOOL)shouldDelayWindowOrderingForEvent:(NSEvent *)event;
- (void)scrollRect:(NSRect)rect by:(NSSize)delta;
- (void)scrollClipView:(NSClipView *)clip toPoint:(NSPoint)point;
- (void)displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context;
@end

@interface NSClipView (FerrySWT)
@property (retain) NSCursor *documentCursor;
@end
@interface NSScrollView (FerrySWT)
@property (retain) NSCursor *documentCursor;
@end

@interface NSControl (FerrySWT)
@property NSWritingDirection baseWritingDirection;
@end

@interface NSWindow (FerrySWT)
+ (CGFloat)minFrameWidthWithTitle:(NSString *)title styleMask:(NSWindowStyleMask)style;
@property (assign) NSButtonCell *defaultButtonCell;
@property BOOL showsToolbarButton;
@end

@interface NSBox (FerrySWT)
@property (readonly) id titleCell;
@end

@interface NSCell (FerrySWT)
- (NSRect)expansionFrameWithFrame:(NSRect)frame inView:(NSView *)view;
- (void)drawWithExpansionFrame:(NSRect)frame inView:(NSView *)view;
@end

@interface NSGraphicsContext (FerrySWT)
+ (NSGraphicsContext *)graphicsContextWithWindow:(NSWindow *)window;
@property NSImageInterpolation imageInterpolation;
@property NSPoint patternPhase;
@end

@interface NSBezierPath (FerrySWT)
@property (class) CGFloat defaultFlatness;
@property (readonly, copy) NSBezierPath *bezierPathByFlatteningPath;
@end

@interface NSAttributedString (FerrySWT)
- (NSUInteger)nextWordFromIndex:(NSUInteger)index forward:(BOOL)forward;
@end

@interface NSString (FerryLike)
- (BOOL)isLike:(NSString *)pattern;
- (BOOL)isCaseInsensitiveLike:(NSString *)pattern;
@end

@interface NSTextView (FerrySWT)
@property (readonly) BOOL shouldDrawInsertionPoint;
- (void)drawViewBackgroundInRect:(NSRect)rect;
@end

@interface NSLayoutManager (FerrySWT)
@property BOOL usesScreenFonts;
@property (readonly) id typesetter;
- (CGFloat)defaultBaselineOffsetForFont:(NSFont *)font;
- (void)addTemporaryAttribute:(NSAttributedStringKey)name value:(id)value forCharacterRange:(NSRange)range;
- (void)addTemporaryAttributes:(NSDictionary *)attrs forCharacterRange:(NSRange)range;
- (void)setTemporaryAttributes:(NSDictionary *)attrs forCharacterRange:(NSRange)range;
- (void)removeTemporaryAttribute:(NSAttributedStringKey)name forCharacterRange:(NSRange)range;
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range;
- (NSUInteger)getGlyphs:(CGGlyph *)glyphs range:(NSRange)range;
- (NSUInteger)getGlyphsInRange:(NSRange)range glyphs:(CGGlyph *)glyphs characterIndexes:(NSUInteger *)chars
             glyphInscriptions:(NSGlyphInscription *)inscriptions elasticBits:(BOOL *)elastic bidiLevels:(unsigned char *)bidi;
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)index;
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range withoutAdditionalLayout:(BOOL)flag;
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range withoutAdditionalLayout:(BOOL)flag;
- (NSRectArray)rectArrayForGlyphRange:(NSRange)range withinSelectedGlyphRange:(NSRange)selected
                      inTextContainer:(NSTextContainer *)container rectCount:(NSUInteger *)count;
- (NSRectArray)rectArrayForCharacterRange:(NSRange)range withinSelectedCharacterRange:(NSRange)selected
                          inTextContainer:(NSTextContainer *)container rectCount:(NSUInteger *)count;
@end

@interface NSText (FerrySWT)
@property NSWritingDirection baseWritingDirection;
- (void)setBaseWritingDirection:(NSWritingDirection)direction range:(NSRange)range;
@end

@interface NSTextView (FerrySWTDrag)
- (BOOL)dragSelectionWithEvent:(NSEvent *)event offset:(NSSize)offset slideBack:(BOOL)slide;
@end

@interface NSTextStorage (FerrySWT)
@property (readonly) NSArray *paragraphs;
@end

@interface NSBezierPath (FerrySWTGlyphs)
- (void)appendBezierPathWithGlyphs:(const NSGlyph *)glyphs count:(NSInteger)count inFont:(NSFont *)font;
- (void)appendBezierPathWithGlyph:(NSGlyph)glyph inFont:(NSFont *)font;
- (void)appendBezierPathWithCGGlyph:(CGGlyph)glyph inFont:(NSFont *)font;
- (void)appendBezierPathWithCGGlyphs:(const CGGlyph *)glyphs count:(NSInteger)count inFont:(NSFont *)font;
@end

@interface NSColorPanel (FerrySWT)
- (void)attachColorList:(NSColorList *)list;
- (void)detachColorList:(NSColorList *)list;
@end

@interface NSImage (FerrySWTIcon)
- (instancetype)initWithIconRef:(void *)iconRef;
@end

@interface NSFileWrapper (FerrySWT)
@property (retain) NSImage *icon;
@end

@interface NSMenuItem (FerrySWT)
- (void)setMenu:(NSMenu *)menu;
@end

@interface NSApplication (FerrySWT)
- (void)replyToOpenOrPrint:(NSApplicationDelegateReply)reply;
@end

@interface NSPrintInfo (FerrySWT)
- (void *)PMPrintSession;
- (void *)PMPrintSettings;
- (void *)PMPageFormat;
@end

#endif
