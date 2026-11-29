/* SPDX-License-Identifier: GPL-3.0-or-later
 * PDFKit's view (freemac 1.NEXT), written for freemac from Apple's public
 * PDFKit documentation; no Apple code or headers were used. Built without
 * ARC.
 *
 * A PDFView holds a scroll view whose document view lays the pages out, one
 * under another or side by side, one or two to a row, or only the current
 * one or two, with grey between them. Each page is drawn by asking the
 * PDFView to -drawPage:toContext: with the context in the shown box's own
 * space (lower left corner at the origin, y up, in points), so a program's
 * own PDFView can draw over a page as it does on a Mac; the selection and
 * highlighted selections are drawn after. Clicks, drags and keys go to the
 * PDFView: dragging selects text, a double click a word, a triple click a
 * line, a click on a link follows it, the arrows and space bar scroll. The
 * page under the top of the view is the current page; going to a page or
 * a destination keeps a history to go back and forward through. */
#import "APDFKit.h"
#include <objc/runtime.h>

NSNotificationName const PDFViewDocumentChangedNotification = @"PDFViewDocumentChanged";
NSNotificationName const PDFViewChangedHistoryNotification = @"PDFViewChangedHistory";
NSNotificationName const PDFViewPageChangedNotification = @"PDFViewChangedPage";
NSNotificationName const PDFViewScaleChangedNotification = @"PDFViewScaleChanged";
NSNotificationName const PDFViewAnnotationHitNotification = @"PDFViewAnnotationHit";
NSNotificationName const PDFViewCopyPermissionNotification = @"PDFViewCopyPermission";
NSNotificationName const PDFViewPrintPermissionNotification = @"PDFViewPrintPermission";
NSNotificationName const PDFViewAnnotationWillHitNotification = @"PDFViewAnnotationWillHit";
NSNotificationName const PDFViewSelectionChangedNotification = @"PDFViewSelectionChanged";
NSNotificationName const PDFViewDisplayModeChangedNotification = @"PDFViewDisplayModeChanged";
NSNotificationName const PDFViewDisplayBoxChangedNotification = @"PDFViewDisplayBoxChanged";
NSNotificationName const PDFViewVisiblePagesChangedNotification = @"PDFViewVisiblePagesChanged";

@class FerryPDFDocumentView;
@interface PDFView (FerryPDFView)
- (void)ferryDrawDocumentRect:(NSRect)dirty;
- (void)ferryUpdateTracking;
@end

/* ---- the document view ------------------------------------------------------------- */

@interface FerryPDFDocumentView : NSView {
@public
    PDFView *_pdfView; /* not retained: it holds this */
    NSTrackingArea *_tracking;
}
@end

@implementation FerryPDFDocumentView
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)dirty { [_pdfView ferryDrawDocumentRect:dirty]; }
- (void)dealloc
{
    [_tracking release];
    [super dealloc];
}
- (void)updateTrackingAreas
{
    if (_tracking)
        [self removeTrackingArea:_tracking];
    [_tracking release];
    _tracking = [[NSTrackingArea alloc]
        initWithRect:NSZeroRect
             options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect |
                     NSTrackingCursorUpdate
               owner:self
            userInfo:nil];
    [self addTrackingArea:_tracking];
    [super updateTrackingAreas];
}
- (void)mouseDown:(NSEvent *)e
{
    if (self.window.firstResponder != _pdfView)
        [self.window makeFirstResponder:_pdfView];
    [_pdfView mouseDown:e];
}
- (void)mouseDragged:(NSEvent *)e { [_pdfView mouseDragged:e]; }
- (void)mouseUp:(NSEvent *)e { [_pdfView mouseUp:e]; }
- (void)mouseMoved:(NSEvent *)e { [_pdfView mouseMoved:e]; }
- (void)cursorUpdate:(NSEvent *)e { [_pdfView mouseMoved:e]; }
- (void)rightMouseDown:(NSEvent *)e { [_pdfView rightMouseDown:e]; }
- (void)otherMouseDown:(NSEvent *)e { [_pdfView otherMouseDown:e]; }
- (NSMenu *)menuForEvent:(NSEvent *)e { return [_pdfView menuForEvent:e]; }
@end

/* ---- the view ----------------------------------------------------------------------- */

@implementation PDFView {
    PDFDocument *_document;
    NSScrollView *_scroll;
    FerryPDFDocumentView *_docView;
    NSMutableArray<NSValue *> *_pageRects; /* each page's place in the document view, or NSZeroRect */
    PDFDisplayMode _mode;
    PDFDisplayDirection _direction;
    BOOL _pageBreaks, _asBook, _rtl, _autoScales, _markup, _shadows, _acceptsDrops, _dragging, _dataDetectors;
    NSEdgeInsets _margins;
    PDFDisplayBox _box;
    NSColor *_background;
    PDFInterpolationQuality _interpolation;
    id<PDFViewDelegate> _delegate;
    CGFloat _scale, _minScale, _maxScale;
    PDFSelection *_selection;
    NSArray *_highlights;
    NSMutableArray<PDFDestination *> *_history;
    NSUInteger _historyIndex;
    PDFPage *_currentPage; /* not retained: the document holds it */
    BOOL _laying, _settingScale;
    /* a press in progress */
    PDFPage *_downPage;
    NSPoint _downPoint;
    PDFAnnotation *_downLink;
    NSInteger _downClicks;
    BOOL _dragged;
}

- (void)ferrySetUp
{
    _pageRects = [[NSMutableArray alloc] init];
    _history = [[NSMutableArray alloc] init];
    _mode = kPDFDisplaySinglePageContinuous;
    _box = kPDFDisplayBoxCropBox;
    _pageBreaks = YES;
    _shadows = YES;
    _margins = NSEdgeInsetsMake(4.75, 4, 4, 4);
    _scale = 1;
    _minScale = 0.1;
    _maxScale = 20;
    _background = [[NSColor colorWithCalibratedWhite:0.62 alpha:1] retain];
    _scroll = [[NSScrollView alloc] initWithFrame:self.bounds];
    _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scroll.hasVerticalScroller = YES;
    _scroll.hasHorizontalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.drawsBackground = YES;
    _scroll.backgroundColor = _background;
    _scroll.borderType = NSNoBorder;
    _docView = [[FerryPDFDocumentView alloc] initWithFrame:self.bounds];
    _docView->_pdfView = self;
    _scroll.documentView = _docView;
    [self addSubview:_scroll];
    NSClipView *clip = _scroll.contentView;
    clip.postsBoundsChangedNotifications = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(ferryScrolled:) name:NSViewBoundsDidChangeNotification object:clip];
    [nc addObserver:self selector:@selector(ferryAnnotationChanged:) name:FerryPDFAnnotationChangedNotification
             object:nil];
}
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame]))
        [self ferrySetUp];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super initWithCoder:coder])) {
        for (NSView *v in [[self.subviews copy] autorelease])
            [v removeFromSuperview];
        [self ferrySetUp];
    }
    return self;
}
- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _docView->_pdfView = nil;
    [_docView release];
    [_scroll release];
    [_document release];
    [_pageRects release];
    [_history release];
    [_background release];
    [_selection release];
    [_highlights release];
    [super dealloc];
}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

