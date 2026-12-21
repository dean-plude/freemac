/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: NSWindow and NSPanel. Each window draws its views into a
 * backing image of its own, with Core Graphics; when there is a display,
 * the window is also a GTK toplevel holding one drawing area, which shows
 * that image and turns GTK's input into NSEvents. The compositor decorates
 * the window, so a window's frame is its content rectangle. Wayland doesn't
 * let a program place its own windows, so there a window's position on
 * screen is only what the program last set; under X11 (since freemac
 * 1.229) the window is put where its frame says, and a move the user makes
 * comes back into the frame. A sheet is drawn inside its window, by a
 * view over the window's own (ASheetHost), and gets its events from it; one
 * too big for its window gets a GTK window of its own instead, modal for
 * its window's. The sheet calls are written from Apple's public NSWindow
 * documentation; no Apple code was used. */
#import "AInternal.h"
#import <objc/runtime.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>

NSNotificationName const NSWindowWillCloseNotification = @"NSWindowWillCloseNotification";
NSNotificationName const NSWindowDidResizeNotification = @"NSWindowDidResizeNotification";
NSNotificationName const NSWindowDidChangeBackingPropertiesNotification = @"NSWindowDidChangeBackingPropertiesNotification";
NSString *const NSBackingPropertyOldScaleFactorKey = @"NSBackingPropertyOldScaleFactorKey";
NSString *const NSBackingPropertyOldColorSpaceKey = @"NSBackingPropertyOldColorSpaceKey";
NSNotificationName const NSWindowDidMoveNotification = @"NSWindowDidMoveNotification";
/* a move the user starts by the title bar, heard before it happens (freemac
 * 1.333; JUCE watches it) */
NSNotificationName const NSWindowWillMoveNotification = @"NSWindowWillMoveNotification";
NSNotificationName const NSWindowDidBecomeKeyNotification = @"NSWindowDidBecomeKeyNotification";
NSNotificationName const NSWindowDidResignKeyNotification = @"NSWindowDidResignKeyNotification";
NSNotificationName const NSWindowDidBecomeMainNotification = @"NSWindowDidBecomeMainNotification";
NSNotificationName const NSWindowDidResignMainNotification = @"NSWindowDidResignMainNotification";
NSNotificationName const NSWindowDidMiniaturizeNotification = @"NSWindowDidMiniaturizeNotification";
NSNotificationName const NSWindowDidDeminiaturizeNotification = @"NSWindowDidDeminiaturizeNotification";
NSNotificationName const NSWindowDidChangeOcclusionStateNotification = @"NSWindowDidChangeOcclusionStateNotification";
NSNotificationName const NSWindowWillBeginSheetNotification = @"NSWindowWillBeginSheetNotification";
NSNotificationName const NSWindowDidEndSheetNotification = @"NSWindowDidEndSheetNotification";
NSNotificationName const NSWindowDidUpdateNotification = @"NSWindowDidUpdateNotification";
/* a window coming onto the screen or leaving it, which Tk watches to know
 * when its windows are mapped (freemac 1.NEXT) */
NSNotificationName const NSWindowWillOrderOnScreenNotification = @"NSWindowWillOrderOnScreenNotification";
NSNotificationName const NSWindowDidOrderOnScreenNotification = @"NSWindowDidOrderOnScreenNotification";
NSNotificationName const NSWindowWillOrderOffScreenNotification = @"NSWindowWillOrderOffScreenNotification";
NSNotificationName const NSWindowDidOrderOffScreenNotification = @"NSWindowDidOrderOffScreenNotification";

static NSMutableArray *all_windows;
static NSInteger next_number = 1;
static NSWindow *key_window, *main_window;

NSArray *AAllWindows(void) { return all_windows ?: @[]; }
/* each window brought to the front takes the next number, so the windows
 * can be listed front to back (freemac 1.333) */
static NSUInteger front_serial;

/* The base view a window's content view sits in is the window itself; this
 * view fills the window with its background colour under the content. */
@implementation NSWindow {
    CGFloat _contentBorder[4];
    NSRect _frame;
    NSWindowStyleMask _style;
    NSString *_title;
    NSString *_miniwindowTitle;
    NSImage *_miniwindowImage;
    NSView *_contentView;
    NSView *_frameView;               /* AMakeWindowFrameView, made when asked */
    id _delegate;
    NSInteger _number;
    BOOL _visible, _released, _acceptsMoved, _needsDisplay, _miniaturized, _zoomed, _closing, _opaque, _shadow, _seeThrough;
    BOOL _closed;   /* closed and kept: shown again, it opens again, as on a Mac */
    BOOL _autoKeyLoop, _movable, _transparentTitle;
    NSInteger _titleVisibility;
    NSColor *_background;
    NSResponder *_first;              /* not retained */
    NSView *_initialFirst;            /* not retained */
    NSSize _minSize, _maxSize;
    NSRect _unzoomedFrame;            /* where zoom: puts it back */
    NSRect _mouseConfinement;         /* kept, not enforced */
    NSWindowLevel _level;
    NSUInteger _frontSerial;          /* when it last came to the front */
    CGFloat _alpha;
    NSString *_autosaveName;
    NSWindowController *_windowController;      /* not retained */
    NSViewController *_contentViewController;
    BOOL _edited;
    NSView *_mouseView[3];            /* retained while a button is down */
    NSEvent *_current;
    /* drawing and GTK */
    cairo_surface_t *_backing;
    CGContextRef _ctx;
    CGFloat _scale;
    int _backingW, _backingH;
    GtkWidget *_gtk, *_area;
    NSSize _gtkWanted;                /* a size asked of GTK and not yet given */
    int _gtkWantedTries;
    int _gtkMoveX, _gtkMoveY, _gtkMovesPending; /* a place asked of X11 and not yet seen */
    NSMutableSet *_keysDown;
    NSInteger _lastButton, _clicks;
    NSTimeInterval _lastClickTime;
    NSPoint _lastClickPoint;
    NSArray *_draggedTypes;
    BOOL _dropsWanted, _dropsOn;
    /* the toolbar (NSToolbar.m) and its strip, and an open menu (NSPopUpButton.m) */
    NSToolbar *_toolbar;
    NSView *_toolbarView, *_overlay;
    CGFloat _toolbarHeight;
    BOOL _frameUnsettled; /* a titled window not yet given a frame (see setFrame:display:) */
    BOOL _savedFrame; /* its frame, toolbar and all, came from the defaults while it was off screen */
    NSWindowToolbarStyle _toolbarStyle;
    /* sheets: the one shown and those waiting their turn; as a sheet, its
     * window (not retained), its handler and whether it is drawn there */
    NSWindow *_sheet, *_sheetParent;
    NSMutableArray *_pendingSheets;
    void (^_sheetHandler)(NSModalResponse);
    NSView *_sheetHost;
    BOOL _hostedSheet, _endingSheet, _legacySheet;
    NSURL *_representedURL;
    NSUndoManager *_undo;
    /* child windows (retained) and the parent (not retained), and the
     * behaviours that are kept and partly acted on (freemac 1.219) */
    NSMutableArray *_children;
    NSWindow *_parent;
    BOOL _hiddenWithParent, _ignoresMouse, _hidesOnDeactivate, _hiddenByDeactivate, _excludedFromMenu, _oneShot;
    NSWindowCollectionBehavior _collection;
    NSWindowAnimationBehavior _animation;
    NSInteger _flushDisabled;
}

/* Whether the window is held at its minimum size: any but a borderless one
 * that cannot be resized, which is how GTK makes its pop-ups. */
static BOOL keeps_min_size(NSWindow *w)
{
    return (w->_style & (NSWindowStyleMaskTitled | NSWindowStyleMaskResizable)) != 0;
}

/* Drag and drop (NSDragging.m): the window's own types, whose drops go to
 * its delegate, and the GTK drop target, set up once anything in the
 * window takes drops. */
/* Backing coordinates: points times the scale, the window's pixels. */
- (NSRect)convertRectToBacking:(NSRect)r
{
    CGFloat s = [self backingScaleFactor];
    return NSMakeRect(r.origin.x * s, r.origin.y * s, r.size.width * s, r.size.height * s);
}
- (NSRect)convertRectFromBacking:(NSRect)r
{
    CGFloat s = [self backingScaleFactor];
    return NSMakeRect(r.origin.x / s, r.origin.y / s, r.size.width / s, r.size.height / s);
}
- (NSPoint)convertPointToBacking:(NSPoint)p
{
    CGFloat s = [self backingScaleFactor];
    return NSMakePoint(p.x * s, p.y * s);
}
- (NSPoint)convertPointFromBacking:(NSPoint)p
{
    CGFloat s = [self backingScaleFactor];
    return NSMakePoint(p.x / s, p.y / s);
}
/* Out to whole pixels (or in, or to the nearest, as the options say). */
- (NSRect)backingAlignedRect:(NSRect)r options:(NSAlignmentOptions)options
{
    NSRect b = [self convertRectToBacking:r];
    CGFloat x0 = NSMinX(b), y0 = NSMinY(b), x1 = NSMaxX(b), y1 = NSMaxY(b);
    x0 = options & NSAlignMinXInward ? ceil(x0) : options & NSAlignMinXNearest ? round(x0) : floor(x0);
    y0 = options & NSAlignMinYInward ? ceil(y0) : options & NSAlignMinYNearest ? round(y0) : floor(y0);
    x1 = options & NSAlignMaxXInward ? floor(x1) : options & NSAlignMaxXNearest ? round(x1) : ceil(x1);
    y1 = options & NSAlignMaxYInward ? floor(y1) : options & NSAlignMaxYNearest ? round(y1) : ceil(y1);
    return [self convertRectFromBacking:NSMakeRect(x0, y0, x1 - x0, y1 - y0)];
}

- (void)registerForDraggedTypes:(NSArray *)types
{
    id wasDraggedTypes = _draggedTypes;
    _draggedTypes = [types copy];
    [wasDraggedTypes release];
    [self _enableDrops];
}
- (void)unregisterDraggedTypes
{
    [_draggedTypes release];
    _draggedTypes = nil;
}
- (NSArray *)_registeredDraggedTypes { return _draggedTypes ?: @[]; }
- (void)_enableDrops
{
    _dropsWanted = YES;
    if (_area && !_dropsOn) {
        _dropsOn = YES;
        ADragAttach(self, _area);
    }
}

+ (NSRect)frameRectForContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style { return rect; }
+ (NSRect)contentRectForFrameRect:(NSRect)rect styleMask:(NSWindowStyleMask)style { return rect; }
/* A window's own answers count its toolbar's strip, which is inside the
 * frame and above the content. */
- (NSRect)frameRectForContentRect:(NSRect)rect
{
    rect.size.height += _toolbarHeight;
    return rect;
}
- (NSRect)contentRectForFrameRect:(NSRect)rect
{
    rect.size.height = fmax(rect.size.height - _toolbarHeight, 0);
    return rect;
}

- (instancetype)init
{
    return [self initWithContentRect:NSMakeRect(0, 0, 480, 270) styleMask:NSWindowStyleMaskTitled
                             backing:NSBackingStoreBuffered defer:YES];
}

- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style
                            backing:(NSBackingStoreType)backing defer:(BOOL)defer
{
    if (!(self = [super init]))
        return nil;
    _frame = rect;
    _style = style;
    _frameUnsettled = (style & NSWindowStyleMaskTitled) != 0;
    _title = @"";
    _number = next_number++;
    _released = ![self isKindOfClass:[NSPanel class]];
    _opaque = _shadow = _autoKeyLoop = YES;
    _alpha = 1;
    _hidesOnDeactivate = [self isKindOfClass:[NSPanel class]];   /* as on a Mac */
    _minSize = NSMakeSize(1, 1);
    _maxSize = NSMakeSize(3.40282347e+38, 3.40282347e+38);   /* FLT_MAX, as on a Mac */
    _keysDown = [[NSMutableSet alloc] init];
    if (!all_windows)
        all_windows = [[NSMutableArray alloc] init];
    [all_windows addObject:self];
    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, rect.size.width, rect.size.height)];
    [self setContentView:content];
    [content release];
    AGTKWindowMade(self);
    return self;
}

- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style
                            backing:(NSBackingStoreType)backing defer:(BOOL)defer screen:(NSScreen *)screen
{
    return [self initWithContentRect:rect styleMask:style backing:backing defer:defer];
}

- (void)_destroyGtk
{
    if (_gtk) {
        GtkWidget *w = _gtk;
        _gtk = _area = NULL;
        _dropsOn = NO;
        gtk_widget_destroy(w);
    }
}

- (void)dealloc
{
    /* work queued on this window from its own teardown must not outlive it */
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self _destroyGtk];
    [_draggedTypes release];
    /* The content view is no longer the window's before it is told it is
     * leaving: its superview, the frame view, was being asked for (and its
     * frame) from there after it was freed, and tracking work queued on this
     * window, which outlived it (freemac 1.NEXT, DBeaver closing a popup). */
    NSView *content = _contentView;
    _contentView = nil;
    [content _setWindow:nil];
    [content setNextResponder:nil];
    [content release];
    AWindowFrameViewDetach(_frameView);
    [_frameView release];
    _frameView = nil;
    [_overlay _setWindow:nil];
    [_overlay release];
    [_toolbar _setWindow:nil];
    [_toolbar release];
    [_toolbarView _setWindow:nil];
    [_toolbarView release];
    [_title release];
    [_miniwindowTitle release];
    [_miniwindowImage release];
    [_background release];
    [_autosaveName release];
    [_sheet release];
    [_pendingSheets release];
    [_sheetHandler release];
    [_sheetHost _setWindow:nil];
    [_sheetHost release];
    [_representedURL release];
    [_undo release];
    [_keysDown release];
    for (int i = 0; i < 3; i++)
        [_mouseView[i] release];
    CGContextRelease(_ctx);
    if (_backing)
        cairo_surface_destroy(_backing);
    if (key_window == self)
        key_window = nil;
    if (main_window == self)
        main_window = nil;
    [super dealloc];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@: %p> windowNumber=%ld title=%@", [self class], self, (long)_number, _title];
}

/* ---- properties ------------------------------------------------------------------ */

- (NSString *)title { return _title; }
/* the title under the window's picture in the Dock while it's minimized:
 * the window's title unless set (Apple's NSWindow reference) */
- (NSString *)miniwindowTitle { return _miniwindowTitle ?: _title; }
- (void)setMiniwindowTitle:(NSString *)title
{
    NSString *old = _miniwindowTitle;
    _miniwindowTitle = [title copy];
    [old release];
}
/* the picture the Dock shows for the window while it's minimized: kept,
 * as there is no Dock picture of a window here (freemac 1.NEXT: Java) */
- (NSImage *)miniwindowImage { return _miniwindowImage; }
- (void)setMiniwindowImage:(NSImage *)image
{
    [image retain];
    [_miniwindowImage release];
    _miniwindowImage = image;
}
/* The thick bottom or top border of textured windows: kept, but drawn as
 * part of the window's ordinary background. */
- (void)setContentBorderThickness:(CGFloat)thickness forEdge:(NSRectEdge)edge
{
    if (edge < 4)
        _contentBorder[edge] = thickness;
}
- (CGFloat)contentBorderThicknessForEdge:(NSRectEdge)edge { return edge < 4 ? _contentBorder[edge] : 0; }
- (void)setAutorecalculatesContentBorderThickness:(BOOL)flag forEdge:(NSRectEdge)edge {}
- (BOOL)autorecalculatesContentBorderThicknessForEdge:(NSRectEdge)edge { return YES; }
/* What the title bar shows: an edited document's title says so, as a
 * Mac's title bar does. */
/* A Mac shows a subtitle (macOS 11) under the title in the title bar; the
 * desktop's title bar has one line, so it follows the title there. */
/* A window's identifier (NSUserInterfaceItemIdentification), which a
 * storyboard sets and an app restores its windows by (freemac 1.278). */
