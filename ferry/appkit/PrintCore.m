/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Core Printing (PrintCore), written from Apple's public Core
 * Printing reference; no Apple code or headers were used.
 *
 * Page formats and print settings are views on an NSPrintInfo: the ones a
 * print info hands out (-PMPageFormat, -PMPrintSettings) read and write
 * that print info itself, so its -updateFromPM... methods have nothing
 * left to do, and ones made on their own keep a print info of their own.
 * A page format holds the paper, its orientation and the scale; print
 * settings hold the copies, collation, page range, duplex mode, job name
 * and output resolution. Printers are the ones this system's print
 * service knows (NSPrinter), or a generic one when it knows none, with the
 * papers NSPrintInfo knows by name, none with margins of its own. A
 * session prints a document drawn with Core Graphics into a PDF, which is
 * spooled through lp as NSPrintOperation does, or saved where the print
 * info's job says.
 *
 * wxWidgets reads and sets a document's paper this way (KiCad's
 * schematic editor, freemac 1.296). Built without ARC. */
#import "AInternal.h"
#import <ApplicationServices/PrintCore.h>
#include <objc/runtime.h>

#define kPMKeyNotFound -9589

/* ---- papers ---- */

@interface APMPaper : NSObject {
  @public
    NSString *_id, *_name;
    double _width, _height; /* points, portrait */
    PMPaperMargins _margins;
}
@end
@implementation APMPaper
- (void)dealloc
{
    [_id release];
    [_name release];
    [super dealloc];
}
@end

static APMPaper *new_paper(NSString *pid, NSString *name, double w, double h, const PMPaperMargins *m)
{
    APMPaper *p = [[APMPaper alloc] init];
    p->_id = [pid copy];
    p->_name = [name copy];
    p->_width = w;
    p->_height = h;
    if (m)
        p->_margins = *m;
    return p;
}

/* the papers NSPrintInfo knows by name */
static NSArray *known_papers(void)
{
    static NSArray *papers;
    if (!papers) {
        NSMutableArray *a = [NSMutableArray array];
        static const char *names[] = {"na-letter", "na-legal", "iso-a4", "iso-a3",
                                      "iso-a5",    "iso-b5",   "tabloid", "na-number-10-envelope"};
        static const char *shown[] = {"US Letter", "US Legal", "A4", "A3", "A5", "B5", "Tabloid", "Envelope #10"};
        for (size_t i = 0; i < sizeof names / sizeof names[0]; i++) {
            NSSize s = [NSPrintInfo sizeForPaperName:@(names[i])];
            if (s.width <= 0)
                continue;
            APMPaper *p = new_paper(@(names[i]), @(shown[i]), fmin(s.width, s.height), fmax(s.width, s.height), NULL);
            [a addObject:p];
            [p release];
        }
        papers = [a copy];
    }
    return papers;
}

/* ---- printers ---- */

@interface APMPrinter : NSObject {
  @public
    NSString *_name; /* nil: the generic printer, there being no other */
    PMResolution _resolution;
}
@end
@implementation APMPrinter
- (void)dealloc
{
    [_name release];
    [super dealloc];
}
- (NSString *)_id { return _name ?: @"Generic"; }
@end

static APMPrinter *new_printer(NSString *name)
{
    APMPrinter *p = [[APMPrinter alloc] init];
    p->_name = [name copy];
    return p;
}

static APMPrinter *default_printer(void)
{
    return [new_printer([[NSPrintInfo defaultPrinter] name]) autorelease];
}

/* ---- page formats and print settings ---- */

@interface APMPageFormat : NSObject {
  @public
    NSPrintInfo *_info; /* retained unless the print info owns this */
    BOOL _owned;
    APMPaper *_paper;   /* the last one handed out */
}
@end
@implementation APMPageFormat
- (void)dealloc
{
    if (!_owned)
        [_info release];
    [_paper release];
    [super dealloc];
}
@end

@interface APMPrintSettings : NSObject {
  @public
    NSPrintInfo *_info;
    BOOL _owned;
}
@end
@implementation APMPrintSettings
- (void)dealloc
{
    if (!_owned)
        [_info release];
    [super dealloc];
}
@end

@interface APMPrintSession : NSObject {
  @public
    APMPrinter *_printer;
    OSStatus _error;
    CGContextRef _ctx;
    NSString *_path;
    NSPrintInfo *_info; /* the document's settings, for spooling */
    NSString *_title;
    CGRect _media;
}
@end
@implementation APMPrintSession
- (void)dealloc
{
    [_printer release];
    if (_ctx)
        CGContextRelease(_ctx);
    [_path release];
    [_info release];
    [_title release];
    [super dealloc];
}
@end