/* ---- the document ---- */

- (PDFDocument *)document { return _document; }
- (void)setDocument:(PDFDocument *)document
{
    if (document == _document)
        return;
    [document retain];
    [_document release];
    _document = document;
    [_selection release];
    _selection = nil;
    [_highlights release];
    _highlights = nil;
    [_history removeAllObjects];
    _historyIndex = 0;
    _currentPage = document.pageCount ? [document pageAtIndex:0] : nil;
    [self layoutDocumentView];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
    [_scroll reflectScrolledClipView:_scroll.contentView];
    [self ferryUpdateCurrentPage];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewDocumentChangedNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewPageChangedNotification object:self];
}
- (NSView *)documentView { return _docView; }
- (id<PDFViewDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<PDFViewDelegate>)d { _delegate = d; }

/* ---- how it's shown ---- */

#define LAYOUT_SETTER(type, get, set, ivar, note)                                                                        \
    -(type)get { return ivar; }                                                                                          \
    -(void)set:(type)v                                                                                                   \
    {                                                                                                                    \
        if (v == ivar)                                                                                                   \
            return;                                                                                                      \
        PDFDestination *at = [[self.currentDestination retain] autorelease];                                             \
        ivar = v;                                                                                                        \
        [self layoutDocumentView];                                                                                       \
        [self ferryScrollToDestination:at];                                                                              \
        if (note)                                                                                                        \
            [[NSNotificationCenter defaultCenter] postNotificationName:note object:self];                                \
    }
LAYOUT_SETTER(PDFDisplayMode, displayMode, setDisplayMode, _mode, PDFViewDisplayModeChangedNotification)
LAYOUT_SETTER(PDFDisplayDirection, displayDirection, setDisplayDirection, _direction, nil)
LAYOUT_SETTER(BOOL, displaysPageBreaks, setDisplaysPageBreaks, _pageBreaks, nil)
LAYOUT_SETTER(PDFDisplayBox, displayBox, setDisplayBox, _box, PDFViewDisplayBoxChangedNotification)
LAYOUT_SETTER(BOOL, displaysAsBook, setDisplaysAsBook, _asBook, nil)
LAYOUT_SETTER(BOOL, displaysRTL, setDisplaysRTL, _rtl, nil)
- (NSEdgeInsets)pageBreakMargins { return _margins; }
- (void)setPageBreakMargins:(NSEdgeInsets)m
{
    _margins = m;
    [self layoutDocumentView];
}
- (NSColor *)backgroundColor { return _background; }
- (void)setBackgroundColor:(NSColor *)c
{
    [c retain];
    [_background release];
    _background = c ?: [[NSColor colorWithCalibratedWhite:0.62 alpha:1] retain];
    _scroll.backgroundColor = _background;
    [_docView setNeedsDisplay:YES];
}
- (PDFInterpolationQuality)interpolationQuality { return _interpolation; }
- (void)setInterpolationQuality:(PDFInterpolationQuality)q { _interpolation = q; }
- (BOOL)isInMarkupMode { return _markup; }
- (void)setInMarkupMode:(BOOL)m { _markup = m; }
- (BOOL)pageShadowsEnabled { return _shadows; }
- (void)enablePageShadows:(BOOL)s
{
    _shadows = s;
    [_docView setNeedsDisplay:YES];
}
- (BOOL)acceptsDraggedFiles { return _acceptsDrops; }
- (void)setAcceptsDraggedFiles:(BOOL)a { _acceptsDrops = a; }
- (BOOL)allowsDragging { return _dragging; }
- (void)setAllowsDragging:(BOOL)a { _dragging = a; }
- (BOOL)enableDataDetectors { return _dataDetectors; }
- (void)setEnableDataDetectors:(BOOL)d { _dataDetectors = d; }

/* ---- laying the pages out ---- */

