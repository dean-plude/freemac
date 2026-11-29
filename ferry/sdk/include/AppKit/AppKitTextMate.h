/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry SDK)
 * What TextMate, a native Objective-C++ text editor, calls in AppKit
 * besides (freemac 1.NEXT), written from Apple's public documentation; not
 * Apple's header. Implemented in appkit/AppKitTextMate.m. Imported by
 * AppKit.h. */
#ifndef _FERRY_APPKIT_TEXTMATE_H_
#define _FERRY_APPKIT_TEXTMATE_H_

@interface NSScrollView (FerryKnobStyle)
/* the style of the knobs of both scrollers */
@property NSScrollerKnobStyle scrollerKnobStyle;
@end

/* ---- text blocks, tables and lists: what a paragraph style can sit in ---- */

typedef NS_ENUM(NSUInteger, NSTextBlockValueType) {
    NSTextBlockAbsoluteValueType = 0, NSTextBlockPercentageValueType = 1,
};
typedef NS_ENUM(NSUInteger, NSTextBlockDimension) {
    NSTextBlockWidth = 0, NSTextBlockMinimumWidth = 1, NSTextBlockMaximumWidth = 2,
    NSTextBlockHeight = 4, NSTextBlockMinimumHeight = 5, NSTextBlockMaximumHeight = 6,
};
typedef NS_ENUM(NSInteger, NSTextBlockLayer) {
    NSTextBlockPadding = -1, NSTextBlockBorder = 0, NSTextBlockMargin = 1,
};
typedef NS_ENUM(NSUInteger, NSTextBlockVerticalAlignment) {
    NSTextBlockTopAlignment = 0, NSTextBlockMiddleAlignment = 1, NSTextBlockBottomAlignment = 2,
    NSTextBlockBaselineAlignment = 3,
};
typedef NS_ENUM(NSUInteger, NSTextTableLayoutAlgorithm) {
    NSTextTableAutomaticLayoutAlgorithm = 0, NSTextTableFixedLayoutAlgorithm = 1,
};

@interface NSTextBlock : NSObject <NSCopying, NSSecureCoding>
- (instancetype)init;
- (void)setValue:(CGFloat)val type:(NSTextBlockValueType)type forDimension:(NSTextBlockDimension)dimension;
- (CGFloat)valueForDimension:(NSTextBlockDimension)dimension;
- (NSTextBlockValueType)valueTypeForDimension:(NSTextBlockDimension)dimension;
- (void)setContentWidth:(CGFloat)val type:(NSTextBlockValueType)type;
@property (readonly) CGFloat contentWidth;
@property (readonly) NSTextBlockValueType contentWidthValueType;
- (void)setWidth:(CGFloat)val type:(NSTextBlockValueType)type forLayer:(NSTextBlockLayer)layer edge:(NSRectEdge)edge;
- (void)setWidth:(CGFloat)val type:(NSTextBlockValueType)type forLayer:(NSTextBlockLayer)layer;
- (CGFloat)widthForLayer:(NSTextBlockLayer)layer edge:(NSRectEdge)edge;
- (NSTextBlockValueType)widthValueTypeForLayer:(NSTextBlockLayer)layer edge:(NSRectEdge)edge;
@property NSTextBlockVerticalAlignment verticalAlignment;
@property (copy) NSColor *backgroundColor;
- (void)setBorderColor:(NSColor *)color forEdge:(NSRectEdge)edge;
- (void)setBorderColor:(NSColor *)color;
- (NSColor *)borderColorForEdge:(NSRectEdge)edge;
@end

@interface NSTextTable : NSTextBlock
@property NSUInteger numberOfColumns;
@property NSTextTableLayoutAlgorithm layoutAlgorithm;
@property BOOL collapsesBorders;
@property BOOL hidesEmptyCells;
@end

@interface NSTextTableBlock : NSTextBlock
- (instancetype)initWithTable:(NSTextTable *)table startingRow:(NSInteger)row rowSpan:(NSInteger)rowSpan
               startingColumn:(NSInteger)col columnSpan:(NSInteger)colSpan;
@property (readonly) NSTextTable *table;
@property (readonly) NSInteger startingRow, rowSpan, startingColumn, columnSpan;
@end

typedef NS_OPTIONS(NSUInteger, NSTextListOptions) { NSTextListPrependEnclosingMarker = 1 };
typedef NSString *NSTextListMarkerFormat;
extern NSTextListMarkerFormat const NSTextListMarkerBox, NSTextListMarkerCheck, NSTextListMarkerCircle,
    NSTextListMarkerDiamond, NSTextListMarkerDisc, NSTextListMarkerHyphen, NSTextListMarkerSquare,
    NSTextListMarkerLowercaseHexadecimal, NSTextListMarkerUppercaseHexadecimal, NSTextListMarkerOctal,
    NSTextListMarkerLowercaseAlpha, NSTextListMarkerUppercaseAlpha, NSTextListMarkerLowercaseLatin,
    NSTextListMarkerUppercaseLatin, NSTextListMarkerLowercaseRoman, NSTextListMarkerUppercaseRoman,
    NSTextListMarkerDecimal;
@interface NSTextList : NSObject <NSCopying, NSSecureCoding>
- (instancetype)initWithMarkerFormat:(NSTextListMarkerFormat)format options:(NSUInteger)mask;
@property (readonly, copy) NSTextListMarkerFormat markerFormat;
@property (readonly) NSTextListOptions listOptions;
@property NSInteger startingItemNumber;
/* the marker shown before the item with this number, as "•" or "3." */
- (NSString *)markerForItemNumber:(NSInteger)itemNum;
@end

@interface NSParagraphStyle (FerryTextBlocks)
@property (readonly, copy) NSArray<NSTextBlock *> *textBlocks;
@property (readonly, copy) NSArray<NSTextList *> *textLists;
@end
@interface NSMutableParagraphStyle (FerryTextBlocks)
@property (copy) NSArray<NSTextBlock *> *textBlocks;
@property (copy) NSArray<NSTextList *> *textLists;
@end

#endif