static char identifier_key;
- (NSUserInterfaceItemIdentifier)identifier { return objc_getAssociatedObject(self, &identifier_key); }
- (void)setIdentifier:(NSUserInterfaceItemIdentifier)identifier
{
    objc_setAssociatedObject(self, &identifier_key, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static char subtitle_key;
- (NSString *)subtitle { return objc_getAssociatedObject(self, &subtitle_key) ?: @""; }
- (void)setSubtitle:(NSString *)subtitle
{
    objc_setAssociatedObject(self, &subtitle_key, [subtitle length] ? subtitle : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (_gtk)
        gtk_window_set_title(_gtk, [[self _systemTitle] UTF8String]);
}
- (NSString *)_shownTitle
{
    NSString *t = _edited ? [_title stringByAppendingString:@" — Edited"] : _title;
    NSString *sub = objc_getAssociatedObject(self, &subtitle_key);
    return sub ? [NSString stringWithFormat:@"%@ · %@", t, sub] : t;
}
/* The title the window system gets. A window with a title bar and no
 * title of its own goes by the app's name there: a Mac lists such a window
 * under its app, and a desktop's window list would call it "Unnamed
 * Window" (Krita's and LibreOffice's start windows; freemac 1.445). */
- (NSString *)_systemTitle
{
    NSString *t = [self _shownTitle];
    if ([t length] || !(_style & NSWindowStyleMaskTitled) || _sheetParent)
        return t;
    NSBundle *main = [NSBundle mainBundle];
    return [main objectForInfoDictionaryKey:@"CFBundleDisplayName"] ?: [main objectForInfoDictionaryKey:@"CFBundleName"]
        ?: [[NSProcessInfo processInfo] processName] ?: t;
}
- (void)setTitle:(NSString *)title
{
    NSString *old = _title;   /* (copied before the old one goes: they may be the same string) */
    _title = [title ?: @"" copy];
    [old release];
    if (_gtk)
        gtk_window_set_title(_gtk, [[self _systemTitle] UTF8String]);
}
- (void)setTitleWithRepresentedFilename:(NSString *)path
{
    [self setRepresentedFilename:path];
    [self setTitle:[path lastPathComponent]];
}
- (NSURL *)representedURL { return _representedURL; }
- (void)setRepresentedURL:(NSURL *)url
{
    [_representedURL autorelease];
    _representedURL = [url copy];
}
- (NSString *)representedFilename { return [_representedURL isFileURL] ? [_representedURL path] : @""; }
- (void)setRepresentedFilename:(NSString *)path
{
    [self setRepresentedURL:[path length] ? [NSURL fileURLWithPath:path] : nil];
}
- (NSView *)contentView { return _contentView; }
- (NSView *)_frameView
{
    if (!_frameView)
        _frameView = AMakeWindowFrameView(self);
    NSRect f = {NSZeroPoint, _frame.size};
    if (!NSEqualRects([_frameView frame], f))
        [_frameView setFrame:f];
    return _frameView;
}
/* The controller whose view fills the window, told as the window shows
 * and hides: the content view controller, or the controller of a view
 * set as the content view. */
- (NSViewController *)_appearanceController
{
    return _contentViewController ?: [_contentView _viewController];
}

/* As on a Mac, a view controller's view that goes into a window on screen
 * is told it appears, and the one it replaces that it disappears:
 * MASPreferences fills a settings pane's lists in viewWillAppear, counting
 * on setContentView: to call it, and MacDown's theme list and font field
 * stayed empty before freemac 1.348. */
- (void)setContentView:(NSView *)view
{
    if (view == _contentView)
        return;
    NSViewController *gone = _visible ? [self _appearanceController] : nil;
    NSViewController *come = _visible ? (_contentViewController ?: [view _viewController]) : nil;
    if (gone == come)
        gone = come = nil;
    [gone _noteDisappear:NO];
    [come _noteAppear:NO];
    [self _replaceContentView:view];
    [gone _noteDisappear:YES];
    [come _noteAppear:YES];
}
- (void)_replaceContentView:(NSView *)view
{
    [view retain];
    [view removeFromSuperview];
    /* The typing in the view that goes ends with it, as when a view leaves
     * its superview: MacPass's lock swaps the content view out from under a
     * field being typed in, and the field went on looking typed in, keys went
     * elsewhere (freemac 1.364). */
    if ([_first isKindOfClass:[NSView class]] && _contentView &&
        ((NSView *)_first == _contentView || [(NSView *)_first isDescendantOf:_contentView]) &&
        ![self makeFirstResponder:nil])
        _first = nil;   /* it would not let go, but it is leaving the window */
    [_contentView _setWindow:nil];
    [_contentView setNextResponder:nil];
    [_contentView release];
    _contentView = view;
    [_contentView setFrame:NSMakeRect(0, 0, _frame.size.width, fmax(_frame.size.height - _toolbarHeight, 0))];
    [_contentView setNextResponder:self];
    [_contentView _setWindow:self];
    [self _noteNeedsDisplay];
}
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)delegate { _delegate = delegate; }
- (NSRect)frame { return _frame; }
- (NSSize)_contentSize { return _frame.size; }
- (NSWindowStyleMask)styleMask { return _style; }
- (void)setStyleMask:(NSWindowStyleMask)style
{
    BOOL wasResizable = (_style & NSWindowStyleMaskResizable) != 0;
    _style = style;
    if (_gtk) {
        BOOL resizable = (style & NSWindowStyleMaskResizable) != 0;
        /* GTK holds a window that can't be resized to its default size and
         * its drawing area's size request, as made (above), so a window
         * that stops being resizable is held to the frame it has now, not
         * to one it had before: OpenBoard's board, made 1695 points wide
         * and then set to the screen, went back to 1695 wide when it
         * stopped being resizable and a menu opened (freemac 1.393). One
         * that becomes resizable may shrink to its minimum again. */
        if (_area && resizable != wasResizable) {
            if (resizable) {
                gtk_widget_set_size_request(_area, (int)fmax(_minSize.width, 1), (int)fmax(_minSize.height, 1));
            } else {
                gtk_widget_set_size_request(_area, (int)_frame.size.width, (int)_frame.size.height);
                gtk_window_set_default_size(_gtk, (int)_frame.size.width, (int)_frame.size.height);
            }
        }
        gtk_window_set_resizable(_gtk, resizable);
        gtk_window_set_decorated(_gtk, (style & NSWindowStyleMaskTitled) != 0);    /* a non-activating panel too has none (1.299) */
    }
}
- (NSInteger)windowNumber { return _number; }
- (BOOL)isVisible { return _visible; }
/* visible while ordered in and not minimized (freemac 1.232) */
/* A Mac's window server also sets bit 13 in every window's occlusion state,
 * on screen or not, and apps compare the whole value: Stats opens a panel
 * when its window's is exactly 8192, not visible (freemac 1.271) */
- (NSWindowOcclusionState)occlusionState
{
    return (1UL << 13) | (_visible && !_miniaturized ? NSWindowOcclusionStateVisible : 0);
}
/* A Mac's window server works occlusion out after the window is on screen,
 * so the window's notice comes on a later turn of the run loop, not while
 * the window is being ordered in: UTM's VM window controller reads views in
 * windowDidChangeOcclusionState: that are set only after its nib is loaded
 * (freemac 1.310). Several changes in one turn make one notice. A window
 * closed before then sends none: its delegate may be gone by that turn
 * (Ghostty's window controller is, after the shell exits; freemac 1.368). */
- (void)_postOcclusion
{
    if (_closed)
        return;
    [self _post:NSWindowDidChangeOcclusionStateNotification selector:@selector(windowDidChangeOcclusionState:)];
}
- (void)_occlusionChanged
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_postOcclusion) object:nil];
    [self performSelector:@selector(_postOcclusion) withObject:nil afterDelay:0
                  inModes:@[NSRunLoopCommonModes]];
    /* and the app's, when that changes with it */
    static NSUInteger app_state;
    NSUInteger now = [NSApp occlusionState];
    if (now != app_state) {
        app_state = now;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationDidChangeOcclusionStateNotification
                                                            object:NSApp];
    }
}
- (BOOL)isKeyWindow { return key_window == self; }
- (BOOL)isMainWindow { return main_window == self; }
- (BOOL)isMiniaturized { return _miniaturized; }
- (BOOL)isZoomed { return _zoomed; }
- (BOOL)canBecomeKeyWindow
{
    return (_style & NSWindowStyleMaskTitled) || [self isKindOfClass:[NSPanel class]] || _sheetParent;
}
- (BOOL)canBecomeMainWindow
{
    return [self canBecomeKeyWindow] && ![self isKindOfClass:[NSPanel class]] && !_sheetParent;
}
- (BOOL)isReleasedWhenClosed { return _released; }
- (void)setReleasedWhenClosed:(BOOL)flag { _released = flag; }
/* A view draws its controls light on dark in a HUD panel, and wherever its
 * appearance is a dark one: the app's, its window's or one it or a view
 * around it chose, as HandBrake's picture controls do (freemac 1.410) */
BOOL AViewIsDark(NSView *view)
{
    NSWindow *w = [view window];
    if (w && ([w styleMask] & NSWindowStyleMaskHUDWindow) != 0)
        return YES;
    return view && AAppearanceIsDark([view effectiveAppearance]);
}

NSColor *ADarkText(NSColor *c)
{
    if (!c || [c isEqual:[NSColor labelColor]] || [c isEqual:[NSColor textColor]] ||
        [c isEqual:[NSColor controlTextColor]] || [c isEqual:[NSColor blackColor]])
        return [NSColor colorWithWhite:1 alpha:0.9];
    if ([c isEqual:[NSColor secondaryLabelColor]] || [c isEqual:[NSColor disabledControlTextColor]])
        return [NSColor colorWithWhite:1 alpha:0.55];
    if ([c isEqual:[NSColor tertiaryLabelColor]] || [c isEqual:[NSColor placeholderTextColor]])
        return [NSColor colorWithWhite:1 alpha:0.35];
    return c;
}

/* A HUD panel (VLC's Media Information and effects, a Mac's Inspector
 * panels) is dark and a little see-through, its text white. */
- (NSColor *)backgroundColor
{
    if (_background)
        return _background;
    if (_style & NSWindowStyleMaskHUDWindow)
        return [NSColor colorWithCalibratedWhite:0.12 alpha:0.94];
    return [NSColor windowBackgroundColor];
}
- (void)setBackgroundColor:(NSColor *)color
{
    /* the colour it already has: nothing to draw again (see setAppearance:) */
    if (color == _background || (color && _background && [color isEqual:_background]))
        return;
    id wasBackground = _background;
    _background = [color retain];
    [wasBackground release];
    [self _noteNeedsDisplay];
}
- (NSResponder *)firstResponder { return _first ?: self; }
- (NSView *)initialFirstResponder { return _initialFirst; }
- (void)setInitialFirstResponder:(NSView *)view { _initialFirst = view; }
- (BOOL)acceptsMouseMovedEvents { return _acceptsMoved; }
- (void)setAcceptsMouseMovedEvents:(BOOL)flag { _acceptsMoved = flag; }
- (BOOL)_wantsMouseMoved { return _acceptsMoved; }
- (BOOL)autorecalculatesKeyViewLoop { return _autoKeyLoop; }
- (void)setAutorecalculatesKeyViewLoop:(BOOL)flag { _autoKeyLoop = flag; }
- (NSSize)minSize { return _minSize; }
- (void)setMinSize:(NSSize)size
{
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p setMinSize %gx%g\n", (void *)self, size.width, size.height);
    _minSize = size;
    /* a borderless window's drawing area asks for its frame, not its
     * minimum (a GTK pop-up list, whose minimum is all of its items, is set
     * to the height of the screen and scrolls: GnuCash's list of
     * currencies, freemac 1.337) */
    if (_area && keeps_min_size(self))
        gtk_widget_set_size_request(_area, (int)size.width, (int)size.height);
}
- (NSSize)maxSize { return _maxSize; }
- (void)setMaxSize:(NSSize)size { _maxSize = size; }
- (NSSize)contentMinSize { return _minSize; }
- (void)setContentMinSize:(NSSize)size { [self setMinSize:size]; }
- (NSSize)contentMaxSize { return _maxSize; }
- (void)setContentMaxSize:(NSSize)size { _maxSize = size; }
- (NSWindowLevel)level { return _level; }
/* A window above the normal level stays above the others, as far as the
 * compositor lets a program say so. */
- (void)setLevel:(NSWindowLevel)level
{
    _level = level;
    if (_gtk)
        gtk_window_set_keep_above(_gtk, level > NSNormalWindowLevel);
}
- (BOOL)isOpaque { return _opaque; }
/* Whether the window shows what is behind it where it draws nothing: one
 * that isn't opaque, and one whose background is wholly clear, which on a
 * Mac shows nothing there either (freemac 1.299: AltTab's switcher, a
 * rounded panel on a clear background, had black corners). */
- (BOOL)_opaqueBackground
{
    if (![self isOpaque])
        return NO;
    NSColor *background = [self backgroundColor];
    if ([background patternImage])
        return YES;
    CGFloat c[4];
    AColorRGBA(background, c);
    return c[3] > 0;
}
- (void)setOpaque:(BOOL)flag { _opaque = flag; }
- (BOOL)hasShadow { return _shadow; }
- (void)setHasShadow:(BOOL)flag { _shadow = flag; }
- (CGFloat)alphaValue { return _alpha; }
/* A see-through window is drawn so by the compositor, where there is one;
 * a window whose alpha is 0 is kept off screen while it stays 0, though it
 * still counts as visible (Sequel Pro fades its progress window in and out
 * this way). */
- (void)setAlphaValue:(CGFloat)alpha
{
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p setAlphaValue: %g\n", (void *)self, alpha);
    CGFloat was = _alpha;
    _alpha = alpha;
    if (!_gtk)
        return;
    gtk_widget_set_opacity(_gtk, alpha < 0 ? 0 : alpha > 1 ? 1 : alpha);
    if (_visible && was <= 0 && alpha > 0)
        gtk_widget_show_all(_gtk);
    else if (_visible && was > 0 && alpha <= 0)
        gtk_widget_hide(_gtk);
}
- (BOOL)isMovableByWindowBackground { return _movable; }
- (void)setMovableByWindowBackground:(BOOL)flag { _movable = flag; }
- (BOOL)viewsNeedDisplay { return _needsDisplay; }
- (void)setViewsNeedDisplay:(BOOL)flag
{
    if (flag)
        [self _noteNeedsDisplay];
    else
        _needsDisplay = NO;
}
- (CGFloat)backingScaleFactor { return _scale > 0 ? _scale : AScreenScale(); }
- (NSScreen *)screen { return [NSScreen mainScreen]; }
/* The window as a device, as a Mac describes it: its screen's resolution
 * and colours, and its own size. LibreOffice reads the resolution of each
 * window it makes (freemac 1.444). */
- (NSDictionary *)deviceDescription
{
    NSMutableDictionary *d = [[[[self screen] deviceDescription] mutableCopy] autorelease] ?: [NSMutableDictionary dictionary];
    [d removeObjectForKey:@"NSScreenNumber"];
    d[NSDeviceSize] = [NSValue valueWithSize:_frame.size];
    return d;
}
- (NSString *)frameAutosaveName { return _autosaveName; }
- (BOOL)setFrameAutosaveName:(NSString *)name
{
    if ([name isEqualToString:_autosaveName])
        return YES;
    id wasAutosaveName = _autosaveName;
    _autosaveName = [name copy];
    [wasAutosaveName release];
    /* a frame saved under the name before is the window's again (1.229) */
    if ([name length])
        [self setFrameUsingName:name];
    return YES;
}
/* the frame kept under that name (appkit/NSKeyCastrCalls.m, freemac 1.224,
 * Ferry 0.48.0) */
- (BOOL)setFrameUsingName:(NSString *)name { return [self setFrameUsingName:name force:NO]; }

/* ---- controllers ---- */
- (NSWindowController *)windowController { return _windowController; }
- (void)setWindowController:(NSWindowController *)wc { [wc setWindow:self]; }
- (NSWindowController *)_windowController { return _windowController; }
- (void)_setWindowController:(NSWindowController *)wc { _windowController = wc; }
- (GtkWidget *)_gtkWindow { return _gtk; }
- (NSViewController *)contentViewController { return _contentViewController; }
- (void)setContentViewController:(NSViewController *)vc
{
    if (vc == _contentViewController)
        return;
    [vc retain];
    [_contentViewController release];
    _contentViewController = vc;
    NSView *view = [vc view];
    if (view) {
        NSSize size = [view frame].size;
        if (size.width > 0 && size.height > 0)
            [self setContentSize:size];
        [self setContentView:view];
    }
    if ([vc title] && ![[self title] length])
        [self setTitle:[vc title]];
}
+ (instancetype)windowWithContentViewController:(NSViewController *)vc
{
    NSView *view = [vc view];
    NSRect r = NSMakeRect(0, 0, view ? [view frame].size.width : 480, view ? [view frame].size.height : 270);
    NSWindow *w = [[[self alloc] initWithContentRect:r
                                           styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                     NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                             backing:NSBackingStoreBuffered
                                               defer:NO] autorelease];
    [w setReleasedWhenClosed:NO];
    [w setContentViewController:vc];
    [w center];
    return w;
}
- (BOOL)isDocumentEdited { return _edited; }
- (void)setDocumentEdited:(BOOL)f
{
    if (f == _edited)
        return;
    _edited = f;
    if (_gtk)
        gtk_window_set_title(_gtk, [[self _systemTitle] UTF8String]);
}

/* The window's undo manager: its delegate's, else its document's, else
 * one of its own. Edit > Undo and Redo send undo: and redo: here. */
- (NSUndoManager *)undoManager
{
    if ([_delegate respondsToSelector:@selector(windowWillReturnUndoManager:)])
        return [_delegate windowWillReturnUndoManager:self];
    id doc = [_windowController document];
    if ([doc respondsToSelector:@selector(undoManager)])
        return [doc undoManager];
    if (!_undo)
        _undo = [[NSUndoManager alloc] init];
    return _undo;
}
- (void)undo:(id)sender { [[self undoManager] undo]; }
- (void)redo:(id)sender { [[self undoManager] redo]; }
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL a = [item action];
    if (a == @selector(undo:) || a == @selector(redo:)) {
        NSUndoManager *u = [self undoManager];
        BOOL undo = a == @selector(undo:);
        [item setTitle:undo ? [u undoMenuItemTitle] : [u redoMenuItemTitle]];
        return undo ? [u canUndo] : [u canRedo];
    }
    if (a == @selector(performClose:))
        return (_style & NSWindowStyleMaskClosable) && !_sheet;
    if (a == @selector(performMiniaturize:))
        return (_style & NSWindowStyleMaskMiniaturizable) != 0;
    if (a == @selector(toggleToolbarShown:)) {
        [item setTitle:[_toolbar isVisible] ? @"Hide Toolbar" : @"Show Toolbar"];
        return _toolbar != nil;
    }
    return YES;
}
- (BOOL)titlebarAppearsTransparent { return _transparentTitle; }
- (void)setTitlebarAppearsTransparent:(BOOL)flag { _transparentTitle = flag; }
- (NSInteger)titleVisibility { return _titleVisibility; }
- (void)setTitleVisibility:(NSInteger)v { _titleVisibility = v; }
- (NSGraphicsContext *)graphicsContext
{
    return _ctx ? [NSGraphicsContext graphicsContextWithCGContext:_ctx flipped:NO] : nil;
}
- (NSEvent *)currentEvent { return _current; }
/* The default button is the one with Return as its key equivalent, which
 * draws in the accent colour and answers Return (freemac 1.NEXT: SWT's
 * dialogs choose theirs this way). */
static char default_cell_key;
- (NSButtonCell *)defaultButtonCell { return objc_getAssociatedObject(self, &default_cell_key); }
- (void)setDefaultButtonCell:(NSButtonCell *)cell
{
    NSButtonCell *old = [self defaultButtonCell];
    if (old == cell)
        return;
    NSButton *was = (NSButton *)[old controlView];
    if ([was isKindOfClass:[NSButton class]] && [[was keyEquivalent] isEqualToString:@"\r"])
        [was setKeyEquivalent:@""];
    objc_setAssociatedObject(self, &default_cell_key, cell, OBJC_ASSOCIATION_ASSIGN);
    NSButton *now = (NSButton *)[cell controlView];
    if ([now isKindOfClass:[NSButton class]])
        [now setKeyEquivalent:@"\r"];
    else
        [cell setKeyEquivalent:@"\r"];
}
/* Each pass of the event loop (as on a Mac): the toolbar's items are
 * validated. */
- (void)update
{
    if (_toolbar && _toolbarHeight > 0)
        [_toolbar validateVisibleItems];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidUpdateNotification object:self];
}
- (void)invalidateShadow {}

/* ---- the toolbar and an open menu ----------------------------------------------------- */

- (NSToolbar *)toolbar { return _toolbar; }
- (void)setToolbar:(NSToolbar *)toolbar
{
    if (toolbar == _toolbar)
        return;
    [toolbar retain];
    [_toolbar _setWindow:nil];
    [_toolbar release];
    [_toolbarView _setWindow:nil];
    [_toolbarView release];
    _toolbarView = nil;
    _toolbar = toolbar;
    if (toolbar) {
        [[toolbar _window] setToolbar:nil];
        [toolbar _setWindow:self];
        _toolbarView = [[toolbar _makeView] retain];
        [_toolbarView setNextResponder:self];
        [_toolbarView _setWindow:self];
    }
    [self _toolbarLayoutChanged];
}
- (NSView *)_toolbarView { return _toolbarView; }
- (NSWindowToolbarStyle)toolbarStyle { return _toolbarStyle; }
- (void)setToolbarStyle:(NSWindowToolbarStyle)style
{
    _toolbarStyle = style;
    [self _toolbarLayoutChanged];
}
- (void)toggleToolbarShown:(id)sender { [_toolbar setVisible:![_toolbar isVisible]]; }
- (void)runToolbarCustomizationPalette:(id)sender { [_toolbar runCustomizationPalette:sender]; }

