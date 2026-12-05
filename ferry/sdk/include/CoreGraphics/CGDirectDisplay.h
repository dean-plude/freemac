/* SPDX-License-Identifier: GPL-3.0-or-later
 * Quartz Display Services, from Apple's public documentation: the list of
 * displays, their bounds and modes, and fades. In Ferry they are the
 * screens AppKit's NSScreen sees (appkit/CGDisplay.m for the list and the
 * fades, appkit/CGDirectDisplay.m for modes, images and the rest), so a
 * display's ID is its NSScreen's NSScreenNumber. Displays can't be
 * captured, mirrored or reconfigured from a program; a fade is drawn as a
 * window over the screens. */
#ifndef FERRY_CGDIRECTDISPLAY_H
#define FERRY_CGDIRECTDISPLAY_H
#include <CoreGraphics/CGEvent.h>
/* the display calls answer colour spaces and images, as on a Mac */
#include <CoreGraphics/CGColorSpace.h>
#include <CoreGraphics/CGImage.h>
#include <mach/boolean.h>
/* as on a Mac, the display calls bring IOKit's registry types (freemac 1.232) */
#include <IOKit/IOKitLib.h>
#include <_ferry.h>

__FERRY_BEGIN

typedef uint32_t CGDirectDisplayID;
typedef uint32_t CGOpenGLDisplayMask;
typedef double CGRefreshRate;
typedef uint32_t CGDisplayCount;
typedef CGError CGDisplayErr;
typedef struct CF_BRIDGED_TYPE(id) CGDisplayMode *CGDisplayModeRef;
typedef uint32_t CGCaptureOptions;
typedef struct _CGDisplayConfigRef *CGDisplayConfigRef;

#define kCGNullDirectDisplay ((CGDirectDisplayID)0)
#define kCGDirectMainDisplay CGMainDisplayID()

typedef uint32_t CGDisplayChangeSummaryFlags;
enum {
    kCGDisplayBeginConfigurationFlag = 1 << 0,
    kCGDisplayMovedFlag = 1 << 1,
    kCGDisplaySetMainFlag = 1 << 2,
    kCGDisplaySetModeFlag = 1 << 3,
    kCGDisplayAddFlag = 1 << 4,
    kCGDisplayRemoveFlag = 1 << 5,
    kCGDisplayEnabledFlag = 1 << 8,
    kCGDisplayDisabledFlag = 1 << 9,
    kCGDisplayMirrorFlag = 1 << 10,
    kCGDisplayUnMirrorFlag = 1 << 11,
    kCGDisplayDesktopShapeChangedFlag = 1 << 12,
};
typedef void (*CGDisplayReconfigurationCallBack)(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *userInfo);

extern const CFStringRef kCGDisplayShowDuplicateLowResolutionModes;

