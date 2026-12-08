/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: NSBrowser and NSBrowserCell (freemac 1.400, Ferry 0.216.0),
 * written for Ferry from Apple's public API documentation
 * (appkit/NSBrowser.m).
 *
 * A browser shows a hierarchy as columns side by side: choosing a branch
 * in one column lists its children in the next. Each column is a list of
 * one row per child, with a chevron on the rows that are branches. The
 * delegate gives the hierarchy in one of three ways, as on a Mac: by items
 * (rootItemForBrowser:, browser:numberOfChildrenOfItem:,
 * browser:child:ofItem:, browser:isLeafItem:, browser:objectValueForItem:),
 * by rows (browser:numberOfRowsInColumn: with
 * browser:willDisplayCell:atRow:column:), or by filling a matrix
 * (browser:createRowsForColumn:inMatrix:). The arrow keys move up and down
 * a column and left and right between columns. */
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, NSBrowserColumnResizingType) {
    NSBrowserNoColumnResizing = 0,
    NSBrowserAutoColumnResizing = 1,
    NSBrowserUserColumnResizing = 2,
};
typedef NS_ENUM(NSUInteger, NSBrowserDropOperation) {
    NSBrowserDropOn,
    NSBrowserDropAbove,
};

APPKIT_EXTERN NSNotificationName const NSBrowserColumnConfigurationDidChangeNotification;
#define NSAppKitVersionNumberWithContinuousScrollingBrowser 680.0
#define NSAppKitVersionNumberWithColumnResizingBrowser 685.0

@interface NSBrowserCell : NSCell
@property (class, readonly, nullable, strong) NSImage *branchImage;
@property (class, readonly, nullable, strong) NSImage *highlightedBranchImage;
- (nullable NSColor *)highlightColorInView:(NSView *)controlView;
@property (getter=isLeaf) BOOL leaf;
@property (getter=isLoaded) BOOL loaded;
- (void)reset;
- (void)set;
@property (nullable, strong) NSImage *alternateImage;
@end

@class NSBrowser;

@protocol NSBrowserDelegate <NSObject>
@optional
- (NSInteger)browser:(NSBrowser *)sender numberOfRowsInColumn:(NSInteger)column;
- (void)browser:(NSBrowser *)sender createRowsForColumn:(NSInteger)column inMatrix:(NSMatrix *)matrix;
- (NSInteger)browser:(NSBrowser *)browser numberOfChildrenOfItem:(nullable id)item;
- (id)browser:(NSBrowser *)browser child:(NSInteger)index ofItem:(nullable id)item;
- (BOOL)browser:(NSBrowser *)browser isLeafItem:(nullable id)item;
- (nullable id)browser:(NSBrowser *)browser objectValueForItem:(nullable id)item;
- (CGFloat)browser:(NSBrowser *)browser heightOfRow:(NSInteger)row inColumn:(NSInteger)columnIndex;
- (nullable id)rootItemForBrowser:(NSBrowser *)browser;
- (void)browser:(NSBrowser *)browser setObjectValue:(nullable id)object forItem:(nullable id)item;
- (BOOL)browser:(NSBrowser *)browser shouldEditItem:(nullable id)item;
- (void)browser:(NSBrowser *)sender willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column;
- (nullable NSString *)browser:(NSBrowser *)sender titleOfColumn:(NSInteger)column;
- (BOOL)browser:(NSBrowser *)sender selectCellWithString:(NSString *)title inColumn:(NSInteger)column;
- (BOOL)browser:(NSBrowser *)sender selectRow:(NSInteger)row inColumn:(NSInteger)column;
- (BOOL)browser:(NSBrowser *)sender isColumnValid:(NSInteger)column;
- (void)browserWillScroll:(NSBrowser *)sender;
- (void)browserDidScroll:(NSBrowser *)sender;
- (CGFloat)browser:(NSBrowser *)browser shouldSizeColumn:(NSInteger)columnIndex forUserResize:(BOOL)forUserResize
           toWidth:(CGFloat)suggestedWidth;
- (CGFloat)browser:(NSBrowser *)browser sizeToFitWidthOfColumn:(NSInteger)columnIndex;
- (void)browserColumnConfigurationDidChange:(NSNotification *)notification;
- (BOOL)browser:(NSBrowser *)browser shouldShowCellExpansionForRow:(NSInteger)row column:(NSInteger)column;
- (NSIndexSet *)browser:(NSBrowser *)browser selectionIndexesForProposedSelection:(NSIndexSet *)proposedSelectionIndexes
               inColumn:(NSInteger)column;
- (void)browser:(NSBrowser *)browser didChangeLastColumn:(NSInteger)oldLastColumn toColumn:(NSInteger)column;
- (BOOL)browser:(NSBrowser *)browser shouldTypeSelectForEvent:(NSEvent *)event withCurrentSearchString:(nullable NSString *)searchString;
- (nullable NSString *)browser:(NSBrowser *)browser typeSelectStringForRow:(NSInteger)row inColumn:(NSInteger)column;
- (nullable NSViewController *)browser:(NSBrowser *)browser previewViewControllerForLeafItem:(id)item;
- (nullable NSViewController *)browser:(NSBrowser *)browser headerViewControllerForItem:(nullable id)item;
@end