/* The strip's height changed: the frame grows or shrinks by as much, its
 * top edge staying put, as a Mac's does, so the content keeps its size. */
- (void)_frameCameFromSaved
{
    if (!_visible)
        _savedFrame = YES;
}
- (void)_toolbarLayoutChanged
{
    CGFloat h = _toolbar ? [_toolbar _height] : 0;
    CGFloat delta = h - _toolbarHeight;
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p toolbar height %g -> %g, frame %gx%g\n", (void *)self, _toolbarHeight, h,
                _frame.size.width, _frame.size.height);
    if (delta != 0 && _savedFrame && !_visible) {
        /* a frame saved with its toolbar in it is the window's whole frame
         * again, so a toolbar put on it before it shows comes out of its
         * content, not on top: without this each launch grew the window by
         * the toolbar's height (freemac 1.288, CotEditor) */
        _toolbarHeight = h;
        /* the frame keeps its size, so _resizedTo: would do nothing */
        [_contentView setFrameSize:NSMakeSize(_frame.size.width, fmax(_frame.size.height - h, 0))];
    } else if (delta != 0) {
        NSSize old = _frame.size;
        _toolbarHeight = h;
        _frame.size.height = fmax(_frame.size.height + delta, 1);
        _frame.origin.y -= delta;
        if (_gtk) {
            _gtkWanted = _frame.size, _gtkWantedTries = 0;
            [self _askSize];
        }
        NSSize wanted = _frame.size;
        _frame.size = old;
        [self _resizedTo:wanted];
    }
    [_toolbarView setFrame:NSMakeRect(0, _frame.size.height - h, _frame.size.width, h)];
    [_toolbarView setHidden:h <= 0];
    [_toolbarView setNeedsDisplay:YES];
    [self _noteNeedsDisplay];
}

- (NSView *)_overlayView { return _overlay; }
- (void)_setOverlayView:(NSView *)view
{
    if (view == _overlay)
        return;
    [view retain];
    [_overlay _setWindow:nil];
    [_overlay release];
    _overlay = view;
    [view setFrame:NSMakeRect(0, 0, _frame.size.width, _frame.size.height)];
    [view setNextResponder:self];
    [view _setWindow:self];
    [self _noteNeedsDisplay];
}

/* ---- size and place --------------------------------------------------------------- */

- (void)_post:(NSNotificationName)name selector:(SEL)sel
{
    NSNotification *n = [NSNotification notificationWithName:name object:self];
    if ([_delegate respondsToSelector:sel])
        ((void (*)(id, SEL, id))objc_msgSend)(_delegate, sel, n);
    [[NSNotificationCenter defaultCenter] postNotification:n];
}

/* The content size changed (asked for, or the compositor resized us). */
- (void)_resizedTo:(NSSize)size
{
    if (NSEqualSizes(size, _frame.size))
        return;
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p resized to %gx%g from %gx%g\n", (void *)self, size.width, size.height,
                _frame.size.width, _frame.size.height);
    _frameUnsettled = NO;
    _frame.size = size;
    [_contentView setFrameSize:NSMakeSize(size.width, fmax(size.height - _toolbarHeight, 0))];
    [_toolbarView setFrame:NSMakeRect(0, size.height - _toolbarHeight, size.width, _toolbarHeight)];
    [_overlay setFrameSize:size];
    [_sheetHost setFrameSize:size];
    [self _noteNeedsDisplay];
    [self _post:NSWindowDidResizeNotification selector:@selector(windowDidResize:)];
}

/* Asks GTK for the window's size. A window that can't be resized is held
 * to its size by its drawing area's size request, which would keep it
 * from shrinking. */
- (void)_askSize
{
    if (!_gtk || _gtkWanted.width <= 0)
        return;
    if (!(_style & NSWindowStyleMaskResizable)) {
        /* nor smaller than its default size */
        gtk_widget_set_size_request(_area, (int)_gtkWanted.width, (int)_gtkWanted.height);
        gtk_window_set_default_size(_gtk, (int)_gtkWanted.width, (int)_gtkWanted.height);
    }
    gtk_window_resize(_gtk, (int)_gtkWanted.width, (int)_gtkWanted.height);
}
/* GTK gives the window a size: until it gives the one asked for (a resize
 * asked while drawing, as when constraints resize the window, comes a
 * little later), an older size is not taken, but asked over again. */
- (void)_allocated:(NSSize)size
{
    if (_gtkWanted.width > 0) {
        if (NSEqualSizes(size, _gtkWanted) || ++_gtkWantedTries > 20) {
            _gtkWanted = NSZeroSize;
        } else {
            [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_askSize) object:nil];
            [self performSelector:@selector(_askSize) withObject:nil afterDelay:0];
            return;
        }
    }
    BOOL changed = !NSEqualSizes(size, _frame.size);
    /* its top left corner stays where it is on the screen, so the frame's
     * origin, which is its bottom left, moves by what the height changed:
     * Inkscape, made taller by the user, wrote a window place far above
     * the screen into its document */
    if (changed)
        _frame.origin.y -= size.height - _frame.size.height;
    [self _resizedTo:size];
    /* The user or the compositor resized the window: on a Mac the resize
     * ends with events for the program (the mouse coming up, AppKit's own
     * notes), so an event loop waiting for the next event goes round and
     * sees what its windowDidResize: left for it. GTK's Mac windows queue a
     * configure event there and lay the window out again only when their
     * loop next turns: Inkscape's window kept its old layout in a corner of
     * the resized window until the next click (freemac 1.443). The event is
     * the one AppKit sends for a window the user moved. */
    if (changed)
        AEnqueueEvent([NSEvent otherEventWithType:NSEventTypeAppKitDefined location:NSZeroPoint modifierFlags:0
                                        timestamp:[[NSProcessInfo processInfo] systemUptime] windowNumber:_number
                                          context:nil subtype:4 /* NSEventSubtypeWindowMoved */ data1:0 data2:0]);
}

/* Whether this program places its own windows: under X11, yes; Wayland
 * leaves it to the compositor. */
static BOOL places_own_windows(void)
{
    static int x11 = -1;
    if (x11 < 0) {
        GdkDisplay *d = ADisplayAvailable() ? gdk_display_get_default() : NULL;
        const char *type = d ? g_type_name(**(size_t **)d) : NULL;
        x11 = type && !strcmp(type, "GdkX11Display");
    }
    return x11;
}

/* The window goes where its frame says: a Mac's screen coordinates run up
 * from the main screen's bottom, X11's down from its top. */
- (void)_placeGtk
{
    if (!_gtk || !places_own_windows() || _hostedSheet)
        return;
    int x = (int)floor(_frame.origin.x), y = (int)floor(AScreenFrame(NO).size.height - NSMaxY(_frame));
    _gtkMoveX = x, _gtkMoveY = y, _gtkMovesPending = 5;
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p placed at %d,%d\n", self, x, y);
    gtk_window_move(_gtk, x, y);
}
/* X11 says where the window is: a place it wasn't asked for is the user's
 * move (or the window manager's), which the frame takes. */
- (void)_gtkMovedTo:(int)x y:(int)y
{
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p X11 says %d,%d (pending %d)\n", self, x, y, _gtkMovesPending);
    if (_gtkMovesPending) {
        if (x == _gtkMoveX && y == _gtkMoveY)
            _gtkMovesPending = 0;
        else
            _gtkMovesPending--;
        return;
    }
    NSPoint origin = NSMakePoint(x, AScreenFrame(NO).size.height - y - _frame.size.height);
    if (fabs(origin.x - _frame.origin.x) < 1 && fabs(origin.y - _frame.origin.y) < 1)
        return;
    [self _post:NSWindowWillMoveNotification selector:@selector(windowWillMove:)];
    CGFloat dx = origin.x - _frame.origin.x, dy = origin.y - _frame.origin.y;
    _frame.origin = origin;
    for (NSWindow *c in [[_children copy] autorelease])
        [c setFrameOrigin:NSMakePoint(c->_frame.origin.x + dx, c->_frame.origin.y + dy)];
    [self _saveAutosavedFrame];
    [self _post:NSWindowDidMoveNotification selector:@selector(windowDidMove:)];
}
/* A window with an autosave name keeps its frame in the defaults as it
 * moves or is resized on screen. */
- (void)_saveAutosavedFrame
{
    if (_visible && [_autosaveName length] && !_closing)
        [self saveFrameUsingName:_autosaveName];
}
/* A titled window put on screen keeps its title bar there: one whose top
 * is above the screen's visible top comes down, and a resizable one taller
 * than the screen's visible part is made to fit it, as a Mac constrains
 * it (OBS asks for 960 points on a 900-point screen) (freemac 1.247).
 * A child window is one too when it has a title bar: GTK makes each of a
 * window's dialogs its child, and Gramps' Edit Person dialog, centred on
 * a shorter main window, came up with its top above the screen's
 * (freemac 1.343). */
- (void)_constrainToScreen
{
    if (!(_style & NSWindowStyleMaskTitled) || _sheetParent || (_style & NSWindowStyleMaskFullScreen))
        return;
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p constrained to the screen%s\n", (void *)self, _parent ? " (a child)" : "");
    NSRect vis = AScreenFrame(YES), r = _frame;
    if ((_style & NSWindowStyleMaskResizable) && r.size.height > vis.size.height)
        r.size.height = fmax(vis.size.height, [self minSize].height);
    if (r.size.height != _frame.size.height && NSMinY(r) < NSMinY(vis))
        r.origin.y = NSMinY(vis);
    if (NSMaxY(r) > NSMaxY(vis))
        r.origin.y = NSMaxY(vis) - r.size.height;
    /* The first time it comes on screen, a window that runs off the
     * screen's right or bottom edge comes back inside, its left and top
     * edges staying on screen. Qt makes a main window with a menu bar
     * before it knows its size, centred at the size it had then, and
     * grows it from that top-left corner when it is shown: Tiled's
     * 1200 by 700 window came up with a third of it past the right and
     * bottom of a 1440 by 900 screen (freemac 1.340). */
    if (!_gtk) {
        if (NSMaxX(r) > NSMaxX(vis))
            r.origin.x = fmax(NSMinX(vis), NSMaxX(vis) - r.size.width);
        if (NSMinY(r) < NSMinY(vis))
            r.origin.y = fmin(NSMaxY(vis) - r.size.height, NSMinY(vis));
        if (NSMaxY(r) > NSMaxY(vis))
            r.origin.y = NSMaxY(vis) - r.size.height;
    }
    if (r.size.height != _frame.size.height)
        [self setFrame:r display:NO];
    else if (!NSEqualPoints(r.origin, _frame.origin))
        [self setFrameOrigin:r.origin];
}

/* The frame is taken as asked: a Mac asks the delegate's
 * windowWillResize:toSize: only when the user resizes the window, so an
 * app that works out a frame itself (VLC fitting its window to a video)
 * gets that frame, its top where the app put it. */
- (void)setFrame:(NSRect)frame display:(BOOL)display
{
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p setFrame (%g,%g %gx%g) from %gx%g\n", (void *)self, frame.origin.x, frame.origin.y,
                frame.size.width, frame.size.height, _frame.size.width, _frame.size.height);
    if (getenv("FERRY_WINDOW_TRACE") && getenv("FERRY_WINDOW_TRACE")[0] == '2') {
        NSArray *stack = [NSThread callStackSymbols];
        for (NSUInteger i = 1; i < [stack count] && i < 24; i++)
            fprintf(stderr, "  %s\n", [[stack objectAtIndex:i] UTF8String]);
    }
    /* never smaller than the window's minimum size, unless it is a pop-up
     * (above): its drawing area asks
     * GTK for at least that much, so GTK keeps the window that big however
     * small a frame is set, and a frame taken as set would leave the content
     * smaller than the window (MeshLab's dialogs, set to Qt's 100 by 30
     * after their minimum, showed only a corner of their controls). It
     * grows down from the top edge that was asked for, where the program
     * means its window to start (Scribus's New Document dialog went off the
     * top of the screen when it grew up from the bottom). */
    BOOL keepMin = keeps_min_size(self);
    frame.size.width = fmax(frame.size.width, fmax(keepMin ? _minSize.width : 1, 1));
    CGFloat height = fmax(frame.size.height, fmax(keepMin ? _minSize.height : 1, 1));
    frame.origin.y -= height - frame.size.height;
    frame.size.height = height;
    /* A window with a title bar, on screen, isn't moved up past the top of
     * the screen: a Mac keeps its title bar under the menu bar whatever
     * frame the program sets. Qt centres a dialog on its window once more
     * after showing it, and Wireshark's Save dialog, taller than its window
     * near the top of the screen, went up out of reach (freemac 1.440). */
    if (_visible && (_style & NSWindowStyleMaskTitled) && !_sheetParent &&
        !(_style & NSWindowStyleMaskFullScreen)) {
        NSRect vis = AScreenFrame(YES);
        if (vis.size.height > 0 && NSMaxY(frame) > NSMaxY(vis) && NSMaxY(frame) > NSMaxY(_frame) &&
            NSMaxX(frame) > NSMinX(vis) && NSMinX(frame) < NSMaxX(vis))
            frame.origin.y = fmax(NSMaxY(vis), NSMaxY(_frame)) - frame.size.height;
    }
    BOOL moved = !NSEqualPoints(frame.origin, _frame.origin);
    CGFloat dx = frame.origin.x - _frame.origin.x, dy = frame.origin.y - _frame.origin.y;
    _frame.origin = frame.origin;
    if (moved) /* child windows move with their parent */
        for (NSWindow *c in [[_children copy] autorelease])
            [c setFrameOrigin:NSMakePoint(c->_frame.origin.x + dx, c->_frame.origin.y + dy)];
    if (_gtk && !NSEqualSizes(frame.size, _frame.size)) {
        _gtkWanted = frame.size, _gtkWantedTries = 0;
        [self _askSize];
    }
    /* On a Mac a titled window's frame is taller than the content rect it
     * was made with, by its title bar, so the first frame a program sets to
     * that rect resizes it. Java makes its windows with the frame it wants
     * as their content rect, then sets that frame, and makes its drawing
     * surface only when it hears of the resize (freemac 1.NEXT, Logisim):
     * here frame and content are the same, so it is told all the same. */
    BOOL first = _frameUnsettled;
    _frameUnsettled = NO;
    if (first && NSEqualSizes(frame.size, _frame.size))
        [self _post:NSWindowDidResizeNotification selector:@selector(windowDidResize:)];
    [self _resizedTo:frame.size];
    if (moved)
        [self _placeGtk];
    [self _saveAutosavedFrame];
    if (moved)
        [self _post:NSWindowDidMoveNotification selector:@selector(windowDidMove:)];
    if (display)
        [self displayIfNeeded];
}
- (void)setFrame:(NSRect)frame display:(BOOL)display animate:(BOOL)animate { [self setFrame:frame display:display]; }
/* only a move: a window centered or placed before its frame is set (as a
 * Mac's is, with no resize) still hears of the first frame it is given */
- (void)setFrameOrigin:(NSPoint)origin
{
    BOOL unsettled = _frameUnsettled;
    _frameUnsettled = NO;
    [self setFrame:(NSRect){origin, _frame.size} display:NO];
    _frameUnsettled = unsettled;
}
- (void)setFrameTopLeftPoint:(NSPoint)p { [self setFrameOrigin:NSMakePoint(p.x, p.y - _frame.size.height)]; }
- (NSPoint)cascadeTopLeftFromPoint:(NSPoint)p
{
    if (p.x == 0 && p.y == 0)
        p = NSMakePoint(_frame.origin.x, NSMaxY(_frame));
    /* one that would run off the screen starts again at its top left */
    NSRect vis = AScreenFrame(YES);
    if (p.y - _frame.size.height < NSMinY(vis) || p.x + _frame.size.width > NSMaxX(vis))
        p = NSMakePoint(NSMinX(vis) + 20, NSMaxY(vis) - 20);
    [self setFrameTopLeftPoint:p];
    return NSMakePoint(p.x + 20, p.y - 20);
}
- (void)setContentSize:(NSSize)size
{
    [self setFrame:(NSRect){_frame.origin, {size.width, size.height + _toolbarHeight}} display:YES];
}
- (void)center
{
    NSRect screen = AScreenFrame(YES);
    [self setFrameOrigin:NSMakePoint(floor(NSMidX(screen) - _frame.size.width / 2),
                                     floor(screen.origin.y + (screen.size.height - _frame.size.height) * 2 / 3))];
}

- (NSRect)convertRectToScreen:(NSRect)r { return NSOffsetRect(r, _frame.origin.x, _frame.origin.y); }
- (NSRect)convertRectFromScreen:(NSRect)r { return NSOffsetRect(r, -_frame.origin.x, -_frame.origin.y); }
- (NSPoint)convertPointToScreen:(NSPoint)p { return NSMakePoint(p.x + _frame.origin.x, p.y + _frame.origin.y); }
- (NSPoint)convertPointFromScreen:(NSPoint)p { return NSMakePoint(p.x - _frame.origin.x, p.y - _frame.origin.y); }
- (NSPoint)convertBaseToScreen:(NSPoint)p { return [self convertPointToScreen:p]; }
- (NSPoint)convertScreenToBase:(NSPoint)p { return [self convertPointFromScreen:p]; }
- (NSPoint)mouseLocationOutsideOfEventStream { return [self convertPointFromScreen:[NSEvent mouseLocation]]; }

/* ---- drawing ----------------------------------------------------------------------- */

- (void)_noteNeedsDisplay
{
    _needsDisplay = YES;
    if (_hostedSheet)
        [_sheetParent _noteNeedsDisplay];   /* drawn in its window */
    if (_area)
        gtk_widget_queue_draw(_area);
}

/* A view asked to be drawn: only the part it marked is (see display),
 * and only that part goes to the screen. Display usually runs at the end
 * of the run loop's turn and tells GTK which rectangles changed; asking
 * GTK for a draw of one point here only makes sure the window is drawn
 * (on_draw) when the app's own loop doesn't turn ours. Asking for the
 * whole window had GTK copy all of it to the screen for every caret blink
 * and every spinner frame (freemac 1.297). */
- (void)_noteViewNeedsDisplay
{
    if (_hostedSheet)
        [_sheetParent _noteNeedsDisplay];   /* drawn in its window */
    if (_area)
        gtk_widget_queue_draw_area(_area, 0, 0, 1, 1);
}

/* The part of the window that changed, in window coordinates, to the
 * screen. */
- (void)_queueScreenRect:(NSRect)r
{
    if (!_area || NSIsEmptyRect(r))
        return;
    int x0 = (int)floor(NSMinX(r)), x1 = (int)ceil(NSMaxX(r));
    int y0 = (int)floor(_backingH - NSMaxY(r)), y1 = (int)ceil(_backingH - NSMinY(r));
    gtk_widget_queue_draw_area(_area, x0, y0, x1 - x0, y1 - y0);
}