#define CHECK(obj, cls)                                                                                          \
    if (!(obj) || ![(id)(obj) isKindOfClass:[cls class]])                                                       \
        return kPMInvalidParameter;
#define FORMAT(f) ((APMPageFormat *)(f))
#define SETTINGS(s) ((APMPrintSettings *)(s))
#define SESSION(s) ((APMPrintSession *)(s))
#define PRINTER(p) ((APMPrinter *)(p))
#define PAPER(p) ((APMPaper *)(p))

static APMPageFormat *new_format(NSPrintInfo *info, BOOL owned)
{
    APMPageFormat *f = [[APMPageFormat alloc] init];
    f->_info = owned ? info : [info retain];
    f->_owned = owned;
    return f;
}
static APMPrintSettings *new_settings(NSPrintInfo *info, BOOL owned)
{
    APMPrintSettings *s = [[APMPrintSettings alloc] init];
    s->_info = owned ? info : [info retain];
    s->_owned = owned;
    return s;
}

static char format_key, settings_key, session_key;

@implementation NSPrintInfo (FerryPrintCore)
/* the Core Printing page format, settings and session behind the print
 * info, made the first time they're asked for and kept with it */
- (void *)PMPageFormat
{
    APMPageFormat *f = objc_getAssociatedObject(self, &format_key);
    if (!f) {
        f = [new_format(self, YES) autorelease];
        objc_setAssociatedObject(self, &format_key, f, OBJC_ASSOCIATION_RETAIN);
    }
    return f;
}
- (void *)PMPrintSettings
{
    APMPrintSettings *s = objc_getAssociatedObject(self, &settings_key);
    if (!s) {
        s = [new_settings(self, YES) autorelease];
        objc_setAssociatedObject(self, &settings_key, s, OBJC_ASSOCIATION_RETAIN);
    }
    return s;
}
- (void *)PMPrintSession
{
    APMPrintSession *s = objc_getAssociatedObject(self, &session_key);
    if (!s) {
        s = [[[APMPrintSession alloc] init] autorelease];
        objc_setAssociatedObject(self, &session_key, s, OBJC_ASSOCIATION_RETAIN);
    }
    return s;
}
@end

/* ---- objects ---- */

OSStatus PMRetain(PMObject object)
{
    if (!object)
        return kPMInvalidParameter;
    [(id)object retain];
    return noErr;
}
OSStatus PMRelease(PMObject object)
{
    if (!object)
        return kPMInvalidParameter;
    [(id)object release];
    return noErr;
}

OSStatus PMCreateSession(PMPrintSession *session)
{
    if (!session)
        return kPMInvalidParameter;
    *session = (PMPrintSession)[[APMPrintSession alloc] init];
    return noErr;
}
OSStatus PMCreatePageFormat(PMPageFormat *format)
{
    if (!format)
        return kPMInvalidParameter;
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    *format = (PMPageFormat)new_format(info, NO);
    return noErr;
}
OSStatus PMCreatePrintSettings(PMPrintSettings *settings)
{
    if (!settings)
        return kPMInvalidParameter;
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    *settings = (PMPrintSettings)new_settings(info, NO);
    return noErr;
}

/* the paper's size, the print info turned as the orientation says */
static void set_paper(NSPrintInfo *info, APMPaper *paper)
{
    BOOL landscape = [info orientation] == NSPaperOrientationLandscape;
    NSSize s = landscape ? NSMakeSize(paper->_height, paper->_width) : NSMakeSize(paper->_width, paper->_height);
    [info setPaperSize:s];
    if ([info orientation] != (landscape ? NSPaperOrientationLandscape : NSPaperOrientationPortrait))
        [info setOrientation:landscape ? NSPaperOrientationLandscape : NSPaperOrientationPortrait];
}

OSStatus PMCreatePageFormatWithPMPaper(PMPageFormat *format, PMPaper paper)
{
    CHECK(paper, APMPaper);
    OSStatus err = PMCreatePageFormat(format);
    if (err)
        return err;
    set_paper(FORMAT(*format)->_info, PAPER(paper));
    return noErr;
}

static NSString *page_keys[] = {@"NSPaperName", @"NSPaperSize", @"NSOrientation", @"NSScalingFactor"};

