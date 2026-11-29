/* PDFKit (freemac 1.NEXT): a three-page PDF (pdfkit.pdf, made with cairo:
 * title "Ferry PDF test", an outline of three chapters, a link on page 1
 * to page 3) read, its text found and selected, notes added and drawn,
 * and shown in a PDFView that pages and zooms; and a PDF drawn with a
 * CGPDFContext (as Skim draws its toolbar images) read back as a document
 * and as an image. */
#import <Cocoa/Cocoa.h>
#import <PDFKit/PDFKit.h>

@interface Page : PDFPage
@end
@implementation Page
@end
@interface Delegate : NSObject <PDFDocumentDelegate>
@end
@implementation Delegate
- (Class)classForPage { return [Page class]; }
@end

static int changes;

int main(void)
{
    @autoreleasepool {
        NSString *path = [NSString stringWithFormat:@"%s/pdfkit.pdf", getenv("FERRY_TEST_DATA")];
        PDFDocument *doc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:path]];
        Delegate *delegate = [Delegate new];
        doc.delegate = delegate;
        printf("pages %lu locked %d version %ld.%ld\n", (unsigned long)doc.pageCount, doc.isLocked,
               (long)doc.majorVersion, (long)doc.minorVersion);
        printf("title %s author %s\n", [doc.documentAttributes[PDFDocumentTitleAttribute] UTF8String],
               [doc.documentAttributes[PDFDocumentAuthorAttribute] UTF8String]);
        PDFPage *first = [doc pageAtIndex:0];
        printf("page class %s label %s same %d index %lu\n", class_getName([first class]), first.label.UTF8String,
               first == [doc pageAtIndex:0], (unsigned long)[doc indexForPage:[doc pageAtIndex:2]]);
        NSRect b = [first boundsForBox:kPDFDisplayBoxCropBox];
        printf("bounds %s\n", NSStringFromRect(b).UTF8String);

        PDFOutline *root = doc.outlineRoot;
        for (NSUInteger i = 0; i < root.numberOfChildren; i++) {
            PDFOutline *o = [root childAtIndex:i];
            printf("outline %s -> page %lu\n", o.label.UTF8String,
                   (unsigned long)[doc indexForPage:o.destination.page] + 1);
        }

        NSString *text = first.string;
        printf("text starts \"%s\"\n", [[text substringToIndex:MIN(text.length, 20)] UTF8String]);
        NSArray *found = [doc findString:@"chapter" withOptions:NSCaseInsensitiveSearch];
        printf("found %lu\n", (unsigned long)found.count);
        PDFSelection *sel = found.firstObject;
        NSRect sb = [sel boundsForPage:sel.pages.firstObject];
        printf("first found \"%s\" on page %lu, %s\n", sel.string.UTF8String,
               (unsigned long)[doc indexForPage:sel.pages.firstObject] + 1, sb.size.width > 10 ? "with a box" : "no box");
        NSPoint mid = NSMakePoint(NSMidX(sb), NSMidY(sb));
        printf("word at it \"%s\" char %s\n", [[first selectionForWordAtPoint:mid] string].UTF8String,
               [first characterIndexAtPoint:mid] != NSNotFound ? "found" : "missing");
        PDFSelection *next = [doc findString:@"chapter" fromSelection:sel withOptions:NSCaseInsensitiveSearch];
        printf("next on page %lu\n", (unsigned long)[doc indexForPage:next.pages.firstObject] + 1);

        PDFAnnotation *link = nil;
        for (PDFAnnotation *a in first.annotations)
            if ([a.type isEqualToString:@"Link"])
                link = a;
        printf("link %s to page %lu\n", link ? "found" : "missing",
               (unsigned long)[doc indexForPage:link.destination.page] + 1);

        [[NSNotificationCenter defaultCenter] addObserverForName:@"FerryPDFAnnotationChanged" object:nil queue:nil
                                                      usingBlock:^(NSNotification *n) { changes++; }];
        PDFAnnotation *square = [[PDFAnnotation alloc] initWithBounds:NSMakeRect(100, 100, 50, 40)
                                                              forType:PDFAnnotationSubtypeSquare withProperties:nil];
        square.color = [NSColor redColor];
        [first addAnnotation:square];
        printf("square type %s subtype %s page %d count %lu changes %d\n", square.type.UTF8String,
               [[square valueForAnnotationKey:PDFAnnotationKeySubtype] UTF8String], square.page == first,
               (unsigned long)first.annotations.count, changes > 0);
        PDFAnnotation *line = [[PDFAnnotationLine alloc] initWithBounds:NSMakeRect(10, 10, 100, 50)];
        line.startPoint = NSMakePoint(0, 0);
        line.endPoint = NSMakePoint(100, 50);
        line.endLineStyle = kPDFLineStyleClosedArrow;
        printf("line %s points %s le %s\n", line.type.UTF8String,
               [[[line valueForAnnotationKey:PDFAnnotationKeyLinePoints] componentsJoinedByString:@" "] UTF8String],
               [[[line valueForAnnotationKey:PDFAnnotationKeyLineEndingStyles] componentsJoinedByString:@" "] UTF8String]);
        [line setValue:@"x" forAnnotationKey:@"/SkimTest"];
        printf("own key %s\n", [[line valueForAnnotationKey:@"/SkimTest"] UTF8String]);
        PDFAnnotation *copy = [square copy];
        printf("copy %s %s\n", copy.type.UTF8String, NSStringFromRect(copy.bounds).UTF8String);

        /* drawn: the red square's edge shows on the page */
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)b.size.width pixelsHigh:(NSInteger)b.size.height
                       bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                      colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        [first drawWithBox:kPDFDisplayBoxCropBox toContext:[[NSGraphicsContext currentContext] CGContext]];
        [NSGraphicsContext restoreGraphicsState];
        NSColor *edge = [rep colorAtX:100 y:(NSInteger)b.size.height - 120];
        NSColor *paper = [rep colorAtX:5 y:5];
        printf("drawn edge red %d paper white %d\n", edge.redComponent > 0.8 && edge.greenComponent < 0.3,
               paper.redComponent > 0.95 && paper.greenComponent > 0.95);
        NSImage *thumb = [first thumbnailOfSize:NSMakeSize(100, 100) forBox:kPDFDisplayBoxCropBox];
        printf("thumbnail %s\n", NSStringFromSize(thumb.size).UTF8String);

        [first removeAnnotation:square];
        printf("removed %lu\n", (unsigned long)first.annotations.count);
        printf("data same %d\n", [[doc dataRepresentation] isEqualToData:[NSData dataWithContentsOfFile:path]]);

        PDFView *view = [[PDFView alloc] initWithFrame:NSMakeRect(0, 0, 600, 500)];
        __block int pageChanges = 0;
        [[NSNotificationCenter defaultCenter] addObserverForName:PDFViewPageChangedNotification object:view queue:nil
                                                      usingBlock:^(NSNotification *n) { pageChanges++; }];
        view.document = doc;
        printf("view page %lu scroll %d\n", (unsigned long)[doc indexForPage:view.currentPage] + 1,
               [view.subviews.firstObject isKindOfClass:[NSScrollView class]]);
        [view goToPage:[doc pageAtIndex:2]];
        printf("went to page %lu back %d\n", (unsigned long)[doc indexForPage:view.currentPage] + 1, view.canGoBack);
        [view goBack:nil];
        printf("back to page %lu forward %d\n", (unsigned long)[doc indexForPage:view.currentPage] + 1,
               view.canGoForward);
        [view goToNextPage:nil];
        printf("next page %lu changes %d\n", (unsigned long)[doc indexForPage:view.currentPage] + 1, pageChanges >= 3);
        view.autoScales = YES;
        printf("fits %d\n", fabs(view.scaleFactor * (b.size.width + 8) - [(NSScrollView *)view.subviews.firstObject contentSize].width) < 2);
        [view zoomIn:nil];
        printf("zoomed %d auto %d\n", view.scaleFactor > 1, view.autoScales);
        NSPoint inView = [view convertPoint:NSMakePoint(72, 700) fromPage:view.currentPage];
        NSPoint back = [view convertPoint:inView toPage:view.currentPage];
        printf("round trip %.0f %.0f page %lu\n", back.x, back.y,
               (unsigned long)[doc indexForPage:[view pageForPoint:inView nearest:NO]] + 1);
        view.displayMode = kPDFDisplaySinglePage;
        [view goToLastPage:nil];
        printf("single page %lu visible %lu\n", (unsigned long)[doc indexForPage:view.currentPage] + 1,
               (unsigned long)view.visiblePages.count);
        view.currentSelection = sel;
        printf("selected \"%s\"\n", view.currentSelection.string.UTF8String);

        /* a PDF drawn here: two pages, a red square on a 100 by 80 page, then a wider page */
        CFMutableDataRef made = CFDataCreateMutable(NULL, 0);
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(made);
        CGRect box = CGRectMake(0, 0, 100, 80);
        CGContextRef pdf = CGPDFContextCreate(consumer, &box, NULL);
        CGDataConsumerRelease(consumer);
        CGPDFContextBeginPage(pdf, NULL);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:pdf flipped:NO]];
        [[NSColor redColor] setFill];
        NSRectFill(NSMakeRect(10, 10, 30, 20));
        [NSGraphicsContext restoreGraphicsState];
        CGPDFContextEndPage(pdf);
        CGRect wide = CGRectMake(0, 0, 200, 80);
        NSData *wideBox = [NSData dataWithBytes:&wide length:sizeof wide];
        CGPDFContextBeginPage(pdf, (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGPDFContextMediaBox : wideBox});
        CGContextSetRGBFillColor(pdf, 0, 0, 1, 1);
        CGContextFillRect(pdf, CGRectMake(150, 40, 20, 20));
        CGPDFContextEndPage(pdf);
        CGPDFContextClose(pdf);
        CGContextRelease(pdf);
        NSData *bytes = CFBridgingRelease(made);
        PDFDocument *drawn = [[PDFDocument alloc] initWithData:bytes];
        printf("drawn pdf %d pages %lu sizes %s %s\n", (int)(bytes.length > 100),
               (unsigned long)drawn.pageCount,
               NSStringFromSize([[drawn pageAtIndex:0] boundsForBox:kPDFDisplayBoxMediaBox].size).UTF8String,
               NSStringFromSize([[drawn pageAtIndex:1] boundsForBox:kPDFDisplayBoxMediaBox].size).UTF8String);
        NSImage *image = [[NSImage alloc] initWithData:bytes];
        NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL pixelsWide:100 pixelsHigh:80 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:pixels]];
        [image drawInRect:NSMakeRect(0, 0, 100, 80)];
        [NSGraphicsContext restoreGraphicsState];
        NSColor *in = [pixels colorAtX:20 y:80 - 20], *out = [pixels colorAtX:70 y:80 - 60];
        printf("image %s %s red inside %d clear outside %d\n", class_getName([image.representations.firstObject class]),
               NSStringFromSize(image.size).UTF8String, in.redComponent > 0.9 && in.greenComponent < 0.1,
               out.alphaComponent < 0.1);
    }
    return 0;
}