- (void)_ensureBacking
{
    CGFloat scale = _area ? gtk_widget_get_scale_factor(_area) : 1;
    if (scale < 1)
        scale = 1;
    int w = (int)ceil(_frame.size.width), h = (int)ceil(_frame.size.height);
    if (_backing && w == _backingW && h == _backingH && scale == _scale)
        return;
    CGContextRelease(_ctx);
    if (_backing)
        cairo_surface_destroy(_backing);
    _backingW = w;
    _backingH = h;
    CGFloat old = _scale;
    _scale = scale;
    if (old > 0 && old != scale) {
        /* moved to a screen of another scale (or the screen's scale changed) */
        [_contentView _backingPropertiesChanged];
        NSNotification *n = [NSNotification notificationWithName:NSWindowDidChangeBackingPropertiesNotification
                                                          object:self
                                                        userInfo:@{NSBackingPropertyOldScaleFactorKey : @(old)}];
        if ([_delegate respondsToSelector:@selector(windowDidChangeBackingProperties:)])
            [_delegate windowDidChangeBackingProperties:n];
        [[NSNotificationCenter defaultCenter] postNotification:n];
    }
    _backing = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, (int)(w * scale), (int)(h * scale));
    cairo_surface_set_device_scale(_backing, scale, scale);
    _ctx = GContextCreateWithSurface(_backing, h);
    _needsDisplay = YES;
}

/* The background, then the root views: content, toolbar strip, a sheet
 * shown in the window, an open menu. */
- (void)_drawWindowInContext:(CGContextRef)ctx screen:(BOOL)screen
{
    /* in the window's own appearance, if it has one (freemac 1.245) */
    NSAppearance *appearance = ABeginDrawingAppearance(self);
    [self _drawWindowContentInContext:ctx screen:screen];
    AEndDrawingAppearance(appearance);
}
- (void)_drawWindowContentInContext:(CGContextRef)ctx screen:(BOOL)screen
{
    [self _drawWindowContentInContext:ctx screen:screen rect:NSMakeRect(0, 0, _frame.size.width, _frame.size.height)];
}
/* Only what lies in rect (window coordinates), clipped to it. */
- (void)_drawWindowContentInContext:(CGContextRef)ctx screen:(BOOL)screen rect:(NSRect)all
{
    CGContextSaveGState(ctx);
    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGFloat c[4];
    NSColor *background = [self backgroundColor];
    AColorRGBA(background, c);
    /* a pattern colour (Flycut's bezel is a rounded rectangle drawn into an
     * image) is its image, tiled from the window's bottom left corner, over
     * nothing (or, in an opaque window, over its average colour) */
    NSImage *pattern = [background patternImage];
    CGImageRef tile = pattern ? [pattern CGImageForProposedRect:NULL context:nil hints:nil] : NULL;
    NSSize ts = pattern ? [pattern size] : NSZeroSize;
    if (tile && ts.width >= 1 && ts.height >= 1) {
        CGContextSetRGBFillColor(ctx, c[0], c[1], c[2], [self _opaqueBackground] ? 1 : 0);
        CGContextFillRect(ctx, all);
        CGContextSetBlendMode(ctx, kCGBlendModeNormal);
        CGContextClipToRect(ctx, all);
        CGContextDrawTiledImage(ctx, CGRectMake(0, 0, ts.width, ts.height), tile);
    } else {
        CGContextSetRGBFillColor(ctx, c[0], c[1], c[2], [self _opaqueBackground] ? 1 : c[3]);
        CGContextFillRect(ctx, all);
    }
    CGContextRestoreGState(ctx);
    [_contentView _drawInContext:ctx dirty:all screen:screen];
    [_toolbarView _drawInContext:ctx dirty:all screen:screen];
    [[self _ferryTitleBarRoot] _drawInContext:ctx dirty:all screen:screen];
    [_sheetHost _drawInContext:ctx dirty:all screen:screen];
    [_overlay _drawInContext:ctx dirty:all screen:screen];
}

/* FERRY_VIEW_TREE=1: the window's views and their layers, as drawn, for
 * finding where an app's content went (freemac 1.266). */
static void dump_layer(CALayer *l, int depth)
{
    CGRect f = [l frame];
    id c = [l contents];
    fprintf(stderr, "%*slayer %s %p (%g,%g %gx%g) flipped %d hidden %d contents %s gravity %s rect (%g,%g %gx%g) transform %d\n",
            depth * 2, "", object_getClassName(l), (void *)l, f.origin.x, f.origin.y, f.size.width, f.size.height,
            [l isGeometryFlipped], [l isHidden], c ? object_getClassName(c) : "-", [[l contentsGravity] UTF8String],
            [l contentsRect].origin.x, [l contentsRect].origin.y, [l contentsRect].size.width,
            [l contentsRect].size.height, !CATransform3DIsIdentity([l transform]));
    for (CALayer *sub in [l sublayers])
        dump_layer(sub, depth + 1);
}
static void dump_view(NSView *v, int depth)
{
    NSRect f = [v frame], b = [v bounds];
    fprintf(stderr, "%*sview %s %p (%g,%g %gx%g) bounds (%g,%g %gx%g) flipped %d hidden %d\n", depth * 2, "",
            object_getClassName(v), (void *)v, f.origin.x, f.origin.y, f.size.width, f.size.height, b.origin.x,
            b.origin.y, b.size.width, b.size.height, [v isFlipped], [v isHidden]);
    /* a button's title, style and appearance, for one drawn wrong (freemac 1.410) */
    if ([v isKindOfClass:[NSButton class]])
        fprintf(stderr, "%*s  button \"%s\" bezel %ld bordered %d image %d appearance %s\n", depth * 2, "",
                [[(NSButton *)v title] UTF8String] ?: "", (long)[(NSButton *)v bezelStyle], [(NSButton *)v isBordered],
                [(NSButton *)v image] != nil, [[[v effectiveAppearance] name] UTF8String] ?: "-");
    if ([v layer])
        dump_layer([v layer], depth + 1);
    for (NSView *sub in [v subviews])
        dump_view(sub, depth + 1);
}

/* FERRY_DRAW_STATS=1: every second, how many times windows were drawn
 * whole and in part, and how many points that covered, for finding what
 * an app draws more than it needs to (freemac 1.297). */
static void draw_stats(int whole, double points)
{
    static int on = -1, n[2];
    static double area[2], last;
    if (on < 0)
        on = getenv("FERRY_DRAW_STATS") != NULL;
    if (!on)
        return;
    n[whole]++;
    area[whole] += points;
    double now = [NSDate timeIntervalSinceReferenceDate];
    if (!last)
        last = now;
    if (now - last >= 1) {
        fprintf(stderr, "ferry: windows drawn %d times whole (%.0f kpt), %d rectangles in part (%.0f kpt)\n", n[1],
                area[1] / 1000, n[0], area[0] / 1000);
        n[0] = n[1] = 0;
        area[0] = area[1] = 0;
        last = now;
    }
}

- (void)display
{
    AMainThreadOnly("-[NSWindow display]");
    if (_hostedSheet) {
        _needsDisplay = NO;
        [_sheetParent display];
        return;
    }
    ALayoutWindowIfNeeded(_contentView);
    [self _ensureBacking];
    /* Only the rectangles views marked are drawn again, over what the
     * backing already holds; the whole window when the window itself was
     * marked (a resize, a new backing), a sheet is in it, or a view with a
     * layer changed. An OpenGL view in the rectangles puts its frame back
     * as it draws; drawing every window whole whenever OpenGL was in use
     * had KiCad's windows redrawn from end to end at each new frame of its
     * board, or tick of a status icon (freemac 1.296). */
    /* New OpenGL frames alone: put each on the window, drawing no other
     * view (NSView.m, freemac 1.296) */
    if (AGLViewCount > 0 && !_needsDisplay && !_sheet) {
        NSMutableArray *frames = [NSMutableArray array];
        NSView *roots[] = {_contentView, _toolbarView, _sheetHost, _overlay, [self _ferryTitleBarRoot]};
        BOOL only = YES;
        for (int i = 0; i < 5 && only; i++)
            only = !roots[i] || [roots[i] _dirtyOnlyGLFrames:frames];
        if (only && [frames count]) {
            for (NSView *v in frames)
                [v _drawGLFrameInContext:_ctx];
            CGContextFlush(_ctx);
            for (NSView *v in frames)
                [self _queueScreenRect:[v convertRect:[v visibleRect] toView:nil]];
            return;
        }
    }
    enum { MAXDIRTY = 8 };
    NSRect rects[MAXDIRTY];
    int n = 0;
    BOOL full = _needsDisplay || _sheet;
    NSView *roots[] = {_contentView, _toolbarView, _sheetHost, _overlay, [self _ferryTitleBarRoot]};
    for (int i = 0; i < 5 && !full; i++)
        full = roots[i] && ![roots[i] _collectDirty:rects count:&n max:MAXDIRTY];
    _needsDisplay = NO;
    /* FERRY_VIEW_TREE=1 dumps the first 12 full redraws; any other value,
     * every redraw of a window whose title holds it */
    static int dumps;
    const char *tree = getenv("FERRY_VIEW_TREE");
    BOOL titled = tree && strcmp(tree, "1") && strstr([[self title] UTF8String] ?: "", tree);
    if (tree && ((full && !strcmp(tree, "1") && dumps++ < 12) || titled)) {
        fprintf(stderr, "window %p frame %gx%g:\n", (void *)self, _frame.size.width, _frame.size.height);
        dump_view(_contentView, 1);
        if (_toolbarView)
            dump_view(_toolbarView, 1);
        for (NSView *v in [_frameView subviews])
            if (v != _contentView)
                dump_view(v, 1);
        if ([self _ferryTitleBarRoot])
            dump_view([self _ferryTitleBarRoot], 1);
    }
    if (full) {
        draw_stats(1, _frame.size.width * _frame.size.height);
        [self _drawWindowInContext:_ctx screen:YES];
    } else {
        NSRect all = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
        NSAppearance *appearance = ABeginDrawingAppearance(self);
        for (int i = 0; i < n; i++) {
            NSRect r = NSIntersectionRect(rects[i], all);
            if (NSIsEmptyRect(r))
                continue;
            draw_stats(0, r.size.width * r.size.height);
            CGContextSaveGState(_ctx);
            CGContextClipToRect(_ctx, r);
            [self _drawWindowContentInContext:_ctx screen:YES rect:r];
            CGContextRestoreGState(_ctx);
        }
        AEndDrawingAppearance(appearance);
    }
    CGContextFlush(_ctx);
    if (full) {
        if (_area)
            gtk_widget_queue_draw(_area);
    } else {
        NSRect all = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
        for (int i = 0; i < n; i++)
            [self _queueScreenRect:NSIntersectionRect(rects[i], all)];
    }
}

/* -[NSView lockFocus] draws straight into the window's backing, outside
 * drawRect: (wxWidgets' client DCs, a playhead over a waveform). */
- (CGContextRef)_focusContext
{
    if (_hostedSheet)
        return NULL;
    [self _ensureBacking];
    return _ctx;
}
- (void)_focusDrawn
{
    if (!_ctx)
        return;
    CGContextFlush(_ctx);
    if (_area)
        gtk_widget_queue_draw(_area);
}

- (BOOL)_rootViewsNeedDisplay
{
    return _needsDisplay || [_contentView _needsDisplayAnywhere] || [_toolbarView _needsDisplayAnywhere] ||
           [[self _ferryTitleBarRoot] _needsDisplayAnywhere] ||
           [_overlay _needsDisplayAnywhere] || (_hostedSheet && [_sheetHost _needsDisplayAnywhere]);
}

- (void)displayIfNeeded
{
    if (_hostedSheet) {
        [_sheetParent displayIfNeeded];
        return;
    }
    /* constraints first: what they move needs drawing too */
    ALayoutWindowIfNeeded(_contentView);
    if ([self _rootViewsNeedDisplay] || [_sheet _rootViewsNeedDisplay] || !_backing)
        [self display];
}

/* ---- a picture of the window ------------------------------------------------------------
 * What the window shows, with a title bar drawn above it as the desktop's
 * compositor (Strata) draws one: neutral grey buttons, the close button
 * holding a dot while the document is edited, and the title centred. For
 * pictures of windows in tests and bug reports; on screen, the compositor
 * draws the real title bar. */
- (NSBitmapImageRep *)_pictureWithTitleBar:(BOOL)titleBar
{
    CGFloat bar = titleBar && _style != NSWindowStyleMaskBorderless ? 28 : 0;
    NSSize s = _frame.size;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)ceil(s.width) pixelsHigh:(NSInteger)ceil(s.height + bar)
                   bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                     bytesPerRow:0 bitsPerPixel:32] autorelease];
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    CGContextRef ctx = [gc CGContext];
    [self _drawWindowInContext:ctx screen:NO];
    if (bar > 0) {
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:gc];
        NSRect strip = NSMakeRect(0, s.height, s.width, bar);
        [[self backgroundColor] setFill];
        NSRectFill(strip);
        [[NSColor colorWithWhite:0 alpha:0.12] setFill];
        NSRectFill(NSMakeRect(0, s.height, s.width, 1));
        BOOL active = [self isKeyWindow] || [self isMainWindow] || [_sheet isKeyWindow];
        BOOL enabled[3] = {(_style & NSWindowStyleMaskClosable) != 0, (_style & NSWindowStyleMaskMiniaturizable) != 0,
                           (_style & NSWindowStyleMaskResizable) != 0};
        for (int i = 0; i < 3; i++) {
            NSRect r = NSMakeRect(9 + i * 20, s.height + (bar - 12) / 2, 12, 12);
            NSBezierPath *b = [NSBezierPath bezierPathWithOvalInRect:r];
            [[NSColor colorWithWhite:active && enabled[i] ? 0.62 : 0.82 alpha:1] setFill];
            [b fill];
            [[NSColor colorWithWhite:0 alpha:0.22] setStroke];
            [b setLineWidth:0.5];
            [b stroke];
            if (i == 0 && _edited) {
                [[NSColor colorWithWhite:0.25 alpha:1] setFill];
                [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 3.5, 3.5)] fill];
            }
        }
        NSMutableParagraphStyle *p = [[[NSMutableParagraphStyle alloc] init] autorelease];
        [p setAlignment:NSTextAlignmentCenter];
        [p setLineBreakMode:NSLineBreakByTruncatingTail];
        NSDictionary *a = @{NSFontAttributeName : [NSFont boldSystemFontOfSize:13],
                            NSForegroundColorAttributeName : [NSColor colorWithWhite:active ? 0.15 : 0.55 alpha:1],
                            NSParagraphStyleAttributeName : p};
        [_title drawInRect:NSMakeRect(72, s.height + (bar - 17) / 2, fmax(s.width - 144, 0), 17) withAttributes:a];
        [NSGraphicsContext restoreGraphicsState];
    }
    CGContextFlush(ctx);
    return rep;
}

/* ---- ordering, key and main ---------------------------------------------------------- */

static int on_draw(GtkWidget *w, cairo_t *cr, void *data);
static int on_button(GtkWidget *w, GdkEvent *e, void *data);
static int on_motion(GtkWidget *w, GdkEvent *e, void *data);
static int on_leave(GtkWidget *w, GdkEvent *e, void *data);
static int on_scroll(GtkWidget *w, GdkEvent *e, void *data);
static int on_key(GtkWidget *w, GdkEvent *e, void *data);
static int on_delete(GtkWidget *w, GdkEvent *e, void *data);
static int on_focus_in(GtkWidget *w, GdkEvent *e, void *data);
static int on_focus_out(GtkWidget *w, GdkEvent *e, void *data);
static void on_size(GtkWidget *w, GdkRectangle *r, void *data);
static int on_configure(GtkWidget *w, GdkEvent *e, void *data);

static void connect(GtkWidget *w, const char *signal, void *handler, NSWindow *window)
{
    g_signal_connect_data(w, signal, (GCallback)handler, window, NULL, 0);
}

/* once GTK has the window: where the app's menus are, for the menu bar */
static void on_realize(GtkWidget *w, void *data) { AMainMenuBarAttach(gtk_widget_get_window(w)); }

- (void)_makeGtk
{
    if (_gtk || _hostedSheet || !ADisplayAvailable())
        return;
    [self _constrainToScreen];
    _gtk = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(_gtk, [[self _systemTitle] UTF8String]);
    if (![self _opaqueBackground]) {
        /* A window that isn't opaque shows what is behind it wherever it
         * draws nothing, as Kap's cropper does over the whole screen: it
         * needs a visual with alpha, and GTK must leave its background
         * unpainted. Without a compositor there is no blending to do, and
         * the window keeps the ordinary visual. */
        GdkScreen *screen = gtk_widget_get_screen(_gtk);
        GdkVisual *rgba = screen ? gdk_screen_get_rgba_visual(screen) : NULL;
        if (rgba && gdk_screen_is_composited(screen)) {
            gtk_widget_set_visual(_gtk, rgba);
            gtk_widget_set_app_paintable(_gtk, 1);
            _seeThrough = YES;
        }
    }
    if (_sheetParent && _sheetParent->_gtk) {
        /* a sheet too big for its window: modal for it, which a compositor
         * may show attached to it */
        gtk_window_set_transient_for(_gtk, _sheetParent->_gtk);
        gtk_window_set_modal(_gtk, 1);
    } else if (_parent && _parent->_gtk) {
        gtk_window_set_transient_for(_gtk, _parent->_gtk);
    }
    if (_level > NSNormalWindowLevel)
        gtk_window_set_keep_above(_gtk, 1);
    if (![self canBecomeKeyWindow]) {
        /* A pop-up menu, a tooltip, a floating badge: on a Mac it shows
         * without taking the keys from the window that has them, and the
         * app's menus stay open over it. Qt's pop-up menus close as soon as
         * their window loses key, so one that took the focus would close
         * the moment it opened. */
        gtk_window_set_accept_focus(_gtk, 0);
        gtk_window_set_focus_on_map(_gtk, 0);
        gtk_window_set_skip_taskbar_hint(_gtk, 1);
        gtk_window_set_skip_pager_hint(_gtk, 1);
        if (_level >= NSPopUpMenuWindowLevel)
            gtk_window_set_type_hint(_gtk, GDK_WINDOW_TYPE_HINT_POPUP_MENU);
    }
    gtk_window_set_default_size(_gtk, (int)_frame.size.width, (int)_frame.size.height);
    gtk_window_set_resizable(_gtk, (_style & NSWindowStyleMaskResizable) != 0);
    /* no title bar unless the window asks for one, as on a Mac */
    gtk_window_set_decorated(_gtk, (_style & NSWindowStyleMaskTitled) != 0);
    if (!(_style & NSWindowStyleMaskTitled))
        /* GTK tells the compositor that a window with a title bar of its own
         * draws its own frame; one never shown means none at all, where Strata
         * would otherwise draw one (freemac 1.299: AltTab's switcher, a panel
         * with no title, came with a title bar) */
        gtk_window_set_titlebar(_gtk, gtk_drawing_area_new());
    gtk_window_set_deletable(_gtk, (_style & NSWindowStyleMaskClosable) != 0);
    _area = gtk_drawing_area_new();
    if (_style & NSWindowStyleMaskResizable)
        gtk_widget_set_size_request(_area, (int)fmax(_minSize.width, 1), (int)fmax(_minSize.height, 1));
    else
        gtk_widget_set_size_request(_area, (int)_frame.size.width, (int)_frame.size.height);
    gtk_widget_add_events(_area, GDK_POINTER_MOTION_MASK | GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK |
                                     GDK_SCROLL_MASK | GDK_SMOOTH_SCROLL_MASK | GDK_ENTER_NOTIFY_MASK |
                                     GDK_LEAVE_NOTIFY_MASK);
    gtk_widget_set_can_focus(_area, 1);
    gtk_container_add(_gtk, _area);
    connect(_area, "draw", on_draw, self);
    connect(_area, "button-press-event", on_button, self);
    connect(_area, "button-release-event", on_button, self);
    connect(_area, "motion-notify-event", on_motion, self);
    connect(_area, "leave-notify-event", on_leave, self);
    connect(_area, "scroll-event", on_scroll, self);
    connect(_area, "size-allocate", on_size, self);
    connect(_gtk, "key-press-event", on_key, self);
    connect(_gtk, "key-release-event", on_key, self);
    connect(_gtk, "delete-event", on_delete, self);
    connect(_gtk, "focus-in-event", on_focus_in, self);
    connect(_gtk, "focus-out-event", on_focus_out, self);
    connect(_gtk, "realize", on_realize, self);
    if (places_own_windows()) {
        connect(_gtk, "configure-event", on_configure, self);
        [self _placeGtk];
    } else if (_zoomed) {
        gtk_window_maximize(_gtk);   /* zoomed before it was shown */
    }
    if (_dropsWanted)
        [self _enableDrops];
    if (_alpha != 1)
        gtk_widget_set_opacity(_gtk, _alpha < 0 ? 0 : _alpha > 1 ? 1 : _alpha);
    if (_alpha > 0)
        gtk_widget_show_all(_gtk);
    else
        gtk_widget_show(_area);
    gtk_widget_grab_focus(_area);
}

