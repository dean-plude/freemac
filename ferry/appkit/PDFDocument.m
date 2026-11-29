/* SPDX-License-Identifier: GPL-3.0-or-later
 * PDFKit's documents, pages, text selections, destinations, outlines and
 * actions (freemac 1.NEXT), written for freemac from Apple's public PDFKit
 * documentation and read and drawn by this system's Poppler; no Apple code
 * or headers were used. Built without ARC.
 *
 * A document reads its file once with Poppler and makes its pages when
 * they're first asked for, of the class -pageClass names, so a program's
 * own page class is the one it gets. A page's text, and the box each of its
 * characters sits in, come from Poppler's text layout, read the first time
 * they're needed; selections are stretches of those characters, so finding,
 * selecting with the mouse and copying all work on the same text. The
 * outline is read from the file's bookmarks, with named destinations looked
 * up. Pages are drawn by Poppler, white under them, then the annotations
 * this side draws (PDFAnnotation.m). */
#import "APDFKit.h"
#include <float.h>

const CGFloat kPDFDestinationUnspecifiedValue = FLT_MAX;

/* ---- names ---------------------------------------------------------------------- */

NSNotificationName const PDFDocumentDidUnlockNotification = @"PDFDocumentDidUnlock";
NSNotificationName const PDFDocumentDidBeginFindNotification = @"PDFDocumentDidBeginFind";
NSNotificationName const PDFDocumentDidEndFindNotification = @"PDFDocumentDidEndFind";
NSNotificationName const PDFDocumentDidBeginPageFindNotification = @"PDFDocumentDidBeginPageFind";
NSNotificationName const PDFDocumentDidEndPageFindNotification = @"PDFDocumentDidEndPageFind";
NSNotificationName const PDFDocumentDidFindMatchNotification = @"PDFDocumentDidFindMatch";
NSNotificationName const PDFDocumentDidBeginWriteNotification = @"PDFDocumentDidBeginWrite";
NSNotificationName const PDFDocumentDidEndWriteNotification = @"PDFDocumentDidEndWrite";
NSNotificationName const PDFDocumentDidBeginPageWriteNotification = @"PDFDocumentDidBeginPageWrite";
NSNotificationName const PDFDocumentDidEndPageWriteNotification = @"PDFDocumentDidEndPageWrite";
NSString *const PDFDocumentFoundSelectionKey = @"PDFDocumentFoundSelection";
NSString *const PDFDocumentPageIndexKey = @"PDFDocumentPageIndex";

PDFDocumentAttribute const PDFDocumentTitleAttribute = @"Title";
PDFDocumentAttribute const PDFDocumentAuthorAttribute = @"Author";
PDFDocumentAttribute const PDFDocumentSubjectAttribute = @"Subject";
PDFDocumentAttribute const PDFDocumentCreatorAttribute = @"Creator";
PDFDocumentAttribute const PDFDocumentProducerAttribute = @"Producer";
PDFDocumentAttribute const PDFDocumentCreationDateAttribute = @"CreationDate";
PDFDocumentAttribute const PDFDocumentModificationDateAttribute = @"ModDate";
PDFDocumentAttribute const PDFDocumentKeywordsAttribute = @"Keywords";

PDFDocumentWriteOption const PDFDocumentOwnerPasswordOption = @"OwnerPassword";
PDFDocumentWriteOption const PDFDocumentUserPasswordOption = @"UserPassword";
PDFDocumentWriteOption const PDFDocumentAccessPermissionsOption = @"AccessPermissions";
PDFDocumentWriteOption const PDFDocumentBurnInAnnotationsOption = @"BurnInAnnotations";
PDFDocumentWriteOption const PDFDocumentSaveTextFromOCROption = @"SaveTextFromOCR";
PDFDocumentWriteOption const PDFDocumentSaveImagesAsJPEGOption = @"SaveImagesAsJPEG";
PDFDocumentWriteOption const PDFDocumentOptimizeImagesForScreenOption = @"OptimizeImagesForScreen";

static NSString *take_string(char *s)
{
    if (!s)
        return nil;
    NSString *r = [NSString stringWithUTF8String:s];
    g_free(s);
    return r.length ? r : nil;
}

/* ---- destinations --------------------------------------------------------------------- */


id FerryPopplerGuard(void)
{
    static id guard;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        guard = [[NSObject alloc] init];
    });
    return guard;
}

@implementation PDFDestination {
    PDFPage *_page;
    NSPoint _point;
    CGFloat _zoom;
}
- (instancetype)initWithPage:(PDFPage *)page atPoint:(NSPoint)point
{
    if ((self = [super init])) {
        _page = [page retain];
        _point = point;
        _zoom = kPDFDestinationUnspecifiedValue;
    }
    return self;
}
- (void)dealloc
{
    [_page release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFDestination *d = [[PDFDestination alloc] initWithPage:_page atPoint:_point];
    d->_zoom = _zoom;
    return d;
}
- (PDFPage *)page { return _page; }
- (NSPoint)point { return _point; }
- (CGFloat)zoom { return _zoom; }
- (void)setZoom:(CGFloat)zoom { _zoom = zoom; }
/* earlier in the document reads first: by page, then top to bottom, then left to right */
- (NSComparisonResult)compare:(PDFDestination *)other
{
    NSUInteger a = [[_page document] indexForPage:_page], b = [[other.page document] indexForPage:other.page];
    if (a != b)
        return a < b ? NSOrderedAscending : NSOrderedDescending;
    NSPoint p = other.point;
    if (_point.y != p.y)
        return _point.y > p.y ? NSOrderedAscending : NSOrderedDescending;
    if (_point.x != p.x)
        return _point.x < p.x ? NSOrderedAscending : NSOrderedDescending;
    return NSOrderedSame;
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<PDFDestination page %lu at %@>",
                     (unsigned long)[[_page document] indexForPage:_page], NSStringFromPoint(_point)];
}
@end

/* A Poppler destination, as PDFKit's. */
static PDFDestination *destination_for(PDFDocument *doc, PopplerDest *dest)
{
    if (!dest)
        return nil;
    PopplerDest *found = NULL;
    if (dest->type == POPPLER_DEST_NAMED && dest->named_dest) {
        @synchronized(FerryPopplerGuard()) {
            found = poppler_document_find_dest([doc ferryPoppler], dest->named_dest);
        }
        if (!found)
            return nil;
        dest = found;
    }
    PDFDestination *d = nil;
    if (dest->page_num >= 1 && (NSUInteger)dest->page_num <= doc.pageCount) {
        CGFloat x = kPDFDestinationUnspecifiedValue, y = kPDFDestinationUnspecifiedValue;
        switch (dest->type) {
        case POPPLER_DEST_XYZ:
            if (dest->change_left)
                x = dest->left;
            if (dest->change_top)
                y = dest->top;
            break;
        case POPPLER_DEST_FITH:
        case POPPLER_DEST_FITBH:
            y = dest->top;
            break;
        case POPPLER_DEST_FITV:
        case POPPLER_DEST_FITBV:
            x = dest->left;
            break;
        case POPPLER_DEST_FITR:
            x = dest->left;
            y = dest->top;
            break;
        default:
            break;
        }
        d = [[[PDFDestination alloc] initWithPage:[doc pageAtIndex:dest->page_num - 1] atPoint:NSMakePoint(x, y)]
            autorelease];
        if (dest->type == POPPLER_DEST_XYZ && dest->change_zoom && dest->zoom > 0)
            d.zoom = dest->zoom;
    }
    if (found)
        poppler_dest_free(found);
    return d;
}

/* ---- actions ---------------------------------------------------------------------------- */

