/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: PDFKit (freemac 1.NEXT), written for freemac from Apple's
 * public documentation; not Apple's header. Documents, pages, text
 * selections, outlines, annotations and a scrolling view for them, read
 * and drawn by this system's Poppler. Served from AppKit's file, as
 * PDFKit and as part of Quartz.
 *
 * Page space is the page's crop box with its lower left corner at the
 * origin, one unit to a point, y going up, as Poppler gives it; every
 * box reads as that rectangle. A page's own /Rotate is drawn into it
 * (rotation reads 0 for every page as it comes); a rotation set on a page
 * turns it on top of that, in steps of 90 degrees.
 *
 * Annotations a file brings are drawn with the page by Poppler. Changing
 * how one looks (its bounds, colour, text or border) takes it off the page
 * and has it drawn here from then on, like the annotations a program adds.
 * Writing a document gives the file with what Poppler holds of it: removed
 * and changed annotations from the file are gone; pages added, removed or
 * moved, and annotations a program added, aren't written into the file.
 * Form fields show as the file draws them; their values aren't edited.
 */
#ifndef _FERRY_PDFKIT_H_
#define _FERRY_PDFKIT_H_
#import <AppKit/AppKit.h>

#define PDFKIT_EXTERN extern
#define PDFKIT_AVAILABLE(...)
typedef NSPoint PDFPoint;
typedef NSRect PDFRect;
typedef NSSize PDFSize;
typedef NSEdgeInsets PDFEdgeInsets;
typedef NSColor PDFKitPlatformColor;
typedef NSFont PDFKitPlatformFont;
typedef NSImage PDFKitPlatformImage;
typedef NSView PDFKitPlatformView;
typedef NSBezierPath PDFKitPlatformBezierPath;
typedef NSAccessibilityElement PDFKitPlatformAccessibilityElement;
typedef NSString *PDFAnnotationKey NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFAnnotationSubtype NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFAnnotationWidgetSubtype NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFAnnotationLineEndingStyle NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFAnnotationHighlightingMode NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFDocumentAttribute NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFDocumentWriteOption NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFAppearanceCharacteristicsKey NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *PDFBorderKey NS_TYPED_EXTENSIBLE_ENUM;

@class PDFDocument, PDFPage, PDFView, PDFSelection, PDFAnnotation, PDFOutline, PDFDestination, PDFAction, PDFBorder;