OSStatus PMCopyPageFormat(PMPageFormat source, PMPageFormat destination)
{
    CHECK(source, APMPageFormat);
    CHECK(destination, APMPageFormat);
    NSMutableDictionary *from = [FORMAT(source)->_info dictionary], *to = [FORMAT(destination)->_info dictionary];
    for (size_t i = 0; i < sizeof page_keys / sizeof page_keys[0]; i++) {
        id v = [from objectForKey:page_keys[i]];
        if (v)
            [to setObject:v forKey:page_keys[i]];
        else
            [to removeObjectForKey:page_keys[i]];
    }
    return noErr;
}

static NSString *settings_keys[] = {@"NSCopies", @"NSMustCollate", @"NSAllPages", @"NSFirstPage", @"NSLastPage"};

OSStatus PMCopyPrintSettings(PMPrintSettings source, PMPrintSettings destination)
{
    CHECK(source, APMPrintSettings);
    CHECK(destination, APMPrintSettings);
    NSPrintInfo *a = SETTINGS(source)->_info, *b = SETTINGS(destination)->_info;
    for (size_t i = 0; i < sizeof settings_keys / sizeof settings_keys[0]; i++) {
        id v = [[a dictionary] objectForKey:settings_keys[i]];
        if (v)
            [[b dictionary] setObject:v forKey:settings_keys[i]];
    }
    [[b printSettings] addEntriesFromDictionary:[a printSettings]];
    return noErr;
}

/* ---- sessions ---- */

OSStatus PMSessionDefaultPageFormat(PMPrintSession session, PMPageFormat format)
{
    CHECK(format, APMPageFormat);
    NSPrintInfo *fresh = [[[NSPrintInfo alloc] init] autorelease];
    APMPageFormat *f = new_format(fresh, NO);
    PMCopyPageFormat((PMPageFormat)f, format);
    [f release];
    return noErr;
}
OSStatus PMSessionDefaultPrintSettings(PMPrintSession session, PMPrintSettings settings)
{
    CHECK(settings, APMPrintSettings);
    NSPrintInfo *fresh = [[[NSPrintInfo alloc] init] autorelease];
    APMPrintSettings *s = new_settings(fresh, NO);
    PMCopyPrintSettings((PMPrintSettings)s, settings);
    [s release];
    return noErr;
}
OSStatus PMSessionValidatePageFormat(PMPrintSession session, PMPageFormat format, Boolean *changed)
{
    CHECK(format, APMPageFormat);
    if (changed)
        *changed = false;
    return noErr;
}
OSStatus PMSessionValidatePrintSettings(PMPrintSession session, PMPrintSettings settings, Boolean *changed)
{
    CHECK(settings, APMPrintSettings);
    if (changed)
        *changed = false;
    return noErr;
}
OSStatus PMSessionGetCurrentPrinter(PMPrintSession session, PMPrinter *printer)
{
    CHECK(session, APMPrintSession);
    if (!printer)
        return kPMInvalidParameter;
    APMPrintSession *s = SESSION(session);
    if (!s->_printer)
        s->_printer = [default_printer() retain];
    *printer = (PMPrinter)s->_printer;
    return noErr;
}
OSStatus PMSessionSetCurrentPMPrinter(PMPrintSession session, PMPrinter printer)
{
    CHECK(session, APMPrintSession);
    CHECK(printer, APMPrinter);
    APMPrintSession *s = SESSION(session);
    [(id)printer retain];
    [s->_printer release];
    s->_printer = PRINTER(printer);
    return noErr;
}
OSStatus PMSessionError(PMPrintSession session)
{
    CHECK(session, APMPrintSession);
    return SESSION(session)->_error;
}
OSStatus PMSessionSetError(PMPrintSession session, OSStatus error)
{
    CHECK(session, APMPrintSession);
    SESSION(session)->_error = error;
    return noErr;
}
OSStatus PMSessionCreatePrinterList(PMPrintSession session, CFArrayRef *printers, CFIndex *current,
                                    PMPrinter *currentPrinter)
{
    CHECK(session, APMPrintSession);
    if (!printers)
        return kPMInvalidParameter;
    PMPrinter now = NULL;
    PMSessionGetCurrentPrinter(session, &now);
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *n in [NSPrinter printerNames])
        [names addObject:n];
    if (![names count])
        [names addObject:[PRINTER(now) _id]];
    *printers = (CFArrayRef)[names copy];
    if (current) {
        NSUInteger i = [names indexOfObject:[PRINTER(now) _id]];
        *current = i == NSNotFound ? 0 : (CFIndex)i;
    }
    if (currentPrinter)
        *currentPrinter = now;
    return noErr;
}

/* A document is drawn into a PDF on the paper of the format it begins
 * with; ending it spools the PDF, or saves it where the print info's job
 * says to. */