@implementation PDFAction
- (NSString *)type { return @"Unknown"; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end

@implementation PDFActionGoTo {
    PDFDestination *_destination;
}
- (instancetype)initWithDestination:(PDFDestination *)destination
{
    if ((self = [super init]))
        _destination = [destination retain];
    return self;
}
- (void)dealloc
{
    [_destination release];
    [super dealloc];
}
- (NSString *)type { return @"GoTo"; }
- (PDFDestination *)destination { return _destination; }
- (void)setDestination:(PDFDestination *)d
{
    [d retain];
    [_destination release];
    _destination = d;
}
@end

@implementation PDFActionURL {
    NSURL *_URL;
}
- (instancetype)initWithURL:(NSURL *)url
{
    if ((self = [super init]))
        _URL = [url copy];
    return self;
}
- (void)dealloc
{
    [_URL release];
    [super dealloc];
}
- (NSString *)type { return @"URI"; }
- (NSURL *)URL { return _URL; }
- (void)setURL:(NSURL *)url
{
    url = [url copy];
    [_URL release];
    _URL = url;
}
@end

@implementation PDFActionNamed {
    PDFActionNamedName _name;
}
- (instancetype)initWithName:(PDFActionNamedName)name
{
    if ((self = [super init]))
        _name = name;
    return self;
}
- (NSString *)type { return @"Named"; }
- (PDFActionNamedName)name { return _name; }
- (void)setName:(PDFActionNamedName)name { _name = name; }
@end

@implementation PDFActionRemoteGoTo {
    NSUInteger _pageIndex;
    NSPoint _point;
    NSURL *_URL;
}
- (instancetype)initWithPageIndex:(NSUInteger)pageIndex atPoint:(NSPoint)point fileURL:(NSURL *)url
{
    if ((self = [super init])) {
        _pageIndex = pageIndex;
        _point = point;
        _URL = [url copy];
    }
    return self;
}
- (void)dealloc
{
    [_URL release];
    [super dealloc];
}
- (NSString *)type { return @"GoToR"; }
- (NSUInteger)pageIndex { return _pageIndex; }
- (void)setPageIndex:(NSUInteger)i { _pageIndex = i; }
- (NSPoint)point { return _point; }
- (void)setPoint:(NSPoint)p { _point = p; }
- (NSURL *)URL { return _URL; }
- (void)setURL:(NSURL *)url
{
    url = [url copy];
    [_URL release];
    _URL = url;
}
@end

@implementation PDFActionResetForm {
    NSArray *_fields;
    BOOL _cleared;
}
- (instancetype)init { return [super init]; }
- (void)dealloc
{
    [_fields release];
    [super dealloc];
}
- (NSString *)type { return @"ResetForm"; }
- (NSArray *)fields { return _fields; }
- (void)setFields:(NSArray *)f
{
    f = [f copy];
    [_fields release];
    _fields = f;
}
- (BOOL)fieldsIncludedAreCleared { return _cleared; }
- (void)setFieldsIncludedAreCleared:(BOOL)c { _cleared = c; }
@end

static PDFActionNamedName named_action(const char *name)
{
    static const struct { const char *pdf; PDFActionNamedName name; } names[] = {
        {"NextPage", kPDFActionNamedNextPage},   {"PrevPage", kPDFActionNamedPreviousPage},
        {"FirstPage", kPDFActionNamedFirstPage}, {"LastPage", kPDFActionNamedLastPage},
        {"GoBack", kPDFActionNamedGoBack},       {"GoForward", kPDFActionNamedGoForward},
        {"GoToPage", kPDFActionNamedGoToPage},   {"Find", kPDFActionNamedFind},
        {"Print", kPDFActionNamedPrint},         {"ZoomIn", kPDFActionNamedZoomIn},
        {"ZoomOut", kPDFActionNamedZoomOut},
    };
    for (size_t i = 0; name && i < sizeof names / sizeof *names; i++)
        if (!strcmp(name, names[i].pdf))
            return names[i].name;
    return kPDFActionNamedNone;
}

/* A Poppler action, as PDFKit's (nil for kinds PDFKit has no class for). */
static PDFAction *action_for(PDFDocument *doc, PopplerAction *a)
{
    if (!a)
        return nil;
    switch (a->type) {
    case POPPLER_ACTION_GOTO_DEST: {
        PDFDestination *d = destination_for(doc, a->goto_dest.dest);
        return d ? [[[PDFActionGoTo alloc] initWithDestination:d] autorelease] : nil;
    }
    case POPPLER_ACTION_URI: {
        NSString *s = a->uri.uri ? [NSString stringWithUTF8String:a->uri.uri] : nil;
        NSURL *u = s ? [NSURL URLWithString:s] : nil;
        return u ? [[[PDFActionURL alloc] initWithURL:u] autorelease] : nil;
    }
    case POPPLER_ACTION_NAMED: {
        PDFActionNamedName n = named_action(a->named.named_dest);
        return n != kPDFActionNamedNone ? [[[PDFActionNamed alloc] initWithName:n] autorelease] : nil;
    }
    case POPPLER_ACTION_GOTO_REMOTE: {
        NSString *f = a->goto_remote.file_name ? [NSString stringWithUTF8String:a->goto_remote.file_name] : nil;
        PopplerDest *d = a->goto_remote.dest;
        if (!f)
            return nil;
        return [[[PDFActionRemoteGoTo alloc]
            initWithPageIndex:d && d->page_num > 0 ? d->page_num - 1 : 0
                      atPoint:NSMakePoint(d && d->change_left ? d->left : kPDFDestinationUnspecifiedValue,
                                          d && d->change_top ? d->top : kPDFDestinationUnspecifiedValue)
                      fileURL:[NSURL fileURLWithPath:f]] autorelease];
    }
    case POPPLER_ACTION_RESET_FORM:
        return [[[PDFActionResetForm alloc] init] autorelease];
    default:
        return nil;
    }
}

/* ---- outlines ----------------------------------------------------------------------- */

@implementation PDFOutline {
    PDFDocument *_document;  /* not retained */
    PDFOutline *_parent;     /* not retained */
    NSMutableArray *_children;
    NSString *_label;
    BOOL _open;
    PDFDestination *_destination;
    PDFAction *_action;
}
- (instancetype)init
{
    if ((self = [super init]))
        _children = [[NSMutableArray alloc] init];
    return self;
}
- (void)dealloc
{
    for (PDFOutline *c in _children)
        c->_parent = nil;
    [_children release];
    [_label release];
    [_destination release];
    [_action release];
    [super dealloc];
}
- (void)ferrySetDocument:(PDFDocument *)d
{
    _document = d;
    for (PDFOutline *c in _children)
        [c ferrySetDocument:d];
}
- (PDFDocument *)document { return _document; }
- (PDFOutline *)parent { return _parent; }
- (NSUInteger)numberOfChildren { return _children.count; }
- (NSUInteger)index { return _parent ? [_parent->_children indexOfObjectIdenticalTo:self] : 0; }
- (PDFOutline *)childAtIndex:(NSUInteger)i { return i < _children.count ? _children[i] : nil; }
- (void)insertChild:(PDFOutline *)child atIndex:(NSUInteger)i
{
    if (!child)
        return;
    [[child retain] autorelease];
    [child removeFromParent];
    if (i > _children.count)
        i = _children.count;
    [_children insertObject:child atIndex:i];
    child->_parent = self;
    [child ferrySetDocument:_document];
}
- (void)removeFromParent
{
    if (!_parent)
        return;
    PDFOutline *p = _parent;
    _parent = nil;
    [p->_children removeObjectIdenticalTo:self];
}
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)l
{
    l = [l copy];
    [_label release];
    _label = l;
}
- (BOOL)isOpen { return _open; }
- (void)setIsOpen:(BOOL)o { _open = o; }
- (PDFDestination *)destination
{
    if (!_destination && [_action isKindOfClass:[PDFActionGoTo class]])
        return [(PDFActionGoTo *)_action destination];
    return _destination;
}
- (void)setDestination:(PDFDestination *)d
{
    [d retain];
    [_destination release];
    _destination = d;
}
- (PDFAction *)action { return _action; }
- (void)setAction:(PDFAction *)a
{
    [a retain];
    [_action release];
    _action = a;
}
@end

static void read_outline(PDFDocument *doc, PDFOutline *parent, PopplerIndexIter *it)
{
    do {
        PopplerAction *a = poppler_index_iter_get_action(it);
        PDFOutline *o = [[PDFOutline alloc] init];
        if (a && a->any.title)
            o.label = [NSString stringWithUTF8String:a->any.title];
        PDFAction *action = action_for(doc, a);
        o.action = action;
        if ([action isKindOfClass:[PDFActionGoTo class]])
            o.destination = [(PDFActionGoTo *)action destination];
        o.isOpen = poppler_index_iter_is_open(it) != 0;
        [parent insertChild:o atIndex:parent.numberOfChildren];
        [o release];
        PopplerIndexIter *child = poppler_index_iter_get_child(it);
        if (child) {
            read_outline(doc, o, child);
            poppler_index_iter_free(child);
        }
        if (a)
            poppler_action_free(a);
    } while (poppler_index_iter_next(it));
}

/* ---- selections -------------------------------------------------------------------- */

@implementation FerryPDFRange
- (void)dealloc
{
    [page release];
    [super dealloc];
}
@end

static FerryPDFRange *new_range(PDFPage *page, NSRange r)
{
    FerryPDFRange *x = [[FerryPDFRange alloc] init];
    x->page = [page retain];
    x->range = r;
    return [x autorelease];
}