typedef NS_ENUM(NSInteger, PDFDisplayBox) {
    kPDFDisplayBoxMediaBox = 0, kPDFDisplayBoxCropBox = 1, kPDFDisplayBoxBleedBox = 2, kPDFDisplayBoxTrimBox = 3,
    kPDFDisplayBoxArtBox = 4
};
typedef NS_ENUM(NSInteger, PDFDisplayMode) {
    kPDFDisplaySinglePage = 0, kPDFDisplaySinglePageContinuous = 1, kPDFDisplayTwoUp = 2, kPDFDisplayTwoUpContinuous = 3
};
typedef NS_ENUM(NSInteger, PDFDisplayDirection) { kPDFDisplayDirectionVertical = 0, kPDFDisplayDirectionHorizontal = 1 };
typedef NS_OPTIONS(NSInteger, PDFAreaOfInterest) {
    kPDFNoArea = 0, kPDFPageArea = 1 << 0, kPDFTextArea = 1 << 1, kPDFAnnotationArea = 1 << 2, kPDFLinkArea = 1 << 3,
    kPDFControlArea = 1 << 4, kPDFTextFieldArea = 1 << 5, kPDFIconArea = 1 << 6, kPDFPopupArea = 1 << 7,
    kPDFImageArea = 1 << 8, kPDFAnyArea = NSIntegerMax
};
typedef NS_ENUM(NSInteger, PDFInterpolationQuality) {
    kPDFInterpolationQualityNone = 0, kPDFInterpolationQualityLow = 1, kPDFInterpolationQualityHigh = 2
};
typedef NS_ENUM(NSInteger, PDFDocumentPermissions) {
    kPDFDocumentPermissionsNone = 0, kPDFDocumentPermissionsUser = 1, kPDFDocumentPermissionsOwner = 2
};
typedef NS_ENUM(NSInteger, PDFPrintScalingMode) {
    kPDFPrintPageScaleNone = 0, kPDFPrintPageScaleToFit = 1, kPDFPrintPageScaleDownToFit = 2
};
typedef NS_ENUM(NSInteger, PDFLineStyle) {
    kPDFLineStyleNone = 0, kPDFLineStyleSquare = 1, kPDFLineStyleCircle = 2, kPDFLineStyleDiamond = 3,
    kPDFLineStyleOpenArrow = 4, kPDFLineStyleClosedArrow = 5
};
typedef NS_ENUM(NSInteger, PDFTextAnnotationIconType) {
    kPDFTextAnnotationIconComment = 0, kPDFTextAnnotationIconKey = 1, kPDFTextAnnotationIconNote = 2,
    kPDFTextAnnotationIconHelp = 3, kPDFTextAnnotationIconNewParagraph = 4, kPDFTextAnnotationIconParagraph = 5,
    kPDFTextAnnotationIconInsert = 6
};
typedef NS_ENUM(NSInteger, PDFMarkupType) {
    kPDFMarkupTypeHighlight = 0, kPDFMarkupTypeStrikeOut = 1, kPDFMarkupTypeUnderline = 2, kPDFMarkupTypeRedact = 3
};
typedef NS_ENUM(NSInteger, PDFWidgetControlType) {
    kPDFWidgetUnknownControl = -1, kPDFWidgetPushButtonControl = 0, kPDFWidgetRadioButtonControl = 1,
    kPDFWidgetCheckBoxControl = 2
};
typedef NS_ENUM(NSInteger, PDFWidgetCellState) { kPDFWidgetMixedState = -1, kPDFWidgetOffState = 0, kPDFWidgetOnState = 1 };
typedef NS_ENUM(NSInteger, PDFBorderStyle) {
    kPDFBorderStyleSolid = 0, kPDFBorderStyleDashed = 1, kPDFBorderStyleBeveled = 2, kPDFBorderStyleInset = 3,
    kPDFBorderStyleUnderline = 4
};
typedef NS_ENUM(NSInteger, PDFSelectionGranularity) {
    PDFSelectionGranularityCharacter = 0, PDFSelectionGranularityWord = 1, PDFSelectionGranularityLine = 2
};
typedef NS_ENUM(NSInteger, PDFActionNamedName) {
    kPDFActionNamedNone = 0, kPDFActionNamedNextPage = 1, kPDFActionNamedPreviousPage = 2, kPDFActionNamedFirstPage = 3,
    kPDFActionNamedLastPage = 4, kPDFActionNamedGoBack = 5, kPDFActionNamedGoForward = 6, kPDFActionNamedGoToPage = 7,
    kPDFActionNamedFind = 8, kPDFActionNamedPrint = 9, kPDFActionNamedZoomIn = 10, kPDFActionNamedZoomOut = 11
};
typedef NS_OPTIONS(NSInteger, PDFAccessPermissions) {
    PDFAllowsLowQualityPrinting = 1 << 0, PDFAllowsHighQualityPrinting = 1 << 1, PDFAllowsDocumentChanges = 1 << 2,
    PDFAllowsDocumentAssembly = 1 << 3, PDFAllowsContentCopying = 1 << 4, PDFAllowsContentAccessibility = 1 << 5,
    PDFAllowsCommenting = 1 << 6, PDFAllowsFormFieldEntry = 1 << 7
};

/* kPDFDestinationUnspecifiedValue: a destination's point or zoom left to the view */
PDFKIT_EXTERN const CGFloat kPDFDestinationUnspecifiedValue;

/* ---- documents ---------------------------------------------------------------- */
PDFKIT_EXTERN NSNotificationName const PDFDocumentDidUnlockNotification, PDFDocumentDidBeginFindNotification,
    PDFDocumentDidEndFindNotification, PDFDocumentDidBeginPageFindNotification, PDFDocumentDidEndPageFindNotification,
    PDFDocumentDidFindMatchNotification, PDFDocumentDidBeginWriteNotification, PDFDocumentDidEndWriteNotification,
    PDFDocumentDidBeginPageWriteNotification, PDFDocumentDidEndPageWriteNotification;
PDFKIT_EXTERN PDFDocumentAttribute const PDFDocumentTitleAttribute, PDFDocumentAuthorAttribute,
    PDFDocumentSubjectAttribute, PDFDocumentCreatorAttribute, PDFDocumentProducerAttribute,
    PDFDocumentCreationDateAttribute, PDFDocumentModificationDateAttribute, PDFDocumentKeywordsAttribute;
