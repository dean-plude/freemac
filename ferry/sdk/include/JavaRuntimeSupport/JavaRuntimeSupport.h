/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * JavaRuntimeSupport (freemac 1.NEXT): the private framework a Mac's Java
 * runtime draws its Aqua look with (JRSUI) and sets its text rendering with
 * (JRSFont). Apple publishes no header for it; these declarations follow
 * how OpenJDK's own sources (libosxui's JRSUIController.m and
 * JRSUIConstantSync.m, libawt_lwawt's font code) call it, and the numbers
 * are the ones OpenJDK's apple.laf.JRSUIConstants gives. Ferry's copy lives
 * in AppKit's file (appkit/JavaRuntimeSupport.m). */
#ifndef FERRY_JAVARUNTIMESUPPORT_H
#define FERRY_JAVARUNTIMESUPPORT_H
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct __JRSUIRenderer *JRSUIRendererRef;
typedef struct __JRSUIControl *JRSUIControlRef;

/* the keys of JRSUIGetKey */
enum {
    kJRSUI_Key_widget = 1, kJRSUI_Key_state, kJRSUI_Key_size, kJRSUI_Key_direction, kJRSUI_Key_orientation,
    kJRSUI_Key_verticalAlignment, kJRSUI_Key_horizontalAlignment, kJRSUI_Key_position, kJRSUI_Key_pressedPart,
    kJRSUI_Key_variant, kJRSUI_Key_windowType, kJRSUI_Key_focused, kJRSUI_Key_indicatorOnly,
    kJRSUI_Key_noIndicator, kJRSUI_Key_nothingToScroll, kJRSUI_Key_arrowsOnly, kJRSUI_Key_frameOnly,
    kJRSUI_Key_segmentTrailingSeparator, kJRSUI_Key_maximumValue, kJRSUI_Key_value,
    kJRSUI_Key_animationStartTime, kJRSUI_Key_animationTime, kJRSUI_Key_animationFrame,
    kJRSUI_Key_thumbProportion, kJRSUI_Key_thumbStart, kJRSUI_Key_windowFrameDrawClipped,
    kJRSUI_Key_windowFrameDrawTitleSeparator, kJRSUI_Key_windowTitleBarHeight,
    kJRSUI_Key_segmentLeadingSeparator,
};

/* widgets, in apple.laf.JRSUIConstants.Widget's order */
enum {
    kJRSUI_Widget_background = 1, kJRSUI_Widget_buttonBevel, kJRSUI_Widget_buttonBevelInset,
    kJRSUI_Widget_buttonBevelRound, kJRSUI_Widget_buttonCheckBox, kJRSUI_Widget_buttonComboBox,
    kJRSUI_Widget_buttonComboBoxInset, kJRSUI_Widget_buttonDisclosure, kJRSUI_Widget_buttonListHeader,
    kJRSUI_Widget_buttonLittleArrows, kJRSUI_Widget_buttonPopDown, kJRSUI_Widget_buttonPopDownInset,
    kJRSUI_Widget_buttonPopDownSquare, kJRSUI_Widget_buttonPopUp, kJRSUI_Widget_buttonPopUpInset,
    kJRSUI_Widget_buttonPopUpSquare, kJRSUI_Widget_buttonPush, kJRSUI_Widget_buttonPushScope,
    kJRSUI_Widget_buttonPushScope2, kJRSUI_Widget_buttonPushTextured, kJRSUI_Widget_buttonPushInset,
    kJRSUI_Widget_buttonPushInset2, kJRSUI_Widget_buttonRadio, kJRSUI_Widget_buttonRound,
    kJRSUI_Widget_buttonRoundHelp, kJRSUI_Widget_buttonRoundInset, kJRSUI_Widget_buttonRoundInset2,
    kJRSUI_Widget_buttonSearchFieldCancel, kJRSUI_Widget_buttonSearchFieldFind, kJRSUI_Widget_buttonSegmented,
    kJRSUI_Widget_buttonSegmentedInset, kJRSUI_Widget_buttonSegmentedInset2, kJRSUI_Widget_buttonSegmentedSCurve,
    kJRSUI_Widget_buttonSegmentedTextured, kJRSUI_Widget_buttonSegmentedToolbar, kJRSUI_Widget_dial,
    kJRSUI_Widget_disclosureTriangle, kJRSUI_Widget_dividerGrabber, kJRSUI_Widget_dividerSeparatorBar,
    kJRSUI_Widget_dividerSplitter, kJRSUI_Widget_focus, kJRSUI_Widget_frameGroupBox,
    kJRSUI_Widget_frameGroupBoxSecondary, kJRSUI_Widget_frameListBox, kJRSUI_Widget_framePlacard,
    kJRSUI_Widget_frameTextField, kJRSUI_Widget_frameTextFieldRound, kJRSUI_Widget_frameWell,
    kJRSUI_Widget_growBox, kJRSUI_Widget_growBoxTextured, kJRSUI_Widget_gradient, kJRSUI_Widget_menu,
    kJRSUI_Widget_menuItem, kJRSUI_Widget_menuBar, kJRSUI_Widget_menuTitle, kJRSUI_Widget_progressBar,
    kJRSUI_Widget_progressIndeterminateBar, kJRSUI_Widget_progressRelevance, kJRSUI_Widget_progressSpinner,
    kJRSUI_Widget_scrollBar, kJRSUI_Widget_scrollColumnSizer, kJRSUI_Widget_slider, kJRSUI_Widget_sliderThumb,
    kJRSUI_Widget_synchronization, kJRSUI_Widget_tab, kJRSUI_Widget_titleBarCloseBox,
    kJRSUI_Widget_titleBarCollapseBox, kJRSUI_Widget_titleBarZoomBox, kJRSUI_Widget_titleBarToolbarButton,
    kJRSUI_Widget_toolbarItemWell, kJRSUI_Widget_windowFrame,
};