@implementation PDFSelection {
    PDFDocument *_document; /* not retained */
    NSMutableArray<FerryPDFRange *> *_ranges;
    NSColor *_color;
}
- (instancetype)initWithDocument:(PDFDocument *)document
{
    if ((self = [super init])) {
        _document = document;
        _ranges = [[NSMutableArray alloc] init];
    }
    return self;
}
- (instancetype)ferryInitWithPage:(PDFPage *)page range:(NSRange)range
{
    if ((self = [self initWithDocument:page.document]) && range.length)
        [_ranges addObject:new_range(page, range)];
    return self;
}
- (void)dealloc
{
    [_ranges release];
    [_color release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFSelection *s = [[[self class] alloc] initWithDocument:_document];
    for (FerryPDFRange *r in _ranges)
        [s->_ranges addObject:new_range(r->page, r->range)];
    s.color = _color;
    return s;
}
- (NSMutableArray *)ferryRanges { return _ranges; }
- (NSArray *)pages
{
    NSMutableArray *pages = [NSMutableArray array];
    for (FerryPDFRange *r in _ranges)
        if (![pages containsObject:r->page])
            [pages addObject:r->page];
    return pages;
}
- (NSColor *)color { return _color; }
- (void)setColor:(NSColor *)c
{
    [c retain];
    [_color release];
    _color = c;
}
- (NSString *)string
{
    NSMutableString *s = [NSMutableString string];
    for (FerryPDFRange *r in _ranges) {
        NSString *text = r->page.string;
        if (NSMaxRange(r->range) > text.length)
            continue;
        if (s.length && ![s hasSuffix:@"\n"])
            [s appendString:@"\n"];
        [s appendString:[text substringWithRange:r->range]];
    }
    return s;
}
- (NSAttributedString *)attributedString
{
    return [[[NSAttributedString alloc] initWithString:self.string] autorelease];
}
- (NSRect)boundsForPage:(PDFPage *)page
{
    NSRect u = NSZeroRect;
    for (FerryPDFRange *r in _ranges) {
        if (r->page != page)
            continue;
        const NSRect *rects = [page ferryCharacterRects];
        NSUInteger n = page.string.length;
        for (NSUInteger i = r->range.location; rects && i < NSMaxRange(r->range) && i < n; i++) {
            if (NSIsEmptyRect(rects[i]))
                continue;
            u = NSIsEmptyRect(u) ? rects[i] : NSUnionRect(u, rects[i]);
        }
    }
    return u;
}
- (NSUInteger)numberOfTextRangesOnPage:(PDFPage *)page
{
    NSUInteger n = 0;
    for (FerryPDFRange *r in _ranges)
        if (r->page == page)
            n++;
    return n;
}
- (NSRange)rangeAtIndex:(NSUInteger)index onPage:(PDFPage *)page
{
    for (FerryPDFRange *r in _ranges)
        if (r->page == page && index-- == 0)
            return r->range;
    return NSMakeRange(NSNotFound, 0);
}
- (NSArray *)selectionsByLine
{
    NSMutableArray *lines = [NSMutableArray array];
    for (FerryPDFRange *r in _ranges) {
        NSString *text = r->page.string;
        NSUInteger start = r->range.location, end = MIN(NSMaxRange(r->range), text.length);
        NSUInteger i = start;
        while (i < end) {
            NSUInteger j = i;
            while (j < end && [text characterAtIndex:j] != '\n')
                j++;
            if (j > i) {
                PDFSelection *line = [[PDFSelection alloc] ferryInitWithPage:r->page range:NSMakeRange(i, j - i)];
                [lines addObject:line];
                [line release];
            }
            i = j + 1;
        }
    }
    return lines;
}
/* a stretch joins one it touches on the same page */
- (void)ferryAdd:(FerryPDFRange *)add
{
    for (FerryPDFRange *r in _ranges) {
        if (r->page != add->page)
            continue;
        if (add->range.location <= NSMaxRange(r->range) && r->range.location <= NSMaxRange(add->range)) {
            r->range = NSUnionRange(r->range, add->range);
            return;
        }
    }
    [_ranges addObject:new_range(add->page, add->range)];
}
- (void)addSelection:(PDFSelection *)s
{
    for (FerryPDFRange *r in [s ferryRanges])
        [self ferryAdd:r];
    [_ranges sortUsingComparator:^NSComparisonResult(FerryPDFRange *a, FerryPDFRange *b) {
        NSUInteger ia = [_document indexForPage:a->page], ib = [_document indexForPage:b->page];
        if (ia != ib)
            return ia < ib ? NSOrderedAscending : NSOrderedDescending;
        return a->range.location < b->range.location ? NSOrderedAscending
               : a->range.location > b->range.location ? NSOrderedDescending : NSOrderedSame;
    }];
}
- (void)addSelections:(NSArray *)selections
{
    for (PDFSelection *s in selections)
        [self addSelection:s];
}
- (void)extendSelectionAtEnd:(NSInteger)n
{
    FerryPDFRange *r = _ranges.lastObject;
    if (!r)
        return;
    NSInteger len = (NSInteger)r->range.length + n, max = (NSInteger)(r->page.string.length - r->range.location);
    r->range.length = (NSUInteger)MAX(0, MIN(len, max));
}
- (void)extendSelectionAtStart:(NSInteger)n
{
    FerryPDFRange *r = _ranges.firstObject;
    if (!r)
        return;
    NSInteger loc = (NSInteger)r->range.location - n, end = (NSInteger)NSMaxRange(r->range);
    loc = MAX(0, MIN(loc, end));
    r->range = NSMakeRange((NSUInteger)loc, (NSUInteger)(end - loc));
}
- (void)extendSelectionForLineBoundaries
{
    for (FerryPDFRange *r in _ranges) {
        NSString *text = r->page.string;
        NSUInteger start = r->range.location, end = MIN(NSMaxRange(r->range), text.length);
        while (start > 0 && [text characterAtIndex:start - 1] != '\n')
            start--;
        while (end < text.length && [text characterAtIndex:end] != '\n')
            end++;
        r->range = NSMakeRange(start, end - start);
    }
}
- (void)drawForPage:(PDFPage *)page active:(BOOL)active
{
    [self drawForPage:page withBox:kPDFDisplayBoxCropBox active:active];
}
/* in page space: a box over each line's characters */
- (void)drawForPage:(PDFPage *)page withBox:(PDFDisplayBox)box active:(BOOL)active
{
    NSColor *c = _color ?: (active ? [NSColor selectedTextBackgroundColor]
                                   : [NSColor colorWithCalibratedWhite:0.8 alpha:1]);
    CGContextRef cg = ferry_pdf_current_context();
    CGContextSaveGState(cg);
    CGContextSetBlendMode(cg, kCGBlendModeMultiply);
    [c setFill];
    for (PDFSelection *line in self.selectionsByLine) {
        FerryPDFRange *r = [line ferryRanges].firstObject;
        if (r && r->page == page)
            NSRectFill([line boundsForPage:page]);
    }
    CGContextRestoreGState(cg);
}
- (NSString *)description { return [NSString stringWithFormat:@"<PDFSelection \"%@\">", self.string]; }
@end

/* ---- pages ------------------------------------------------------------------------- */

@implementation PDFPage {
    PDFDocument *_document; /* not retained: the document holds its pages */
    PopplerPage *_poppler;
    NSImage *_image;
    double _width, _height;
    NSRect _boxes[5];
    BOOL _boxSet[5];
    NSInteger _rotation;
    NSMutableArray *_annotations;
    BOOL _annotationsRead;
    BOOL _displaysAnnotations;
    NSString *_string;
    NSRect *_rects;
    BOOL _textRead;
}
- (instancetype)init
{
    if ((self = [super init])) {
        _width = 612;
        _height = 792;
        _displaysAnnotations = YES;
    }
    return self;
}
- (instancetype)initWithImage:(NSImage *)image { return [self initWithImage:image options:nil]; }
- (instancetype)initWithImage:(NSImage *)image options:(NSDictionary *)options
{
    if ((self = [self init])) {
        _image = [image retain];
        _width = image.size.width;
        _height = image.size.height;
        _textRead = YES;
        _annotationsRead = YES;
    }
    return self;
}
- (void)dealloc
{
    for (PDFAnnotation *a in _annotations) {
        a.page = nil;
        [a ferryForgetFile];
    }
    [_annotations release];
    if (_poppler)
        g_object_unref(_poppler);
    [_image release];
    [_string release];
    free(_rects);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFPage *p = [[[self class] alloc] init];
    if (_poppler)
        p->_poppler = g_object_ref(_poppler);
    p->_image = [_image retain];
    p->_width = _width;
    p->_height = _height;
    memcpy(p->_boxes, _boxes, sizeof _boxes);
    memcpy(p->_boxSet, _boxSet, sizeof _boxSet);
    p->_rotation = _rotation;
    p->_annotationsRead = YES;
    p->_annotations = [[NSMutableArray alloc] init];
    for (PDFAnnotation *a in self.annotations)
        if (![a ferryDrawnByPoppler])
            [p addAnnotation:[[a copy] autorelease]];
    return p;
}
- (void)ferrySetDocument:(PDFDocument *)document poppler:(PopplerPage *)page
{
    _document = document;
    if (page) {
        _poppler = page;
        poppler_page_get_size(page, &_width, &_height);
    }
}
- (void)ferrySetDocument:(PDFDocument *)document { _document = document; }
- (PopplerPage *)ferryPoppler { return _poppler; }
- (PDFDocument *)document { return _document; }
- (CGPDFPageRef)pageRef
{
    CGPDFDocumentRef d = _document.documentRef;
    NSUInteger i = [_document indexForPage:self];
    return d && i != NSNotFound ? CGPDFDocumentGetPage(d, i + 1) : NULL;
}
- (NSString *)label
{
    NSString *l = _poppler ? take_string(poppler_page_get_label(_poppler)) : nil;
    if (l)
        return l;
    NSUInteger i = [_document indexForPage:self];
    return i != NSNotFound ? [NSString stringWithFormat:@"%lu", (unsigned long)i + 1] : nil;
}
- (NSRect)boundsForBox:(PDFDisplayBox)box
{
    if (box < 0 || box > kPDFDisplayBoxArtBox)
        box = kPDFDisplayBoxCropBox;
    if (_boxSet[box])
        return _boxes[box];
    /* the crop box stands in for the others it holds, and the media box for it */
    if (box != kPDFDisplayBoxMediaBox && box != kPDFDisplayBoxCropBox && _boxSet[kPDFDisplayBoxCropBox])
        return _boxes[kPDFDisplayBoxCropBox];
    if (box != kPDFDisplayBoxMediaBox && _boxSet[kPDFDisplayBoxMediaBox])
        return _boxes[kPDFDisplayBoxMediaBox];
    return NSMakeRect(0, 0, _width, _height);
}
- (void)setBounds:(NSRect)bounds forBox:(PDFDisplayBox)box
{
    if (box < 0 || box > kPDFDisplayBoxArtBox)
        return;
    _boxes[box] = bounds;
    _boxSet[box] = !NSIsEmptyRect(bounds);
}
- (NSInteger)rotation { return _rotation; }
- (void)setRotation:(NSInteger)r
{
    r %= 360;
    if (r < 0)
        r += 360;
    _rotation = (r / 90) * 90;
}
- (NSRect)ferryDisplayedBounds:(PDFDisplayBox)box
{
    NSRect b = [self boundsForBox:box];
    return _rotation % 180 ? NSMakeRect(0, 0, b.size.height, b.size.width) : NSMakeRect(0, 0, b.size.width, b.size.height);
}
/* from page space into the box once turned, with its corner at the origin */
- (CGAffineTransform)transformForBox:(PDFDisplayBox)box
{
    NSRect b = [self boundsForBox:box];
    CGFloat x = b.origin.x, y = b.origin.y, w = b.size.width, h = b.size.height;
    switch (_rotation) {
    case 90:
        return CGAffineTransformMake(0, -1, 1, 0, -y, w + x);
    case 180:
        return CGAffineTransformMake(-1, 0, 0, -1, w + x, h + y);
    case 270:
        return CGAffineTransformMake(0, 1, -1, 0, h + y, -x);
    default:
        return CGAffineTransformMake(1, 0, 0, 1, -x, -y);
    }
}
- (void)transformContext:(CGContextRef)context forBox:(PDFDisplayBox)box
{
    if (context)
        CGContextConcatCTM(context, [self transformForBox:box]);
}
- (void)transformContextForBox:(PDFDisplayBox)box { [self transformContext:ferry_pdf_current_context() forBox:box]; }

/* Draws the page into the box once turned, its corner at the origin: white
 * paper, then the page, then the annotations drawn this side. */
- (void)drawWithBox:(PDFDisplayBox)box toContext:(CGContextRef)context
{
    if (!context)
        return;
    NSRect shown = [self ferryDisplayedBounds:box];
    CGContextSaveGState(context);
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillRect(context, NSRectToCGRect(shown));
    CGContextClipToRect(context, NSRectToCGRect(shown));
    [self transformContext:context forBox:box];
    if (_poppler) {
        CGContextSaveGState(context);
        /* Poppler draws its crop box from the top, with y going down */
        CGContextTranslateCTM(context, 0, _height);
        CGContextScaleCTM(context, 1, -1);
        GContext *g = (GContext *)context;
        GContextWillDraw(g);
        cairo_save(g->cr);
        @synchronized(FerryPopplerGuard()) {
            poppler_page_render(_poppler, g->cr);
        }
        cairo_restore(g->cr);
        GContextDidDraw(g);
        CGContextRestoreGState(context);
    } else if (_image) {
        NSGraphicsContext *saved = [NSGraphicsContext currentContext];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:context flipped:NO]];
        [_image drawInRect:NSMakeRect(0, 0, _width, _height)];
        [NSGraphicsContext setCurrentContext:saved];
    }
    if (_displaysAnnotations)
        for (PDFAnnotation *a in self.annotations)
            if (a.shouldDisplay && ![a ferryDrawnByPoppler])
                [a drawWithBox:box inContext:context];
    CGContextRestoreGState(context);
}
- (void)drawWithBox:(PDFDisplayBox)box { [self drawWithBox:box toContext:ferry_pdf_current_context()]; }
- (NSImage *)thumbnailOfSize:(NSSize)size forBox:(PDFDisplayBox)box
{
    NSRect shown = [self ferryDisplayedBounds:box];
    if (shown.size.width <= 0 || shown.size.height <= 0 || size.width <= 0 || size.height <= 0)
        return nil;
    CGFloat s = MIN(size.width / shown.size.width, size.height / shown.size.height);
    NSSize px = NSMakeSize(MAX(1, round(shown.size.width * s)), MAX(1, round(shown.size.height * s)));
    NSImage *image = [[[NSImage alloc] initWithSize:px] autorelease];
    [image lockFocus];
    CGContextRef c = ferry_pdf_current_context();
    CGContextScaleCTM(c, s, s);
    [self drawWithBox:box toContext:c];
    [image unlockFocus];
    return image;
}
- (NSData *)dataRepresentation
{
    PDFDocument *d = [[[PDFDocument alloc] init] autorelease];
    [d insertPage:[[self copy] autorelease] atIndex:0];
    return [d dataRepresentation];
}

