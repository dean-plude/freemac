/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Core Printing (PrintCore): sessions, page formats, print
 * settings, printers and papers, written from Apple's public Core
 * Printing reference; no Apple headers were used. */
#ifndef FERRY_PRINTCORE_H
#define FERRY_PRINTCORE_H

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OpaquePMPrintSession *PMPrintSession;
typedef struct OpaquePMPageFormat *PMPageFormat;
typedef struct OpaquePMPrintSettings *PMPrintSettings;
typedef struct OpaquePMPrinter *PMPrinter;
typedef struct OpaquePMPaper *PMPaper;
typedef struct OpaquePMServer *PMServer;
typedef const void *PMObject;

typedef struct {
    double top, left, bottom, right;
} PMRect;
typedef PMRect PMPaperMargins;
typedef struct {
    double hRes, vRes;
} PMResolution;

typedef UInt16 PMOrientation;
enum { kPMPortrait = 1, kPMLandscape = 2, kPMReversePortrait = 3, kPMReverseLandscape = 4 };
typedef UInt32 PMDuplexMode;
enum { kPMDuplexNone = 1, kPMDuplexNoTumble = 2, kPMDuplexTumble = 3, kPMSimplexTumble = 4 };

#define kPMServerLocal ((PMServer)NULL)
#define kPMPrintAllPages ((UInt32)-1)
#define kPMNoError 0
enum {
    kPMGeneralError = -30870,
    kPMOutOfScope = -30871,
    kPMInvalidParameter = -50,
    kPMNoDefaultPrinter = -30872,
    kPMNotImplemented = -30873,
    kPMNoSuchEntry = -30874,
    kPMInvalidPrinter = -30882,
    kPMInvalidPaper = -30889,
};

OSStatus PMRetain(PMObject object);
OSStatus PMRelease(PMObject object);

OSStatus PMCreateSession(PMPrintSession *session);
OSStatus PMCreatePageFormat(PMPageFormat *format);
OSStatus PMCreatePrintSettings(PMPrintSettings *settings);
OSStatus PMCreatePageFormatWithPMPaper(PMPageFormat *format, PMPaper paper);
OSStatus PMCopyPageFormat(PMPageFormat source, PMPageFormat destination);
OSStatus PMCopyPrintSettings(PMPrintSettings source, PMPrintSettings destination);

OSStatus PMSessionDefaultPageFormat(PMPrintSession session, PMPageFormat format);
OSStatus PMSessionDefaultPrintSettings(PMPrintSession session, PMPrintSettings settings);
OSStatus PMSessionValidatePageFormat(PMPrintSession session, PMPageFormat format, Boolean *changed);
OSStatus PMSessionValidatePrintSettings(PMPrintSession session, PMPrintSettings settings, Boolean *changed);
OSStatus PMSessionGetCurrentPrinter(PMPrintSession session, PMPrinter *printer);
OSStatus PMSessionSetCurrentPMPrinter(PMPrintSession session, PMPrinter printer);
OSStatus PMSessionError(PMPrintSession session);
OSStatus PMSessionSetError(PMPrintSession session, OSStatus error);
OSStatus PMSessionBeginCGDocumentNoDialog(PMPrintSession session, PMPrintSettings settings, PMPageFormat format);
OSStatus PMSessionEndDocumentNoDialog(PMPrintSession session);
OSStatus PMSessionBeginPageNoDialog(PMPrintSession session, PMPageFormat format, const PMRect *pageFrame);
OSStatus PMSessionEndPageNoDialog(PMPrintSession session);
OSStatus PMSessionGetCGGraphicsContext(PMPrintSession session, CGContextRef *context);
OSStatus PMSessionCreatePrinterList(PMPrintSession session, CFArrayRef *printers, CFIndex *current,
                                    PMPrinter *currentPrinter);