enum { kJRSUI_State_active = 1, kJRSUI_State_inactive, kJRSUI_State_disabled, kJRSUI_State_pressed,
       kJRSUI_State_pulsed, kJRSUI_State_rollover, kJRSUI_State_drag };
enum { kJRSUI_Size_mini = 1, kJRSUI_Size_small, kJRSUI_Size_regular, kJRSUI_Size_large };
enum { kJRSUI_Direction_none = 1, kJRSUI_Direction_up, kJRSUI_Direction_down, kJRSUI_Direction_left,
       kJRSUI_Direction_right, kJRSUI_Direction_north, kJRSUI_Direction_south, kJRSUI_Direction_east,
       kJRSUI_Direction_west };
enum { kJRSUI_Orientation_horizontal = 1, kJRSUI_Orientation_vertical };
enum { kJRSUI_AlignmentHorizontal_left = 1, kJRSUI_AlignmentHorizontal_center, kJRSUI_AlignmentHorizontal_right };
enum { kJRSUI_AlignmentVertical_top = 1, kJRSUI_AlignmentVertical_center, kJRSUI_AlignmentVertical_bottom };
enum { kJRSUI_SegmentPosition_first = 1, kJRSUI_SegmentPosition_middle, kJRSUI_SegmentPosition_last,
       kJRSUI_SegmentPosition_only };
enum { kJRSUI_ScrollBarPart_none = 1, kJRSUI_ScrollBarPart_thumb, kJRSUI_ScrollBarPart_arrowMin,
       kJRSUI_ScrollBarPart_arrowMax, kJRSUI_ScrollBarPart_arrowMaxInside, kJRSUI_ScrollBarPart_arrowMinInside,
       kJRSUI_ScrollBarPart_trackMin, kJRSUI_ScrollBarPart_trackMax };
enum { kJRSUI_Variant_menuGlyph = 1, kJRSUI_Variant_menuPopup, kJRSUI_Variant_menuPulldown,
       kJRSUI_Variant_menuHierarchical, kJRSUI_Variant_gradientListBackgroundEven,
       kJRSUI_Variant_gradientListBackgroundOdd, kJRSUI_Variant_gradientSideBar,
       kJRSUI_Variant_gradientSideBarSelection, kJRSUI_Variant_gradientSideBarFocusedSelection };
enum { kJRSUI_WindowType_document = 1, kJRSUI_WindowType_utility, kJRSUI_WindowType_titlelessUtility };