OSStatus PMSessionBeginCGDocumentNoDialog(PMPrintSession session, PMPrintSettings settings, PMPageFormat format)
{
    CHECK(session, APMPrintSession);
    CHECK(settings, APMPrintSettings);
    CHECK(format, APMPageFormat);
    APMPrintSession *s = SESSION(session);
    if (s->_path)
        return kPMOutOfScope;
    NSString *name = [NSString stringWithFormat:@"ferry-print-%d-%u.pdf", getpid(), arc4random()];
    s->_path = [[NSTemporaryDirectory() stringByAppendingPathComponent:name] retain];
    NSSize paper = [FORMAT(format)->_info paperSize];
    s->_media = CGRectMake(0, 0, paper.width, paper.height);
    s->_ctx = CGPDFContextCreateWithURL((CFURLRef)[NSURL fileURLWithPath:s->_path], &s->_media, NULL);
    if (!s->_ctx) {
        [s->_path release];
        s->_path = nil;
        return s->_error = kPMGeneralError;
    }
    s->_info = [SETTINGS(settings)->_info copy];
    s->_title = [[[SETTINGS(settings)->_info printSettings] objectForKey:@"FerryPMJobName"] copy];
    s->_error = noErr;
    return noErr;
}
OSStatus PMSessionBeginPageNoDialog(PMPrintSession session, PMPageFormat format, const PMRect *pageFrame)
{
    CHECK(session, APMPrintSession);
    APMPrintSession *s = SESSION(session);
    if (!s->_ctx)
        return kPMOutOfScope;
    CGPDFContextBeginPage(s->_ctx, NULL);
    return noErr;
}
OSStatus PMSessionEndPageNoDialog(PMPrintSession session)
{
    CHECK(session, APMPrintSession);
    APMPrintSession *s = SESSION(session);
    if (!s->_ctx)
        return kPMOutOfScope;
    CGPDFContextEndPage(s->_ctx);
    return noErr;
}
OSStatus PMSessionGetCGGraphicsContext(PMPrintSession session, CGContextRef *context)
{
    CHECK(session, APMPrintSession);
    if (!context)
        return kPMInvalidParameter;
    *context = SESSION(session)->_ctx;
    return *context ? noErr : kPMOutOfScope;
}
OSStatus PMSessionEndDocumentNoDialog(PMPrintSession session)
{
    CHECK(session, APMPrintSession);
    APMPrintSession *s = SESSION(session);
    if (!s->_ctx)
        return kPMOutOfScope;
    CGPDFContextClose(s->_ctx);
    CGContextRelease(s->_ctx);
    s->_ctx = NULL;
    BOOL ok;
    NSURL *save = [[s->_info dictionary] objectForKey:NSPrintJobSavingURL];
    if (s->_error)
        ok = NO;
    else if ([[s->_info jobDisposition] isEqual:NSPrintSaveJob] && [save isKindOfClass:[NSURL class]]) {
        [[NSFileManager defaultManager] removeItemAtURL:save error:NULL];
        ok = [[NSFileManager defaultManager] copyItemAtPath:s->_path toPath:[save path] error:NULL];
    } else if ([[s->_info jobDisposition] isEqual:NSPrintCancelJob])
        ok = YES;
    else {
        if (s->_printer && s->_printer->_name)
            [s->_info setPrinter:[NSPrinter printerWithName:s->_printer->_name]];
        ok = ASpoolPDF(s->_path, s->_info, s->_title ?: @"Untitled");
    }
    [[NSFileManager defaultManager] removeItemAtPath:s->_path error:NULL];
    [s->_path release];
    s->_path = nil;
    [s->_info release];
    s->_info = nil;
    [s->_title release];
    s->_title = nil;
    if (!ok)
        s->_error = kPMGeneralError;
    return ok ? noErr : kPMGeneralError;
}

/* ---- printers ---- */

OSStatus PMServerCreatePrinterList(PMServer server, CFArrayRef *printers)
{
    if (!printers)
        return kPMInvalidParameter;
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *n in [NSPrinter printerNames]) {
        APMPrinter *p = new_printer(n);
        [list addObject:p];
        [p release];
    }
    if (![list count])
        [list addObject:default_printer()];
    *printers = (CFArrayRef)[list copy];
    return noErr;
}
PMPrinter PMPrinterCreateFromPrinterID(CFStringRef printerID)
{
    NSString *n = (NSString *)printerID;
    if (![n length] || ![[NSPrinter printerNames] containsObject:n])
        return NULL;
    return (PMPrinter)new_printer(n);
}
CFStringRef PMPrinterGetID(PMPrinter printer)
{
    if (!printer || ![(id)printer isKindOfClass:[APMPrinter class]])
        return NULL;
    return (CFStringRef)[PRINTER(printer) _id];
}
CFStringRef PMPrinterGetName(PMPrinter printer) { return PMPrinterGetID(printer); }
Boolean PMPrinterIsDefault(PMPrinter printer)
{
    if (!printer || ![(id)printer isKindOfClass:[APMPrinter class]])
        return false;
    NSString *def = [[NSPrintInfo defaultPrinter] name];
    NSString *name = PRINTER(printer)->_name;
    return (!name && !def) || (name && [name isEqual:def]);
}
OSStatus PMPrinterGetPaperList(PMPrinter printer, CFArrayRef *papers)
{
    CHECK(printer, APMPrinter);
    if (!papers)
        return kPMInvalidParameter;
    *papers = (CFArrayRef)known_papers(); /* not to be released: a Get */
    return noErr;
}