CGDirectDisplayID CGMainDisplayID(void);
/* the login session at the screen (freemac 1.271) */
CFDictionaryRef CGSessionCopyCurrentDictionary(void);
#define kCGSessionUserIDKey CFSTR("kCGSSessionUserIDKey")
#define kCGSessionUserNameKey CFSTR("kCGSSessionUserNameKey")
#define kCGSessionOnConsoleKey CFSTR("kCGSSessionOnConsoleKey")
#define kCGSessionLoginDoneKey CFSTR("kCGSessionLoginDoneKey")
/* the main display, as older code names it (freemac 1.237, VLC) */
#define kCGDirectMainDisplay CGMainDisplayID()
CGError CGGetOnlineDisplayList(uint32_t maxDisplays, CGDirectDisplayID *onlineDisplays, uint32_t *displayCount);
CGError CGGetActiveDisplayList(uint32_t maxDisplays, CGDirectDisplayID *activeDisplays, uint32_t *displayCount);
CGError CGGetDisplaysWithRect(CGRect rect, uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *matchingDisplayCount);
CGError CGGetDisplaysWithPoint(CGPoint point, uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *matchingDisplayCount);
CGError CGGetDisplaysWithOpenGLDisplayMask(CGOpenGLDisplayMask mask, uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *matchingDisplayCount);
CGDirectDisplayID CGOpenGLDisplayMaskToDisplayID(CGOpenGLDisplayMask mask);
CGOpenGLDisplayMask CGDisplayIDToOpenGLDisplayMask(CGDirectDisplayID display);
CGRect CGDisplayBounds(CGDirectDisplayID display);
size_t CGDisplayPixelsWide(CGDirectDisplayID display);
size_t CGDisplayPixelsHigh(CGDirectDisplayID display);
CGSize CGDisplayScreenSize(CGDirectDisplayID display);
double CGDisplayRotation(CGDirectDisplayID display);
boolean_t CGDisplayIsActive(CGDirectDisplayID display);
boolean_t CGDisplayIsAsleep(CGDirectDisplayID display);
boolean_t CGDisplayIsOnline(CGDirectDisplayID display);
boolean_t CGDisplayIsMain(CGDirectDisplayID display);
boolean_t CGDisplayIsBuiltin(CGDirectDisplayID display);
boolean_t CGDisplayUsesForceToGray(void);
boolean_t CGDisplayUsesInvertedPolarity(void);
boolean_t CGDisplayIsInMirrorSet(CGDirectDisplayID display);
boolean_t CGDisplayIsAlwaysInMirrorSet(CGDirectDisplayID display);
boolean_t CGDisplayIsInHWMirrorSet(CGDirectDisplayID display);
boolean_t CGDisplayUsesOpenGLAcceleration(CGDirectDisplayID display);
boolean_t CGDisplayIsStereo(CGDirectDisplayID display);
CGDirectDisplayID CGDisplayMirrorsDisplay(CGDirectDisplayID display);
CGDirectDisplayID CGDisplayPrimaryDisplay(CGDirectDisplayID display);
uint32_t CGDisplayUnitNumber(CGDirectDisplayID display);
uint32_t CGDisplayVendorNumber(CGDirectDisplayID display);
uint32_t CGDisplayModelNumber(CGDirectDisplayID display);
uint32_t CGDisplaySerialNumber(CGDirectDisplayID display);
CGColorSpaceRef CGDisplayCopyColorSpace(CGDirectDisplayID display);

CFTypeID CGDisplayModeGetTypeID(void);
CGDisplayModeRef CGDisplayCopyDisplayMode(CGDirectDisplayID display);
CFArrayRef CGDisplayCopyAllDisplayModes(CGDirectDisplayID display, CFDictionaryRef options);
CGError CGDisplaySetDisplayMode(CGDirectDisplayID display, CGDisplayModeRef mode, CFDictionaryRef options);
size_t CGDisplayModeGetWidth(CGDisplayModeRef mode);
size_t CGDisplayModeGetHeight(CGDisplayModeRef mode);
size_t CGDisplayModeGetPixelWidth(CGDisplayModeRef mode);
size_t CGDisplayModeGetPixelHeight(CGDisplayModeRef mode);
double CGDisplayModeGetRefreshRate(CGDisplayModeRef mode);
uint32_t CGDisplayModeGetIOFlags(CGDisplayModeRef mode);
int32_t CGDisplayModeGetIODisplayModeID(CGDisplayModeRef mode);
bool CGDisplayModeIsUsableForDesktopGUI(CGDisplayModeRef mode);
CGDisplayModeRef CGDisplayModeRetain(CGDisplayModeRef mode);
void CGDisplayModeRelease(CGDisplayModeRef mode);

CGError CGDisplayRegisterReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo);
CGError CGDisplayRemoveReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo);

CGError CGDisplayCapture(CGDirectDisplayID display);
CGError CGDisplayRelease(CGDirectDisplayID display);
CGError CGCaptureAllDisplays(void);
CGError CGReleaseAllDisplays(void);
boolean_t CGDisplayIsCaptured(CGDirectDisplayID display);
CGError CGDisplayHideCursor(CGDirectDisplayID display);
CGError CGDisplayShowCursor(CGDirectDisplayID display);
CGError CGDisplayMoveCursorToPoint(CGDirectDisplayID display, CGPoint point);
CGError CGWarpMouseCursorPosition(CGPoint newCursorPosition);
CGError CGAssociateMouseAndMouseCursorPosition(boolean_t connected);
CGImageRef CGDisplayCreateImage(CGDirectDisplayID display);
CGImageRef CGDisplayCreateImageForRect(CGDirectDisplayID display, CGRect rect);

/* the UUID a Mac gives each display (ColorSync's call, kept here as there) */
CFUUIDRef CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID displayID);
CGDirectDisplayID CGDisplayGetDisplayIDFromUUID(CFUUIDRef uuid);


/* Display modes (freemac 1.238, Ferry 0.62.0): a display has the one mode
 * it runs in, its size in points and in pixels; it can't be changed. */