/* ---- the text ---- */

- (void)ferryReadText
{
    @synchronized(FerryPopplerGuard()) {
        [self ferryReadTextGuarded];
    }
}
- (void)ferryReadTextGuarded
{
    if (_textRead)
        return;
    _textRead = YES;
    char *utf8 = _poppler ? poppler_page_get_text(_poppler) : NULL;
    _string = [(utf8 ? [NSString stringWithUTF8String:utf8] : @"") copy];
    PopplerRectangle *boxes = NULL;
    unsigned int n = 0;
    if (utf8 && _string.length && poppler_page_get_text_layout(_poppler, &boxes, &n) && boxes) {
        /* a box for each character Poppler counts; a character past the
         * 16-bit range takes two of NSString's units, each with its box */
        _rects = calloc(_string.length, sizeof(NSRect));
        NSUInteger unit = 0;
        const unsigned char *p = (const unsigned char *)utf8;
        for (unsigned int i = 0; i < n && *p && unit < _string.length; i++) {
            unsigned char c = *p;
            int bytes = c < 0x80 ? 1 : c < 0xe0 ? 2 : c < 0xf0 ? 3 : 4;
            PopplerRectangle r = boxes[i];
            NSRect rect = NSMakeRect(r.x1, _height - r.y2, r.x2 - r.x1, r.y2 - r.y1);
            _rects[unit++] = rect;
            if (bytes == 4 && unit < _string.length)
                _rects[unit++] = rect;
            for (int k = 0; k < bytes && *p; k++)
                p++;
        }
        g_free(boxes);
    }
    g_free(utf8);
}
- (NSString *)string
{
    [self ferryReadText];
    return _string;
}
- (NSAttributedString *)attributedString
{
    return [[[NSAttributedString alloc] initWithString:self.string] autorelease];
}
- (NSUInteger)numberOfCharacters { return self.string.length; }
- (const NSRect *)ferryCharacterRects
{
    [self ferryReadText];
    return _rects;
}
- (NSRect)characterBoundsAtIndex:(NSInteger)i
{
    const NSRect *r = [self ferryCharacterRects];
    return r && i >= 0 && (NSUInteger)i < _string.length ? r[i] : NSZeroRect;
}
- (NSInteger)characterIndexAtPoint:(NSPoint)point
{
    const NSRect *r = [self ferryCharacterRects];
    for (NSUInteger i = 0; r && i < _string.length; i++)
        if ([_string characterAtIndex:i] != '\n' && NSPointInRect(point, r[i]))
            return (NSInteger)i;
    return NSNotFound;
}
/* the character the point is on, or else the nearest one on the nearest line */
- (NSInteger)ferryCharacterIndexNearPoint:(NSPoint)point
{
    const NSRect *r = [self ferryCharacterRects];
    NSInteger best = NSNotFound;
    CGFloat bestScore = CGFLOAT_MAX;
    for (NSUInteger i = 0; r && i < _string.length; i++) {
        if (NSIsEmptyRect(r[i]) || [_string characterAtIndex:i] == '\n')
            continue;
        CGFloat dy = point.y < NSMinY(r[i]) ? NSMinY(r[i]) - point.y : point.y > NSMaxY(r[i]) ? point.y - NSMaxY(r[i]) : 0;
        CGFloat dx = point.x < NSMinX(r[i]) ? NSMinX(r[i]) - point.x : point.x > NSMaxX(r[i]) ? point.x - NSMaxX(r[i]) : 0;
        CGFloat score = dy * 1000 + dx;
        if (score < bestScore) {
            bestScore = score;
            best = (NSInteger)i;
        }
    }
    return best;
}
static BOOL is_word_char(unichar c)
{
    return [[NSCharacterSet alphanumericCharacterSet] characterIsMember:c] || c == '\'' || c == 0x2019;
}
- (PDFSelection *)selectionForRange:(NSRange)range
{
    NSUInteger n = self.string.length;
    if (range.location >= n)
        return nil;
    if (NSMaxRange(range) > n)
        range.length = n - range.location;
    return [[[PDFSelection alloc] ferryInitWithPage:self range:range] autorelease];
}
- (PDFSelection *)selectionForRect:(NSRect)rect
{
    const NSRect *r = [self ferryCharacterRects];
    PDFSelection *s = [[[PDFSelection alloc] initWithDocument:_document] autorelease];
    NSUInteger start = NSNotFound;
    for (NSUInteger i = 0; r && i <= _string.length; i++) {
        BOOL in = i < _string.length && !NSIsEmptyRect(r[i]) &&
                  NSPointInRect(NSMakePoint(NSMidX(r[i]), NSMidY(r[i])), rect);
        if (in && start == NSNotFound)
            start = i;
        else if (!in && start != NSNotFound) {
            [s addSelection:[self selectionForRange:NSMakeRange(start, i - start)]];
            start = NSNotFound;
        }
    }
    return [s ferryRanges].count ? s : nil;
}
- (PDFSelection *)selectionForWordAtPoint:(NSPoint)point
{
    NSInteger i = [self characterIndexAtPoint:point];
    if (i == NSNotFound)
        return nil;
    NSString *t = _string;
    NSUInteger start = (NSUInteger)i, end = (NSUInteger)i + 1;
    if (is_word_char([t characterAtIndex:i])) {
        while (start > 0 && is_word_char([t characterAtIndex:start - 1]))
            start--;
        while (end < t.length && is_word_char([t characterAtIndex:end]))
            end++;
    }
    return [self selectionForRange:NSMakeRange(start, end - start)];
}
- (PDFSelection *)selectionForLineAtPoint:(NSPoint)point
{
    NSInteger i = [self characterIndexAtPoint:point];
    if (i == NSNotFound)
        i = [self ferryCharacterIndexNearPoint:point];
    if (i == NSNotFound)
        return nil;
    PDFSelection *s = [self selectionForRange:NSMakeRange((NSUInteger)i, 1)];
    [s extendSelectionForLineBoundaries];
    return s;
}
- (PDFSelection *)selectionFromPoint:(NSPoint)a toPoint:(NSPoint)b
{
    return [self selectionFromPoint:a toPoint:b type:PDFSelectionGranularityCharacter];
}
- (PDFSelection *)selectionFromPoint:(NSPoint)a toPoint:(NSPoint)b type:(PDFSelectionGranularity)type
{
    NSInteger i = [self ferryCharacterIndexNearPoint:a], j = [self ferryCharacterIndexNearPoint:b];
    if (i == NSNotFound || j == NSNotFound)
        return nil;
    NSUInteger lo = (NSUInteger)MIN(i, j), hi = (NSUInteger)MAX(i, j) + 1;
    if (type == PDFSelectionGranularityWord) {
        while (lo > 0 && is_word_char([_string characterAtIndex:lo - 1]))
            lo--;
        while (hi < _string.length && is_word_char([_string characterAtIndex:hi]))
            hi++;
    }
    PDFSelection *s = [self selectionForRange:NSMakeRange(lo, hi - lo)];
    if (type == PDFSelectionGranularityLine)
        [s extendSelectionForLineBoundaries];
    return s;
}