/* On a Mac, orderFront: and orderOut: go through -orderWindow:relativeTo:
 * (Swift's order(_:relativeTo:)), so a subclass that overrides it sees every
 * ordering: Flutter's window_manager hides the window there while the app
 * starts (freemac 1.277, LocalSend). The window being ordered that way now. */
static NSWindow *ordering_window;
/* set while -makeKeyAndOrderFront: orders its window, which is to take the keys */
static NSWindow *ordering_key_window;
static void raise_gtk(NSWindow *w);

/* Whether a window is kept under the window that runs modal: any window
 * but the modal one, its children, those at a higher level (a pop-up menu,
 * a tooltip) and those that say they work while another runs modal. */
static BOOL AStaysUnderModal(NSWindow *w)
{
    NSWindow *modal = [NSApp modalWindow];
    return modal && modal != w && modal->_visible && modal->_alpha > 0 && w->_level <= modal->_level &&
           ![w _isChildOf:modal];
}
static BOOL overrides_ordering(NSWindow *w)
{
    static IMP mine;
    if (!mine)
        mine = class_getMethodImplementation([NSWindow class], @selector(orderWindow:relativeTo:));
    return class_getMethodImplementation(object_getClass(w), @selector(orderWindow:relativeTo:)) != mine;
}
/* -setIsVisible: orders the window without going through
 * orderWindow:relativeTo:, as a Mac's does: window_manager hides the window
 * with it from inside its own override, which would otherwise call itself
 * again and again. */
/* The visible windows front to back, as a Mac's window server stacks them:
 * higher levels above lower ones, and within a level the one brought to
 * the front last on top. JUCE asks which window is under the pointer and
 * ignores moves over a window that isn't on top, so a pop-up menu above
 * its window must come first (freemac 1.333, Surge XT). */
NSArray *AWindowsFrontToBack(void)
{
    NSMutableArray *out = [NSMutableArray array];
    for (NSWindow *w in all_windows)
        if ([w isVisible])
            [out addObject:w];
    [out sortWithOptions:NSSortStable
         usingComparator:^NSComparisonResult(NSWindow *a, NSWindow *b) {
             if (a->_level != b->_level)
                 return a->_level > b->_level ? NSOrderedAscending : NSOrderedDescending;
             if (a->_frontSerial != b->_frontSerial)
                 return a->_frontSerial > b->_frontSerial ? NSOrderedAscending : NSOrderedDescending;
             return NSOrderedSame;
         }];
    return out;
}

void AWindowOrderDirectly(NSWindow *w, BOOL front)
{
    NSWindow *outer = ordering_window;
    ordering_window = w;
    if (front)
        [w orderFront:nil];
    else
        [w orderOut:nil];
    ordering_window = outer;
}

- (void)orderFront:(id)sender
{
    AMainThreadOnly("-[NSWindow orderFront:]");
    if (ordering_window != self && overrides_ordering(self)) {
        [self orderWindow:NSWindowAbove relativeTo:0];
        return;
    }
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p orderFront: %s frame (%g,%g %gx%g) alpha %g closing %d\n", (void *)self,
                [NSStringFromClass([self class]) UTF8String], _frame.origin.x, _frame.origin.y, _frame.size.width,
                _frame.size.height, _alpha, _closing);
    /* a window closed but not released opens again, as on a Mac: Ice's
     * Settings window, closed at launch and opened from its menu (freemac
     * 1.286) */
    if (_closed) {
        _closed = NO;
        if (![all_windows containsObject:self])
            [all_windows addObject:self];
    }
    if (_closing)
        return;
    BOOL was = _visible;
    if (!was)
        [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowWillOrderOnScreenNotification object:self];
    /* as a Mac puts it on screen, display or not; and a window shown
     * again whose title bar is above the screen's top comes down, as
     * Rectangle's settings, grown to its tabs' 628 points from a nib
     * window near the top, came up cut to 284 before freemac 1.320 */
    if (!was && (!_gtk || NSMaxY(_frame) > NSMaxY(AScreenFrame(YES))))
        [self _constrainToScreen];
    if (!was)
        [[self _appearanceController] _noteAppear:NO];
        AViewTreeAppearance(_contentView, 0);
    _visible = YES;
    _frontSerial = ++front_serial;
    _savedFrame = NO;
    if (!was) {
        /* With no initial first responder set, a Mac starts the window at
         * the first view of its key-view loop that takes one, as its
         * first text field gets the caret. Qt counts on this: it never
         * makes its own view first responder, so mGBA's arrow keys went
         * to the window and no further before freemac 1.344. */
        if (!_first)
            [self makeFirstResponder:_initialFirst ? _initialFirst : [self _firstContentKeyView]];
        [self _noteNeedsDisplay];
        AWindowsNeedUpdate();
        if (!_miniaturized)
            [self _occlusionChanged];
    }
    BOOL had = _gtk != NULL;
    [self _makeGtk];
    /* On a Mac, -orderFront: brings a window forward without making it
     * key. A window already shown, while another of the app's windows has
     * the keys, is only raised here: presenting it would focus it. Java
     * brings a dialog's owner forward when the dialog becomes main, and
     * the dialog forward again when its owner becomes key, so the two
     * took the focus from each other without end and the dialog was never
     * drawn (freemac 1.347, Processing's "save changes?" box). */
    BOOL raiseOnly = was && had && key_window && key_window != self && ordering_key_window != self &&
                     key_window->_visible;
    if (_gtk && _alpha > 0 && raiseOnly) {
        raise_gtk(self);
        [self _raiseWhatStaysAbove];
    } else if (_gtk && _alpha > 0) {
        /* A window that can't be key (a pop-up, a tooltip, a list of
         * completions) is shown and raised, not presented: presenting it
         * focuses it, and with no window manager the X server then gave the
         * keyboard back to no window at all when it closed, so the key
         * window lost key, and Qt stopped taking the app's shortcuts
         * (OpenSCAD's F5 did nothing after a completion list, freemac
         * 1.383). */
        /* Nor is a window that goes under one running modal: the modal
         * window keeps the keys, as on a Mac. Blender brings its window
         * forward whenever it becomes key; presenting it under its "graphics
         * card not supported" alert took the focus from the alert, which
         * took it back, and so on without end, so the alert was never
         * drawn (freemac 1.439). */
        if ([self canBecomeKeyWindow] && !AStaysUnderModal(self)) {
            gtk_window_present(_gtk);
        } else {
            gtk_widget_show(_gtk);
            raise_gtk(self);
        }
        /* a window shown again goes where its frame now says: X11 keeps a
         * hidden window where it was, and GTK forgets a move made while it
         * was hidden (freemac 1.277: LocalSend hides its window, sets its
         * frame, then shows it) */
        if (had && !was)
            [self _placeGtk];
        [self _raiseWhatStaysAbove];
    }
    /* the children put away with it come back, above it */
    for (NSWindow *c in [[_children copy] autorelease])
        if (c->_hiddenWithParent || !was) {
            c->_hiddenWithParent = NO;
            [c orderFront:nil];
        }
    /* While a window runs modal it stays above the app's other windows, as
     * on a Mac: a document window opened under Audacity's welcome dialog
     * would otherwise hide the dialog that takes every click. A window at a
     * higher level, like a pop-up menu or a tooltip, still shows above it
     * (freemac 1.338: Mumble's device menus in its audio wizard opened
     * under the wizard). */
    NSWindow *modal = [NSApp modalWindow];
    if (AStaysUnderModal(self)) {
        modal->_frontSerial = ++front_serial;
        if (modal->_gtk) {
            /* raised; and given the keys only if it hasn't them already */
            if (gtk_window_has_toplevel_focus(modal->_gtk))
                raise_gtk(modal);
            else
                gtk_window_present(modal->_gtk);
            [modal _raiseWhatStaysAbove];
        }
    }
    if (!was) {
        AViewTreeAppearance(_contentView, 1);
        [[self _appearanceController] _noteAppear:YES];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidOrderOnScreenNotification object:self];
    }
}
/* On a Mac a window brought forward stays under its own child windows and
 * under the app's windows at a higher level: Avalonia orders its main window
 * front again just after opening a menu, which is a window of its own (freemac
 * 1.NEXT, for UVtools). Those are raised again here, without the keys. */
static void raise_gtk(NSWindow *w)
{
    GdkWindow *g = w->_gtk ? gtk_widget_get_window(w->_gtk) : NULL;
    if (g)
        gdk_window_raise(g);
}
- (void)_raiseChildren
{
    for (NSWindow *c in [[_children copy] autorelease])
        if (c->_visible && c->_alpha > 0) {
            raise_gtk(c);
            [c _raiseChildren];
        }
}
- (void)_raiseWhatStaysAbove
{
    [self _raiseChildren];
    for (NSWindow *w in [NSApp windows])
        if (w != self && w->_visible && w->_alpha > 0 && w->_level > _level && ![self _isChildOf:w]) {
            raise_gtk(w);
            [w _raiseChildren];
        }
}
- (BOOL)_isChildOf:(NSWindow *)w
{
    for (NSWindow *p = _parent; p; p = p->_parent)
        if (p == w)
            return YES;
    return _sheetParent == w;
}
- (void)orderFrontRegardless { [self orderFront:nil]; }
- (void)orderBack:(id)sender { [self orderFront:sender]; }
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)other
{
    NSWindow *outer = ordering_window;
    ordering_window = self;
    if (place == NSWindowOut)
        [self orderOut:nil];
    else
        [self orderFront:nil];
    ordering_window = outer;
}
- (void)orderOut:(id)sender
{
    if (ordering_window != self && overrides_ordering(self)) {
        [self orderWindow:NSWindowOut relativeTo:0];
        return;
    }
    if (_sheetParent && !_endingSheet) {
        /* a sheet put away without endSheet: it leaves its window, with no
         * handler called */
        [_sheetParent _detachSheet:self];
        return;
    }
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p orderOut: %s visible %d\n", (void *)self, [NSStringFromClass([self class]) UTF8String],
                _visible);
    if (!_visible)
        return;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowWillOrderOffScreenNotification object:self];
    [[self _appearanceController] _noteDisappear:NO];
    AViewTreeAppearance(_contentView, 2);
    _visible = NO;
    if (_gtk)
        gtk_widget_hide(_gtk);
    if (!_miniaturized)
        [self _occlusionChanged];
    for (NSWindow *c in [[_children copy] autorelease])
        if ([c isVisible]) {
            [c orderOut:nil];
            c->_hiddenWithParent = YES;
        }
    if (key_window == self)
        [self resignKeyWindow];
    if (main_window == self)
        [self resignMainWindow];
    AViewTreeAppearance(_contentView, 3);
    [[self _appearanceController] _noteDisappear:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidOrderOffScreenNotification object:self];
}

/* ---- child windows and window behaviour (freemac 1.219, Ferry 0.43.0) ------------------- */

/* A child keeps its place against its parent: it moves when the parent
 * moves, is put away and brought back with it, and is shown above it (GTK's
 * transient-for, which a compositor may use to keep it there). Where on
 * screen a window goes is the compositor's to say under Wayland, so there
 * the frames are Ferry's own bookkeeping. */
- (void)addChildWindow:(NSWindow *)child ordered:(NSWindowOrderingMode)place
{
    if (!child || child == self)
        return;
    if (child->_parent == self)
        return;
    [child retain];
    [child->_parent removeChildWindow:child];
    if (!_children)
        _children = [[NSMutableArray alloc] init];
    [_children addObject:child];
    child->_parent = self;
    if (child->_gtk && _gtk)
        gtk_window_set_transient_for(child->_gtk, _gtk);
    if (_visible && place != NSWindowOut)
        [child orderFront:nil];
    [child release];
}
- (void)removeChildWindow:(NSWindow *)child
{
    if (!child || child->_parent != self)
        return;
    child->_parent = nil;
    child->_hiddenWithParent = NO;
    if (child->_gtk)
        gtk_window_set_transient_for(child->_gtk, NULL);
    [_children removeObjectIdenticalTo:child];
}
- (NSArray *)childWindows { return _children ? [[_children copy] autorelease] : nil; }
/* No window has drawers here; Quicksilver asks before it closes them (freemac 1.NEXT). */
- (NSArray *)drawers { return nil; }
- (NSWindow *)parentWindow { return _parent; }
- (void)setParentWindow:(NSWindow *)parent
{
    if (parent)
        [parent addChildWindow:self ordered:NSWindowAbove];
    else
        [_parent removeChildWindow:self];
}
/* Mouse events that reach a window that ignores them are dropped; the
 * compositor still gives the window the clicks, so they don't pass through
 * to what is under it. */
- (BOOL)ignoresMouseEvents { return _ignoresMouse; }
- (void)setIgnoresMouseEvents:(BOOL)flag { _ignoresMouse = flag; }
- (BOOL)hidesOnDeactivate { return _hidesOnDeactivate; }
- (void)setHidesOnDeactivate:(BOOL)flag { _hidesOnDeactivate = flag; }
- (void)_appDidResignActive
{
    if (_hidesOnDeactivate && _visible && !_parent) {
        [self orderOut:nil];
        _hiddenByDeactivate = YES;
    }
}
- (void)_appDidBecomeActive
{
    if (_hiddenByDeactivate) {
        _hiddenByDeactivate = NO;
        [self orderFront:nil];
    }
}
/* A one-shot window frees its backing store when hidden on a Mac; here
 * there is nothing to free, and the flag is kept (SDL sets it, freemac 1.341) */
- (BOOL)isOneShot { return _oneShot; }
/* The rectangle a Mac keeps the pointer in while the window is key (SDL's
 * mouse rect and grab, from macOS 10.13). Kept and given back; the pointer
 * isn't held in it here (freemac 1.341, DOSBox Staging). */
- (NSRect)mouseConfinementRect { return _mouseConfinement; }
- (void)setMouseConfinementRect:(NSRect)rect { _mouseConfinement = rect; }
- (void)setOneShot:(BOOL)flag { _oneShot = flag; }
- (BOOL)isExcludedFromWindowsMenu { return _excludedFromMenu; }
- (void)setExcludedFromWindowsMenu:(BOOL)flag { _excludedFromMenu = flag; }
- (NSWindowCollectionBehavior)collectionBehavior { return _collection; }
- (void)setCollectionBehavior:(NSWindowCollectionBehavior)behavior { _collection = behavior; }
- (NSWindowAnimationBehavior)animationBehavior { return _animation; }
- (void)setAnimationBehavior:(NSWindowAnimationBehavior)behavior { _animation = behavior; }
/* While flushing is off, flushWindow does nothing; the window still shows
 * what it draws, since it puts each whole frame on screen at once. */
- (void)disableFlushWindow { _flushDisabled++; }
- (void)enableFlushWindow
{
    if (_flushDisabled > 0)
        _flushDisabled--;
}
- (BOOL)isFlushWindowDisabled { return _flushDisabled > 0; }
- (void)flushWindow
{
    if (!_flushDisabled)
        [self displayIfNeeded];
}
- (void)flushWindowIfNeeded { [self flushWindow]; }
- (BOOL)_ferryIgnoresMouse { return _ignoresMouse; }

/* ---- sheets --------------------------------------------------------------------------- */

- (NSWindow *)attachedSheet { return _sheet; }
- (NSWindow *)sheetParent { return _sheetParent; }
- (BOOL)isSheet { return _sheetParent != nil; }
- (NSArray *)sheets
{
    NSMutableArray *all = [NSMutableArray array];
    if (_sheet)
        [all addObject:_sheet];
    for (NSArray *p in _pendingSheets)
        [all addObject:p[0]];
    return all;
}

/* Where the sheet is drawn, in this window's coordinates: centred, its top
 * edge under the toolbar (the title bar is above the window's frame), or
 * where the delegate says. */
- (NSRect)_sheetRect
{
    NSSize s = _sheet ? [_sheet frame].size : NSZeroSize;
    CGFloat top = _frame.size.height - _toolbarHeight;
    NSRect r = NSMakeRect(floor((_frame.size.width - s.width) / 2), top - s.height, s.width, s.height);
    if ([_delegate respondsToSelector:@selector(window:willPositionSheet:usingRect:)]) {
        NSRect at = [_delegate window:self willPositionSheet:_sheet
                            usingRect:NSMakeRect(0, top, _frame.size.width, 0)];
        r.origin.y = NSMinY(at) - s.height;
        if (at.size.width > 0)
            r.origin.x = floor(NSMidX(at) - s.width / 2);
    }
    return r;
}