static const PMResolution resolutions[] = {{72, 72}, {150, 150}, {300, 300}, {600, 600}};

OSStatus PMPrinterGetPrinterResolutionCount(PMPrinter printer, UInt32 *count)
{
    CHECK(printer, APMPrinter);
    if (!count)
        return kPMInvalidParameter;
    *count = sizeof resolutions / sizeof resolutions[0];
    return noErr;
}
OSStatus PMPrinterGetIndexedPrinterResolution(PMPrinter printer, UInt32 index, PMResolution *resolution)
{
    CHECK(printer, APMPrinter);
    /* counted from 1 */
    if (!resolution || index < 1 || index > sizeof resolutions / sizeof resolutions[0])
        return kPMInvalidParameter;
    *resolution = resolutions[index - 1];
    return noErr;
}
OSStatus PMPrinterGetOutputResolution(PMPrinter printer, PMPrintSettings settings, PMResolution *resolution)
{
    CHECK(settings, APMPrintSettings);
    if (!resolution)
        return kPMInvalidParameter;
    NSArray *r = [[SETTINGS(settings)->_info printSettings] objectForKey:@"FerryPMResolution"];
    if (![r isKindOfClass:[NSArray class]] || [r count] != 2)
        return kPMKeyNotFound;
    resolution->hRes = [[r objectAtIndex:0] doubleValue];
    resolution->vRes = [[r objectAtIndex:1] doubleValue];
    return noErr;
}
OSStatus PMPrinterSetOutputResolution(PMPrinter printer, PMPrintSettings settings, const PMResolution *resolution)
{
    CHECK(settings, APMPrintSettings);
    if (!resolution || resolution->hRes <= 0 || resolution->vRes <= 0)
        return kPMInvalidParameter;
    [[SETTINGS(settings)->_info printSettings] setObject:@[ @(resolution->hRes), @(resolution->vRes) ]
                                                  forKey:@"FerryPMResolution"];
    return noErr;
}

/* What Qt's print support asks of each printer when it lists them
 * (freemac 1.377, Veusz): where it is, what it is, whether it's ready and
 * what it takes. This system's print service is asked for none of these;
 * every printer here is a local one that's ready and takes PDF, and none
 * has a PPD file to describe it. */
const CFStringRef kPMPPDDescriptionType = CFSTR("PMPPDDescriptionType");
OSStatus PMPrinterGetLocation(PMPrinter printer, CFStringRef *location)
{
    CHECK(printer, APMPrinter);
    if (!location)
        return kPMInvalidParameter;
    *location = CFSTR("");
    return noErr;
}
OSStatus PMPrinterGetMakeAndModelName(PMPrinter printer, CFStringRef *makeAndModel)
{
    CHECK(printer, APMPrinter);
    if (!makeAndModel)
        return kPMInvalidParameter;
    *makeAndModel = PRINTER(printer)->_name ? (CFStringRef)PRINTER(printer)->_name : CFSTR("Generic PDF printer");
    return noErr;
}
OSStatus PMPrinterGetState(PMPrinter printer, PMPrinterState *state)
{
    CHECK(printer, APMPrinter);
    if (!state)
        return kPMInvalidParameter;
    *state = kPMPrinterIdle;
    return noErr;
}
OSStatus PMPrinterIsRemote(PMPrinter printer, Boolean *isRemote)
{
    CHECK(printer, APMPrinter);
    if (!isRemote)
        return kPMInvalidParameter;
    *isRemote = false;
    return noErr;
}
OSStatus PMPrinterGetMimeTypes(PMPrinter printer, PMPrintSettings settings, CFArrayRef *mimeTypes)
{
    CHECK(printer, APMPrinter);
    if (!mimeTypes)
        return kPMInvalidParameter;
    static NSArray *types;
    if (!types)
        types = [@[ @"application/pdf" ] retain];
    *mimeTypes = (CFArrayRef)types; /* a Get */
    return noErr;
}
OSStatus PMPrinterCopyDescriptionURL(PMPrinter printer, CFStringRef descriptionType, CFURLRef *fileURL)
{
    CHECK(printer, APMPrinter);
    if (fileURL)
        *fileURL = NULL;
    return kPMGeneralError;
}