- (BOOL)ferryContinuous { return _mode == kPDFDisplaySinglePageContinuous || _mode == kPDFDisplayTwoUpContinuous; }
- (BOOL)ferryTwoUp { return _mode == kPDFDisplayTwoUp || _mode == kPDFDisplayTwoUpContinuous; }
/* the rows: each one page, or two side by side */
- (NSArray<NSArray<NSNumber *> *> *)ferryRows
{
    NSMutableArray *rows = [NSMutableArray array];
    NSUInteger n = _document.pageCount, i = 0;
    if (self.ferryTwoUp && _asBook && n)
        [rows addObject:@[ @0 ]], i = 1;
    for (; i < n; i += self.ferryTwoUp ? 2 : 1) {
        if (self.ferryTwoUp && i + 1 < n)
            [rows addObject:_rtl ? @[ @(i + 1), @(i) ] : @[ @(i), @(i + 1) ]];
        else
            [rows addObject:@[ @(i) ]];
    }
    return rows;
}
- (NSSize)ferryShownSize:(NSUInteger)i scale:(CGFloat)s
{
    NSRect b = [[_document pageAtIndex:i] ferryDisplayedBounds:_box];
    return NSMakeSize(b.size.width * s, b.size.height * s);
}
- (NSSize)ferryRowSize:(NSArray<NSNumber *> *)row scale:(CGFloat)s
{
    CGFloat gap = _pageBreaks ? (_margins.left + _margins.right) * s : 0;
    NSSize size = NSZeroSize;
    for (NSNumber *n in row) {
        NSSize p = [self ferryShownSize:n.unsignedIntegerValue scale:s];
        size.width += p.width + gap;
        size.height = MAX(size.height, p.height);
    }
    size.height += _pageBreaks ? (_margins.top + _margins.bottom) * s : 0;
    return size;
}
- (CGFloat)scaleFactorForSizeToFit
{
    if (!_document.pageCount)
        return 1;
    NSSize avail = _scroll.contentSize;
    CGFloat widest = 0, tallest = 0;
    NSArray *rows = self.ferryRows;
    for (NSArray *row in rows) {
        NSSize r = [self ferryRowSize:row scale:1];
        widest = MAX(widest, r.width);
        tallest = MAX(tallest, r.height);
    }
    if (widest <= 0 || avail.width <= 0)
        return 1;
    CGFloat s = avail.width / widest;
    if (!self.ferryContinuous && tallest > 0 && avail.height > 0)
        s = MIN(s, avail.height / tallest);
    else if (_direction == kPDFDisplayDirectionHorizontal && tallest > 0 && avail.height > 0)
        s = avail.height / tallest;
    return MAX(_minScale, MIN(_maxScale, s));
}
- (void)layoutDocumentView
{
    if (!_scroll || _laying)
        return;
    _laying = YES;
    if (_autoScales) {
        CGFloat fit = self.scaleFactorForSizeToFit;
        if (fabs(fit - _scale) > 0.0001) {
            _scale = fit;
            [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewScaleChangedNotification object:self];
        }
    }
    CGFloat s = _scale;
    NSUInteger n = _document.pageCount;
    [_pageRects removeAllObjects];
    for (NSUInteger i = 0; i < n; i++)
        [_pageRects addObject:[NSValue valueWithRect:NSZeroRect]];
    NSArray *rows = self.ferryRows;
    if (!self.ferryContinuous) {
        NSUInteger cur = _currentPage ? [_document indexForPage:_currentPage] : 0;
        for (NSArray *row in rows)
            if ([row containsObject:@(cur)]) {
                rows = @[ row ];
                break;
            }
        if (rows.count > 1)
            rows = @[ rows.firstObject ];
    }
    BOOL horizontal = _direction == kPDFDisplayDirectionHorizontal && self.ferryContinuous;
    NSSize avail = _scroll.contentSize;
    CGFloat total = 0, across = 0;
    for (NSArray *row in rows) {
        NSSize r = [self ferryRowSize:row scale:s];
        total += horizontal ? r.width : r.height;
        across = MAX(across, horizontal ? r.height : r.width);
    }
    NSSize docSize = horizontal ? NSMakeSize(MAX(total, avail.width), MAX(across, avail.height))
                                : NSMakeSize(MAX(across, avail.width), MAX(total, avail.height));
    [_docView setFrameSize:docSize];
    CGFloat along = 0;
    if (!horizontal && total < avail.height)
        along = round((avail.height - total) / 2);
    if (horizontal && total < avail.width)
        along = round((avail.width - total) / 2);
    CGFloat mt = _pageBreaks ? _margins.top * s : 0, mb = _pageBreaks ? _margins.bottom * s : 0;
    CGFloat ml = _pageBreaks ? _margins.left * s : 0, mr = _pageBreaks ? _margins.right * s : 0;
    for (NSArray *row in rows) {
        NSSize r = [self ferryRowSize:row scale:s];
        CGFloat x = horizontal ? along : round((docSize.width - r.width) / 2);
        CGFloat y = horizontal ? round((docSize.height - r.height) / 2) : along;
        for (NSNumber *num in row) {
            NSUInteger i = num.unsignedIntegerValue;
            NSSize p = [self ferryShownSize:i scale:s];
            x += ml;
            NSRect rect = NSMakeRect(round(x), round(y + mt + (r.height - mt - mb - p.height) / 2), round(p.width),
                                     round(p.height));
            _pageRects[i] = [NSValue valueWithRect:rect];
            x += p.width + mr;
        }
        along += horizontal ? r.width : r.height;
    }
    [_docView setNeedsDisplay:YES];
    _laying = NO;
}
- (void)setFrameSize:(NSSize)size
{
    PDFDestination *at = [[self.currentDestination retain] autorelease];
    [super setFrameSize:size];
    _scroll.frame = self.bounds;
    [self layoutDocumentView];
    if (_autoScales)
        [self ferryScrollToDestination:at];
}
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [self layoutDocumentView];
}
- (NSSize)rowSizeForPage:(PDFPage *)page
{
    NSUInteger i = [_document indexForPage:page];
    for (NSArray *row in self.ferryRows)
        if ([row containsObject:@(i)])
            return [self ferryRowSize:row scale:_scale];
    return NSZeroSize;
}
- (NSRect)ferryRectOfPage:(PDFPage *)page
{
    NSUInteger i = page ? [_document indexForPage:page] : NSNotFound;
    return i < _pageRects.count ? _pageRects[i].rectValue : NSZeroRect;
}

/* ---- drawing ---- */