- (void)beginSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler
{
    if (!sheet || sheet == self || sheet->_sheetParent)
        return;
    if (_sheet) {
        /* one at a time: this one waits for the one shown to end */
        if (!_pendingSheets)
            _pendingSheets = [[NSMutableArray alloc] init];
        void (^h)(NSModalResponse) = [handler copy] ?: [^(NSModalResponse r) {} copy];
        [_pendingSheets addObject:@[ sheet, h ]];
        [h release];
        return;
    }
    if ([_overlay isKindOfClass:[AMenuView class]])
        [(AMenuView *)_overlay dismiss];
    [self _post:NSWindowWillBeginSheetNotification selector:@selector(windowWillBeginSheet:)];
    _sheet = [sheet retain];
    sheet->_sheetParent = self;
    [sheet->_sheetHandler release];
    sheet->_sheetHandler = [handler copy];
    NSSize s = [sheet frame].size;
    sheet->_hostedSheet = s.width <= _frame.size.width && s.height <= _frame.size.height - _toolbarHeight;
    if (sheet->_hostedSheet) {
        [sheet _destroyGtk];
        _sheetHost = [[NSClassFromString(@"ASheetHost") alloc] initWithFrame:NSMakeRect(0, 0, _frame.size.width,
                                                                                      _frame.size.height)];
        [_sheetHost setNextResponder:self];
        [_sheetHost _setWindow:self];
        NSRect r = [self _sheetRect];
        [sheet setFrameOrigin:NSMakePoint(_frame.origin.x + r.origin.x, _frame.origin.y + r.origin.y)];
    } else {
        /* A sheet too big for its window is a window of its own. A Mac puts a
         * sheet where it belongs whatever frame the program gave it: across
         * the middle of its window, from under the title bar down, and on the
         * screen. Qt leaves its sheets centred on their window, so Wireshark's
         * Save dialog, bigger than its window, had its title bar and one side
         * off the screen (freemac 1.440). */
        NSRect content = [self contentRectForFrameRect:_frame];
        NSRect vis = [([self screen] ?: [NSScreen mainScreen]) visibleFrame];
        CGFloat x = NSMidX(_frame) - s.width / 2;
        CGFloat y = NSMaxY(content) - _toolbarHeight - s.height;
        if (vis.size.width > 0 && vis.size.height > 0) {
            if (x + s.width > NSMaxX(vis))
                x = NSMaxX(vis) - s.width;
            if (x < NSMinX(vis))
                x = NSMinX(vis);
            if (y < NSMinY(vis))
                y = NSMinY(vis);
            if (y + s.height > NSMaxY(vis))
                y = NSMaxY(vis) - s.height;
        }
        [sheet setFrameOrigin:NSMakePoint(round(x), round(y))];
    }
    [sheet makeKeyAndOrderFront:nil];
    [self _noteNeedsDisplay];
}
- (void)beginCriticalSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler
{
    if (_sheet && sheet && !sheet->_sheetParent) {
        /* shown before any waiting */
        if (!_pendingSheets)
            _pendingSheets = [[NSMutableArray alloc] init];
        void (^h)(NSModalResponse) = [handler copy] ?: [^(NSModalResponse r) {} copy];
        [_pendingSheets insertObject:@[ sheet, h ] atIndex:0];
        [h release];
        return;
    }
    [self beginSheet:sheet completionHandler:handler];
}

/* Takes the sheet out of this window, then shows the next one waiting. */
- (void)_detachSheet:(NSWindow *)sheet
{
    if (sheet != _sheet || !sheet)
        return;
    [[sheet retain] autorelease];
    BOOL wasKey = key_window == sheet;
    sheet->_endingSheet = YES;
    [sheet orderOut:nil];
    sheet->_endingSheet = NO;
    sheet->_sheetParent = nil;
    sheet->_hostedSheet = NO;
    [sheet _destroyGtk];
    [_sheet release];
    _sheet = nil;
    [_sheetHost _setWindow:nil];
    [_sheetHost release];
    _sheetHost = nil;
    [self _noteNeedsDisplay];
    if ((wasKey || !key_window) && _visible)
        [self makeKeyWindow];
    [self _post:NSWindowDidEndSheetNotification selector:@selector(windowDidEndSheet:)];
    if ([_pendingSheets count] && !_sheet) {
        NSArray *next = [[_pendingSheets[0] retain] autorelease];
        [_pendingSheets removeObjectAtIndex:0];
        [self beginSheet:next[0] completionHandler:next[1]];
    }
}

- (void)endSheet:(NSWindow *)sheet { [self endSheet:sheet returnCode:NSModalResponseStop]; }
- (void)endSheet:(NSWindow *)sheet returnCode:(NSModalResponse)code
{
    if (!sheet || sheet != _sheet)
        return;
    void (^handler)(NSModalResponse) = [sheet->_sheetHandler autorelease];
    sheet->_sheetHandler = nil;
    BOOL legacy = sheet->_legacySheet;
    sheet->_legacySheet = NO;
    if (legacy && handler) {
        /* NSApp's old sheet calls: the delegate hears first, with the sheet
         * still up, and usually orders it out itself */
        sheet->_endingSheet = YES;
        handler(code);
        sheet->_endingSheet = NO;
        handler = nil;
    }
    [self _detachSheet:sheet];
    if (handler)
        handler(code);
}

/* Shown over the window's own views, the sheet gets the window's mouse
 * events (a click beside it only beeps) and draws there. */
- (NSView *)_sheetHost { return _sheetHost; }
- (BOOL)_isHostedSheet { return _hostedSheet; }
- (void)_drawSheetContentInContext:(CGContextRef)ctx screen:(BOOL)screen
{
    NSRect all = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
    _needsDisplay = NO;
    [_contentView _drawInContext:ctx dirty:all screen:screen];
    [_toolbarView _drawInContext:ctx dirty:all screen:screen];
    [[self _ferryTitleBarRoot] _drawInContext:ctx dirty:all screen:screen];
    /* a sheet of its own, as an alert a sheet shows (UTM's new-machine
     * wizard, freemac 1.309), is drawn over it the same way */
    [_sheetHost _drawInContext:ctx dirty:all screen:screen];
    [_overlay _drawInContext:ctx dirty:all screen:screen];
}
- (void)_setLegacySheet:(BOOL)flag { _legacySheet = flag; }

- (void)makeKeyAndOrderFront:(id)sender
{
    NSWindow *outer = ordering_key_window;
    ordering_key_window = self;
    [self orderFront:sender];
    ordering_key_window = outer;
    [self makeKeyWindow];
    if ([self canBecomeMainWindow])
        [self makeMainWindow];
}

- (void)makeKeyWindow
{
    if (_sheet && [_sheet isVisible]) {
        [_sheet makeKeyWindow];    /* the sheet takes the window's keys */
        return;
    }
    if (key_window == self || ![self canBecomeKeyWindow])
        return;
    [key_window resignKeyWindow];
    key_window = self;
    [self becomeKeyWindow];
}
- (void)makeMainWindow
{
    if (main_window == self || ![self canBecomeMainWindow])
        return;
    [main_window resignMainWindow];
    main_window = self;
    [self becomeMainWindow];
}
- (void)becomeKeyWindow
{
    if (!_first) {
        if (_initialFirst)
            [self makeFirstResponder:_initialFirst];
    }
    [self _noteNeedsDisplay];
    [self _post:NSWindowDidBecomeKeyNotification selector:@selector(windowDidBecomeKey:)];
}
- (void)resignKeyWindow
{
    if (key_window == self)
        key_window = nil;
    if ([_overlay isKindOfClass:[AMenuView class]])
        [(AMenuView *)_overlay dismiss];     /* an open menu closes, as a Mac's does */
    [self _noteNeedsDisplay];
    [self _post:NSWindowDidResignKeyNotification selector:@selector(windowDidResignKey:)];
}
- (void)becomeMainWindow { [self _post:NSWindowDidBecomeMainNotification selector:@selector(windowDidBecomeMain:)]; }
- (void)resignMainWindow
{
    if (main_window == self)
        main_window = nil;
    [self _post:NSWindowDidResignMainNotification selector:@selector(windowDidResignMain:)];
}

/* A document's window asks its document first (which may ask to save its
 * changes, in a sheet), as a Mac's does. */
- (void)performClose:(id)sender
{
    if (!(_style & NSWindowStyleMaskClosable) || _sheet) {
        NSBeep();
        return;
    }
    if ([_delegate respondsToSelector:@selector(windowShouldClose:)] && ![_delegate windowShouldClose:self])
        return;
    id doc = [_windowController document];
    SEL ask = @selector(shouldCloseWindowController:delegate:shouldCloseSelector:contextInfo:);
    if ([doc respondsToSelector:ask]) {
        ((void (*)(id, SEL, id, id, SEL, void *))objc_msgSend)(doc, ask, _windowController, self,
                                                               @selector(_document:shouldClose:contextInfo:), NULL);
        return;
    }
    [self close];
}
- (void)_document:(id)document shouldClose:(BOOL)ok contextInfo:(void *)context
{
    if (ok)
        [self close];
}

- (void)close
{
    if (_closing || _closed)
        return;
    _closing = YES;
    [self retain];
    if (_sheet)
        [self _detachSheet:_sheet];
    [_pendingSheets removeAllObjects];
    if (_sheetParent)
        [_sheetParent _detachSheet:self];
    [_parent removeChildWindow:self];
    for (NSWindow *c in [[_children copy] autorelease]) {
        [self removeChildWindow:c];
        [c orderOut:nil];
    }
    [self _post:NSWindowWillCloseNotification selector:@selector(windowWillClose:)];
    [self orderOut:nil];
    [self _destroyGtk];
    [all_windows removeObjectIdenticalTo:self];
    AWindowDidClose(self);
    /* "release when closed" is ignored for a window a window controller
     * owns, as NSWindow's documentation says: the controller releases it */
    if (_released && !_windowController)
        [self autorelease];
    _closing = NO;
    _closed = YES;
    [self release];
}

- (void)miniaturize:(id)sender
{
    _miniaturized = YES;
    if (_gtk)
        gtk_window_iconify(_gtk);
    [self _post:NSWindowDidMiniaturizeNotification selector:@selector(windowDidMiniaturize:)];
    if (_visible)
        [self _occlusionChanged];
}
- (void)deminiaturize:(id)sender
{
    _miniaturized = NO;
    if (_gtk)
        gtk_window_deiconify(_gtk);
    [self _post:NSWindowDidDeminiaturizeNotification selector:@selector(windowDidDeminiaturize:)];
    if (_visible)
        [self _occlusionChanged];
}
- (void)performMiniaturize:(id)sender { [self miniaturize:sender]; }
/* The frame zoom: grows a window to: the visible screen, as the delegate
 * would have it, no bigger than its maximum size, keeping its top. */
- (NSRect)_standardFrame
{
    NSRect vis = AScreenFrame(YES);
    if ([_delegate respondsToSelector:@selector(windowWillUseStandardFrame:defaultFrame:)])
        vis = [_delegate windowWillUseStandardFrame:self defaultFrame:vis];
    if (vis.size.width > _maxSize.width)
        vis.size.width = _maxSize.width;
    if (vis.size.height > _maxSize.height) {
        vis.origin.y = NSMaxY(vis) - _maxSize.height;
        vis.size.height = _maxSize.height;
    }
    return vis;
}

/* On a Mac zoom: works whether or not the window is on screen yet: Qt's
 * showMaximized() zooms first and orders front after (freemac 1.340:
 * LibreCAD came up small on its first start). Where this program places
 * its own windows the frame changes here; elsewhere the compositor is
 * asked to maximize, now or when the window is made. */
- (void)zoom:(id)sender
{
    if (getenv("FERRY_WINDOW_TRACE"))
        fprintf(stderr, "window %p zoom: zoomed %d\n", (void *)self, _zoomed);
    /* A titled window that can't be resized doesn't zoom. One with no title
     * bar draws its own frame and buttons, and zooms when it asks: GTK's
     * windows with their own header bar are borderless and miniaturizable,
     * and their maximize button sends zoom: (freemac 1.376, Meld). */
    if ((_style & NSWindowStyleMaskTitled) && !(_style & NSWindowStyleMaskResizable))
        return;
    NSRect standard = [self _standardFrame];
    BOOL zoomIn = !_zoomed;
    if (_zoomed && !places_own_windows() && !_gtk)
        zoomIn = NO;
    else if (_zoomed && places_own_windows() && !NSEqualRects(NSIntegralRect(_frame), NSIntegralRect(standard)))
        zoomIn = YES;   /* moved or resized since: zoom again, as a Mac does */
    NSRect to = zoomIn ? standard : _unzoomedFrame;
    if ([_delegate respondsToSelector:@selector(windowShouldZoom:toFrame:)] &&
        ![_delegate windowShouldZoom:self toFrame:to])
        return;
    if (zoomIn && !_zoomed)
        _unzoomedFrame = _frame;
    _zoomed = zoomIn;
    if (places_own_windows() || !ADisplayAvailable()) {
        if (!NSIsEmptyRect(to))
            [self setFrame:to display:YES];
    } else if (_gtk) {
        if (_zoomed)
            gtk_window_maximize(_gtk);
        else
            gtk_window_unmaximize(_gtk);
    }
}
- (void)performZoom:(id)sender { [self zoom:sender]; }
- (void)toggleFullScreen:(id)sender { [self zoom:sender]; }

/* ---- the first responder and key views ---------------------------------------------- */

- (BOOL)makeFirstResponder:(NSResponder *)responder
{
    if (responder == self)
        responder = nil;
    if (responder == _first)
        return YES;
    if (_first && ![_first resignFirstResponder])
        return NO;
    NSResponder *old = _first;
    _first = nil;
    if ([old isKindOfClass:[NSView class]])
        [(NSView *)old setNeedsDisplay:YES];
    if (!responder)
        return YES;
    /* As on a Mac, the responder is only asked to become first responder:
     * acceptsFirstResponder is for clicks and the key-view loop, and a view
     * that keeps NSView's NO can still be made first responder by its app
     * (GPUI's view, in Zed, which takes all its typing) (freemac 1.268). */
    if (![responder becomeFirstResponder])
        return NO;
    _first = responder;
    if ([responder isKindOfClass:[NSView class]])
        [(NSView *)responder setNeedsDisplay:YES];
    return YES;
}

static void collect_key_views(NSView *view, NSMutableArray *out)
{
    if ([view isHidden])
        return;
    if ([view acceptsFirstResponder])
        [out addObject:view];
    for (NSView *v in [view subviews])
        collect_key_views(v, out);
}

/* Without a key-view loop set by the program, the order is reading order:
 * top to bottom, then left to right, as a Mac works it out. */