PDFKIT_EXTERN PDFDocumentWriteOption const PDFDocumentOwnerPasswordOption, PDFDocumentUserPasswordOption,
    PDFDocumentAccessPermissionsOption, PDFDocumentBurnInAnnotationsOption, PDFDocumentSaveTextFromOCROption,
    PDFDocumentSaveImagesAsJPEGOption, PDFDocumentOptimizeImagesForScreenOption;
/* the userInfo keys of the find notifications */
PDFKIT_EXTERN NSString *const PDFDocumentFoundSelectionKey, *const PDFDocumentPageIndexKey;

@protocol PDFDocumentDelegate <NSObject>
@optional
- (void)documentDidUnlock:(NSNotification *)notification;
- (void)documentDidBeginDocumentFind:(NSNotification *)notification;
- (void)documentDidEndDocumentFind:(NSNotification *)notification;
- (void)documentDidBeginPageFind:(NSNotification *)notification;
- (void)documentDidEndPageFind:(NSNotification *)notification;
- (void)documentDidFindMatch:(NSNotification *)notification;
- (void)didMatchString:(PDFSelection *)instance;
- (Class)classForPage;
- (Class)classForAnnotationType:(NSString *)annotationType;
- (Class)classForAnnotationClass:(Class)annotationClass;
@end

@interface PDFDocument : NSObject <NSCopying>
- (instancetype)init;
- (instancetype)initWithURL:(NSURL *)url;
- (instancetype)initWithData:(NSData *)data;
@property (readonly) NSURL *documentURL;
@property (readonly) CGPDFDocumentRef documentRef;
@property (copy) NSDictionary *documentAttributes;
@property (readonly) NSInteger majorVersion, minorVersion;
@property (readonly) BOOL isEncrypted, isLocked;
- (BOOL)unlockWithPassword:(NSString *)password;
@property (readonly) BOOL allowsPrinting, allowsCopying, allowsDocumentChanges, allowsDocumentAssembly,
    allowsContentAccessibility, allowsCommenting, allowsFormFieldEntry;
@property (readonly) PDFAccessPermissions accessPermissions;
@property (readonly) PDFDocumentPermissions permissionsStatus;
@property (readonly) NSString *string;
@property (assign) id<PDFDocumentDelegate> delegate;
- (NSData *)dataRepresentation;
- (NSData *)dataRepresentationWithOptions:(NSDictionary *)options;
- (BOOL)writeToFile:(NSString *)path;
- (BOOL)writeToFile:(NSString *)path withOptions:(NSDictionary<PDFDocumentWriteOption, id> *)options;
- (BOOL)writeToURL:(NSURL *)url;
- (BOOL)writeToURL:(NSURL *)url withOptions:(NSDictionary<PDFDocumentWriteOption, id> *)options;
@property (retain) PDFOutline *outlineRoot;
- (PDFOutline *)outlineItemForSelection:(PDFSelection *)selection;
@property (readonly) NSUInteger pageCount;
- (PDFPage *)pageAtIndex:(NSUInteger)index;
- (NSUInteger)indexForPage:(PDFPage *)page;
- (void)removePageAtIndex:(NSUInteger)index;
- (void)insertPage:(PDFPage *)page atIndex:(NSUInteger)index;
- (void)exchangePageAtIndex:(NSUInteger)indexA withPageAtIndex:(NSUInteger)indexB;
@property (readonly) Class pageClass;
- (NSArray<PDFSelection *> *)findString:(NSString *)string withOptions:(NSStringCompareOptions)options;
- (void)beginFindString:(NSString *)string withOptions:(NSStringCompareOptions)options;
- (void)beginFindStrings:(NSArray<NSString *> *)strings withOptions:(NSStringCompareOptions)options;
- (PDFSelection *)findString:(NSString *)string fromSelection:(PDFSelection *)selection
                 withOptions:(NSStringCompareOptions)options;
@property (readonly) BOOL isFinding;
- (void)cancelFindString;
- (PDFSelection *)selectionForEntireDocument;
- (PDFSelection *)selectionFromPage:(PDFPage *)startPage atPoint:(PDFPoint)startPoint toPage:(PDFPage *)endPage
                            atPoint:(PDFPoint)endPoint;
- (PDFSelection *)selectionFromPage:(PDFPage *)startPage atPoint:(PDFPoint)startPoint toPage:(PDFPage *)endPage
                            atPoint:(PDFPoint)endPoint withGranularity:(PDFSelectionGranularity)granularity;