- (void)ferryDrawDocumentRect:(NSRect)dirty
{
    [_background setFill];
    NSRectFill(dirty);
    CGContextRef c = ferry_pdf_current_context();
    BOOL oldStyle = [self methodForSelector:@selector(drawPage:)] !=
                    class_getMethodImplementation([PDFView class], @selector(drawPage:));
    BOOL oldPost = [self methodForSelector:@selector(drawPagePost:)] !=
                   class_getMethodImplementation([PDFView class], @selector(drawPagePost:));
    for (NSUInteger i = 0; i < _pageRects.count; i++) {
        NSRect r = _pageRects[i].rectValue;
        if (NSIsEmptyRect(r) || !NSIntersectsRect(NSInsetRect(r, -6, -6), dirty))
            continue;
        PDFPage *page = [_document pageAtIndex:i];
        if (_shadows && _pageBreaks) {
            [[NSColor colorWithCalibratedWhite:0 alpha:0.18] setFill];
            NSRectFill(NSOffsetRect(r, 1, 2));
            NSRectFill(NSOffsetRect(r, 0, 1));
        }
        CGContextSaveGState(c);
        CGContextClipToRect(c, NSRectToCGRect(r));
        CGContextTranslateCTM(c, NSMinX(r), NSMaxY(r));
        CGContextScaleCTM(c, _scale, -_scale);
        NSGraphicsContext *saved = [[NSGraphicsContext currentContext] retain];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        if (oldStyle)
            [self drawPage:page];
        else
            [self drawPage:page toContext:c];
        if (oldPost)
            [self drawPagePost:page];
        else
            [self drawPagePost:page toContext:c];
        [NSGraphicsContext setCurrentContext:saved];
        [saved release];
        CGContextRestoreGState(c);
    }
}
- (void)drawPage:(PDFPage *)page toContext:(CGContextRef)context { [page drawWithBox:_box toContext:context]; }
- (void)drawPage:(PDFPage *)page { [self drawPage:page toContext:ferry_pdf_current_context()]; }
- (void)drawPagePost:(PDFPage *)page toContext:(CGContextRef)context
{
    if (!_selection && !_highlights.count)
        return;
    CGContextSaveGState(context);
    [page transformContext:context forBox:_box];
    for (PDFSelection *h in _highlights)
        if ([h.pages containsObject:page])
            [h drawForPage:page withBox:_box active:NO];
    if ([_selection.pages containsObject:page])
        [_selection drawForPage:page withBox:_box active:self.window.firstResponder == self];
    CGContextRestoreGState(context);
}
- (void)drawPagePost:(PDFPage *)page { [self drawPagePost:page toContext:ferry_pdf_current_context()]; }
- (void)setNeedsDisplayInRect:(NSRect)rect ofPage:(PDFPage *)page
{
    NSRect r = [self convertRect:rect fromPage:page];
    [_docView setNeedsDisplayInRect:NSInsetRect([_docView convertRect:r fromView:self], -2, -2)];
}
- (void)setNeedsDisplayForPage:(PDFPage *)page
{
    NSRect r = [self ferryRectOfPage:page];
    if (!NSIsEmptyRect(r))
        [_docView setNeedsDisplayInRect:r];
}
- (void)annotationsChangedOnPage:(PDFPage *)page { [self setNeedsDisplayForPage:page]; }
- (void)ferryAnnotationChanged:(NSNotification *)n
{
    PDFPage *page = [(PDFAnnotation *)n.object page];
    if (page && page.document == _document)
        [self setNeedsDisplayForPage:page];
}

/* ---- where things are ---- */

- (PDFPage *)pageForPoint:(NSPoint)point nearest:(BOOL)nearest
{
    NSPoint p = [_docView convertPoint:point fromView:self];
    PDFPage *best = nil;
    CGFloat bestD = CGFLOAT_MAX;
    for (NSUInteger i = 0; i < _pageRects.count; i++) {
        NSRect r = _pageRects[i].rectValue;
        if (NSIsEmptyRect(r))
            continue;
        if (NSPointInRect(p, r))
            return [_document pageAtIndex:i];
        if (nearest) {
            CGFloat dx = p.x < NSMinX(r) ? NSMinX(r) - p.x : p.x > NSMaxX(r) ? p.x - NSMaxX(r) : 0;
            CGFloat dy = p.y < NSMinY(r) ? NSMinY(r) - p.y : p.y > NSMaxY(r) ? p.y - NSMaxY(r) : 0;
            CGFloat d = dx * dx + dy * dy;
            if (d < bestD) {
                bestD = d;
                best = [_document pageAtIndex:i];
            }
        }
    }
    return best;
}
- (NSPoint)convertPoint:(NSPoint)point toPage:(PDFPage *)page
{
    NSRect r = [self ferryRectOfPage:page];
    NSPoint p = [_docView convertPoint:point fromView:self];
    CGPoint shown = CGPointMake((p.x - NSMinX(r)) / _scale, (NSMaxY(r) - p.y) / _scale);
    CGPoint q = CGPointApplyAffineTransform(shown, CGAffineTransformInvert([page transformForBox:_box]));
    return NSMakePoint(q.x, q.y);
}
- (NSPoint)convertPoint:(NSPoint)point fromPage:(PDFPage *)page
{
    NSRect r = [self ferryRectOfPage:page];
    CGPoint shown = CGPointApplyAffineTransform(CGPointMake(point.x, point.y), [page transformForBox:_box]);
    NSPoint p = NSMakePoint(NSMinX(r) + shown.x * _scale, NSMaxY(r) - shown.y * _scale);
    return [self convertPoint:p fromView:_docView];
}
- (NSRect)convertRect:(NSRect)rect toPage:(PDFPage *)page
{
    NSPoint a = [self convertPoint:rect.origin toPage:page];
    NSPoint b = [self convertPoint:NSMakePoint(NSMaxX(rect), NSMaxY(rect)) toPage:page];
    return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y));
}
- (NSRect)convertRect:(NSRect)rect fromPage:(PDFPage *)page
{
    NSPoint a = [self convertPoint:rect.origin fromPage:page];
    NSPoint b = [self convertPoint:NSMakePoint(NSMaxX(rect), NSMaxY(rect)) fromPage:page];
    return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y));
}
- (NSArray<PDFPage *> *)visiblePages
{
    NSRect visible = _scroll.documentVisibleRect;
    NSMutableArray *pages = [NSMutableArray array];
    for (NSUInteger i = 0; i < _pageRects.count; i++)
        if (NSIntersectsRect(_pageRects[i].rectValue, visible))
            [pages addObject:[_document pageAtIndex:i]];
    return pages;
}

/* ---- the current page ---- */

- (PDFPage *)currentPage { return _currentPage; }
/* the page across the top of what's showing, or the most of it */
- (void)ferryUpdateCurrentPage
{
    if (!self.ferryContinuous || !_document.pageCount)
        return;
    NSRect visible = _scroll.documentVisibleRect;
    BOOL horizontal = _direction == kPDFDisplayDirectionHorizontal;
    NSPoint probe = horizontal ? NSMakePoint(NSMinX(visible) + 1, NSMidY(visible))
                               : NSMakePoint(NSMidX(visible), NSMinY(visible) + visible.size.height * 0.25);
    PDFPage *found = nil;
    CGFloat bestArea = 0;
    for (NSUInteger i = 0; i < _pageRects.count; i++) {
        NSRect r = _pageRects[i].rectValue;
        if (NSIsEmptyRect(r))
            continue;
        NSRect band = horizontal ? NSMakeRect(NSMinX(r), NSMinY(visible), r.size.width, visible.size.height)
                                 : NSMakeRect(NSMinX(visible), NSMinY(r), visible.size.width, r.size.height);
        if (NSPointInRect(probe, band)) {
            found = [_document pageAtIndex:i];
            break;
        }
        NSRect seen = NSIntersectionRect(r, visible);
        CGFloat area = seen.size.width * seen.size.height;
        if (area > bestArea) {
            bestArea = area;
            found = [_document pageAtIndex:i];
        }
    }
    if (found && found != _currentPage) {
        _currentPage = found;
        [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewPageChangedNotification object:self];
    }
}
- (void)ferryScrolled:(NSNotification *)n
{
    if (_laying)
        return;
    [self ferryUpdateCurrentPage];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewVisiblePagesChangedNotification object:self];
}
- (PDFDestination *)currentDestination
{
    PDFPage *page = _currentPage;
    if (!page)
        return nil;
    NSRect visible = _scroll.documentVisibleRect;
    NSRect r = [self ferryRectOfPage:page];
    NSPoint top = NSMakePoint(MAX(NSMinX(visible), NSMinX(r)), MAX(NSMinY(visible), NSMinY(r)));
    NSPoint at = [self convertPoint:[self convertPoint:top fromView:_docView] toPage:page];
    return [[[PDFDestination alloc] initWithPage:page atPoint:at] autorelease];
}