/* ---- annotations ---- */

- (void)ferryReadAnnotations
{
    @synchronized(FerryPopplerGuard()) {
        [self ferryReadAnnotationsGuarded];
    }
}
- (void)ferryReadAnnotationsGuarded
{
    if (_annotationsRead)
        return;
    _annotationsRead = YES;
    _annotations = [[NSMutableArray alloc] init];
    if (!_poppler)
        return;
    /* links, with where they go */
    GList *links = poppler_page_get_link_mapping(_poppler);
    GList *annots = poppler_page_get_annot_mapping(_poppler);
    for (GList *l = links; l; l = l->next) {
        PopplerLinkMapping *m = l->data;
        NSRect r = NSMakeRect(m->area.x1, m->area.y1, m->area.x2 - m->area.x1, m->area.y2 - m->area.y1);
        PDFAnnotation *a = [[PDFAnnotation alloc] initWithBounds:r forType:PDFAnnotationSubtypeLink withProperties:nil];
        PDFAction *action = action_for(_document, m->action);
        if ([action isKindOfClass:[PDFActionGoTo class]])
            a.destination = [(PDFActionGoTo *)action destination];
        else if ([action isKindOfClass:[PDFActionURL class]])
            a.URL = [(PDFActionURL *)action URL];
        else
            a.action = action;
        for (GList *k = annots; k; k = k->next) {
            PopplerAnnotMapping *am = k->data;
            if (poppler_annot_get_annot_type(am->annot) == POPPLER_ANNOT_LINK &&
                fabs(am->area.x1 - m->area.x1) < 0.5 && fabs(am->area.y1 - m->area.y1) < 0.5 &&
                fabs(am->area.x2 - m->area.x2) < 0.5 && fabs(am->area.y2 - m->area.y2) < 0.5) {
                [a ferryTieToFile:am->annot];
                break;
            }
        }
        if (![a ferryDrawnByPoppler])
            [a ferryTieToFile:NULL];
        a.page = self;
        [_annotations addObject:a];
        [a release];
    }
    poppler_page_free_link_mapping(links);
    static const struct { PopplerAnnotType kind; NSString *const *type; } kinds[] = {
        {POPPLER_ANNOT_TEXT, &PDFAnnotationSubtypeText},           {POPPLER_ANNOT_FREE_TEXT, &PDFAnnotationSubtypeFreeText},
        {POPPLER_ANNOT_LINE, &PDFAnnotationSubtypeLine},           {POPPLER_ANNOT_SQUARE, &PDFAnnotationSubtypeSquare},
        {POPPLER_ANNOT_CIRCLE, &PDFAnnotationSubtypeCircle},       {POPPLER_ANNOT_HIGHLIGHT, &PDFAnnotationSubtypeHighlight},
        {POPPLER_ANNOT_UNDERLINE, &PDFAnnotationSubtypeUnderline}, {POPPLER_ANNOT_STRIKE_OUT, &PDFAnnotationSubtypeStrikeOut},
        {POPPLER_ANNOT_STAMP, &PDFAnnotationSubtypeStamp},         {POPPLER_ANNOT_INK, &PDFAnnotationSubtypeInk},
    };
    for (GList *k = annots; k; k = k->next) {
        PopplerAnnotMapping *am = k->data;
        PopplerAnnotType kind = poppler_annot_get_annot_type(am->annot);
        NSString *type = nil;
        for (size_t i = 0; i < sizeof kinds / sizeof *kinds; i++)
            if (kinds[i].kind == kind)
                type = *kinds[i].type;
        if (!type)
            continue; /* links came above; popups belong to their note; forms show as the file draws them */
        NSRect r = NSMakeRect(am->area.x1, am->area.y1, am->area.x2 - am->area.x1, am->area.y2 - am->area.y1);
        Class cls = [PDFAnnotation class];
        id<PDFDocumentDelegate> delegate = _document.delegate;
        if ([delegate respondsToSelector:@selector(classForAnnotationType:)])
            cls = [delegate classForAnnotationType:[type substringFromIndex:1]] ?: cls;
        PDFAnnotation *a = [[cls alloc] initWithBounds:r forType:type withProperties:nil];
        a.contents = take_string(poppler_annot_get_contents(am->annot));
        a.userName = take_string(poppler_annot_markup_get_label(am->annot));
        PopplerColor *c = poppler_annot_get_color(am->annot);
        if (c) {
            a.color = [NSColor colorWithCalibratedRed:c->red / 65535.0 green:c->green / 65535.0 blue:c->blue / 65535.0
                                                alpha:1];
            g_free(c);
        }
        unsigned int flags = poppler_annot_get_flags(am->annot);
        a.shouldDisplay = !(flags & POPPLER_ANNOT_FLAG_HIDDEN);
        a.shouldPrint = (flags & POPPLER_ANNOT_FLAG_PRINT) != 0;
        [a ferryTieToFile:am->annot];
        a.page = self;
        [_annotations addObject:a];
        [a release];
    }
    poppler_page_free_annot_mapping(annots);
}
- (NSArray *)annotations
{
    [self ferryReadAnnotations];
    return [[_annotations copy] autorelease];
}
- (BOOL)displaysAnnotations { return _displaysAnnotations; }
- (void)setDisplaysAnnotations:(BOOL)d { _displaysAnnotations = d; }
- (void)addAnnotation:(PDFAnnotation *)a
{
    if (!a)
        return;
    [self ferryReadAnnotations];
    if (a.page && a.page != self)
        [a.page removeAnnotation:a];
    if (![_annotations containsObject:a])
        [_annotations addObject:a];
    a.page = self;
}
- (void)removeAnnotation:(PDFAnnotation *)a
{
    [self ferryReadAnnotations];
    if (![_annotations containsObject:a])
        return;
    [[a retain] autorelease];
    [a ferryLeaveFile];
    [_annotations removeObject:a];
    if (a.page == self)
        a.page = nil;
}
- (PDFAnnotation *)annotationAtPoint:(NSPoint)point
{
    NSArray *all = self.annotations;
    for (PDFAnnotation *a in all.reverseObjectEnumerator)
        if (a.shouldDisplay && ![a.type isEqualToString:@"Popup"] && NSPointInRect(point, a.bounds))
            return a;
    return nil;
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %p page %@>", [self class], self, self.label];
}
@end