/* ---- papers ---- */

OSStatus PMPaperCreateCustom(PMPrinter printer, CFStringRef paperID, CFStringRef name, double width, double height,
                             const PMPaperMargins *margins, PMPaper *paper)
{
    if (!paper || width <= 0 || height <= 0)
        return kPMInvalidParameter;
    *paper = (PMPaper)new_paper((NSString *)paperID ?: @"custom", (NSString *)name ?: @"Custom", width, height,
                                margins);
    return noErr;
}
OSStatus PMPaperGetID(PMPaper paper, CFStringRef *paperID)
{
    CHECK(paper, APMPaper);
    if (!paperID)
        return kPMInvalidParameter;
    *paperID = (CFStringRef)PAPER(paper)->_id;
    return noErr;
}
OSStatus PMPaperGetWidth(PMPaper paper, double *width)
{
    CHECK(paper, APMPaper);
    if (!width)
        return kPMInvalidParameter;
    *width = PAPER(paper)->_width;
    return noErr;
}
OSStatus PMPaperGetHeight(PMPaper paper, double *height)
{
    CHECK(paper, APMPaper);
    if (!height)
        return kPMInvalidParameter;
    *height = PAPER(paper)->_height;
    return noErr;
}
OSStatus PMPaperGetMargins(PMPaper paper, PMPaperMargins *margins)
{
    CHECK(paper, APMPaper);
    if (!margins)
        return kPMInvalidParameter;
    *margins = PAPER(paper)->_margins;
    return noErr;
}
OSStatus PMPaperGetPPDPaperName(PMPaper paper, CFStringRef *name)
{
    CHECK(paper, APMPaper);
    if (!name)
        return kPMInvalidParameter;
    *name = (CFStringRef)PAPER(paper)->_id;
    return noErr;
}
OSStatus PMPaperCreateLocalizedName(PMPaper paper, PMPrinter printer, CFStringRef *name)
{
    CHECK(paper, APMPaper);
    if (!name)
        return kPMInvalidParameter;
    *name = (CFStringRef)[PAPER(paper)->_name copy];
    return noErr;
}

/* ---- page formats ---- */

/* the format's paper, portrait, as a Get: kept by the format */
OSStatus PMGetPageFormatPaper(PMPageFormat format, PMPaper *paper)
{
    CHECK(format, APMPageFormat);
    if (!paper)
        return kPMInvalidParameter;
    APMPageFormat *f = FORMAT(format);
    NSPrintInfo *info = f->_info;
    NSSize s = [info paperSize];
    double w = fmin(s.width, s.height), h = fmax(s.width, s.height);
    APMPaper *found = nil;
    NSString *name = [info paperName];
    for (APMPaper *p in known_papers())
        if ((name && [p->_id isEqual:name]) || (!name && fabs(p->_width - w) < 1 && fabs(p->_height - h) < 1)) {
            found = [p retain];
            break;
        }
    if (!found)
        found = new_paper(@"custom", @"Custom", w, h, NULL);
    [f->_paper release];
    f->_paper = found;
    *paper = (PMPaper)found;
    return noErr;
}
OSStatus PMGetOrientation(PMPageFormat format, PMOrientation *orientation)
{
    CHECK(format, APMPageFormat);
    if (!orientation)
        return kPMInvalidParameter;
    *orientation = [FORMAT(format)->_info orientation] == NSPaperOrientationLandscape ? kPMLandscape : kPMPortrait;
    return noErr;
}
OSStatus PMSetOrientation(PMPageFormat format, PMOrientation orientation, Boolean lock)
{
    CHECK(format, APMPageFormat);
    if (orientation < kPMPortrait || orientation > kPMReverseLandscape)
        return kPMInvalidParameter;
    BOOL landscape = orientation == kPMLandscape || orientation == kPMReverseLandscape;
    [FORMAT(format)->_info setOrientation:landscape ? NSPaperOrientationLandscape : NSPaperOrientationPortrait];
    return noErr;
}
OSStatus PMGetScale(PMPageFormat format, double *scale)
{
    CHECK(format, APMPageFormat);
    if (!scale)
        return kPMInvalidParameter;
    *scale = [FORMAT(format)->_info scalingFactor] * 100;
    return noErr;
}
OSStatus PMSetScale(PMPageFormat format, double scale)
{
    CHECK(format, APMPageFormat);
    if (scale <= 0)
        return kPMInvalidParameter;
    [FORMAT(format)->_info setScalingFactor:scale / 100];
    return noErr;
}