- (PDFSelection *)selectionFromPage:(PDFPage *)startPage atCharacterIndex:(NSUInteger)startCharacter
                             toPage:(PDFPage *)endPage atCharacterIndex:(NSUInteger)endCharacter;
- (NSPrintOperation *)printOperationForPrintInfo:(NSPrintInfo *)printInfo scalingMode:(PDFPrintScalingMode)scaleMode
                                      autoRotate:(BOOL)doRotate;
@end

/* ---- pages -------------------------------------------------------------------- */
@interface PDFPage : NSObject <NSCopying>
- (instancetype)init;
- (instancetype)initWithImage:(NSImage *)image;
- (instancetype)initWithImage:(NSImage *)image options:(NSDictionary *)options;
@property (readonly, assign) PDFDocument *document;
@property (readonly) CGPDFPageRef pageRef;
@property (readonly) NSString *label;
- (PDFRect)boundsForBox:(PDFDisplayBox)box;
- (void)setBounds:(PDFRect)bounds forBox:(PDFDisplayBox)box;
@property NSInteger rotation;
@property (readonly) NSArray<PDFAnnotation *> *annotations;
@property BOOL displaysAnnotations;
- (void)addAnnotation:(PDFAnnotation *)annotation;
- (void)removeAnnotation:(PDFAnnotation *)annotation;
- (PDFAnnotation *)annotationAtPoint:(PDFPoint)point;
- (CGAffineTransform)transformForBox:(PDFDisplayBox)box;
- (void)drawWithBox:(PDFDisplayBox)box toContext:(CGContextRef)context;
- (void)drawWithBox:(PDFDisplayBox)box;
- (void)transformContext:(CGContextRef)context forBox:(PDFDisplayBox)box;
- (void)transformContextForBox:(PDFDisplayBox)box;
- (NSImage *)thumbnailOfSize:(PDFSize)size forBox:(PDFDisplayBox)box;
@property (readonly) NSUInteger numberOfCharacters;
@property (readonly) NSString *string;
@property (readonly) NSAttributedString *attributedString;
- (PDFRect)characterBoundsAtIndex:(NSInteger)index;
- (NSInteger)characterIndexAtPoint:(PDFPoint)point;
- (PDFSelection *)selectionForRect:(PDFRect)rect;
- (PDFSelection *)selectionForWordAtPoint:(PDFPoint)point;
- (PDFSelection *)selectionForLineAtPoint:(PDFPoint)point;
- (PDFSelection *)selectionFromPoint:(PDFPoint)startPoint toPoint:(PDFPoint)endPoint;
- (PDFSelection *)selectionFromPoint:(PDFPoint)startPoint toPoint:(PDFPoint)endPoint
                               type:(PDFSelectionGranularity)type;
- (PDFSelection *)selectionForRange:(NSRange)range;
@property (readonly) NSData *dataRepresentation;
@end

/* ---- selections --------------------------------------------------------------- */
@interface PDFSelection : NSObject <NSCopying>
- (instancetype)initWithDocument:(PDFDocument *)document;
@property (readonly) NSArray<PDFPage *> *pages;
@property (retain) NSColor *color;
@property (readonly) NSString *string;
@property (readonly) NSAttributedString *attributedString;
- (PDFRect)boundsForPage:(PDFPage *)page;
- (NSUInteger)numberOfTextRangesOnPage:(PDFPage *)page;
- (NSRange)rangeAtIndex:(NSUInteger)index onPage:(PDFPage *)page;
- (NSArray<PDFSelection *> *)selectionsByLine;
- (void)addSelection:(PDFSelection *)selection;
- (void)addSelections:(NSArray<PDFSelection *> *)selections;
- (void)extendSelectionAtEnd:(NSInteger)succeed;
- (void)extendSelectionAtStart:(NSInteger)precede;
- (void)extendSelectionForLineBoundaries;
- (void)drawForPage:(PDFPage *)page active:(BOOL)active;
- (void)drawForPage:(PDFPage *)page withBox:(PDFDisplayBox)box active:(BOOL)active;
@end

/* ---- destinations, outlines and actions ---------------------------------------- */
@interface PDFDestination : NSObject <NSCopying>
- (instancetype)initWithPage:(PDFPage *)page atPoint:(PDFPoint)point;
@property (readonly, assign) PDFPage *page;
@property (readonly) PDFPoint point;
@property CGFloat zoom;
- (NSComparisonResult)compare:(PDFDestination *)destination;
@end