/* ---- going places ---- */

- (void)ferryScrollDocumentTo:(NSPoint)p
{
    NSClipView *clip = _scroll.contentView;
    NSRect proposed = clip.bounds;
    proposed.origin = p;
    proposed = [clip constrainBoundsRect:proposed];
    [clip scrollToPoint:proposed.origin];
    [_scroll reflectScrolledClipView:clip];
    [self ferryUpdateCurrentPage];
}
- (void)ferryShowPage:(PDFPage *)page
{
    if (!page)
        return;
    if (!self.ferryContinuous && page != _currentPage) {
        NSRect old = [self ferryRectOfPage:page];
        _currentPage = page;
        if (NSIsEmptyRect(old))
            [self layoutDocumentView];
        [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewPageChangedNotification object:self];
    }
}
- (void)ferryScrollToDestination:(PDFDestination *)d
{
    PDFPage *page = d.page;
    if (!page || [_document indexForPage:page] == NSNotFound)
        return;
    [self ferryShowPage:page];
    NSRect r = [self ferryRectOfPage:page];
    NSPoint pt = d.point;
    NSRect visible = _scroll.documentVisibleRect;
    NSPoint target = NSMakePoint(NSMinX(visible), NSMinY(r) - (_pageBreaks ? _margins.top * _scale : 0));
    if (pt.x != kPDFDestinationUnspecifiedValue || pt.y != kPDFDestinationUnspecifiedValue) {
        NSRect b = [page boundsForBox:_box];
        NSPoint q = NSMakePoint(pt.x == kPDFDestinationUnspecifiedValue ? NSMinX(b) : pt.x,
                                pt.y == kPDFDestinationUnspecifiedValue ? NSMaxY(b) : pt.y);
        NSPoint inDoc = [_docView convertPoint:[self convertPoint:q fromPage:page] fromView:self];
        if (pt.y != kPDFDestinationUnspecifiedValue)
            target.y = inDoc.y;
        if (pt.x != kPDFDestinationUnspecifiedValue && (inDoc.x < NSMinX(visible) || inDoc.x > NSMaxX(visible)))
            target.x = inDoc.x;
    }
    if (_direction == kPDFDisplayDirectionHorizontal && self.ferryContinuous)
        target = NSMakePoint(NSMinX(r) - (_pageBreaks ? _margins.left * _scale : 0), NSMinY(visible));
    [self ferryScrollDocumentTo:target];
    if (_currentPage != page) {
        _currentPage = page;
        [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewPageChangedNotification object:self];
    }
}
/* where it was, kept before a jump, so going back returns there */
- (void)ferryRemember
{
    PDFDestination *here = self.currentDestination;
    if (!here)
        return;
    if (_historyIndex < _history.count)
        [_history removeObjectsInRange:NSMakeRange(_historyIndex, _history.count - _historyIndex)];
    [_history addObject:here];
    _historyIndex = _history.count;
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewChangedHistoryNotification object:self];
}
- (void)goToDestination:(PDFDestination *)destination
{
    if (!destination.page)
        return;
    [self ferryRemember];
    [self ferryScrollToDestination:destination];
}
- (void)goToPage:(PDFPage *)page
{
    if (!page)
        return;
    [self ferryRemember];
    [self ferryScrollToDestination:[[[PDFDestination alloc]
                                       initWithPage:page
                                            atPoint:NSMakePoint(kPDFDestinationUnspecifiedValue,
                                                                kPDFDestinationUnspecifiedValue)] autorelease]];
}
- (void)goToRect:(NSRect)rect onPage:(PDFPage *)page
{
    if (!page)
        return;
    [self ferryRemember];
    [self ferryShowPage:page];
    NSRect r = [_docView convertRect:[self convertRect:rect fromPage:page] fromView:self];
    [_docView scrollRectToVisible:NSInsetRect(r, -20, -20)];
    [self ferryUpdateCurrentPage];
}
- (void)goToSelection:(PDFSelection *)selection
{
    PDFPage *page = selection.pages.firstObject;
    if (page)
        [self goToRect:[selection boundsForPage:page] onPage:page];
}
- (void)scrollSelectionToVisible:(id)sender { [self goToSelection:_selection]; }
- (NSUInteger)ferryCurrentIndex { return _currentPage ? [_document indexForPage:_currentPage] : 0; }
- (NSUInteger)ferryStep { return self.ferryTwoUp ? 2 : 1; }
- (BOOL)canGoToFirstPage { return _document.pageCount && self.ferryCurrentIndex > 0; }
- (BOOL)canGoToLastPage { return _document.pageCount && self.ferryCurrentIndex + 1 < _document.pageCount; }
- (BOOL)canGoToNextPage { return self.canGoToLastPage; }
- (BOOL)canGoToPreviousPage { return self.canGoToFirstPage; }
- (IBAction)goToFirstPage:(id)sender
{
    if (_document.pageCount)
        [self goToPage:[_document pageAtIndex:0]];
}
- (IBAction)goToLastPage:(id)sender
{
    if (_document.pageCount)
        [self goToPage:[_document pageAtIndex:_document.pageCount - 1]];
}
- (IBAction)goToNextPage:(id)sender
{
    if (self.canGoToNextPage)
        [self goToPage:[_document pageAtIndex:MIN(self.ferryCurrentIndex + self.ferryStep, _document.pageCount - 1)]];
}
- (IBAction)goToPreviousPage:(id)sender
{
    if (self.canGoToPreviousPage) {
        NSUInteger i = self.ferryCurrentIndex;
        [self goToPage:[_document pageAtIndex:i >= self.ferryStep ? i - self.ferryStep : 0]];
    }
}
- (BOOL)canGoBack { return _historyIndex > 0; }
- (BOOL)canGoForward { return _historyIndex + 1 < _history.count; }
- (IBAction)goBack:(id)sender
{
    if (!self.canGoBack)
        return;
    if (_historyIndex == _history.count) {
        PDFDestination *here = self.currentDestination;
        if (here)
            [_history addObject:here];
    }
    _historyIndex--;
    [self ferryScrollToDestination:_history[_historyIndex]];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewChangedHistoryNotification object:self];
}
- (IBAction)goForward:(id)sender
{
    if (!self.canGoForward)
        return;
    _historyIndex++;
    [self ferryScrollToDestination:_history[_historyIndex]];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewChangedHistoryNotification object:self];
}
/* Skim and others ask for the place in the history */
- (NSUInteger)currentHistoryIndex { return _historyIndex; }