@interface NSBrowser : NSControl
@property (class, readonly) Class cellClass;
- (void)loadColumnZero;
@property (getter=isLoaded, readonly) BOOL loaded;
@property (nullable) SEL doubleAction;
- (void)setCellClass:(Class)factoryId;
@property (nullable, strong) id cellPrototype;
@property (nullable, weak) id<NSBrowserDelegate> delegate;
@property BOOL reusesColumns;
@property BOOL hasHorizontalScroller;
@property BOOL autohidesScroller;
@property BOOL separatesColumns;
@property (getter=isTitled) BOOL titled;
@property CGFloat minColumnWidth;
@property NSInteger maxVisibleColumns;
@property BOOL allowsMultipleSelection;
@property BOOL allowsBranchSelection;
@property BOOL allowsEmptySelection;
@property BOOL takesTitleFromPreviousColumn;
@property BOOL sendsActionOnArrowKeys;
@property BOOL acceptsArrowKeys;
@property BOOL allowsTypeSelect;
@property (copy) NSColor *backgroundColor;
@property CGFloat rowHeight;
@property NSBrowserColumnResizingType columnResizingType;
@property BOOL prefersAllColumnUserResizing;
@property (nullable, copy) NSString *columnsAutosaveName;
@property (readonly) NSInteger clickedColumn;
@property (readonly) NSInteger clickedRow;
@property (readonly) NSInteger selectedColumn;
@property NSInteger lastColumn;
@property (readonly) NSInteger firstVisibleColumn;
@property (readonly) NSInteger lastVisibleColumn;
@property (readonly) NSInteger numberOfVisibleColumns;
@property (readonly, nullable, strong) id selectedCell;
@property (readonly, copy) NSArray *selectedCells;
@property (copy) NSString *pathSeparator;
@property (nullable, copy) NSIndexPath *selectionIndexPath;
@property (copy) NSArray<NSIndexPath *> *selectionIndexPaths;
@property (readonly) CGFloat titleHeight;
@property CGFloat defaultColumnWidth;
- (nullable id)itemAtIndexPath:(NSIndexPath *)indexPath;
- (nullable id)itemAtRow:(NSInteger)row inColumn:(NSInteger)column;
- (NSIndexPath *)indexPathForColumn:(NSInteger)column;
- (BOOL)isLeafItem:(nullable id)item;
- (void)reloadDataForRowIndexes:(NSIndexSet *)rowIndexes inColumn:(NSInteger)column;
- (nullable id)parentForItemsInColumn:(NSInteger)column;
- (void)scrollRowToVisible:(NSInteger)row inColumn:(NSInteger)column;
- (void)setTitle:(NSString *)string ofColumn:(NSInteger)column;
- (nullable NSString *)titleOfColumn:(NSInteger)column;
- (BOOL)setPath:(NSString *)path;
- (NSString *)path;
- (NSString *)pathToColumn:(NSInteger)column;
- (NSInteger)selectedRowInColumn:(NSInteger)column;
- (nullable id)selectedCellInColumn:(NSInteger)column;
- (void)selectRow:(NSInteger)row inColumn:(NSInteger)column;
- (nullable NSIndexSet *)selectedRowIndexesInColumn:(NSInteger)column;
- (void)selectRowIndexes:(NSIndexSet *)indexes inColumn:(NSInteger)column;
- (nullable id)loadedCellAtRow:(NSInteger)row column:(NSInteger)column;
- (nullable NSMatrix *)matrixInColumn:(NSInteger)column;
- (NSInteger)columnOfMatrix:(NSMatrix *)matrix;
- (void)reloadColumn:(NSInteger)column;
- (void)validateVisibleColumns;
- (void)addColumn;
- (void)scrollColumnToVisible:(NSInteger)column;
- (void)scrollColumnsLeftBy:(NSInteger)shiftAmount;
- (void)scrollColumnsRightBy:(NSInteger)shiftAmount;
- (void)tile;
- (void)doClick:(nullable id)sender;
- (void)doDoubleClick:(nullable id)sender;
- (BOOL)sendAction;
- (NSRect)titleFrameOfColumn:(NSInteger)column;
- (void)drawTitleOfColumn:(NSInteger)column inRect:(NSRect)rect;
- (NSRect)frameOfColumn:(NSInteger)column;
- (NSRect)frameOfInsideOfColumn:(NSInteger)column;
- (NSRect)frameOfRow:(NSInteger)row inColumn:(NSInteger)column;
- (BOOL)getRow:(nullable NSInteger *)row column:(nullable NSInteger *)column forPoint:(NSPoint)point;
- (CGFloat)columnContentWidthForColumnWidth:(CGFloat)columnWidth;
- (CGFloat)columnWidthForColumnContentWidth:(CGFloat)columnContentWidth;
- (void)setWidth:(CGFloat)columnWidth ofColumn:(NSInteger)columnIndex;
- (CGFloat)widthOfColumn:(NSInteger)column;
- (void)noteHeightOfRowsWithIndexesChanged:(NSIndexSet *)indexSet inColumn:(NSInteger)columnIndex;
- (void)setDefaultColumnWidth:(CGFloat)columnWidth;
- (void)editItemAtIndexPath:(NSIndexPath *)indexPath withEvent:(nullable NSEvent *)event select:(BOOL)select;
- (void)setDraggingSourceOperationMask:(NSDragOperation)mask forLocal:(BOOL)isLocal;
+ (void)removeSavedColumnsWithAutosaveName:(NSString *)name;
@end

NS_ASSUME_NONNULL_END