@interface PDFOutline : NSObject
- (instancetype)init;
@property (readonly, assign) PDFDocument *document;
@property (readonly, assign) PDFOutline *parent;
@property (readonly) NSUInteger numberOfChildren;
@property (readonly) NSUInteger index;
- (PDFOutline *)childAtIndex:(NSUInteger)index;
- (void)insertChild:(PDFOutline *)child atIndex:(NSUInteger)index;
- (void)removeFromParent;
@property (copy) NSString *label;
@property BOOL isOpen;
@property (retain) PDFDestination *destination;
@property (retain) PDFAction *action;
@end

@interface PDFAction : NSObject <NSCopying>
@property (readonly) NSString *type;
@end
@interface PDFActionGoTo : PDFAction
- (instancetype)initWithDestination:(PDFDestination *)destination;
@property (retain) PDFDestination *destination;
@end
@interface PDFActionURL : PDFAction
- (instancetype)initWithURL:(NSURL *)url;
@property (copy) NSURL *URL;
@end
@interface PDFActionNamed : PDFAction
- (instancetype)initWithName:(PDFActionNamedName)name;
@property PDFActionNamedName name;
@end
@interface PDFActionRemoteGoTo : PDFAction
- (instancetype)initWithPageIndex:(NSUInteger)pageIndex atPoint:(PDFPoint)point fileURL:(NSURL *)url;
@property NSUInteger pageIndex;
@property PDFPoint point;
@property (copy) NSURL *URL;
@end
@interface PDFActionResetForm : PDFAction
- (instancetype)init;
@property (copy) NSArray<NSString *> *fields;
@property BOOL fieldsIncludedAreCleared;
@end

/* ---- annotations ---------------------------------------------------------------- */
PDFKIT_EXTERN PDFAnnotationKey const PDFAnnotationKeyAppearanceDictionary, PDFAnnotationKeyAppearanceState,
    PDFAnnotationKeyBorder, PDFAnnotationKeyColor, PDFAnnotationKeyContents, PDFAnnotationKeyFlags,
    PDFAnnotationKeyDate, PDFAnnotationKeyName, PDFAnnotationKeyPage, PDFAnnotationKeyParent, PDFAnnotationKeyPopup,
    PDFAnnotationKeyRect, PDFAnnotationKeySubtype, PDFAnnotationKeyTitle, PDFAnnotationKeyAction,
    PDFAnnotationKeyAdditionalActions, PDFAnnotationKeyBorderStyle, PDFAnnotationKeyDefaultAppearance,
    PDFAnnotationKeyDestination, PDFAnnotationKeyHighlightingMode, PDFAnnotationKeyInklist,
    PDFAnnotationKeyInteriorColor, PDFAnnotationKeyLinePoints, PDFAnnotationKeyLineEndingStyles,
    PDFAnnotationKeyIconName, PDFAnnotationKeyOpen, PDFAnnotationKeyQuadPoints, PDFAnnotationKeyQuadding,
    PDFAnnotationKeyTextLabel, PDFAnnotationKeyWidgetAppearanceDictionary, PDFAnnotationKeyWidgetBorderColor,
    PDFAnnotationKeyWidgetBackgroundColor, PDFAnnotationKeyWidgetCaption, PDFAnnotationKeyWidgetDefaultValue,
    PDFAnnotationKeyWidgetDownCaption, PDFAnnotationKeyWidgetFieldFlags, PDFAnnotationKeyWidgetFieldType,
    PDFAnnotationKeyWidgetMaxLen, PDFAnnotationKeyWidgetOptions, PDFAnnotationKeyWidgetRotation,
    PDFAnnotationKeyWidgetRolloverCaption, PDFAnnotationKeyWidgetTextLabelUI, PDFAnnotationKeyWidgetValue;
PDFKIT_EXTERN PDFAnnotationSubtype const PDFAnnotationSubtypeText, PDFAnnotationSubtypeLink,
    PDFAnnotationSubtypeFreeText, PDFAnnotationSubtypeLine, PDFAnnotationSubtypeSquare, PDFAnnotationSubtypeCircle,
    PDFAnnotationSubtypeHighlight, PDFAnnotationSubtypeUnderline, PDFAnnotationSubtypeStrikeOut,
    PDFAnnotationSubtypeInk, PDFAnnotationSubtypeStamp, PDFAnnotationSubtypePopup, PDFAnnotationSubtypeWidget;