/* what JRSUIControlGetHitPart answers: nothing, the control, or a part of a scroll bar */
enum { kJRSUI_Hit_unknown = -1, kJRSUI_Hit_none = 0, kJRSUI_Hit_hit = 1, kJRSUI_ScrollBarHit_thumb = 2,
       kJRSUI_ScrollBarHit_trackMin, kJRSUI_ScrollBarHit_trackMax, kJRSUI_ScrollBarHit_arrowMin,
       kJRSUI_ScrollBarHit_arrowMax, kJRSUI_ScrollBarHit_arrowMaxInside, kJRSUI_ScrollBarHit_arrowMinInside };

CFTypeRef JRSUIGetKey(int key);
JRSUIRendererRef JRSUIRendererCreate(void);
void JRSUIRendererRelease(JRSUIRendererRef renderer);

JRSUIControlRef JRSUIControlCreate(Boolean flipped);
void JRSUIControlRelease(JRSUIControlRef control);
void JRSUIControlSetWidget(JRSUIControlRef control, long value);
void JRSUIControlSetState(JRSUIControlRef control, long value);
void JRSUIControlSetSize(JRSUIControlRef control, long value);
void JRSUIControlSetDirection(JRSUIControlRef control, long value);
void JRSUIControlSetOrientation(JRSUIControlRef control, long value);
void JRSUIControlSetAlignmentVertical(JRSUIControlRef control, long value);
void JRSUIControlSetAlignmentHorizontal(JRSUIControlRef control, long value);
void JRSUIControlSetSegmentPosition(JRSUIControlRef control, long value);
void JRSUIControlSetScrollBarPart(JRSUIControlRef control, long value);
void JRSUIControlSetVariant(JRSUIControlRef control, long value);
void JRSUIControlSetWindowType(JRSUIControlRef control, long value);
void JRSUIControlSetShowArrows(JRSUIControlRef control, long value);
void JRSUIControlSetAnimating(JRSUIControlRef control, Boolean animating);
void JRSUIControlSetValueByKey(JRSUIControlRef control, CFTypeRef key, CFTypeRef value);

void JRSUIControlDraw(JRSUIRendererRef renderer, JRSUIControlRef control, CGContextRef context, CGRect bounds);
int JRSUIControlGetHitPart(JRSUIRendererRef renderer, JRSUIControlRef control, CGRect bounds, CGPoint point);
Boolean JRSUIControlShouldScrollToClick(void);
CGRect JRSUIControlGetScrollBarPartBounds(JRSUIControlRef control, CGRect frame, int part);
CGFloat JRSUIControlGetScrollBarOffsetFor(JRSUIControlRef control, CGRect frame, CGFloat offset,
                                          CGFloat visibleAmount, CGFloat extent);

/* Text: a style is antialiased or not and measures in fractions or in
 * whole pixels, as Java's rendering hints ask. */
typedef uint32_t JRSFontRenderingStyle;
JRSFontRenderingStyle JRSFontGetRenderingStyleForHints(int fractionalMetricsHint, int antialiasHint);
Boolean JRSFontStyleUsesFractionalMetrics(JRSFontRenderingStyle style);
JRSFontRenderingStyle JRSFontAlignStyleForFractionalMeasurement(JRSFontRenderingStyle style);
void JRSFontSetRenderingStyleOnContext(CGContextRef context, JRSFontRenderingStyle style);
CGRect JRSFontGetBoundingBoxesForGlyphsAndStyle(CTFontRef font, const CGAffineTransform *tx,
                                              JRSFontRenderingStyle style, const CGGlyph glyphs[], size_t count,
                                              CGRect bboxes[]);
CTFontRef JRSFontCreateFallbackFontForCharacters(CTFontRef font, const UniChar *characters, CFIndex length);

#ifdef __cplusplus
}
#endif
#endif

#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface NSMenu (JavaRuntimeSupport)
+ (NSMenu *)javaMenuWithTitle:(NSString *)title;
- (BOOL)isJavaMenu;
- (void)setJavaMenuDelegate:(id)delegate;
- (id)javaMenuDelegate;
@end
@interface NSEvent (JavaRuntimeSupport)
- (BOOL)willBeHandledByComplexInputMethod;
@end
#endif