- (NSArray *)_keyViewOrder
{
    NSMutableArray *views = [NSMutableArray array];
    if (_toolbarHeight > 0)
        collect_key_views(_toolbarView, views);
    collect_key_views(_contentView, views);
    [views sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        NSRect ra = [a convertRect:[a bounds] toView:nil], rb = [b convertRect:[b bounds] toView:nil];
        if (fabs(NSMaxY(ra) - NSMaxY(rb)) > 1)
            return NSMaxY(ra) > NSMaxY(rb) ? NSOrderedAscending : NSOrderedDescending;
        if (ra.origin.x != rb.origin.x)
            return ra.origin.x < rb.origin.x ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return views;
}

/* the first view of the key-view loop inside the content view, not the
 * toolbar's: where a window starts its typing */
- (NSView *)_firstContentKeyView
{
    for (NSView *v in [self _keyViewOrder])
        if (v == _contentView || [v isDescendantOf:_contentView])
            return v;
    return nil;
}

- (NSView *)_keyViewAfter:(NSView *)view forward:(BOOL)forward
{
    if (view) {
        NSView *v = forward ? [view nextValidKeyView] : nil;
        if (!forward)
            for (NSView *p = [view previousKeyView]; p && p != view; p = [p previousKeyView])
                if ([p canBecomeKeyView]) {
                    v = p;
                    break;
                }
        if (v)
            return v;
    }
    NSArray *order = [self _keyViewOrder];
    if (![order count])
        return nil;
    NSUInteger i = view ? [order indexOfObjectIdenticalTo:view] : NSNotFound;
    if (i == NSNotFound)
        return forward ? order[0] : [order lastObject];
    NSUInteger n = [order count];
    return order[forward ? (i + 1) % n : (i + n - 1) % n];
}

- (void)selectKeyViewFollowingView:(NSView *)view
{
    NSView *v = [self _keyViewAfter:view forward:YES];
    if (v)
        [self makeFirstResponder:v];
}
- (void)selectKeyViewPrecedingView:(NSView *)view
{
    NSView *v = [self _keyViewAfter:view forward:NO];
    if (v)
        [self makeFirstResponder:v];
}
- (void)selectNextKeyView:(id)sender
{
    [self selectKeyViewFollowingView:[_first isKindOfClass:[NSView class]] ? (NSView *)_first : nil];
}
- (void)selectPreviousKeyView:(id)sender
{
    [self selectKeyViewPrecedingView:[_first isKindOfClass:[NSView class]] ? (NSView *)_first : nil];
}
- (void)recalculateKeyViewLoop {}

/* ---- events -------------------------------------------------------------------------- */

static int button_index(NSEventType t)
{
    switch (t) {
    case NSEventTypeRightMouseDown:
    case NSEventTypeRightMouseDragged:
    case NSEventTypeRightMouseUp:
        return 1;
    case NSEventTypeOtherMouseDown:
    case NSEventTypeOtherMouseDragged:
    case NSEventTypeOtherMouseUp:
        return 2;
    default:
        return 0;
    }
}

/* The view under a point in window coordinates: an open menu overlay
 * takes everything, then the toolbar strip, then the content view. */
- (NSView *)_viewAt:(NSPoint)p
{
    if (_overlay)
        return [_overlay hitTest:p] ?: _overlay;
    if (_sheetHost)
        return _sheetHost;
    NSView *bar = [self _ferryTitleBarRoot];
    if (bar) {
        /* the app's own views there; the title bar's plain views and
         * Ferry's buttons, which the desktop's title bar stands in for,
         * let the click through */
        NSView *v = [bar hitTest:p];
        if (getenv("FERRY_HIT_TRACE"))
            fprintf(stderr, "title bar hit (%g,%g): %s %p\n", p.x, p.y, v ? object_getClassName(v) : "-", (void *)v);
        if (v && [v class] != [NSView class] && ![NSStringFromClass([v class]) isEqualToString:@"FerryWindowButton"])
            return v;
    }
    if (_toolbarView && _toolbarHeight > 0 && ![_toolbarView isHidden]) {
        NSView *v = [_toolbarView hitTest:p];
        if (v)
            return v;
    }
    return [_contentView hitTest:p];
}

- (void)sendEvent:(NSEvent *)e
{
    if ((_closing || _closed) && [e type] != NSEventTypeApplicationDefined)
        return;
    if (ATrackEvent(self, e))      /* tracking areas and cursor rectangles (NSTrackingArea.m) */
        return;
    NSEvent *saved = _current;
    _current = e;
    [self retain];
    NSEventType t = [e type];
    int b = button_index(t);
    if ((t == NSEventTypeLeftMouseDragged || t == NSEventTypeLeftMouseUp) && ADragSessionTakes(e)) {
        if (t == NSEventTypeLeftMouseUp) {
            [_mouseView[0] release];      /* the drag had the release: no mouseUp: */
            _mouseView[0] = nil;
        }
        t = NSEventTypeApplicationDefined;    /* nothing more to do with it */
    }
    switch (t) {
    case NSEventTypeLeftMouseDown:
    case NSEventTypeRightMouseDown:
    case NSEventTypeOtherMouseDown: {
        if (_sheet && !_sheetHost) {
            NSBeep();     /* its sheet, in a window of its own, must be answered first */
            [_sheet makeKeyAndOrderFront:nil];
            break;
        }
        if (![self isKeyWindow] && [self canBecomeKeyWindow])
            [self makeKeyAndOrderFront:nil];
        NSView *v = [self _viewAt:[e locationInWindow]];
        if (getenv("FERRY_EVENT_TRACE"))
            fprintf(stderr, "ferry: mouse down at %.0f,%.0f in %s: %s (key %d, can %d)\n", [e locationInWindow].x,
                    [e locationInWindow].y, object_getClassName(self), v ? object_getClassName(v) : "no view",
                    [self isKeyWindow], [self canBecomeKeyWindow]);
        /* a view that would become first responder asks the views around it first; one that
         * says no (a table, for a text field in a row that isn't selected) takes the click */
        if (v && t == NSEventTypeLeftMouseDown && !_overlay && v != (NSView *)_first && [v acceptsFirstResponder])
            for (NSView *up = [v superview]; up; up = [up superview])
                if (![up validateProposedFirstResponder:v forEvent:e]) {
                    v = up;
                    break;
                }
        [_mouseView[b] release];
        _mouseView[b] = [v retain];
        if (!v)
            break;
        if (t == NSEventTypeLeftMouseDown && !_overlay && v != (NSView *)_first && [v acceptsFirstResponder])
            [self makeFirstResponder:v];
        if (!_overlay && AGestureEvent(self, e, v))   /* a gesture recognizer has it (freemac 1.411) */
            break;
        if (t == NSEventTypeLeftMouseDown)
            [v mouseDown:e];
        else if (t == NSEventTypeRightMouseDown)
            [v rightMouseDown:e];
        else
            [v otherMouseDown:e];
        break;
    }
    case NSEventTypeLeftMouseDragged:
        if (!AGestureEvent(self, e, _mouseView[0]))
            [_mouseView[0] mouseDragged:e];
        break;
    case NSEventTypeRightMouseDragged:
        if (!AGestureEvent(self, e, _mouseView[1]))
            [_mouseView[1] rightMouseDragged:e];
        break;
    case NSEventTypeOtherMouseDragged:
        if (!AGestureEvent(self, e, _mouseView[2]))
            [_mouseView[2] otherMouseDragged:e];
        break;
    case NSEventTypeLeftMouseUp:
    case NSEventTypeRightMouseUp:
    case NSEventTypeOtherMouseUp: {
        NSView *v = _mouseView[b];
        _mouseView[b] = nil;
        if (AGestureEvent(self, e, v))
            ;
        else if (t == NSEventTypeLeftMouseUp)
            [v mouseUp:e];
        else if (t == NSEventTypeRightMouseUp)
            [v rightMouseUp:e];
        else
            [v otherMouseUp:e];
        [v release];
        break;
    }
    case NSEventTypeMouseMoved:
        if (_overlay)
            [_overlay mouseMoved:e];
        else if (_sheetHost)
            [_sheetHost mouseMoved:e];
        else if (_acceptsMoved) {
            NSResponder *r = [[self firstResponder] retain];
            [r mouseMoved:e];
            [r release];
        }
        break;
    case NSEventTypeScrollWheel: {
        NSView *v = [[self _viewAt:[e locationInWindow]] retain];
        [(v ?: (id)self) scrollWheel:e];
        [v release];
        ATrackAfterScroll(self, e);
        break;
    }
    case NSEventTypeKeyDown:
        if (_overlay) {          /* an open menu takes the keys */
            [_overlay keyDown:e];
            break;
        }
        if (([e modifierFlags] & NSEventModifierFlagCommand) && [self performKeyEquivalent:e])
            break;
        /* The responder is held while it handles the key, as a Mac's
         * AppKit holds what it's working with: Return in Qt's file dialog
         * closed the dialog, whose view went in an autorelease pool drained
         * inside its own keyDown:, which then wrote into it, and the app
         * crashed later on the damaged memory (freemac 1.392, Sigil). The
         * mouse's view was held already. */
        {
            NSResponder *r = [[self firstResponder] retain];
            [r keyDown:e];
            [r release];
        }
        break;
    case NSEventTypeKeyUp:
        if (_overlay)
            break;
        {
            NSResponder *r = [[self firstResponder] retain];
            [r keyUp:e];
            [r release];
        }
        break;
    case NSEventTypeFlagsChanged: {
        NSResponder *r = [[self firstResponder] retain];
        [r flagsChanged:e];
        [r release];
        break;
    }
    default:
        break;
    }
    _current = saved;
    [self release];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if ([_contentView performKeyEquivalent:event])
        return YES;
    return _toolbarView && _toolbarHeight > 0 && [_toolbarView performKeyEquivalent:event];
}

/* The end of the responder chain for keys: Return and Escape press the
 * window's default and cancel buttons (the ones whose key equivalent is
 * Return or Escape), and Tab moves between key views. A key with Command
 * that comes this far is offered as a key equivalent again, to the window's
 * views and then the menus: a Flutter app takes every key first and passes
 * on the ones it doesn't use by sending them here, so its menus' keys
 * (Command-Q) work only this way (freemac 1.360, AppFlowy). */
- (void)keyDown:(NSEvent *)event
{
    NSString *c = [event charactersIgnoringModifiers];
    unichar ch = [c length] ? [c characterAtIndex:0] : 0;
    if (([event modifierFlags] & NSEventModifierFlagCommand) &&
        ([self performKeyEquivalent:event] || [[NSApp mainMenu] performKeyEquivalent:event]))
        return;
    if (ch == NSCarriageReturnCharacter || ch == NSEnterCharacter || ch == 0x1b) {
        if ([self performKeyEquivalent:event])
            return;
    } else if (ch == NSTabCharacter && !([event modifierFlags] & NSEventModifierFlagShift)) {
        [self selectNextKeyView:nil];
        return;
    } else if (ch == NSBackTabCharacter || ch == NSTabCharacter) {
        [self selectPreviousKeyView:nil];
        return;
    }
    [super keyDown:event];
}

- (void)postEvent:(NSEvent *)event atStart:(BOOL)atStart { [NSApp postEvent:event atStart:atStart]; }
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask
{
    return [self nextEventMatchingMask:mask untilDate:[NSDate distantFuture] inMode:NSDefaultRunLoopMode dequeue:YES];
}
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)date inMode:(NSRunLoopMode)mode
                           dequeue:(BOOL)dequeue
{
    return [NSApp nextEventMatchingMask:mask untilDate:date inMode:mode dequeue:dequeue];
}

/* ---- GTK's side ------------------------------------------------------------------------ */

static int on_draw(GtkWidget *w, cairo_t *cr, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        int width = gtk_widget_get_allocated_width(w), height = gtk_widget_get_allocated_height(w);
        A_REPORTING([win _allocated:NSMakeSize(width, height)]; [win _ensureBacking]; [win displayIfNeeded];)
        if (win->_backing) {
            /* a see-through window's backing replaces what is there,
             * alpha and all */
            if (win->_seeThrough)
                cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
            cairo_set_source_surface(cr, win->_backing, 0, 0);
            cairo_paint(cr);
        }
    }
    return 1;
}

static void on_size(GtkWidget *w, GdkRectangle *r, void *data)
{
    @autoreleasepool {
        A_REPORTING([(NSWindow *)data _allocated:NSMakeSize(r->width, r->height)];)
    }
}
static int on_configure(GtkWidget *w, GdkEvent *e, void *data)
{
    int x = 0, y = 0;
    gtk_window_get_position(w, &x, &y);
    @autoreleasepool {
        A_REPORTING([(NSWindow *)data _gtkMovedTo:x y:y];)
    }
    return 0;
}

static NSPoint location(NSWindow *win, const GdkEvent *e, unsigned *state)
{
    double x = 0, y = 0;
    gdk_event_get_coords(e, &x, &y);
    if (state)
        gdk_event_get_state(e, state);
    NSPoint p = NSMakePoint(x, win->_frame.size.height - y);
    return p;
}

static NSUInteger buttons_from(unsigned state)
{
    NSUInteger b = 0;
    if (state & GDK_BUTTON1_MASK)
        b |= 1;
    if (state & GDK_BUTTON3_MASK)
        b |= 2;
    if (state & GDK_BUTTON2_MASK)
        b |= 4;
    return b;
}

/* A button event carries the time it happened, not the time it was read,
 * so a quick click stays quick however long the app took to read it. Only
 * buttons: stamping motion and keys as well left GTK ignoring the first
 * click on a new dialog and clicks on tree expanders (GnuCash, freemac 1.337). */
static NSEvent *stamped(NSEvent *event, GdkEvent *e)
{
    AEventSetTime(event, AEventTimeFromServer(gdk_event_get_time(e)));
    return event;
}

static int on_button(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        if ([win _ferryIgnoresMouse])
            return 1;
        int type = gdk_event_get_event_type(e);
        if (type == GDK_2BUTTON_PRESS || type == GDK_3BUTTON_PRESS)
            return 1;   /* counted below from the single presses */
        unsigned state = 0, button = 1;
        NSPoint p = location(win, e, &state);
        gdk_event_get_button(e, &button);
        NSInteger b = button == 1 ? 0 : button == 3 ? 1 : 2;
        BOOL down = type == GDK_BUTTON_PRESS;
        NSEventModifierFlags flags = AModifiersFromGdk(state);
        if (down) {
            NSTimeInterval t = gdk_event_get_time(e) / 1000.0;
            if (b == win->_lastButton && t - win->_lastClickTime <= [NSEvent doubleClickInterval] &&
                fabs(p.x - win->_lastClickPoint.x) <= 4 && fabs(p.y - win->_lastClickPoint.y) <= 4)
                win->_clicks++;
            else
                win->_clicks = 1;
            win->_lastButton = b;
            win->_lastClickTime = t;
            win->_lastClickPoint = p;
        }
        static const NSEventType types[2][3] = {
            {NSEventTypeLeftMouseUp, NSEventTypeRightMouseUp, NSEventTypeOtherMouseUp},
            {NSEventTypeLeftMouseDown, NSEventTypeRightMouseDown, NSEventTypeOtherMouseDown},
        };
        NSUInteger pressed = buttons_from(state);
        NSUInteger bit = b == 0 ? 1 : b == 1 ? 2 : 4;
        pressed = down ? pressed | bit : pressed & ~bit;
        ASetMouseLocation([win convertPointToScreen:p], pressed);
        ASetCurrentModifiers(flags);
        /* A Mac numbers the right button 1 and the middle one 2, the other
         * way round from X11; back and forward (X11's 8 and 9) are 3 and 4.
         * pugl (Cardinal) goes by the number, not the event type (freemac 1.334). */
        NSInteger number = button == 1 ? 0 : button == 3 ? 1 : button == 2 ? 2 : button >= 8 ? (NSInteger)button - 5
                                                                                          : (NSInteger)button - 1;
        AEnqueueEvent(stamped(AMouseEvent(types[down][b], p, flags, win, win->_clicks, number), e));
    }
    return 1;
}

static int on_motion(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        if ([win _ferryIgnoresMouse])
            return 1;
        unsigned state = 0;
        NSPoint p = location(win, e, &state);
        ASetMouseLocation([win convertPointToScreen:p], buttons_from(state));
        NSEventType type = state & GDK_BUTTON1_MASK   ? NSEventTypeLeftMouseDragged
                           : state & GDK_BUTTON3_MASK ? NSEventTypeRightMouseDragged
                           : state & GDK_BUTTON2_MASK ? NSEventTypeOtherMouseDragged
                                                      : NSEventTypeMouseMoved;
        if (type == NSEventTypeMouseMoved && !win->_acceptsMoved && !win->_overlay && !ATrackingWantsMoves(win))
            return 1;
        AEnqueueEvent(AMouseEvent(type, p, AModifiersFromGdk(state), win, 0, type == NSEventTypeRightMouseDragged));
    }
    return 1;
}

/* The pointer leaving the window: what tracking areas it was in are left. */
static int on_leave(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        AEnqueueEvent(ATrackingWindowExitEvent(win, location(win, e, NULL)));
    }
    return 0;
}

static int on_scroll(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        if ([win _ferryIgnoresMouse])
            return 1;
        unsigned state = 0;
        NSPoint p = location(win, e, &state);
        int direction = GDK_SCROLL_SMOOTH;
        double dx = 0, dy = 0;
        gdk_event_get_scroll_direction(e, &direction);
        BOOL precise = NO;
        if (direction == GDK_SCROLL_SMOOTH) {
            gdk_event_get_scroll_deltas(e, &dx, &dy);
            precise = YES;
        } else {
            dx = direction == GDK_SCROLL_LEFT ? -1 : direction == GDK_SCROLL_RIGHT ? 1 : 0;
            dy = direction == GDK_SCROLL_UP ? -1 : direction == GDK_SCROLL_DOWN ? 1 : 0;
        }
        /* a Mac's deltas are positive scrolling up and left */
        AEnqueueEvent(AScrollEvent(p, AModifiersFromGdk(state), win, -dx, -dy, precise));
    }
    return 1;
}

static unsigned modifier_bit(unsigned keyval)
{
    switch (keyval) {
    case 0xffe1: case 0xffe2: return GDK_SHIFT_MASK;
    case 0xffe3: case 0xffe4: return GDK_CONTROL_MASK;
    case 0xffe5: return GDK_LOCK_MASK;
    case 0xffe9: case 0xffea: return GDK_MOD1_MASK;
    case 0xffe7: case 0xffe8: return GDK_META_MASK;
    case 0xffeb: case 0xffec: return GDK_SUPER_MASK;
    }
    return 0;
}

/* Apps built on GTK's own Mac backend take a Mac's Command key as GTK's
 * Meta and its Control key as Control, and some ported from Linux bind their
 * shortcuts to Control (Rnote's undo is Control-Z on a Mac too). Here the
 * Ctrl key is Command, so a key that one of the app's Control shortcuts
 * names, and none of its Meta ones, reaches it with Control instead: the
 * shortcut works as it does on Linux, and Ctrl with any other key is still
 * Command (freemac 1.350). The app's GTK is asked for its shortcuts. */
struct app_gtk {
    void *(*app_default)(void);
    unsigned long (*app_type)(void);
    int (*is_a)(void *, unsigned long);
    char **(*actions_for)(void *, const char *);
    char *(*name)(unsigned, unsigned);
    void (*strfreev)(char **);
    void (*free)(void *);
};

/* a symbol of the app's own GLib, GIO or GTK: first from a library beside
 * its GTK, then from any of its libraries (never from this system's own) */
static void *app_gtk_symbol(const char *dir, size_t dirlen, const char *symbol)
{
    for (int pass = 0; pass < 2; pass++)
        for (uint32_t i = 0; i < _dyld_image_count(); i++) {
            const char *name = _dyld_get_image_name(i);
            if (!name || (pass == 0 && (strncmp(name, dir, dirlen) || strchr(name + dirlen, '/'))))
                continue;
            const char *base = strrchr(name, '/');
            base = base ? base + 1 : name;
            if (strncmp(base, "libg", 4))
                continue;
            void *h = dlopen(name, RTLD_LAZY | RTLD_NOLOAD);
            void *f = h ? dlsym(h, symbol) : NULL;
            if (f)
                return f;
        }
    return NULL;
}

static struct app_gtk *app_gtk(void)
{
    static struct app_gtk g;
    static int looked;
    if (looked)
        return g.name ? &g : NULL;
    looked = 1;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        const char *base = name ? strrchr(name, '/') : NULL;
        base = base ? base + 1 : name;
        if (!base || (strncmp(base, "libgtk-4.", 9) && strncmp(base, "libgtk-3.", 9) &&
                      strncmp(base, "libgtk-quartz-3.", 16)))
            continue;
        size_t dirlen = (size_t)(base - name);
        g.app_default = (void *(*)(void))app_gtk_symbol(name, dirlen, "g_application_get_default");
        g.app_type = (unsigned long (*)(void))app_gtk_symbol(name, dirlen, "gtk_application_get_type");
        g.is_a = (int (*)(void *, unsigned long))app_gtk_symbol(name, dirlen, "g_type_check_instance_is_a");
        g.actions_for = (char **(*)(void *, const char *))app_gtk_symbol(name, dirlen, "gtk_application_get_actions_for_accel");
        g.name = (char *(*)(unsigned, unsigned))app_gtk_symbol(name, dirlen, "gtk_accelerator_name");
        g.strfreev = (void (*)(char **))app_gtk_symbol(name, dirlen, "g_strfreev");
        g.free = (void (*)(void *))app_gtk_symbol(name, dirlen, "g_free");
        if (g.app_default && g.app_type && g.is_a && g.actions_for && g.name && g.strfreev && g.free)
            return &g;
        if (getenv("FERRY_KEY_TRACE"))
            fprintf(stderr, "ferry: %s lacks some of what its shortcuts need\n", name);
        memset(&g, 0, sizeof g);
    }
    return NULL;
}

/* GDK's modifier bits, the same in GTK 3 and 4 */
enum { AGTK_SHIFT = 1 << 0, AGTK_CONTROL = 1 << 2, AGTK_ALT = 1 << 3, AGTK_META = 1 << 28 };

/* whether the app itself (not GTK's own text and window actions) has a
 * shortcut on this key with these modifiers */
static BOOL app_has_shortcut(struct app_gtk *g, void *app, unsigned key, unsigned mods)
{
    char *accel = g->name(key, mods);
    char **actions = accel ? g->actions_for(app, accel) : NULL;
    static const char *gtks[] = { "text.", "gtkinternal.", "clipboard.", "selection.", "misc.", "menu.", NULL };
    BOOL found = NO;
    for (size_t i = 0; actions && actions[i] && !found; i++) {
        BOOL gtk = NO;
        for (int j = 0; gtks[j] && !gtk; j++)
            gtk = strncmp(actions[i], gtks[j], strlen(gtks[j])) == 0;
        if (getenv("FERRY_KEY_TRACE"))
            fprintf(stderr, "ferry:   %s is %s%s\n", accel, actions[i], gtk ? " (GTK's own)" : "");
        found = !gtk;
    }
    if (actions)
        g->strfreev(actions);
    g->free(accel);
    return found;
}