/* The paper and the page (what can be printed on: here the whole sheet,
 * no printer reporting margins), with the page's top left at 0, 0;
 * adjusted ones are turned as the orientation says. */
static OSStatus page_rect(PMPageFormat format, PMRect *rect, BOOL adjusted, BOOL paper)
{
    CHECK(format, APMPageFormat);
    if (!rect)
        return kPMInvalidParameter;
    NSSize s = [FORMAT(format)->_info paperSize];
    if (!adjusted && s.width > s.height)
        s = NSMakeSize(s.height, s.width);
    (void)paper;
    *rect = (PMRect){0, 0, s.height, s.width};
    return noErr;
}
OSStatus PMGetAdjustedPaperRect(PMPageFormat format, PMRect *rect) { return page_rect(format, rect, YES, YES); }
OSStatus PMGetAdjustedPageRect(PMPageFormat format, PMRect *rect) { return page_rect(format, rect, YES, NO); }
OSStatus PMGetUnadjustedPaperRect(PMPageFormat format, PMRect *rect) { return page_rect(format, rect, NO, YES); }
OSStatus PMGetUnadjustedPageRect(PMPageFormat format, PMRect *rect) { return page_rect(format, rect, NO, NO); }

/* ---- print settings ---- */

static NSMutableDictionary *settings_dict(PMPrintSettings settings) { return [SETTINGS(settings)->_info dictionary]; }