PDFKIT_EXTERN PDFAnnotationWidgetSubtype const PDFAnnotationWidgetSubtypeButton, PDFAnnotationWidgetSubtypeChoice,
    PDFAnnotationWidgetSubtypeSignature, PDFAnnotationWidgetSubtypeText;
PDFKIT_EXTERN PDFAnnotationLineEndingStyle const PDFAnnotationLineEndingStyleNone,
    PDFAnnotationLineEndingStyleSquare, PDFAnnotationLineEndingStyleCircle, PDFAnnotationLineEndingStyleDiamond,
    PDFAnnotationLineEndingStyleOpenArrow, PDFAnnotationLineEndingStyleClosedArrow;
PDFKIT_EXTERN NSString *const PDFAnnotationTextIconTypeComment, *const PDFAnnotationTextIconTypeKey,
    *const PDFAnnotationTextIconTypeNote, *const PDFAnnotationTextIconTypeHelp,
    *const PDFAnnotationTextIconTypeNewParagraph, *const PDFAnnotationTextIconTypeParagraph,
    *const PDFAnnotationTextIconTypeInsert;
PDFKIT_EXTERN PDFAnnotationHighlightingMode const PDFAnnotationHighlightingModeNone,
    PDFAnnotationHighlightingModeInvert, PDFAnnotationHighlightingModeOutline, PDFAnnotationHighlightingModePush;
PDFKIT_EXTERN PDFBorderKey const PDFBorderKeyLineWidth, PDFBorderKeyStyle, PDFBorderKeyDashPattern;

@interface PDFAnnotation : NSObject <NSCopying, NSCoding>
- (instancetype)initWithBounds:(PDFRect)bounds forType:(PDFAnnotationSubtype)annotationType
                withProperties:(NSDictionary *)properties;
- (instancetype)initWithBounds:(PDFRect)bounds;
@property (assign) PDFPage *page;
@property (copy) NSString *type;
@property PDFRect bounds;
@property (copy) NSString *contents;
@property (copy) NSColor *color;
@property (retain) PDFBorder *border;
@property (copy) NSDate *modificationDate;
@property (copy) NSString *userName;
@property BOOL shouldDisplay, shouldPrint;
@property (readonly) BOOL hasAppearanceStream;
@property (getter=isHighlighted) BOOL highlighted;
@property (retain) PDFAction *action;
@property (retain) PDFAction *mouseUpAction;
@property (copy) NSURL *URL;
@property (retain) PDFDestination *destination;
@property (copy) NSString *fieldName;
@property (copy) NSString *toolTip;
@property (retain) PDFAnnotation *popup;
@property (getter=isOpen) BOOL open;
@property (copy) NSString *caption;
@property (copy) NSString *widgetFieldType;
@property (copy) NSString *widgetStringValue, *widgetDefaultStringValue;
@property PDFWidgetControlType widgetControlType;
@property PDFWidgetCellState buttonWidgetState;
@property (copy) NSString *buttonWidgetStateString;
@property (copy) NSArray<NSString *> *choices, *values;
@property (getter=isListChoice) BOOL listChoice;
@property BOOL isMultiline, isPasswordField, comb, allowsToggleToOff, radiosInUnison, readOnly;
@property NSInteger maximumLength;
@property (copy) NSFont *font;
@property (copy) NSColor *fontColor;
@property NSTextAlignment alignment;
@property (copy) NSColor *interiorColor, *backgroundColor;
@property PDFPoint startPoint, endPoint;
@property PDFLineStyle startLineStyle, endLineStyle;
@property (copy) NSArray<NSValue *> *quadrilateralPoints;
@property PDFMarkupType markupType;
@property PDFTextAnnotationIconType iconType;
@property (copy) NSString *stampName;
@property (readonly) NSArray<NSBezierPath *> *paths;
- (void)addBezierPath:(NSBezierPath *)path;
- (void)removeBezierPath:(NSBezierPath *)path;
@property (readonly) NSDictionary *annotationKeyValues;
- (id)valueForAnnotationKey:(PDFAnnotationKey)key;
- (BOOL)setValue:(id)value forAnnotationKey:(PDFAnnotationKey)key;
- (BOOL)setBoolean:(BOOL)value forAnnotationKey:(PDFAnnotationKey)key;
- (BOOL)setRect:(PDFRect)value forAnnotationKey:(PDFAnnotationKey)key;
- (void)removeValueForAnnotationKey:(PDFAnnotationKey)key;
+ (PDFLineStyle)lineStyleFromName:(NSString *)name;
+ (NSString *)nameForLineStyle:(PDFLineStyle)style;
- (void)drawWithBox:(PDFDisplayBox)box inContext:(CGContextRef)context;
- (void)drawWithBox:(PDFDisplayBox)box;
- (void)setNeedsDisplay;
@end