/* ---- scale ---- */

- (CGFloat)scaleFactor { return _scale; }
- (void)setScaleFactor:(CGFloat)scale
{
    if ([_delegate respondsToSelector:@selector(PDFViewWillChangeScaleFactor:toScale:)])
        scale = [_delegate PDFViewWillChangeScaleFactor:self toScale:scale];
    scale = MAX(_minScale, MIN(_maxScale, scale));
    if (scale <= 0 || (fabs(scale - _scale) < 0.0001 && !_autoScales))
        return;
    PDFDestination *at = [[self.currentDestination retain] autorelease];
    _autoScales = NO;
    _scale = scale;
    [self layoutDocumentView];
    [self ferryScrollToDestination:at];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewScaleChangedNotification object:self];
}
- (CGFloat)minScaleFactor { return _minScale; }
- (void)setMinScaleFactor:(CGFloat)s { _minScale = MAX(0.01, s); }
- (CGFloat)maxScaleFactor { return _maxScale; }
- (void)setMaxScaleFactor:(CGFloat)s { _maxScale = MAX(_minScale, s); }
- (BOOL)autoScales { return _autoScales; }
- (void)setAutoScales:(BOOL)a
{
    if (a == _autoScales)
        return;
    PDFDestination *at = [[self.currentDestination retain] autorelease];
    _autoScales = a;
    [self layoutDocumentView];
    [self ferryScrollToDestination:at];
}
- (BOOL)canZoomIn { return _scale * M_SQRT2 <= _maxScale + 0.0001; }
- (BOOL)canZoomOut { return _scale / M_SQRT2 >= _minScale - 0.0001; }
- (IBAction)zoomIn:(id)sender
{
    if (self.canZoomIn)
        self.scaleFactor = _scale * M_SQRT2;
}
- (IBAction)zoomOut:(id)sender
{
    if (self.canZoomOut)
        self.scaleFactor = _scale / M_SQRT2;
}

/* ---- selections ---- */

- (PDFSelection *)currentSelection { return _selection; }
- (void)setCurrentSelection:(PDFSelection *)s
{
    if (s == _selection)
        return;
    NSArray *old = _selection.pages;
    [s retain];
    [_selection release];
    _selection = s;
    for (PDFPage *p in old)
        [self setNeedsDisplayForPage:p];
    for (PDFPage *p in s.pages)
        [self setNeedsDisplayForPage:p];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewSelectionChangedNotification object:self];
}
- (void)setCurrentSelection:(PDFSelection *)s animate:(BOOL)animate { self.currentSelection = s; }
- (void)clearSelection { self.currentSelection = nil; }
- (IBAction)selectAll:(id)sender { self.currentSelection = _document.selectionForEntireDocument; }
- (NSArray *)highlightedSelections { return _highlights; }
- (void)setHighlightedSelections:(NSArray *)h
{
    h = [h copy];
    [_highlights release];
    _highlights = h;
    [_docView setNeedsDisplay:YES];
}
- (IBAction)copy:(id)sender
{
    NSString *s = _selection.string;
    if (!s.length)
        return;
    if (!_document.allowsCopying) {
        [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewCopyPermissionNotification object:self];
        return;
    }
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setString:s forType:NSPasteboardTypeString];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL a = item.action;
    if (a == @selector(copy:))
        return _selection.string.length > 0;
    if (a == @selector(goToNextPage:))
        return self.canGoToNextPage;
    if (a == @selector(goToPreviousPage:))
        return self.canGoToPreviousPage;
    if (a == @selector(goBack:))
        return self.canGoBack;
    if (a == @selector(goForward:))
        return self.canGoForward;
    if (a == @selector(zoomIn:))
        return self.canZoomIn;
    if (a == @selector(zoomOut:))
        return self.canZoomOut;
    return YES;
}
- (void)takePasswordFrom:(id)sender
{
    NSString *password = [sender respondsToSelector:@selector(stringValue)] ? [sender stringValue] : nil;
    if (password && [_document unlockWithPassword:password]) {
        [self layoutDocumentView];
        [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewDocumentChangedNotification object:self];
    }
}

/* ---- the mouse ---- */