/* ---- documents --------------------------------------------------------------------- */

/* SearchKit's way into PDFs (freemac 1.NEXT, BibDesk): SKIndexAddDocument
 * asks this for a file's text, which for a PDF is every page's. */
static CFStringRef ferry_pdf_text_for_search(CFURLRef url, CFStringRef mime)
{
    NSURL *u = (NSURL *)url;
    NSString *ext = [[u pathExtension] lowercaseString];
    if (![u isFileURL] || !([ext isEqual:@"pdf"] || [(NSString *)mime isEqual:@"application/pdf"]))
        return NULL;
    @autoreleasepool {
        PDFDocument *doc = [[PDFDocument alloc] initWithURL:u];
        NSString *text = [[doc string] copy];
        [doc release];
        return (CFStringRef)text;
    }
}
__attribute__((constructor)) static void ferry_pdf_offer_text_to_search(void)
{
    FerrySearchKitSetTextExtractor(ferry_pdf_text_for_search);
}

@implementation PDFDocument {
    NSData *_data;            /* Poppler reads from it for as long as the document lives */
    PopplerDocument *_poppler;
    NSMutableArray *_pages;   /* PDFPage, or NSNull until a page is first asked for */
    NSURL *_url;
    NSDictionary *_attributes;
    id<PDFDocumentDelegate> _delegate;
    PDFOutline *_outline;
    BOOL _outlineRead, _encrypted, _locked, _fileChanged, _finding, _cancelFind;
    CGPDFDocumentRef _cg;
}

- (instancetype)init
{
    if ((self = [super init]))
        _pages = [[NSMutableArray alloc] init];
    return self;
}
- (instancetype)initWithURL:(NSURL *)url
{
    NSData *data = url.isFileURL ? [NSData dataWithContentsOfURL:url] : nil;
    if ((self = [self initWithData:data]))
        _url = [url copy];
    return self;
}
- (BOOL)ferryOpen:(NSString *)password
{
    GError *error = NULL;
    PopplerDocument *doc = poppler_document_new_from_data((char *)_data.bytes, (int)_data.length,
                                                          password.UTF8String, &error);
    BOOL needsPassword = error && error->code == 1; /* POPPLER_ERROR_ENCRYPTED */
    if (error)
        g_error_free(error);
    if (!doc) {
        if (needsPassword)
            _encrypted = _locked = YES;
        return NO;
    }
    if (_poppler)
        g_object_unref(_poppler);
    _poppler = doc;
    _locked = NO;
    if (password)
        _encrypted = YES;
    [_pages removeAllObjects];
    int n = poppler_document_get_n_pages(doc);
    for (int i = 0; i < n; i++)
        [_pages addObject:[NSNull null]];
    return YES;
}
- (instancetype)initWithData:(NSData *)data
{
    if (!(self = [self init]))
        return nil;
    if (data.length < 5) {
        [self release];
        return nil;
    }
    _data = [data copy];
    if (![self ferryOpen:nil] && !_locked) {
        [self release];
        return nil;
    }
    return self;
}
- (void)dealloc
{
    for (id p in _pages)
        if (p != [NSNull null])
            [(PDFPage *)p ferrySetDocument:nil];
    [_pages release];
    [_outline ferrySetDocument:nil];
    [_outline release];
    if (_poppler)
        g_object_unref(_poppler);
    if (_cg)
        CGPDFDocumentRelease(_cg);
    [_data release];
    [_url release];
    [_attributes release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone
{
    PDFDocument *d = _data ? [[PDFDocument alloc] initWithData:[self dataRepresentation]] : [[PDFDocument alloc] init];
    d->_url = [_url copy];
    return d;
}
- (PopplerDocument *)ferryPoppler { return _poppler; }
- (void)ferryNoteFileChanged { _fileChanged = YES; }
- (NSURL *)documentURL { return _url; }
- (CGPDFDocumentRef)documentRef
{
    if (!_cg && _data) {
        CGDataProviderRef p = CGDataProviderCreateWithCFData((CFDataRef)_data);
        _cg = CGPDFDocumentCreateWithProvider(p);
        CGDataProviderRelease(p);
    }
    return _cg;
}
- (id<PDFDocumentDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<PDFDocumentDelegate>)d { _delegate = d; }

- (NSDictionary *)documentAttributes
{
    if (_attributes || !_poppler)
        return _attributes ?: @{};
    NSMutableDictionary *a = [NSMutableDictionary dictionary];
    static const struct { NSString *const *key; char *(*get)(PopplerDocument *); } strings[] = {
        {&PDFDocumentTitleAttribute, poppler_document_get_title},
        {&PDFDocumentAuthorAttribute, poppler_document_get_author},
        {&PDFDocumentSubjectAttribute, poppler_document_get_subject},
        {&PDFDocumentCreatorAttribute, poppler_document_get_creator},
        {&PDFDocumentProducerAttribute, poppler_document_get_producer},
    };
    for (size_t i = 0; i < sizeof strings / sizeof *strings; i++) {
        NSString *v = take_string(strings[i].get(_poppler));
        if (v)
            a[*strings[i].key] = v;
    }
    NSString *keywords = take_string(poppler_document_get_keywords(_poppler));
    if (keywords) {
        NSMutableArray *words = [NSMutableArray array];
        for (NSString *w in [keywords componentsSeparatedByCharactersInSet:
                                          [NSCharacterSet characterSetWithCharactersInString:@",;"]]) {
            NSString *t = [w stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (t.length)
                [words addObject:t];
        }
        a[PDFDocumentKeywordsAttribute] = words;
    }
    time_t made = poppler_document_get_creation_date(_poppler), changed = poppler_document_get_modification_date(_poppler);
    if (made > 0)
        a[PDFDocumentCreationDateAttribute] = [NSDate dateWithTimeIntervalSince1970:made];
    if (changed > 0)
        a[PDFDocumentModificationDateAttribute] = [NSDate dateWithTimeIntervalSince1970:changed];
    _attributes = [a copy];
    return _attributes;
}
- (void)setDocumentAttributes:(NSDictionary *)attributes
{
    attributes = [attributes copy];
    [_attributes release];
    _attributes = attributes;
}
- (NSInteger)majorVersion
{
    unsigned int major = 1, minor = 4;
    if (_poppler)
        poppler_document_get_pdf_version(_poppler, &major, &minor);
    return major;
}
- (NSInteger)minorVersion
{
    unsigned int major = 1, minor = 4;
    if (_poppler)
        poppler_document_get_pdf_version(_poppler, &major, &minor);
    return minor;
}
- (BOOL)isEncrypted { return _encrypted; }
- (BOOL)isLocked { return _locked; }
- (BOOL)unlockWithPassword:(NSString *)password
{
    if (!_locked)
        return YES;
    if (![self ferryOpen:password])
        return NO;
    [_outline release];
    _outline = nil;
    _outlineRead = NO;
    [_attributes release];
    _attributes = nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:PDFDocumentDidUnlockNotification object:self];
    if ([_delegate respondsToSelector:@selector(documentDidUnlock:)])
        [_delegate documentDidUnlock:[NSNotification notificationWithName:PDFDocumentDidUnlockNotification object:self]];
    return YES;
}
- (unsigned int)ferryPermissions { return _poppler ? poppler_document_get_permissions(_poppler) : 0xff; }
- (BOOL)allowsPrinting { return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_PRINT) != 0; }
- (BOOL)allowsCopying { return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_COPY) != 0; }
- (BOOL)allowsDocumentChanges { return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_MODIFY) != 0; }
- (BOOL)allowsDocumentAssembly { return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_ASSEMBLE) != 0; }
- (BOOL)allowsContentAccessibility
{
    return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_EXTRACT_CONTENTS) != 0;
}
- (BOOL)allowsCommenting { return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_ADD_NOTES) != 0; }
- (BOOL)allowsFormFieldEntry { return (self.ferryPermissions & POPPLER_PERMISSIONS_OK_TO_FILL_FORM) != 0; }
- (PDFAccessPermissions)accessPermissions
{
    unsigned int p = self.ferryPermissions;
    PDFAccessPermissions a = 0;
    if (p & POPPLER_PERMISSIONS_OK_TO_PRINT)
        a |= PDFAllowsLowQualityPrinting;
    if (p & POPPLER_PERMISSIONS_OK_TO_PRINT_HIGH_RESOLUTION)
        a |= PDFAllowsHighQualityPrinting;
    if (p & POPPLER_PERMISSIONS_OK_TO_MODIFY)
        a |= PDFAllowsDocumentChanges;
    if (p & POPPLER_PERMISSIONS_OK_TO_ASSEMBLE)
        a |= PDFAllowsDocumentAssembly;
    if (p & POPPLER_PERMISSIONS_OK_TO_COPY)
        a |= PDFAllowsContentCopying;
    if (p & POPPLER_PERMISSIONS_OK_TO_EXTRACT_CONTENTS)
        a |= PDFAllowsContentAccessibility;
    if (p & POPPLER_PERMISSIONS_OK_TO_ADD_NOTES)
        a |= PDFAllowsCommenting;
    if (p & POPPLER_PERMISSIONS_OK_TO_FILL_FORM)
        a |= PDFAllowsFormFieldEntry;
    return a;
}
- (PDFDocumentPermissions)permissionsStatus
{
    return _locked ? kPDFDocumentPermissionsNone : _encrypted ? kPDFDocumentPermissionsUser : kPDFDocumentPermissionsOwner;
}
- (NSString *)string
{
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < self.pageCount; i++) {
        if (i)
            [s appendString:@"\n"];
        [s appendString:[self pageAtIndex:i].string ?: @""];
    }
    return s;
}