typedef struct CGDisplayMode *CGDisplayModeRef;
enum { kDisplayModeValidFlag = 0x00000001, kDisplayModeSafeFlag = 0x00000002, kDisplayModeDefaultFlag = 0x00000004,
       kDisplayModeNativeFlag = 0x02000000 };
extern const CFStringRef kCGDisplayShowDuplicateLowResolutionModes;
CFTypeID CGDisplayModeGetTypeID(void);
CGDisplayModeRef CGDisplayCopyDisplayMode(CGDirectDisplayID display);
CFArrayRef CGDisplayCopyAllDisplayModes(CGDirectDisplayID display, CFDictionaryRef options);
CGError CGDisplaySetDisplayMode(CGDirectDisplayID display, CGDisplayModeRef mode, CFDictionaryRef options);
CGDisplayModeRef CGDisplayModeRetain(CGDisplayModeRef mode);
void CGDisplayModeRelease(CGDisplayModeRef mode);
size_t CGDisplayModeGetWidth(CGDisplayModeRef mode);
size_t CGDisplayModeGetHeight(CGDisplayModeRef mode);
size_t CGDisplayModeGetPixelWidth(CGDisplayModeRef mode);
size_t CGDisplayModeGetPixelHeight(CGDisplayModeRef mode);
double CGDisplayModeGetRefreshRate(CGDisplayModeRef mode);
uint32_t CGDisplayModeGetIOFlags(CGDisplayModeRef mode);
int32_t CGDisplayModeGetIODisplayModeID(CGDisplayModeRef mode);
bool CGDisplayModeIsUsableForDesktopGUI(CGDisplayModeRef mode);
/* the older calls (freemac 1.347): a mode as a dictionary under these keys */
#define kCGDisplayWidth CFSTR("Width")
#define kCGDisplayHeight CFSTR("Height")
#define kCGDisplayMode CFSTR("Mode")
#define kCGDisplayBitsPerPixel CFSTR("BitsPerPixel")
#define kCGDisplayBitsPerSample CFSTR("BitsPerSample")
#define kCGDisplaySamplesPerPixel CFSTR("SamplesPerPixel")
#define kCGDisplayBytesPerRow CFSTR("BytesPerRow")
#define kCGDisplayRefreshRate CFSTR("RefreshRate")
#define kCGDisplayIOFlags CFSTR("IOFlags")
#define kCGDisplayModeUsableForDesktopGUI CFSTR("UsableForDesktopGUI")
CFDictionaryRef CGDisplayCurrentMode(CGDirectDisplayID display);
CFArrayRef CGDisplayAvailableModes(CGDirectDisplayID display);
CFDictionaryRef CGDisplayBestModeForParameters(CGDirectDisplayID display, size_t bitsPerPixel, size_t width,
                                               size_t height, boolean_t *exactMatch);
CFDictionaryRef CGDisplayBestModeForParametersAndRefreshRate(CGDirectDisplayID display, size_t bitsPerPixel,
                                                             size_t width, size_t height, double refreshRate,
                                                             boolean_t *exactMatch);
CGError CGDisplaySwitchToMode(CGDirectDisplayID display, CFDictionaryRef mode);
/* the display's size in millimetres, and its rotation in degrees */
CGSize CGDisplayScreenSize(CGDirectDisplayID display);
double CGDisplayRotation(CGDirectDisplayID display);
uint32_t CGDisplayModelNumber(CGDirectDisplayID display);
uint32_t CGDisplayVendorNumber(CGDirectDisplayID display);
uint32_t CGDisplaySerialNumber(CGDirectDisplayID display);
/* A display's UUID, the same for the same display each time, and back (on
 * a Mac from ColorSync, through ApplicationServices). */
CFUUIDRef CGDisplayCreateUUIDFromDisplayID(uint32_t displayID);
uint32_t CGDisplayGetDisplayIDFromUUID(CFUUIDRef uuid);

/* fades */
typedef uint32_t CGDisplayFadeReservationToken;
typedef float CGDisplayFadeInterval;
typedef float CGDisplayReservationInterval;
typedef float CGDisplayBlendFraction;
#define kCGDisplayFadeReservationInvalidToken (0)
#define kCGDisplayBlendNormal (0.0f)
#define kCGDisplayBlendSolidColor (1.0f)
#define kCGMaxDisplayReservationInterval (15.0f)
CGError CGAcquireDisplayFadeReservation(CGDisplayReservationInterval seconds,
                                        CGDisplayFadeReservationToken *token);