- (PDFAreaOfInterest)areaOfInterestForPoint:(NSPoint)point
{
    PDFPage *page = [self pageForPoint:point nearest:NO];
    if (!page)
        return kPDFNoArea;
    PDFAreaOfInterest area = kPDFPageArea;
    NSPoint p = [self convertPoint:point toPage:page];
    PDFAnnotation *a = [page annotationAtPoint:p];
    if (a) {
        area |= kPDFAnnotationArea;
        NSString *t = a.type;
        if ([t isEqualToString:@"Link"])
            area |= kPDFLinkArea;
        else if ([t isEqualToString:@"Widget"]) {
            area |= kPDFControlArea;
            if ([a.widgetFieldType isEqualToString:PDFAnnotationWidgetSubtypeText])
                area |= kPDFTextFieldArea;
        } else if ([t isEqualToString:@"Text"])
            area |= kPDFIconArea;
        else if ([t isEqualToString:@"Popup"])
            area |= kPDFPopupArea;
    }
    if ([page characterIndexAtPoint:p] != NSNotFound)
        area |= kPDFTextArea;
    return area;
}
- (PDFAreaOfInterest)areaOfInterestForMouse:(NSEvent *)event
{
    return [self areaOfInterestForPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}
- (void)setCursorForAreaOfInterest:(PDFAreaOfInterest)area
{
    if (area & kPDFLinkArea)
        [[NSCursor pointingHandCursor] set];
    else if (area & kPDFTextArea)
        [[NSCursor IBeamCursor] set];
    else
        [[NSCursor arrowCursor] set];
}
- (void)mouseMoved:(NSEvent *)e { [self setCursorForAreaOfInterest:[self areaOfInterestForMouse:e]]; }
- (PDFAnnotation *)ferryLinkAt:(NSPoint)point page:(PDFPage **)pageOut
{
    PDFPage *page = [self pageForPoint:point nearest:NO];
    if (pageOut)
        *pageOut = page;
    PDFAnnotation *a = [page annotationAtPoint:[self convertPoint:point toPage:page]];
    return [a.type isEqualToString:@"Link"] ? a : nil;
}
- (void)mouseDown:(NSEvent *)e
{
    NSPoint point = [self convertPoint:e.locationInWindow fromView:nil];
    PDFPage *page = nil;
    _downLink = [self ferryLinkAt:point page:&page];
    if (!page)
        page = [self pageForPoint:point nearest:YES];
    _downPage = page;
    _downPoint = page ? [self convertPoint:point toPage:page] : NSZeroPoint;
    _downClicks = e.clickCount;
    _dragged = NO;
    if (_downLink || !page)
        return;
    if (_downClicks == 2)
        self.currentSelection = [page selectionForWordAtPoint:_downPoint];
    else if (_downClicks >= 3)
        self.currentSelection = [page selectionForLineAtPoint:_downPoint];
    else if (e.modifierFlags & NSEventModifierFlagShift && _selection) {
        FerryPDFRange *first = [_selection ferryRanges].firstObject;
        NSInteger i = [page ferryCharacterIndexNearPoint:_downPoint];
        if (first && i != NSNotFound)
            self.currentSelection = [_document selectionFromPage:first->page atCharacterIndex:first->range.location
                                                          toPage:page
                                                atCharacterIndex:(NSUInteger)i];
    } else
        self.currentSelection = nil;
}
- (void)mouseDragged:(NSEvent *)e
{
    if (!_downPage)
        return;
    _dragged = YES;
    NSPoint point = [self convertPoint:e.locationInWindow fromView:nil];
    [self autoscroll:e];
    [_docView autoscroll:e];
    PDFPage *page = [self pageForPoint:point nearest:YES];
    if (!page)
        return;
    NSPoint p = [self convertPoint:point toPage:page];
    PDFSelectionGranularity g = _downClicks == 2   ? PDFSelectionGranularityWord
                                : _downClicks >= 3 ? PDFSelectionGranularityLine
                                                   : PDFSelectionGranularityCharacter;
    self.currentSelection = [_document selectionFromPage:_downPage atPoint:_downPoint toPage:page atPoint:p
                                         withGranularity:g];
}
- (void)mouseUp:(NSEvent *)e
{
    PDFAnnotation *link = _downLink;
    _downLink = nil;
    _downPage = nil;
    if (!link || _dragged)
        return;
    NSPoint point = [self convertPoint:e.locationInWindow fromView:nil];
    if ([self ferryLinkAt:point page:NULL] != link)
        return;
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewAnnotationWillHitNotification object:self
                                                      userInfo:@{@"PDFAnnotationHit" : link}];
    if (link.destination)
        [self goToDestination:link.destination];
    else if (link.URL)
        [self performAction:[[[PDFActionURL alloc] initWithURL:link.URL] autorelease]];
    else if (link.action)
        [self performAction:link.action];
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewAnnotationHitNotification object:self
                                                      userInfo:@{@"PDFAnnotationHit" : link}];
}
- (void)performAction:(PDFAction *)action
{
    if ([action isKindOfClass:[PDFActionGoTo class]]) {
        [self goToDestination:[(PDFActionGoTo *)action destination]];
    } else if ([action isKindOfClass:[PDFActionURL class]]) {
        NSURL *url = [(PDFActionURL *)action URL];
        if ([_delegate respondsToSelector:@selector(PDFViewWillClickOnLink:withURL:)])
            [_delegate PDFViewWillClickOnLink:self withURL:url];
        else if (url)
            [[NSWorkspace sharedWorkspace] openURL:url];
    } else if ([action isKindOfClass:[PDFActionNamed class]]) {
        switch ([(PDFActionNamed *)action name]) {
        case kPDFActionNamedNextPage:
            [self goToNextPage:nil];
            break;
        case kPDFActionNamedPreviousPage:
            [self goToPreviousPage:nil];
            break;
        case kPDFActionNamedFirstPage:
            [self goToFirstPage:nil];
            break;
        case kPDFActionNamedLastPage:
            [self goToLastPage:nil];
            break;
        case kPDFActionNamedGoBack:
            [self goBack:nil];
            break;
        case kPDFActionNamedGoForward:
            [self goForward:nil];
            break;
        case kPDFActionNamedZoomIn:
            [self zoomIn:nil];
            break;
        case kPDFActionNamedZoomOut:
            [self zoomOut:nil];
            break;
        case kPDFActionNamedFind:
            if ([_delegate respondsToSelector:@selector(PDFViewPerformFind:)])
                [_delegate PDFViewPerformFind:self];
            break;
        case kPDFActionNamedGoToPage:
            if ([_delegate respondsToSelector:@selector(PDFViewPerformGoToPage:)])
                [_delegate PDFViewPerformGoToPage:self];
            break;
        case kPDFActionNamedPrint:
            if ([_delegate respondsToSelector:@selector(PDFViewPerformPrint:)])
                [_delegate PDFViewPerformPrint:self];
            else
                [self printWithInfo:[NSPrintInfo sharedPrintInfo] autoRotate:YES];
            break;
        default:
            break;
        }
    } else if ([action isKindOfClass:[PDFActionRemoteGoTo class]]) {
        if ([_delegate respondsToSelector:@selector(PDFViewOpenPDF:forRemoteGoToAction:)])
            [_delegate PDFViewOpenPDF:self forRemoteGoToAction:(PDFActionRemoteGoTo *)action];
    }
}
- (NSMenuItem *)ferryItem:(NSString *)title action:(SEL)action
{
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""] autorelease];
    item.target = self;
    return item;
}
- (void)ferrySetModeFromMenu:(NSMenuItem *)item { self.displayMode = item.tag; }
- (void)ferryToggleAutoScale:(id)sender { self.autoScales = !_autoScales; }
- (NSMenu *)menuForEvent:(NSEvent *)event
{
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    if (_selection.string.length)
        [menu addItem:[self ferryItem:@"Copy" action:@selector(copy:)]];
    if (menu.numberOfItems)
        [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:[self ferryItem:@"Zoom In" action:@selector(zoomIn:)]];
    [menu addItem:[self ferryItem:@"Zoom Out" action:@selector(zoomOut:)]];
    NSMenuItem *fit = [self ferryItem:@"Automatically Resize" action:@selector(ferryToggleAutoScale:)];
    fit.state = _autoScales ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:fit];
    [menu addItem:[NSMenuItem separatorItem]];
    NSString *const modes[] = {@"Single Page", @"Single Page Continuous", @"Two Pages", @"Two Pages Continuous"};
    for (NSInteger i = 0; i < 4; i++) {
        NSMenuItem *m = [self ferryItem:modes[i] action:@selector(ferrySetModeFromMenu:)];
        m.tag = i;
        m.state = _mode == i ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:m];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:[self ferryItem:@"Next Page" action:@selector(goToNextPage:)]];
    [menu addItem:[self ferryItem:@"Previous Page" action:@selector(goToPreviousPage:)]];
    return menu;
}
- (void)rightMouseDown:(NSEvent *)e
{
    NSMenu *menu = [self menuForEvent:e];
    if (menu)
        [NSMenu popUpContextMenu:menu withEvent:e forView:self];
}