OSStatus PMServerCreatePrinterList(PMServer server, CFArrayRef *printers);
PMPrinter PMPrinterCreateFromPrinterID(CFStringRef printerID);
CFStringRef PMPrinterGetID(PMPrinter printer);
CFStringRef PMPrinterGetName(PMPrinter printer);
Boolean PMPrinterIsDefault(PMPrinter printer);
typedef UInt16 PMPrinterState;
enum { kPMPrinterIdle = 3, kPMPrinterProcessing = 4, kPMPrinterStopped = 5 };
extern const CFStringRef kPMPPDDescriptionType;
OSStatus PMPrinterGetLocation(PMPrinter printer, CFStringRef *location);
OSStatus PMPrinterGetMakeAndModelName(PMPrinter printer, CFStringRef *makeAndModel);
OSStatus PMPrinterGetState(PMPrinter printer, PMPrinterState *state);
OSStatus PMPrinterIsRemote(PMPrinter printer, Boolean *isRemote);
OSStatus PMPrinterGetMimeTypes(PMPrinter printer, PMPrintSettings settings, CFArrayRef *mimeTypes);
OSStatus PMPrinterCopyDescriptionURL(PMPrinter printer, CFStringRef descriptionType, CFURLRef *fileURL);
OSStatus PMPaperGetPPDPaperName(PMPaper paper, CFStringRef *name);
OSStatus PMPrinterGetPaperList(PMPrinter printer, CFArrayRef *papers);
OSStatus PMPrinterGetPrinterResolutionCount(PMPrinter printer, UInt32 *count);
OSStatus PMPrinterGetIndexedPrinterResolution(PMPrinter printer, UInt32 index, PMResolution *resolution);
OSStatus PMPrinterGetOutputResolution(PMPrinter printer, PMPrintSettings settings, PMResolution *resolution);
OSStatus PMPrinterSetOutputResolution(PMPrinter printer, PMPrintSettings settings, const PMResolution *resolution);

OSStatus PMPaperCreateCustom(PMPrinter printer, CFStringRef paperID, CFStringRef name, double width, double height,
                             const PMPaperMargins *margins, PMPaper *paper);
OSStatus PMPaperGetID(PMPaper paper, CFStringRef *paperID);
OSStatus PMPaperGetWidth(PMPaper paper, double *width);
OSStatus PMPaperGetHeight(PMPaper paper, double *height);
OSStatus PMPaperGetMargins(PMPaper paper, PMPaperMargins *margins);
OSStatus PMPaperCreateLocalizedName(PMPaper paper, PMPrinter printer, CFStringRef *name);

OSStatus PMGetPageFormatPaper(PMPageFormat format, PMPaper *paper);
OSStatus PMGetOrientation(PMPageFormat format, PMOrientation *orientation);
OSStatus PMSetOrientation(PMPageFormat format, PMOrientation orientation, Boolean lock);
OSStatus PMGetScale(PMPageFormat format, double *scale);
OSStatus PMSetScale(PMPageFormat format, double scale);
OSStatus PMGetAdjustedPaperRect(PMPageFormat format, PMRect *rect);
OSStatus PMGetAdjustedPageRect(PMPageFormat format, PMRect *rect);
OSStatus PMGetUnadjustedPaperRect(PMPageFormat format, PMRect *rect);
OSStatus PMGetUnadjustedPageRect(PMPageFormat format, PMRect *rect);

OSStatus PMGetCopies(PMPrintSettings settings, UInt32 *copies);
OSStatus PMSetCopies(PMPrintSettings settings, UInt32 copies, Boolean lock);
OSStatus PMGetCollate(PMPrintSettings settings, Boolean *collate);
OSStatus PMSetCollate(PMPrintSettings settings, Boolean collate);
OSStatus PMGetFirstPage(PMPrintSettings settings, UInt32 *first);
OSStatus PMSetFirstPage(PMPrintSettings settings, UInt32 first, Boolean lock);
OSStatus PMGetLastPage(PMPrintSettings settings, UInt32 *last);
OSStatus PMSetLastPage(PMPrintSettings settings, UInt32 last, Boolean lock);
OSStatus PMGetPageRange(PMPrintSettings settings, UInt32 *minPage, UInt32 *maxPage);
OSStatus PMSetPageRange(PMPrintSettings settings, UInt32 minPage, UInt32 maxPage);
OSStatus PMGetDuplex(PMPrintSettings settings, PMDuplexMode *mode);
OSStatus PMSetDuplex(PMPrintSettings settings, PMDuplexMode mode);
OSStatus PMPrintSettingsGetJobName(PMPrintSettings settings, CFStringRef *name);
OSStatus PMPrintSettingsSetJobName(PMPrintSettings settings, CFStringRef name);

#ifdef __cplusplus
}
#endif

#endif