OSStatus PMGetCopies(PMPrintSettings settings, UInt32 *copies)
{
    CHECK(settings, APMPrintSettings);
    if (!copies)
        return kPMInvalidParameter;
    NSInteger n = [[settings_dict(settings) objectForKey:NSPrintCopies] integerValue];
    *copies = n > 0 ? (UInt32)n : 1;
    return noErr;
}
OSStatus PMSetCopies(PMPrintSettings settings, UInt32 copies, Boolean lock)
{
    CHECK(settings, APMPrintSettings);
    if (copies < 1)
        return kPMInvalidParameter;
    [settings_dict(settings) setObject:@(copies) forKey:NSPrintCopies];
    return noErr;
}
OSStatus PMGetCollate(PMPrintSettings settings, Boolean *collate)
{
    CHECK(settings, APMPrintSettings);
    if (!collate)
        return kPMInvalidParameter;
    id v = [settings_dict(settings) objectForKey:NSPrintMustCollate];
    *collate = v ? [v boolValue] : true;
    return noErr;
}
OSStatus PMSetCollate(PMPrintSettings settings, Boolean collate)
{
    CHECK(settings, APMPrintSettings);
    [settings_dict(settings) setObject:@(collate != 0) forKey:NSPrintMustCollate];
    return noErr;
}
OSStatus PMGetFirstPage(PMPrintSettings settings, UInt32 *first)
{
    CHECK(settings, APMPrintSettings);
    if (!first)
        return kPMInvalidParameter;
    NSInteger n = [[settings_dict(settings) objectForKey:NSPrintFirstPage] integerValue];
    *first = n > 0 ? (UInt32)n : 1;
    return noErr;
}
OSStatus PMSetFirstPage(PMPrintSettings settings, UInt32 first, Boolean lock)
{
    CHECK(settings, APMPrintSettings);
    NSMutableDictionary *d = settings_dict(settings);
    [d setObject:@(first ? first : 1) forKey:NSPrintFirstPage];
    [d setObject:@NO forKey:NSPrintAllPages];
    return noErr;
}
OSStatus PMGetLastPage(PMPrintSettings settings, UInt32 *last)
{
    CHECK(settings, APMPrintSettings);
    if (!last)
        return kPMInvalidParameter;
    NSMutableDictionary *d = settings_dict(settings);
    NSInteger n = [[d objectForKey:NSPrintLastPage] integerValue];
    *last = [[d objectForKey:NSPrintAllPages] boolValue] || n <= 0 || n >= (NSInteger)UINT32_MAX ? kPMPrintAllPages
                                                                                              : (UInt32)n;
    return noErr;
}
OSStatus PMSetLastPage(PMPrintSettings settings, UInt32 last, Boolean lock)
{
    CHECK(settings, APMPrintSettings);
    NSMutableDictionary *d = settings_dict(settings);
    if (last == kPMPrintAllPages) {
        [d setObject:@(NSIntegerMax) forKey:NSPrintLastPage];
    } else {
        [d setObject:@(last) forKey:NSPrintLastPage];
        [d setObject:@NO forKey:NSPrintAllPages];
    }
    return noErr;
}
/* the pages a document has, for the print panel to offer */
OSStatus PMGetPageRange(PMPrintSettings settings, UInt32 *minPage, UInt32 *maxPage)
{
    CHECK(settings, APMPrintSettings);
    NSMutableDictionary *p = [SETTINGS(settings)->_info printSettings];
    if (minPage)
        *minPage = [p objectForKey:@"FerryPMMinPage"] ? [[p objectForKey:@"FerryPMMinPage"] unsignedIntValue] : 1;
    if (maxPage)
        *maxPage = [p objectForKey:@"FerryPMMaxPage"] ? [[p objectForKey:@"FerryPMMaxPage"] unsignedIntValue]
                                                      : kPMPrintAllPages;
    return noErr;
}
OSStatus PMSetPageRange(PMPrintSettings settings, UInt32 minPage, UInt32 maxPage)
{
    CHECK(settings, APMPrintSettings);
    if (minPage < 1 || (maxPage != kPMPrintAllPages && maxPage < minPage))
        return kPMInvalidParameter;
    NSMutableDictionary *p = [SETTINGS(settings)->_info printSettings];
    [p setObject:@(minPage) forKey:@"FerryPMMinPage"];
    [p setObject:@(maxPage) forKey:@"FerryPMMaxPage"];
    return noErr;
}
OSStatus PMGetDuplex(PMPrintSettings settings, PMDuplexMode *mode)
{
    CHECK(settings, APMPrintSettings);
    if (!mode)
        return kPMInvalidParameter;
    id v = [[SETTINGS(settings)->_info printSettings] objectForKey:@"FerryPMDuplex"];
    *mode = v ? [v unsignedIntValue] : kPMDuplexNone;
    return noErr;
}
OSStatus PMSetDuplex(PMPrintSettings settings, PMDuplexMode mode)
{
    CHECK(settings, APMPrintSettings);
    if (mode < kPMDuplexNone || mode > kPMSimplexTumble)
        return kPMInvalidParameter;
    [[SETTINGS(settings)->_info printSettings] setObject:@(mode) forKey:@"FerryPMDuplex"];
    return noErr;
}
OSStatus PMPrintSettingsGetJobName(PMPrintSettings settings, CFStringRef *name)
{
    CHECK(settings, APMPrintSettings);
    if (!name)
        return kPMInvalidParameter;
    *name = (CFStringRef)[[SETTINGS(settings)->_info printSettings] objectForKey:@"FerryPMJobName"];
    return *name ? noErr : kPMKeyNotFound;
}
OSStatus PMPrintSettingsSetJobName(PMPrintSettings settings, CFStringRef name)
{
    CHECK(settings, APMPrintSettings);
    if (name)
        [[SETTINGS(settings)->_info printSettings] setObject:[[(NSString *)name copy] autorelease]
                                                      forKey:@"FerryPMJobName"];
    else
        [[SETTINGS(settings)->_info printSettings] removeObjectForKey:@"FerryPMJobName"];
    return noErr;
}

/* Where a print job goes: always to a printer here, with no file
 * (Qt 4's printing set-up asks: Natron, freemac 1.361). */
OSStatus PMSessionGetDestinationType(PMPrintSession session, PMPrintSettings settings, uint16_t *type)
{
    if (!type)
        return kPMInvalidParameter;
    *type = 1; /* kPMDestinationPrinter */
    return noErr;
}
OSStatus PMSessionSetDestination(PMPrintSession session, PMPrintSettings settings, uint16_t type, CFStringRef format,
                                 CFURLRef location)
{
    return noErr;
}
OSStatus PMSessionCopyDestinationLocation(PMPrintSession session, PMPrintSettings settings, CFURLRef *location)
{
    if (!location)
        return kPMInvalidParameter;
    *location = NULL;
    return noErr;
}
/* the paper sizes a printer offers: the default page format's alone */
OSStatus PMSessionCreatePageFormatList(PMPrintSession session, PMPrinter printer, CFArrayRef *list)
{
    if (!list)
        return kPMInvalidParameter;
    PMPageFormat format = NULL;
    if (PMCreatePageFormat(&format) != noErr || !format) {
        *list = CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
        return noErr;
    }
    const void *one = format;
    *list = CFArrayCreate(NULL, &one, 1, &kCFTypeArrayCallBacks);
    PMRelease(format);
    return noErr;
}