/* ---- keys and scrolling ---- */

- (void)ferryScrollBy:(NSPoint)d
{
    NSRect visible = _scroll.documentVisibleRect;
    [self ferryScrollDocumentTo:NSMakePoint(NSMinX(visible) + d.x, NSMinY(visible) + d.y)];
}
- (IBAction)scrollLineUp:(id)sender { [self ferryScrollBy:NSMakePoint(0, -40)]; }
- (IBAction)scrollLineDown:(id)sender { [self ferryScrollBy:NSMakePoint(0, 40)]; }
- (IBAction)scrollPageUp:(id)sender
{
    if (!self.ferryContinuous && _scroll.documentVisibleRect.origin.y <= 0.5)
        [self goToPreviousPage:sender];
    else
        [self ferryScrollBy:NSMakePoint(0, -(_scroll.documentVisibleRect.size.height - 40))];
}
- (IBAction)scrollPageDown:(id)sender
{
    NSRect v = _scroll.documentVisibleRect;
    if (!self.ferryContinuous && NSMaxY(v) >= NSHeight(_docView.frame) - 0.5)
        [self goToNextPage:sender];
    else
        [self ferryScrollBy:NSMakePoint(0, v.size.height - 40)];
}
- (IBAction)scrollToBeginningOfDocument:(id)sender
{
    if (self.ferryContinuous)
        [self ferryScrollDocumentTo:NSZeroPoint];
    else
        [self goToFirstPage:sender];
}
- (IBAction)scrollToEndOfDocument:(id)sender
{
    if (self.ferryContinuous)
        [self ferryScrollDocumentTo:NSMakePoint(0, NSHeight(_docView.frame))];
    else
        [self goToLastPage:sender];
}
- (void)moveUp:(id)sender { [self scrollLineUp:sender]; }
- (void)moveDown:(id)sender { [self scrollLineDown:sender]; }
- (void)moveLeft:(id)sender
{
    if (self.ferryContinuous && _direction == kPDFDisplayDirectionVertical &&
        NSWidth(_docView.frame) > _scroll.documentVisibleRect.size.width)
        [self ferryScrollBy:NSMakePoint(-40, 0)];
    else
        [self goToPreviousPage:sender];
}
- (void)moveRight:(id)sender
{
    if (self.ferryContinuous && _direction == kPDFDisplayDirectionVertical &&
        NSWidth(_docView.frame) > _scroll.documentVisibleRect.size.width)
        [self ferryScrollBy:NSMakePoint(40, 0)];
    else
        [self goToNextPage:sender];
}
- (void)keyDown:(NSEvent *)e
{
    NSString *chars = e.charactersIgnoringModifiers;
    unichar c = chars.length ? [chars characterAtIndex:0] : 0;
    BOOL shift = (e.modifierFlags & NSEventModifierFlagShift) != 0;
    switch (c) {
    case NSUpArrowFunctionKey:
        [self moveUp:nil];
        return;
    case NSDownArrowFunctionKey:
        [self moveDown:nil];
        return;
    case NSLeftArrowFunctionKey:
        [self moveLeft:nil];
        return;
    case NSRightArrowFunctionKey:
        [self moveRight:nil];
        return;
    case NSPageUpFunctionKey:
        [self scrollPageUp:nil];
        return;
    case NSPageDownFunctionKey:
        [self scrollPageDown:nil];
        return;
    case NSHomeFunctionKey:
        [self scrollToBeginningOfDocument:nil];
        return;
    case NSEndFunctionKey:
        [self scrollToEndOfDocument:nil];
        return;
    case ' ':
        if (shift)
            [self scrollPageUp:nil];
        else
            [self scrollPageDown:nil];
        return;
    default:
        [super keyDown:e];
    }
}

/* ---- printing ---- */

- (void)printWithInfo:(NSPrintInfo *)info autoRotate:(BOOL)rotate
{
    [self printWithInfo:info autoRotate:rotate pageScaling:kPDFPrintPageScaleNone];
}
- (void)printWithInfo:(NSPrintInfo *)info autoRotate:(BOOL)rotate pageScaling:(PDFPrintScalingMode)scale
{
    if (!_document.allowsPrinting) {
        [[NSNotificationCenter defaultCenter] postNotificationName:PDFViewPrintPermissionNotification object:self];
        return;
    }
    NSPrintOperation *op = [NSPrintOperation printOperationWithView:_docView printInfo:info ?: [NSPrintInfo sharedPrintInfo]];
    if ([_delegate respondsToSelector:@selector(PDFViewPrintJobTitle:)])
        op.jobTitle = [_delegate PDFViewPrintJobTitle:self];
    [op runOperationModalForWindow:self.window delegate:nil didRunSelector:NULL contextInfo:NULL];
}
@end