CGError CGReleaseDisplayFadeReservation(CGDisplayFadeReservationToken token);
CGError CGDisplayFade(CGDisplayFadeReservationToken token, CGDisplayFadeInterval duration,
                      CGDisplayBlendFraction startBlend, CGDisplayBlendFraction endBlend, float redBlend,
                      float greenBlend, float blueBlend, boolean_t synchronous);
boolean_t CGDisplayFadeOperationInProgress(void);

/* the GPU that drives a display (CGDirectDisplayMetal.h): Ferry's one Metal
 * device, when the program has Metal loaded (freemac Godot work) */
#ifdef __OBJC__
@protocol MTLDevice;
id<MTLDevice> CGDirectDisplayCopyCurrentMetalDevice(CGDirectDisplayID display);
#endif
/* gamma and transfer tables (CGDisplayConfiguration.h's neighbour,
 * CGDisplayGamma): kept per display and read back; the compositor's own
 * colours are left as they are (freemac 1.274) */
typedef float CGGammaValue;
uint32_t CGDisplayGammaTableCapacity(CGDirectDisplayID display);
CGError CGSetDisplayTransferByFormula(CGDirectDisplayID display, CGGammaValue redMin, CGGammaValue redMax,
                                      CGGammaValue redGamma, CGGammaValue greenMin, CGGammaValue greenMax,
                                      CGGammaValue greenGamma, CGGammaValue blueMin, CGGammaValue blueMax,
                                      CGGammaValue blueGamma);
CGError CGGetDisplayTransferByFormula(CGDirectDisplayID display, CGGammaValue *redMin, CGGammaValue *redMax,
                                      CGGammaValue *redGamma, CGGammaValue *greenMin, CGGammaValue *greenMax,
                                      CGGammaValue *greenGamma, CGGammaValue *blueMin, CGGammaValue *blueMax,
                                      CGGammaValue *blueGamma);
CGError CGSetDisplayTransferByTable(CGDirectDisplayID display, uint32_t tableSize, const CGGammaValue *redTable,
                                    const CGGammaValue *greenTable, const CGGammaValue *blueTable);
CGError CGGetDisplayTransferByTable(CGDirectDisplayID display, uint32_t capacity, CGGammaValue *redTable,
                                    CGGammaValue *greenTable, CGGammaValue *blueTable, uint32_t *sampleCount);
CGError CGSetDisplayTransferByByteTable(CGDirectDisplayID display, uint32_t tableSize, const uint8_t *redTable,
                                        const uint8_t *greenTable, const uint8_t *blueTable);
void CGDisplayRestoreColorSyncSettings(void);
void CGDisplayForceToGray(boolean_t forceToGray);
void CGDisplaySetInvertedPolarity(boolean_t invertedPolarity);

/* display configuration (CGDisplayConfiguration.h): a configuration can be
 * begun and cancelled; completing one that moves or mirrors a display is
 * refused, as Ferry's compositor arranges its outputs itself */
typedef uint32_t CGConfigureOption;
enum { kCGConfigureForAppOnly = 0, kCGConfigureForSession = 1, kCGConfigurePermanently = 2 };
CGError CGBeginDisplayConfiguration(CGDisplayConfigRef *config);
CGError CGConfigureDisplayOrigin(CGDisplayConfigRef config, CGDirectDisplayID display, int32_t x, int32_t y);
CGError CGConfigureDisplayMirrorOfDisplay(CGDisplayConfigRef config, CGDirectDisplayID display, CGDirectDisplayID master);
CGError CGConfigureDisplayWithDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display, CGDisplayModeRef mode,
                                          CFDictionaryRef options);
CGError CGConfigureDisplayStereoOperation(CGDisplayConfigRef config, CGDirectDisplayID display, boolean_t stereo,
                                          boolean_t forceBlueLine);
CGError CGCancelDisplayConfiguration(CGDisplayConfigRef config);
CGError CGCompleteDisplayConfiguration(CGDisplayConfigRef config, CGConfigureOption option);
void CGRestorePermanentDisplayConfiguration(void);
/* the display's IOKit framebuffer: none, as no IOKit driver drives it */
io_service_t CGDisplayIOServicePort(CGDirectDisplayID display);
__FERRY_END
#endif