/* the older one-kind-per-class annotations, kept as PDFAnnotation's kinds */
@interface PDFAnnotationText : PDFAnnotation
@end
@interface PDFAnnotationLink : PDFAnnotation
@end
@interface PDFAnnotationFreeText : PDFAnnotation
@end
@interface PDFAnnotationLine : PDFAnnotation
@end
@interface PDFAnnotationSquare : PDFAnnotation
@end
@interface PDFAnnotationCircle : PDFAnnotation
@end
@interface PDFAnnotationMarkup : PDFAnnotation
@end
@interface PDFAnnotationInk : PDFAnnotation
@end
@interface PDFAnnotationStamp : PDFAnnotation
@property (copy) NSString *name;
@end
@interface PDFAnnotationPopup : PDFAnnotation
@end
@interface PDFAnnotationButtonWidget : PDFAnnotation
@property PDFWidgetControlType controlType;
@property NSInteger state;
@property (copy) NSString *onStateValue;
@end
@interface PDFAnnotationChoiceWidget : PDFAnnotation
@property (copy) NSString *stringValue;
@property (getter=isListChoice) BOOL listChoice;
@end
@interface PDFAnnotationTextWidget : PDFAnnotation
@property (copy) NSString *stringValue;
@property NSInteger rotation;
@end

@interface PDFBorder : NSObject <NSCopying, NSCoding>
@property PDFBorderStyle style;
@property CGFloat lineWidth;
@property (copy) NSArray *dashPattern;
@property CGFloat horizontalCornerRadius, verticalCornerRadius;
@property (readonly) NSDictionary *borderKeyValues;
- (void)drawInRect:(PDFRect)rect;
@end

@interface PDFAppearanceCharacteristics : NSObject <NSCopying>
@property PDFWidgetControlType controlType;
@property (copy) NSColor *backgroundColor, *borderColor;
@property NSInteger rotation;
@property (copy) NSString *caption, *rolloverCaption, *downCaption;
@property (readonly) NSDictionary *appearanceCharacteristicsKeyValues;
@end

/* ---- the view ----------------------------------------------------------------- */
PDFKIT_EXTERN NSNotificationName const PDFViewDocumentChangedNotification, PDFViewChangedHistoryNotification,
    PDFViewPageChangedNotification, PDFViewScaleChangedNotification, PDFViewAnnotationHitNotification,
    PDFViewCopyPermissionNotification, PDFViewPrintPermissionNotification, PDFViewAnnotationWillHitNotification,
    PDFViewSelectionChangedNotification, PDFViewDisplayModeChangedNotification, PDFViewDisplayBoxChangedNotification,
    PDFViewVisiblePagesChangedNotification;

@protocol PDFViewDelegate <NSObject>
@optional
- (CGFloat)PDFViewWillChangeScaleFactor:(PDFView *)sender toScale:(CGFloat)scale;
- (void)PDFViewWillClickOnLink:(PDFView *)sender withURL:(NSURL *)url;
- (NSString *)PDFViewPrintJobTitle:(PDFView *)sender;
- (void)PDFViewPerformFind:(PDFView *)sender;
- (void)PDFViewPerformGoToPage:(PDFView *)sender;
- (void)PDFViewPerformPrint:(PDFView *)sender;
- (void)PDFViewOpenPDF:(PDFView *)sender forRemoteGoToAction:(PDFActionRemoteGoTo *)action;
@end

