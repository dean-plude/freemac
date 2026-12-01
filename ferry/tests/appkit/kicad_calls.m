/* SPDX-License-Identifier: GPL-3.0-or-later
 * What KiCad 10 (wxWidgets 3.2) asks of AppKit and Core Printing
 * (freemac 1.296): a pop-up button given an empty title, as wxWidgets
 * gives each choice list when its font changes, gains no empty item; a
 * wrapping label sized to fit takes its text's own width; a symbol name
 * that isn't one gives no image; and the print calls wxWidgets' Mac
 * printing makes: a session, a page format with its paper and
 * orientation, print settings, the printer list, and a page drawn into a
 * PDF saved where the print info says. */
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>

static void check(const char *what, BOOL ok)
{
    printf("%s: %s\n", what, ok ? "yes" : "NO");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSPopUpButton *pop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 24) pullsDown:NO];
        [pop addItemsWithTitles:@[ @"0.25 mm", @"0.50 mm" ]];
        [pop selectItemAtIndex:1];
        [pop setTitle:@""];
        check("an empty title adds no item", [pop numberOfItems] == 2);
        check("and keeps the selection", [pop indexOfSelectedItem] == 1);
        [pop setTitle:@"1.00 mm"];
        check("a new title adds and selects its item",
              [pop numberOfItems] == 3 && [[pop titleOfSelectedItem] isEqualToString:@"1.00 mm"]);

        NSTextField *label = [NSTextField wrappingLabelWithString:@"Track: use netclass width"];
        [label sizeToFit];
        NSSize one = [[label cell] cellSizeForBounds:NSMakeRect(0, 0, 10000, 10000)];
        check("a wrapping label sized to fit is one line wide", fabs([label frame].size.width - one.width) < 2);
        check("and one line high", [label frame].size.height < 2 * one.height - 2);

        check("a symbol name that isn't one gives no image",
              [NSImage imageWithSystemSymbolName:@"wx/art/Missing Image" accessibilityDescription:nil] == nil);

        PMPrintSession session = NULL;
        PMPageFormat format = NULL;
        PMPrintSettings settings = NULL;
        check("a session, page format and settings",
              PMCreateSession(&session) == noErr && PMCreatePageFormat(&format) == noErr &&
                  PMCreatePrintSettings(&settings) == noErr && session && format && settings);
        PMSessionDefaultPageFormat(session, format);
        PMSessionDefaultPrintSettings(session, settings);
        PMPaper paper = NULL;
        double w = 0, h = 0;
        check("the page format's paper", PMGetPageFormatPaper(format, &paper) == noErr && paper &&
                                             PMPaperGetWidth(paper, &w) == noErr &&
                                             PMPaperGetHeight(paper, &h) == noErr && w > 500 && h > 500);
        PMOrientation o = 0;
        PMSetOrientation(format, kPMLandscape, false);
        check("landscape", PMGetOrientation(format, &o) == noErr && o == kPMLandscape);
        PMRect paperRect;
        PMGetAdjustedPaperRect(format, &paperRect);
        check("its paper rectangle is wider than high", paperRect.right - paperRect.left > paperRect.bottom - paperRect.top);
        PMSetOrientation(format, kPMPortrait, false);
        UInt32 copies = 0, first = 0, last = 0;
        PMSetCopies(settings, 3, false);
        PMSetPageRange(settings, 1, 4);
        PMSetFirstPage(settings, 2, false);
        PMSetLastPage(settings, 3, false);
        PMGetCopies(settings, &copies);
        PMGetFirstPage(settings, &first);
        PMGetLastPage(settings, &last);
        check("3 copies of pages 2 to 3", copies == 3 && first == 2 && last == 3);
        CFArrayRef printers = NULL;
        PMPrinter current = NULL;
        CFIndex index = -1;
        check("a printer list with the current printer",
              PMSessionCreatePrinterList(session, &printers, &index, &current) == noErr && printers &&
                  CFArrayGetCount(printers) >= 1 && current && PMPrinterGetID(current));
        if (printers)
            CFRelease(printers);
        UInt32 resolutions = 0;
        check("printer resolutions", PMPrinterGetPrinterResolutionCount(current, &resolutions) == noErr && resolutions > 0);
        check("the page format from an NSPrintInfo", [[NSPrintInfo sharedPrintInfo] PMPageFormat] != NULL &&
                                                          [[NSPrintInfo sharedPrintInfo] PMPrintSettings] != NULL);

        NSString *pdf = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ferry-kicad-print.pdf"];
        [[NSFileManager defaultManager] removeItemAtPath:pdf error:NULL];
        NSPrintInfo *info = [[NSPrintInfo alloc] initWithDictionary:@{
            NSPrintJobDisposition : NSPrintSaveJob,
            NSPrintJobSavingURL : [NSURL fileURLWithPath:pdf]
        }];
        PMPrintSession s2 = [info PMPrintSession];
        PMPrintSettings set2 = [info PMPrintSettings];
        PMPageFormat f2 = [info PMPageFormat];
        CGContextRef cg = NULL;
        BOOL drew = PMSessionBeginCGDocumentNoDialog(s2, set2, f2) == noErr &&
                    PMSessionBeginPageNoDialog(s2, f2, NULL) == noErr &&
                    PMSessionGetCGGraphicsContext(s2, &cg) == noErr && cg;
        if (cg) {
            CGContextSetRGBFillColor(cg, 1, 0, 0, 1);
            CGContextFillRect(cg, CGRectMake(72, 72, 144, 144));
        }
        drew = drew && PMSessionEndPageNoDialog(s2) == noErr && PMSessionEndDocumentNoDialog(s2) == noErr;
        NSData *data = [NSData dataWithContentsOfFile:pdf];
        check("a page drawn and saved as a PDF",
              drew && [data length] > 100 && !memcmp([data bytes], "%PDF", 4));
        [[NSFileManager defaultManager] removeItemAtPath:pdf error:NULL];
        PMRelease(session);
        PMRelease(format);
        PMRelease(settings);
    }
    return 0;
}