/* ---- writing ---- */

/* What Poppler holds of the file: the file as read, unless an annotation
 * from it was removed or changed, when Poppler writes it out again. */
- (NSData *)dataRepresentation
{
    if (!_data)
        return nil;
    if (!_fileChanged || !_poppler)
        return [[_data retain] autorelease];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                 [NSString stringWithFormat:@"ferry-pdf-%d-%p.pdf", getpid(), self]];
    NSString *uri = [[NSURL fileURLWithPath:path] absoluteString];
    GError *error = NULL;
    NSData *out = nil;
    BOOL saved;
    @synchronized(FerryPopplerGuard()) {
        saved = poppler_document_save(_poppler, uri.UTF8String, &error) != 0;
    }
    if (saved)
        out = [NSData dataWithContentsOfFile:path];
    if (error)
        g_error_free(error);
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    return out ?: [[_data retain] autorelease];
}
- (NSData *)dataRepresentationWithOptions:(NSDictionary *)options { return [self dataRepresentation]; }
- (BOOL)writeToURL:(NSURL *)url withOptions:(NSDictionary *)options
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc postNotificationName:PDFDocumentDidBeginWriteNotification object:self];
    for (NSUInteger i = 0; i < self.pageCount; i++) {
        NSDictionary *info = @{@"PDFDocumentPageIndex" : @(i)};
        [nc postNotificationName:PDFDocumentDidBeginPageWriteNotification object:self userInfo:info];
        [nc postNotificationName:PDFDocumentDidEndPageWriteNotification object:self userInfo:info];
    }
    NSData *data = [self dataRepresentationWithOptions:options];
    BOOL ok = data && [data writeToURL:url atomically:YES];
    [nc postNotificationName:PDFDocumentDidEndWriteNotification object:self];
    return ok;
}
- (BOOL)writeToURL:(NSURL *)url { return [self writeToURL:url withOptions:nil]; }
- (BOOL)writeToFile:(NSString *)path { return [self writeToURL:[NSURL fileURLWithPath:path] withOptions:nil]; }
- (BOOL)writeToFile:(NSString *)path withOptions:(NSDictionary *)options
{
    return [self writeToURL:[NSURL fileURLWithPath:path] withOptions:options];
}

/* ---- the outline ---- */

- (PDFOutline *)outlineRoot
{
    @synchronized(FerryPopplerGuard()) {
        [self ferryReadOutline];
    }
    return _outline;
}
- (void)ferryReadOutline
{
    if (!_outlineRead && _poppler) {
        _outlineRead = YES;
        PopplerIndexIter *it = poppler_index_iter_new(_poppler);
        if (it) {
            _outline = [[PDFOutline alloc] init];
            [_outline ferrySetDocument:self];
            read_outline(self, _outline, it);
            poppler_index_iter_free(it);
        }
    }
}
- (void)setOutlineRoot:(PDFOutline *)o
{
    _outlineRead = YES;
    [o retain];
    [_outline ferrySetDocument:nil];
    [_outline release];
    _outline = o;
    [o ferrySetDocument:self];
}
- (PDFOutline *)outlineItemForSelection:(PDFSelection *)selection
{
    PDFPage *page = selection.pages.firstObject;
    if (!page)
        return nil;
    NSUInteger target = [self indexForPage:page];
    __block PDFOutline *best = nil;
    __block __unsafe_unretained void (^walk)(PDFOutline *) = nil;
    void (^visit)(PDFOutline *) = ^(PDFOutline *o) {
        for (NSUInteger i = 0; i < o.numberOfChildren; i++) {
            PDFOutline *c = [o childAtIndex:i];
            NSUInteger at = c.destination.page ? [self indexForPage:c.destination.page] : NSNotFound;
            if (at != NSNotFound && at <= target)
                best = c;
            walk(c);
        }
    };
    walk = visit;
    if (self.outlineRoot)
        visit(self.outlineRoot);
    return best;
}

/* ---- pages ---- */

- (Class)pageClass
{
    if ([_delegate respondsToSelector:@selector(classForPage)])
        return [_delegate classForPage] ?: [PDFPage class];
    return [PDFPage class];
}
- (NSUInteger)pageCount { return _pages.count; }
- (PDFPage *)pageAtIndex:(NSUInteger)i
{
    /* pages are made on first asking, maybe on two threads at once */
    @synchronized(FerryPopplerGuard()) {
        return [self ferryPageAtIndexGuarded:i];
    }
}
- (PDFPage *)ferryPageAtIndexGuarded:(NSUInteger)i
{
    if (i >= _pages.count)
        return nil;
    id p = _pages[i];
    if (p == [NSNull null]) {
        PDFPage *page = [[[self pageClass] alloc] init];
        [page ferrySetDocument:self poppler:poppler_document_get_page(_poppler, (int)[self ferryFilePageForSlot:i])];
        _pages[i] = page;
        [page release];
        p = page;
    }
    return p;
}
/* Slots still holding NSNull are the file's pages in their own order, since
 * pages are only moved, added or removed once they're made. */
- (NSUInteger)ferryFilePageForSlot:(NSUInteger)slot { return slot; }
- (NSUInteger)indexForPage:(PDFPage *)page
{
    return page ? [_pages indexOfObjectIdenticalTo:page] : NSNotFound;
}
- (void)ferryMakeAllPages
{
    for (NSUInteger i = 0; i < _pages.count; i++)
        [self pageAtIndex:i];
}
- (void)removePageAtIndex:(NSUInteger)i
{
    if (i >= _pages.count)
        return;
    [self ferryMakeAllPages];
    [_pages[i] ferrySetDocument:nil];
    [_pages removeObjectAtIndex:i];
}
- (void)insertPage:(PDFPage *)page atIndex:(NSUInteger)i
{
    if (!page || i > _pages.count)
        return;
    [self ferryMakeAllPages];
    if (page.document && page.document != self)
        [page.document removePageAtIndex:[page.document indexForPage:page]];
    [_pages insertObject:page atIndex:i];
    [page ferrySetDocument:self];
}
- (void)exchangePageAtIndex:(NSUInteger)a withPageAtIndex:(NSUInteger)b
{
    if (a >= _pages.count || b >= _pages.count)
        return;
    [self ferryMakeAllPages];
    [_pages exchangeObjectAtIndex:a withObjectAtIndex:b];
}