@interface PDFView : NSView <NSMenuDelegate, NSAnimationDelegate>
@property (retain) PDFDocument *document;
- (BOOL)canGoToFirstPage;
- (IBAction)goToFirstPage:(id)sender;
- (BOOL)canGoToLastPage;
- (IBAction)goToLastPage:(id)sender;
- (BOOL)canGoToNextPage;
- (IBAction)goToNextPage:(id)sender;
- (BOOL)canGoToPreviousPage;
- (IBAction)goToPreviousPage:(id)sender;
- (BOOL)canGoBack;
- (IBAction)goBack:(id)sender;
- (BOOL)canGoForward;
- (IBAction)goForward:(id)sender;
@property (readonly) PDFPage *currentPage;
- (void)goToPage:(PDFPage *)page;
@property (readonly) PDFDestination *currentDestination;
- (void)goToDestination:(PDFDestination *)destination;
- (void)goToSelection:(PDFSelection *)selection;
- (void)goToRect:(PDFRect)rect onPage:(PDFPage *)page;
@property PDFDisplayMode displayMode;
@property PDFDisplayDirection displayDirection;
@property BOOL displaysPageBreaks;
@property PDFEdgeInsets pageBreakMargins;
@property PDFDisplayBox displayBox;
@property BOOL displaysAsBook, displaysRTL;
@property (retain) NSColor *backgroundColor;
@property PDFInterpolationQuality interpolationQuality;
@property (getter=isInMarkupMode) BOOL inMarkupMode;
@property (nonatomic, setter=enablePageShadows:) BOOL pageShadowsEnabled;
@property BOOL acceptsDraggedFiles;
@property (assign) id<PDFViewDelegate> delegate;
@property CGFloat scaleFactor, minScaleFactor, maxScaleFactor;
@property (readonly) CGFloat scaleFactorForSizeToFit;
@property BOOL autoScales;
- (IBAction)zoomIn:(id)sender;
- (BOOL)canZoomIn;
- (IBAction)zoomOut:(id)sender;
- (BOOL)canZoomOut;
- (PDFAreaOfInterest)areaOfInterestForMouse:(NSEvent *)event;
- (PDFAreaOfInterest)areaOfInterestForPoint:(PDFPoint)cursorLocation;
- (void)setCursorForAreaOfInterest:(PDFAreaOfInterest)area;
- (void)performAction:(PDFAction *)action;
@property (retain) PDFSelection *currentSelection;
- (void)setCurrentSelection:(PDFSelection *)selection animate:(BOOL)animate;
- (void)clearSelection;
- (IBAction)selectAll:(id)sender;
- (void)scrollSelectionToVisible:(id)sender;
@property (copy) NSArray<PDFSelection *> *highlightedSelections;
- (void)takePasswordFrom:(id)sender;
- (void)drawPage:(PDFPage *)page toContext:(CGContextRef)context;
- (void)drawPagePost:(PDFPage *)page toContext:(CGContextRef)context;
- (void)drawPage:(PDFPage *)page;
- (void)drawPagePost:(PDFPage *)page;
- (IBAction)copy:(id)sender;
- (void)printWithInfo:(NSPrintInfo *)printInfo autoRotate:(BOOL)doRotate;
- (void)printWithInfo:(NSPrintInfo *)printInfo autoRotate:(BOOL)doRotate pageScaling:(PDFPrintScalingMode)scale;
- (PDFPage *)pageForPoint:(PDFPoint)point nearest:(BOOL)nearest;
- (PDFPoint)convertPoint:(PDFPoint)point toPage:(PDFPage *)page;
- (PDFRect)convertRect:(PDFRect)rect toPage:(PDFPage *)page;
- (PDFPoint)convertPoint:(PDFPoint)point fromPage:(PDFPage *)page;
- (PDFRect)convertRect:(PDFRect)rect fromPage:(PDFPage *)page;
@property (readonly) NSView *documentView;
- (void)layoutDocumentView;
- (void)annotationsChangedOnPage:(PDFPage *)page;
- (PDFSize)rowSizeForPage:(PDFPage *)page;
@property BOOL allowsDragging;
@property (readonly) NSArray<PDFPage *> *visiblePages;
@property BOOL enableDataDetectors;
- (void)setNeedsDisplayInRect:(PDFRect)rect ofPage:(PDFPage *)page;
- (void)setNeedsDisplayForPage:(PDFPage *)page;
- (IBAction)scrollPageUp:(id)sender;
- (IBAction)scrollPageDown:(id)sender;
- (IBAction)scrollLineUp:(id)sender;
- (IBAction)scrollLineDown:(id)sender;
- (IBAction)scrollToBeginningOfDocument:(id)sender;
- (IBAction)scrollToEndOfDocument:(id)sender;
@end


#endif