static BOOL app_binds_control(unsigned keyval, unsigned state)
{
    struct app_gtk *g = app_gtk();
    void *app = g ? g->app_default() : NULL;
    if (!app || !g->is_a(app, g->app_type()))
        return NO;
    unsigned mods = (state & GDK_SHIFT_MASK ? AGTK_SHIFT : 0) | (state & GDK_MOD1_MASK ? AGTK_ALT : 0);
    unsigned key = gdk_keyval_to_lower(keyval);
    BOOL control = app_has_shortcut(g, app, key, mods | AGTK_CONTROL);
    BOOL command = control && app_has_shortcut(g, app, key, mods | AGTK_META);
    if (getenv("FERRY_KEY_TRACE"))
        fprintf(stderr, "ferry: the app's own shortcuts on key 0x%x: Control %d, Command %d\n", key, control, command);
    return control && !command;
}

static int on_key(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        unsigned keyval = 0, state = 0;
        uint16_t hardware = 0;
        gdk_event_get_keyval(e, &keyval);
        gdk_event_get_keycode(e, &hardware);
        gdk_event_get_state(e, &state);
        /* Keys go to the key window, as on a Mac, even when the X server
         * gave them to a window that can't be key: with no window manager
         * the keyboard follows the pointer, and a code editor's list of
         * completions that opened under it took every key after the first,
         * which went nowhere (OpenSCAD, freemac 1.383). The main window
         * stands in when that focus cost the key window its key. */
        NSWindow *keyWin = key_window ?: main_window;    /* the pop-up's focus may have cost it key */
        if (keyWin && keyWin != win && ![win isKeyWindow] && ![win canBecomeKeyWindow] && keyWin->_gtk && keyWin->_visible) {
            win = keyWin;
            w = keyWin->_gtk;
        }
        /* a GTK view inside the window (a web view) that has the keyboard
         * takes its keys, all but the menus' Command keys */
        GtkWidget *focus = gtk_window_get_focus(w);
        if (getenv("FERRY_KEY_TRACE"))
            fprintf(stderr, "ferry: key %#x (%u) in %p: key window %d, focus %p %s (area %p), first responder %s\n", keyval, hardware,
                    (void *)win, [win isKeyWindow], (void *)focus, focus ? g_type_name(**(size_t **)focus) : "-", (void *)win->_area, object_getClassName([win firstResponder]));
        if (focus && focus != win->_area && !(AModifiersFromGdk(state) & NSEventModifierFlagCommand))
            return 0;
        BOOL down = gdk_event_get_event_type(e) == 8;    /* GDK_KEY_PRESS */
        unsigned short code = AMacKeyCode(hardware);
        unsigned bit = modifier_bit(keyval);
        if (bit) {
            /* GDK's state is from before this key; a Mac reports the new flags */
            unsigned now = down ? state | bit : state & ~bit;
            if (bit == GDK_LOCK_MASK)
                now = state ^ (down ? bit : 0);
            NSEventModifierFlags flags = AModifiersFromGdk(now);
            ASetCurrentModifiers(flags);
            AEnqueueEvent(AKeyEvent(NSEventTypeFlagsChanged, flags, win, @"", @"", NO, code));
            return 1;
        }
        NSNumber *key = @(hardware);
        BOOL repeat = down && [win->_keysDown containsObject:key];
        if (down)
            [win->_keysDown addObject:key];
        else
            [win->_keysDown removeObject:key];
        NSEventModifierFlags flags = AModifiersFromGdk(state);
        ASetCurrentModifiers(flags);
        NSString *chars = ACharactersForKeyval(keyval, state, NO);
        NSString *plain = ACharactersForKeyval(keyval, state, YES);
        if (flags & NSEventModifierFlagCommand)
            plain = [plain lowercaseString];
        if ((flags & NSEventModifierFlagCommand) && !(flags & NSEventModifierFlagControl) &&
            app_binds_control(keyval, state)) {
            flags = (flags & ~NSEventModifierFlagCommand) | NSEventModifierFlagControl;
            uint32_t u = gdk_keyval_to_unicode(gdk_keyval_to_lower(keyval));
            if (u >= 'a' && u <= 'z') {
                unichar c = (unichar)(u - 'a' + 1);
                chars = [NSString stringWithCharacters:&c length:1];
            }
        }
        if ([chars length] == 1 && [chars characterAtIndex:0] >= 0xF700)
            flags |= NSEventModifierFlagFunction;
        AEnqueueEvent(AKeyEvent(down ? NSEventTypeKeyDown : NSEventTypeKeyUp, flags, win, chars, plain, repeat, code));
    }
    return 1;
}

static int on_delete(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        A_REPORTING([(NSWindow *)data performClose:nil];)
    }
    return 1;   /* AppKit decides; GTK mustn't destroy the window itself */
}

static int on_focus_in(GtkWidget *w, GdkEvent *e, void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        if (getenv("FERRY_FOCUS_TRACE"))
            fprintf(stderr, "ferry: focus into %p (%s, can be key %d)\n", (void *)win, object_getClassName(win), [win canBecomeKeyWindow]);
        /* While a window runs modal, the keys stay with it, as on a Mac:
         * a window under it that the desktop focused (a click on it, or a
         * window manager's own choice) hands the focus back and doesn't
         * become key (freemac 1.439). */
        NSWindow *modal = [NSApp modalWindow];
        BOOL works = [win respondsToSelector:@selector(worksWhenModal)] && [(NSPanel *)win worksWhenModal];
        if (!works && AStaysUnderModal(win) && modal->_gtk && [modal canBecomeKeyWindow]) {
            if (!gtk_window_has_toplevel_focus(modal->_gtk))
                gtk_window_present(modal->_gtk);
            return 0;
        }
        A_REPORTING([win makeKeyWindow]; [win makeMainWindow];)
    }
    return 0;
}

/* Whether the keyboard focus is now in one of the app's own windows that
 * can't become key: a pop-up menu or tooltip that a window manager focused
 * anyway. The key window keeps its keys then, as on a Mac. Where the focus
 * follows the pointer (an X server with no window manager, or one set up
 * that way), a pop-up that opens under the pointer takes it without being
 * focused at all: Qt's combo box list opened under the click and closed
 * at once, as its window lost key. */
static BOOL focus_in_keyless_window(void)
{
    GdkWindow *under = NULL;
    GdkDisplay *display = gdk_display_get_default();
    void *seat = display ? gdk_display_get_default_seat(display) : NULL;
    void *pointer = seat ? gdk_seat_get_pointer(seat) : NULL;
    if (pointer && (under = gdk_device_get_window_at_position(pointer, NULL, NULL)))
        under = gdk_window_get_toplevel(under);
    for (NSWindow *w in all_windows) {
        if (!w->_gtk || !w->_visible || [w canBecomeKeyWindow])
            continue;
        if (gtk_window_has_toplevel_focus(w->_gtk))
            return YES;
        if (under && gtk_widget_get_window(w->_gtk) == under)
            return YES;
    }
    return NO;
}

/* The focus moves out first and into its new window after, so whether the
 * key window really lost its keys is asked once both have happened. */
static int resign_if_focus_left(void *data)
{
    @autoreleasepool {
        NSWindow *win = data;
        BOOL still = win->_gtk && gtk_window_has_toplevel_focus(win->_gtk);
        if (getenv("FERRY_FOCUS_TRACE"))
            fprintf(stderr, "ferry: focus left %p? still %d, keyless %d, key %p\n", (void *)win, still, focus_in_keyless_window(), (void *)key_window);
        if (!still && !focus_in_keyless_window() &&
            (key_window == win || (key_window && key_window == win->_sheet && win->_sheet->_hostedSheet)))
            A_REPORTING([key_window resignKeyWindow];)
        [win release];
    }
    return 0;
}

static int on_focus_out(GtkWidget *w, GdkEvent *e, void *data)
{
    NSWindow *win = data;
    if (getenv("FERRY_FOCUS_TRACE"))
        fprintf(stderr, "ferry: focus out of %p (%s, can be key %d)\n", (void *)win, object_getClassName(win), [win canBecomeKeyWindow]);
    if (key_window == win || (key_window && key_window == win->_sheet && win->_sheet->_hostedSheet))
        g_timeout_add(0, (GSourceFunc)resign_if_focus_left, [win retain]);
    else if (key_window && key_window->_gtk && ![win canBecomeKeyWindow])
        /* the focus leaves a pop-up that held it for the key window (see
         * focus_in_keyless_window): asked again for the key window */
        g_timeout_add(0, (GSourceFunc)resign_if_focus_left, [key_window retain]);
    return 0;
}
@end

NSWindow *AKeyWindow(void) { return key_window; }
NSWindow *AMainWindow(void) { return main_window; }

/* As on a Mac, the windows are sent -update once after each event the
 * app handles (and after one is shown, or a hotkey is pressed), not on
 * every turn of the run loop: a window whose -update marks it for display
 * (Flycut's bezel sets its background colour there) would otherwise be
 * updated again by its own redraw, without end. */
static BOOL windows_need_update = YES;
void AWindowsNeedUpdate(void) { windows_need_update = YES; }
void AWindowsUpdate(void)
{
    windows_need_update = NO;
    for (NSWindow *w in [[all_windows copy] autorelease])
        if ([w isVisible])
            [w update];
}
/* Ferry's own parts that follow the windows on every turn (WebKit's
 * embedded pages, placed over their views) hear this, once a turn for each
 * window shown, whether or not the windows were sent -update. */
static NSNotificationName const AWindowTurnNotification = @"AWindowTurnNotification";
void AWindowsDisplayIfNeeded(void)
{
    if (windows_need_update)
        AWindowsUpdate();
    for (NSWindow *w in [[all_windows copy] autorelease])
        if ([w isVisible]) {
            [[NSNotificationCenter defaultCenter] postNotificationName:AWindowTurnNotification object:w];
            [w displayIfNeeded];
        }
}

@implementation NSPanel {
    BOOL _floating, _keyOnlyIfNeeded, _worksWhenModal;
}
- (BOOL)isFloatingPanel { return _floating; }
- (void)setFloatingPanel:(BOOL)flag
{
    _floating = flag;
    [self setLevel:flag ? NSFloatingWindowLevel : NSNormalWindowLevel];   /* as on a Mac */
}
- (BOOL)becomesKeyOnlyIfNeeded { return _keyOnlyIfNeeded; }
- (void)setBecomesKeyOnlyIfNeeded:(BOOL)flag { _keyOnlyIfNeeded = flag; }
- (BOOL)worksWhenModal { return _worksWhenModal; }
- (void)setWorksWhenModal:(BOOL)flag { _worksWhenModal = flag; }

/* Escape that nothing in the panel took closes it, as a panel with a
 * close button does on a Mac (freemac 1.404, TextMate's Find window). */
- (void)cancelOperation:(id)sender
{
    if ([self styleMask] & NSWindowStyleMaskClosable)
        [self performClose:sender];
    else
        [[self nextResponder] doCommandBySelector:@selector(cancelOperation:)];
}
@end

/* Whether a modal session in the window keeps the app from quitting: YES,
 * unless the app says otherwise. Ferry quits as asked either way; the
 * setting is kept for the app to read back (freemac 1.379, Sloth). */
static char prevents_termination_key;
@implementation NSWindow (NSPreventsTermination)
- (BOOL)preventsApplicationTerminationWhenModal
{
    NSNumber *n = objc_getAssociatedObject(self, &prevents_termination_key);
    return n ? [n boolValue] : YES;
}
- (void)setPreventsApplicationTerminationWhenModal:(BOOL)flag
{
    objc_setAssociatedObject(self, &prevents_termination_key, @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* ---- a sheet shown in its window ------------------------------------------------------- */

@interface NSWindow (FerrySheetHosting)
- (NSRect)_sheetRect;
- (BOOL)_rootViewsNeedDisplay;
- (void)_drawSheetContentInContext:(CGContextRef)ctx screen:(BOOL)screen;
@end

/* Covers the whole window, above its content and toolbar: draws the sheet
 * hanging from the top edge, with a shadow, and passes it the mouse events
 * that fall on it, in its own coordinates. */
@interface ASheetHost : NSView
@end
@implementation ASheetHost {
    BOOL _inside[3];
}
- (NSWindow *)_sheet { return [[self window] attachedSheet]; }
- (NSView *)hitTest:(NSPoint)p { return NSPointInRect(p, [self frame]) ? self : nil; }
- (BOOL)_needsDisplayAnywhere { return [super _needsDisplayAnywhere] || [[self _sheet] _rootViewsNeedDisplay]; }

/* The panel: square at the top, where it comes out from under the
 * toolbar, rounded at the bottom. */
static NSBezierPath *sheet_shape(NSRect r, CGFloat radius)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(NSMinX(r), NSMaxY(r))];
    [p lineToPoint:NSMakePoint(NSMinX(r), NSMinY(r) + radius)];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(NSMinX(r) + radius, NSMinY(r) + radius) radius:radius
                              startAngle:180 endAngle:270];
    [p lineToPoint:NSMakePoint(NSMaxX(r) - radius, NSMinY(r))];
    [p appendBezierPathWithArcWithCenter:NSMakePoint(NSMaxX(r) - radius, NSMinY(r) + radius) radius:radius
                              startAngle:270 endAngle:360];
    [p lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r))];
    [p closePath];
    return p;
}

- (void)drawRect:(NSRect)dirty
{
    NSWindow *w = [self window], *s = [self _sheet];
    if (!s)
        return;
    NSRect r = [w _sheetRect];
    for (int i = 8; i >= 1; i--) {
        [[NSColor colorWithWhite:0 alpha:0.025] setFill];
        [sheet_shape(NSMakeRect(NSMinX(r) - i, NSMinY(r) - i - 2, r.size.width + 2 * i, r.size.height + i + 2),
                     10 + i) fill];
    }
    NSBezierPath *panel = sheet_shape(r, 10);
    [[s backgroundColor] setFill];
    [panel fill];
    NSGraphicsContext *gc = [NSGraphicsContext currentContext];
    CGContextRef ctx = [gc CGContext];
    CGContextSaveGState(ctx);
    [panel addClip];
    CGContextTranslateCTM(ctx, r.origin.x, r.origin.y);
    [s _drawSheetContentInContext:ctx screen:[gc isDrawingToScreen]];
    CGContextRestoreGState(ctx);
    [[NSColor colorWithWhite:0 alpha:0.2] setStroke];
    [panel setLineWidth:0.5];
    [panel stroke];
}

static int button_of(NSEventType t)
{
    return t == NSEventTypeRightMouseDown || t == NSEventTypeRightMouseDragged || t == NSEventTypeRightMouseUp ? 1
           : t == NSEventTypeOtherMouseDown || t == NSEventTypeOtherMouseDragged || t == NSEventTypeOtherMouseUp
               ? 2
               : 0;
}

- (void)_forward:(NSEvent *)e
{
    NSWindow *s = [self _sheet];
    if (!s)
        return;
    NSRect r = [[self window] _sheetRect];
    NSPoint p = [e locationInWindow];
    p = NSMakePoint(p.x - r.origin.x, p.y - r.origin.y);
    NSEvent *f = [e type] == NSEventTypeScrollWheel
                     ? AScrollEvent(p, [e modifierFlags], s, [e scrollingDeltaX], [e scrollingDeltaY],
                                    [e hasPreciseScrollingDeltas])
                     : AMouseEvent([e type], p, [e modifierFlags], s, [e clickCount], [e buttonNumber]);
    [s sendEvent:f];
}
- (void)_down:(NSEvent *)e
{
    int b = button_of([e type]);
    _inside[b] = NSPointInRect([e locationInWindow], [[self window] _sheetRect]);
    if (_inside[b])
        [self _forward:e];
    else
        NSBeep();   /* the window waits for its sheet */
}
- (void)_moved:(NSEvent *)e
{
    if (_inside[button_of([e type])])
        [self _forward:e];
}
- (void)_up:(NSEvent *)e
{
    int b = button_of([e type]);
    if (_inside[b])
        [self _forward:e];
    _inside[b] = NO;
}
- (void)mouseDown:(NSEvent *)e { [self _down:e]; }
- (void)rightMouseDown:(NSEvent *)e { [self _down:e]; }
- (void)otherMouseDown:(NSEvent *)e { [self _down:e]; }
- (void)mouseDragged:(NSEvent *)e { [self _moved:e]; }
- (void)rightMouseDragged:(NSEvent *)e { [self _moved:e]; }
- (void)otherMouseDragged:(NSEvent *)e { [self _moved:e]; }
- (void)mouseUp:(NSEvent *)e { [self _up:e]; }
- (void)rightMouseUp:(NSEvent *)e { [self _up:e]; }
- (void)otherMouseUp:(NSEvent *)e { [self _up:e]; }
- (void)mouseMoved:(NSEvent *)e
{
    if (NSPointInRect([e locationInWindow], [[self window] _sheetRect]))
        [self _forward:e];
}
- (void)scrollWheel:(NSEvent *)e
{
    if (NSPointInRect([e locationInWindow], [[self window] _sheetRect]))
        [self _forward:e];
}
@end

/* Screen updates: counted, and nothing waits on them here, since each
 * window shows its whole frame at once. */
static int screen_updates_disabled;
void NSDisableScreenUpdates(void) { screen_updates_disabled++; }
void NSEnableScreenUpdates(void)
{
    if (screen_updates_disabled > 0)
        screen_updates_disabled--;
}

/* Where a nib's window starts (freemac 1.229). Interface Builder keeps the
 * window's rect on the screen it was designed on, and which screen edges
 * its place is fixed to (the xib's initial-position struts). On this
 * screen, an axis with a fixed edge keeps the window's distance from it
 * (the left or the bottom when both are fixed, the origin a Mac's
 * coordinates start from); an axis with neither keeps its place in
 * proportion to the room the window has. */
NSRect AInitialWindowRect(NSRect rect, NSRect design, unsigned mask)
{
    if (design.size.width <= 0 || design.size.height <= 0)
        return rect;
    NSRect screen = AScreenFrame(YES);
    CGFloat x = rect.origin.x - design.origin.x, y = rect.origin.y - design.origin.y;
    if (mask & 1)
        ;
    else if (mask & 2)
        x = screen.size.width - (design.size.width - x);
    else if (design.size.width > rect.size.width)
        x = x / (design.size.width - rect.size.width) * fmax(screen.size.width - rect.size.width, 0);
    if (mask & 8)
        ;
    else if (mask & 4)
        y = screen.size.height - (design.size.height - y);
    else if (design.size.height > rect.size.height)
        y = y / (design.size.height - rect.size.height) * fmax(screen.size.height - rect.size.height, 0);
    rect.origin = NSMakePoint(floor(screen.origin.x + x), floor(screen.origin.y + y));
    return rect;
}