/* ---- finding ---- */

- (NSArray *)ferryFind:(NSString *)string options:(NSStringCompareOptions)options onPage:(PDFPage *)page
{
    NSMutableArray *found = [NSMutableArray array];
    NSString *text = page.string;
    NSRange search = NSMakeRange(0, text.length);
    options &= ~NSBackwardsSearch;
    while (string.length && search.length) {
        NSRange r = [text rangeOfString:string options:options range:search];
        if (r.location == NSNotFound)
            break;
        [found addObject:[page selectionForRange:r]];
        search = NSMakeRange(NSMaxRange(r), text.length - NSMaxRange(r));
    }
    return found;
}
- (NSArray *)findString:(NSString *)string withOptions:(NSStringCompareOptions)options
{
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.pageCount; i++)
        [all addObjectsFromArray:[self ferryFind:string options:options onPage:[self pageAtIndex:i]]];
    return all;
}
- (void)beginFindString:(NSString *)string withOptions:(NSStringCompareOptions)options
{
    [self beginFindStrings:string ? @[ string ] : @[] withOptions:options];
}
/* Looks a page at a time, between turns of the run loop, telling as it goes. */
- (void)beginFindStrings:(NSArray *)strings withOptions:(NSStringCompareOptions)options
{
    [self cancelFindString];
    _finding = YES;
    _cancelFind = NO;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    NSNotification *begin = [NSNotification notificationWithName:PDFDocumentDidBeginFindNotification object:self];
    [nc postNotification:begin];
    if ([_delegate respondsToSelector:@selector(documentDidBeginDocumentFind:)])
        [_delegate documentDidBeginDocumentFind:begin];
    [self ferryFindPage:0 strings:[[strings copy] autorelease] options:options];
}
- (void)ferryFindPage:(NSUInteger)i strings:(NSArray *)strings options:(NSStringCompareOptions)options
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_cancelFind || i >= self.pageCount) {
        _finding = NO;
        NSNotification *end = [NSNotification notificationWithName:PDFDocumentDidEndFindNotification object:self];
        [nc postNotification:end];
        if ([_delegate respondsToSelector:@selector(documentDidEndDocumentFind:)])
            [_delegate documentDidEndDocumentFind:end];
        return;
    }
    NSDictionary *info = @{PDFDocumentPageIndexKey : @(i)};
    NSNotification *pb = [NSNotification notificationWithName:PDFDocumentDidBeginPageFindNotification object:self
                                                     userInfo:info];
    [nc postNotification:pb];
    if ([_delegate respondsToSelector:@selector(documentDidBeginPageFind:)])
        [_delegate documentDidBeginPageFind:pb];
    for (NSString *s in strings) {
        for (PDFSelection *sel in [self ferryFind:s options:options onPage:[self pageAtIndex:i]]) {
            if (_cancelFind)
                break;
            NSNotification *m = [NSNotification notificationWithName:PDFDocumentDidFindMatchNotification object:self
                                                            userInfo:@{PDFDocumentFoundSelectionKey : sel}];
            [nc postNotification:m];
            if ([_delegate respondsToSelector:@selector(documentDidFindMatch:)])
                [_delegate documentDidFindMatch:m];
            if ([_delegate respondsToSelector:@selector(didMatchString:)])
                [_delegate didMatchString:sel];
        }
    }
    NSNotification *pe = [NSNotification notificationWithName:PDFDocumentDidEndPageFindNotification object:self
                                                     userInfo:info];
    [nc postNotification:pe];
    if ([_delegate respondsToSelector:@selector(documentDidEndPageFind:)])
        [_delegate documentDidEndPageFind:pe];
    [self retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ferryFindPage:i + 1 strings:strings options:options];
        [self release];
    });
}
- (BOOL)isFinding { return _finding; }
- (void)cancelFindString
{
    if (_finding)
        _cancelFind = YES;
}
/* the next match after the selection (before it, searching backwards), going round */
- (PDFSelection *)findString:(NSString *)string fromSelection:(PDFSelection *)selection
                 withOptions:(NSStringCompareOptions)options
{
    NSUInteger n = self.pageCount;
    if (!string.length || !n)
        return nil;
    BOOL back = (options & NSBackwardsSearch) != 0;
    FerryPDFRange *at = back ? [selection ferryRanges].firstObject : [selection ferryRanges].lastObject;
    NSUInteger startPage = at ? [self indexForPage:at->page] : (back ? n - 1 : 0);
    if (startPage == NSNotFound)
        startPage = 0;
    for (NSUInteger step = 0; step <= n; step++) {
        NSUInteger pi = back ? (startPage + n - step % n) % n : (startPage + step) % n;
        PDFPage *page = [self pageAtIndex:pi];
        NSString *text = page.string;
        NSRange within = NSMakeRange(0, text.length);
        if (step == 0 && at) {
            within = back ? NSMakeRange(0, MIN(at->range.location, text.length))
                          : NSMakeRange(MIN(NSMaxRange(at->range), text.length),
                                        text.length - MIN(NSMaxRange(at->range), text.length));
        } else if (step == n && at) {
            within = back ? NSMakeRange(MIN(at->range.location, text.length), text.length - MIN(at->range.location, text.length))
                          : NSMakeRange(0, MIN(NSMaxRange(at->range), text.length));
        }
        NSRange r = [text rangeOfString:string options:options range:within];
        if (r.location != NSNotFound)
            return [page selectionForRange:r];
    }
    return nil;
}

/* ---- selections ---- */

- (PDFSelection *)selectionForEntireDocument
{
    PDFSelection *s = [[[PDFSelection alloc] initWithDocument:self] autorelease];
    for (NSUInteger i = 0; i < self.pageCount; i++) {
        PDFPage *p = [self pageAtIndex:i];
        if (p.string.length)
            [[s ferryRanges] addObject:new_range(p, NSMakeRange(0, p.string.length))];
    }
    return s;
}
- (PDFSelection *)selectionFromPage:(PDFPage *)a atCharacterIndex:(NSUInteger)i toPage:(PDFPage *)b
                   atCharacterIndex:(NSUInteger)j
{
    NSUInteger pa = [self indexForPage:a], pb = [self indexForPage:b];
    if (pa == NSNotFound || pb == NSNotFound)
        return nil;
    if (pa > pb || (pa == pb && i > j)) {
        NSUInteger t = pa;
        pa = pb;
        pb = t;
        t = i;
        i = j;
        j = t;
    }
    PDFSelection *s = [[[PDFSelection alloc] initWithDocument:self] autorelease];
    for (NSUInteger p = pa; p <= pb; p++) {
        PDFPage *page = [self pageAtIndex:p];
        NSUInteger len = page.string.length;
        NSUInteger from = p == pa ? MIN(i, len) : 0, to = p == pb ? MIN(j + 1, len) : len;
        if (to > from)
            [[s ferryRanges] addObject:new_range(page, NSMakeRange(from, to - from))];
    }
    return [s ferryRanges].count ? s : nil;
}
- (PDFSelection *)selectionFromPage:(PDFPage *)a atPoint:(NSPoint)pa toPage:(PDFPage *)b atPoint:(NSPoint)pb
{
    return [self selectionFromPage:a atPoint:pa toPage:b atPoint:pb withGranularity:PDFSelectionGranularityCharacter];
}
- (PDFSelection *)selectionFromPage:(PDFPage *)a atPoint:(NSPoint)pa toPage:(PDFPage *)b atPoint:(NSPoint)pb
                    withGranularity:(PDFSelectionGranularity)g
{
    if (a == b)
        return [a selectionFromPoint:pa toPoint:pb type:g];
    NSInteger i = [a ferryCharacterIndexNearPoint:pa], j = [b ferryCharacterIndexNearPoint:pb];
    PDFSelection *s = [self selectionFromPage:a atCharacterIndex:i == NSNotFound ? 0 : (NSUInteger)i toPage:b
                             atCharacterIndex:j == NSNotFound ? b.string.length : (NSUInteger)j];
    if (g == PDFSelectionGranularityLine)
        [s extendSelectionForLineBoundaries];
    return s;
}

/* ---- printing ---- */

- (NSPrintOperation *)printOperationForPrintInfo:(NSPrintInfo *)printInfo scalingMode:(PDFPrintScalingMode)scaleMode
                                      autoRotate:(BOOL)doRotate
{
    PDFView *view = [[[PDFView alloc] initWithFrame:NSMakeRect(0, 0, 612, 792)] autorelease];
    view.document = self;
    return [NSPrintOperation printOperationWithView:[view documentView] printInfo:printInfo ?: [NSPrintInfo sharedPrintInfo]];
}
@end
