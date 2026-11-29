/* SPDX-License-Identifier: GPL-3.0-or-later
 * What PDFKit's own files share (freemac 1.NEXT): a page's Poppler page and
 * text, an annotation's tie to the file, a selection's ranges. */
#ifndef FERRY_APDFKIT_H
#define FERRY_APDFKIT_H
#import "AInternal.h"
#import <PDFKit/PDFKit.h>
#include "APoppler.h"
#include <CoreServices/SearchKit.h>

@interface PDFDocument (FerryPDFKit)
- (PopplerDocument *)ferryPoppler;
- (void)ferryNoteFileChanged; /* an annotation from the file was removed or changed */
@end

@interface PDFPage (FerryPDFKit)
- (void)ferrySetDocument:(PDFDocument *)document poppler:(PopplerPage *)page;
- (void)ferrySetDocument:(PDFDocument *)document;
- (PopplerPage *)ferryPoppler;
/* each UTF-16 unit of -string's box, in page space */
- (const NSRect *)ferryCharacterRects;
- (NSInteger)ferryCharacterIndexNearPoint:(NSPoint)point;
- (NSRect)ferryDisplayedBounds:(PDFDisplayBox)box; /* the box once turned, from the origin */
@end

@interface PDFAnnotation (FerryPDFKit)
- (void)ferryTieToFile:(PopplerAnnot *)annot; /* drawn by Poppler while it stays as the file has it */
- (BOOL)ferryDrawnByPoppler;
- (void)ferryLeaveFile; /* take it off Poppler's page, to draw it here */
- (void)ferryForgetFile;
@end

/* posted with the annotation when anything about it changes, for views to redraw */
extern NSString *const FerryPDFAnnotationChangedNotification;

/* one stretch of characters on one page */
@interface FerryPDFRange : NSObject {
@public
    PDFPage *page;
    NSRange range;
}
@end

@interface PDFSelection (FerryPDFKit)
- (instancetype)ferryInitWithPage:(PDFPage *)page range:(NSRange)range;
- (NSMutableArray<FerryPDFRange *> *)ferryRanges;
@end

/* Poppler's documents are not to be used by two threads at once, and apps
 * draw pages on threads of their own (Skim's thumbnails): every use that
 * may meet another is made under @synchronized of this one object. */
id FerryPopplerGuard(void);

/* the CGContext to draw into now, as NSGraphicsContext gives it */
static inline CGContextRef ferry_pdf_current_context(void)
{
    return [[NSGraphicsContext currentContext] CGContext];
}
#endif
