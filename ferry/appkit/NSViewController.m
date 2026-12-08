/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: NSWindowController and NSViewController. Our own code,
 * written from Apple's public documentation. Each controller loads its nib
 * the first time its window or view is asked for, as File's Owner, keeps
 * the nib's top-level objects alive, and takes its place in the responder
 * chain: a window's next responder is its window controller, and a view
 * controller comes between its view and the view's superview. A window
 * controller of a document shows the document's name and edited state in
 * its window, and when its window closes, closes the document too if it
 * was the document's last window (or shouldCloseDocument is set), else
 * leaves the document. Built without ARC. */
#import "AInternal.h"
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

/* What a window controller tells its document (an NSDocument, or an
 * app's own class) about loading its nib. */
@interface NSObject (FerryDocumentNibLoading)
- (void)windowControllerWillLoadNib:(NSWindowController *)wc;
- (void)windowControllerDidLoadNib:(NSWindowController *)wc;
- (NSString *)displayName;
- (NSArray *)windowControllers;
- (void)removeWindowController:(NSWindowController *)wc;
- (void)close;
- (BOOL)isDocumentEdited;
- (NSURL *)fileURL;
- (BOOL)_isClosing;
@end

/* Loads a nib with owner as File's Owner; nil if it isn't there. */
static NSArray *load_nib(NSString *name, NSString *path, NSBundle *bundle, id owner)
{
    NSNib *nib = path ? [[NSNib alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path]]
                      : [[NSNib alloc] initWithNibNamed:name bundle:bundle ?: [NSBundle mainBundle]];
    NSArray *top = nil;
    BOOL ok = [nib instantiateWithOwner:owner topLevelObjects:&top];
    [nib release];
    return ok ? (top ?: @[]) : nil;
}

/* ---- NSWindowController --------------------------------------------------------------- */

@implementation NSWindowController {
    NSWindow *_window;
    NSString *_nibName, *_nibPath, *_autosaveName;
    id _owner;               /* not retained */
    id _document;            /* not retained, as on a Mac */
    NSArray *_topLevel;
    NSViewController *_contentViewController;
    NSStoryboard *_storyboard;
    BOOL _cascades, _closesWithDocument, _loading, _storyboardWindowPending;
}

- (instancetype)init { return [self initWithWindow:nil]; }
- (instancetype)initWithWindow:(NSWindow *)window
{
    if ((self = [super init])) {
        _cascades = YES;
        [self setWindow:window];
    }
    return self;
}
- (instancetype)initWithWindowNibName:(NSNibName)name { return [self initWithWindowNibName:name owner:nil]; }
- (instancetype)initWithWindowNibName:(NSNibName)name owner:(id)owner
{
    if ((self = [self initWithWindow:nil])) {
        _nibName = [name copy];
        _owner = owner ?: self;
    }
    return self;
}
- (instancetype)initWithWindowNibPath:(NSString *)path owner:(id)owner
{
    if ((self = [self initWithWindow:nil])) {
        _nibPath = [path copy];
        _nibName = [[[path lastPathComponent] stringByDeletingPathExtension] copy];
        _owner = owner ?: self;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [self initWithWindow:nil]) && [coder containsValueForKey:@"NSWindowNibName"])
        _nibName = [[coder decodeObjectForKey:@"NSWindowNibName"] copy];
    if (_nibName)
        _owner = self;
    /* From a storyboard: the window is in the same nib (freemac 1.260). */
    if (self && [coder containsValueForKey:@"IBWindowTemplate"]) {
        _storyboard = [AStoryboardLoading() retain];
        id w = [coder decodeObjectForKey:@"IBWindowTemplate"];
        if ([w isKindOfClass:[NSWindow class]]) {
            [self setWindow:w];
            _storyboardWindowPending = YES;
        }
    }
    if (self)
        AStoryboardKeepSegues(self, coder);
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:_nibName forKey:@"NSWindowNibName"]; }

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if ([_window nextResponder] == self)
        [_window setNextResponder:nil];
    if ([_window _windowController] == self)
        [_window _setWindowController:nil];
    [_window release];
    [_nibName release];
    [_nibPath release];
    [_autosaveName release];
    [_topLevel release];
    [_contentViewController release];
    [_storyboard release];
    [super dealloc];
}

- (NSString *)windowNibName { return _nibName; }
- (NSString *)windowNibPath
{
    if (_nibPath)
        return _nibPath;
    NSString *name = [self windowNibName];
    return name ? [[NSBundle bundleForClass:[[self owner] class]] pathForResource:name ofType:@"nib"] : nil;
}
/* a controller made with -initWithWindow: owns the nib a subclass names (1.225) */
- (id)owner { return _owner ?: self; }
- (BOOL)isWindowLoaded { return _window != nil; }

- (void)windowWillLoad {}
- (void)windowDidLoad {}

/* A controller a storyboard made has its window from the start, so it is
 * never loaded through -window; once its scene is made it hears
 * windowDidLoad all the same, as on a Mac, where apps size and set up
 * their windows there (NetNewsWire) (freemac 1.278). */
- (void)_storyboardSceneDidLoad
{
    if (!_storyboardWindowPending || !_window)
        return;
    _storyboardWindowPending = NO;
    AStoryboardPerformTriggered(self, @"IBSegueTriggerWindowDidLoad");
    [self windowDidLoad];
}
/* a storyboard's segues from it (freemac 1.278) */
- (void)prepareForSegue:(NSStoryboardSegue *)segue sender:(id)sender {}
- (BOOL)shouldPerformSegueWithIdentifier:(NSStoryboardSegueIdentifier)identifier sender:(id)sender { return YES; }
- (void)performSegueWithIdentifier:(NSStoryboardSegueIdentifier)identifier sender:(id)sender
{
    if (!AStoryboardPerformSegue(self, identifier, sender))
        [NSException raise:NSInvalidArgumentException
                    format:@"%@ has no segue with identifier '%@'", self, identifier];
}

/* The nib connects its window to the owner's "window" outlet. */
- (void)loadWindow
{
    /* the nib's name is the controller's -windowNibName, which a subclass
     * may give instead of initWithWindowNibName: (MacPass's do) (1.225) */
    NSString *name = [self windowNibName];
    if (_window || !name)
        return;
    id owner = [self owner];
    NSBundle *bundle = [NSBundle bundleForClass:[owner class]];
    NSArray *top = load_nib(name, _nibPath, bundle, owner);
    if (!top && bundle != [NSBundle mainBundle])
        top = load_nib(name, nil, [NSBundle mainBundle], owner);
    if (!top) {
        fprintf(stderr, "ferry: a window controller couldn't load its window nib \"%s\"\n", [name UTF8String]);
        return;
    }
    id wasTopLevel = _topLevel;
    _topLevel = [top retain];
    [wasTopLevel release];
}

- (NSWindow *)window
{
    if (!_window && !_loading && (_nibName || [self windowNibName])) {
        _loading = YES;
        [self windowWillLoad];
        /* the document hears of the nib only when it is the nib's owner,
         * as when its own -makeWindowControllers made the controller; one
         * that makes its own controllers tells itself (Skim, freemac 1.NEXT) */
        BOOL tell = _document && [self owner] == _document;
        if (tell && [_document respondsToSelector:@selector(windowControllerWillLoadNib:)])
            [_document windowControllerWillLoadNib:self];
        extern __thread NSMutableArray *ANibDeferredVisibleWindows;
        NSMutableArray *outer = ANibDeferredVisibleWindows, *shown = [NSMutableArray array];
        ANibDeferredVisibleWindows = shown;
        id wasTopLevel = _topLevel;
        [self loadWindow];
        ANibDeferredVisibleWindows = outer;
        /* A nib that loaded still means windowDidLoad when it connected no
         * window: MacVim's preferences controller makes its own panel
         * there, replacing any the nib gave (freemac 1.397). */
        BOOL loaded = _window || _topLevel != wasTopLevel;
        if (loaded && !_window) {
            AStoryboardPerformTriggered(self, @"IBSegueTriggerWindowDidLoad");
            [self windowDidLoad];
            if (!_window)
                fprintf(stderr, "ferry: the nib \"%s\" didn't connect a window to its window controller\n",
                        [[self windowNibName] UTF8String]);
            if (tell && [_document respondsToSelector:@selector(windowControllerDidLoadNib:)])
                [_document windowControllerDidLoadNib:self];
        } else if (_window) {
            if (_autosaveName)
                [_window setFrameAutosaveName:_autosaveName];
            /* a document's windows cascade, each below and right of the
             * last, unless the window has a frame saved under its name
             * (1.229) */
            static NSPoint cascade;
            NSString *saved = [_window frameAutosaveName];
            if (_cascades && _document &&
                !([saved length] &&
                  [[NSUserDefaults standardUserDefaults] stringForKey:[@"NSWindow Frame " stringByAppendingString:saved]]))
                cascade = [_window cascadeTopLeftFromPoint:cascade];
            [self _showDocumentState];
            AStoryboardPerformTriggered(self, @"IBSegueTriggerWindowDidLoad");
            [self windowDidLoad];
            if (tell && [_document respondsToSelector:@selector(windowControllerDidLoadNib:)])
                [_document windowControllerDidLoadNib:self];
        }
        for (NSWindow *w in shown)
            [w makeKeyAndOrderFront:nil];
        _loading = NO;
    }
    return _window;
}

- (void)setWindow:(NSWindow *)window
{
    if (window == _window)
        return;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_window)
        [nc removeObserver:self name:NSWindowWillCloseNotification object:_window];
    if ([_window nextResponder] == self)
        [_window setNextResponder:nil];
    if ([_window _windowController] == self)
        [_window _setWindowController:nil];
    [window retain];
    [_window release];
    _window = window;
    if (_window) {
        [_window _setWindowController:self];
        if (![_window nextResponder])
            [_window setNextResponder:self];
        [nc addObserver:self selector:@selector(_windowWillClose:) name:NSWindowWillCloseNotification object:_window];
        if (!_loading)
            [self _showDocumentState];
    }
}

/* The document's last window closing closes the document. */
- (void)_windowWillClose:(NSNotification *)n
{
    id doc = _document;
    if (!doc || ([doc respondsToSelector:@selector(_isClosing)] && [doc _isClosing]))
        return;
    [[self retain] autorelease];
    NSArray *controllers = [doc respondsToSelector:@selector(windowControllers)] ? [doc windowControllers] : nil;
    BOOL last = YES;
    for (NSWindowController *wc in controllers)
        if (wc != self && [[wc window] isVisible])
            last = NO;
    if ((_closesWithDocument || last) && [doc respondsToSelector:@selector(close)])
        [doc close];
    else if ([doc respondsToSelector:@selector(removeWindowController:)])
        [doc removeWindowController:self];
}

- (void)_showDocumentState
{
    if (!_document || !_window)
        return;
    [self synchronizeWindowTitleWithDocumentName];
    if ([_document respondsToSelector:@selector(isDocumentEdited)])
        [_window setDocumentEdited:[_document isDocumentEdited]];
}

/* Errors go to the document, then up to the application. */
- (BOOL)presentError:(NSError *)error
{
    if (_document && [_document respondsToSelector:@selector(presentError:)])
        return [_document presentError:[self willPresentError:error]];
    return [super presentError:error];
}

- (IBAction)showWindow:(id)sender
{
    NSWindow *w = [self window];
    if ([w isKindOfClass:[NSPanel class]] && [(NSPanel *)w becomesKeyOnlyIfNeeded])
        [w orderFront:sender];
    else
        [w makeKeyAndOrderFront:sender];
}
- (void)close { [_window close]; }
- (void)dismissController:(id)sender { [self close]; }

- (NSString *)windowFrameAutosaveName { return _autosaveName ?: @""; }
- (void)setWindowFrameAutosaveName:(NSString *)name
{
    id wasAutosaveName = _autosaveName;
    _autosaveName = [name copy];
    [wasAutosaveName release];
    if (_window)
        [_window setFrameAutosaveName:name];
}
- (BOOL)shouldCascadeWindows { return _cascades; }
- (void)setShouldCascadeWindows:(BOOL)f { _cascades = f; }
- (BOOL)shouldCloseDocument { return _closesWithDocument; }
- (void)setShouldCloseDocument:(BOOL)f { _closesWithDocument = f; }

- (id)document { return _document; }
- (void)setDocument:(id)document
{
    _document = document;
    [self _showDocumentState];
}
- (NSString *)windowTitleForDocumentDisplayName:(NSString *)name { return name; }
- (void)synchronizeWindowTitleWithDocumentName
{
    if (!_document || !_window || ![_document respondsToSelector:@selector(displayName)])
        return;
    [_window setTitle:[self windowTitleForDocumentDisplayName:[_document displayName]]];
    NSURL *url = [_document respondsToSelector:@selector(fileURL)] ? [_document fileURL] : nil;
    [_window setRepresentedURL:[url isFileURL] ? url : nil];
}
- (void)setDocumentEdited:(BOOL)edited { [_window setDocumentEdited:edited]; }

- (NSViewController *)contentViewController
{
    return _contentViewController ?: [_window contentViewController];
}
- (void)setContentViewController:(NSViewController *)vc
{
    [vc retain];
    [_contentViewController release];
    _contentViewController = vc;
    [[self window] setContentViewController:vc];
}
- (NSStoryboard *)storyboard { return _storyboard; }
/* the storyboard's outlet to it (freemac 1.260) */
- (void)setStoryboard:(NSStoryboard *)s
{
    [s retain];
    [_storyboard release];
    _storyboard = s;
}
@end

/* ---- NSViewController ------------------------------------------------------------------- */

@implementation NSViewController {
    NSView *_view;
    NSString *_nibName, *_title;
    NSBundle *_bundle;
    id _represented;
    NSArray *_topLevel;
    NSMutableArray *_children;
    NSViewController *_parent;       /* not retained */
    NSSize _preferred;
    NSStoryboard *_storyboard;
    NSDictionary *_externals;        /* handed to the nib of its view, apart from itself */
    NSArray *_selfNames;             /* the names it hands itself as */
    BOOL _loading, _loaded;
    unsigned char _shown;            /* 0 not shown, 1 appearing, 2 shown, 3 disappearing */
}

- (instancetype)init { return [self initWithNibName:nil bundle:nil]; }
- (instancetype)initWithNibName:(NSNibName)name bundle:(NSBundle *)bundle
{
    if ((self = [super init])) {
        _nibName = [name copy];
        _bundle = [bundle retain];
        _children = [[NSMutableArray alloc] init];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    NSString *name = [coder containsValueForKey:@"NSNibName"] ? [coder decodeObjectForKey:@"NSNibName"] : nil;
    if ((self = [self initWithNibName:[name isKindOfClass:[NSString class]] ? name : nil bundle:nil])) {
        if ([coder containsValueForKey:@"NSView"])
            [self setView:[coder decodeObjectForKey:@"NSView"]];
        if ([coder containsValueForKey:@"NSTitle"])
            _title = [[coder decodeObjectForKey:@"NSTitle"] copy];
        /* From a storyboard: the nib of its view is in the storyboard, and
         * is handed outside objects, the controller among them. Those that
         * are the controller are kept as names, so that it doesn't keep
         * itself (freemac 1.260). */
        if ([coder containsValueForKey:@"NSExternalObjectsTableForViewLoading"] ||
            [coder containsValueForKey:@"NSStoryboardIdentifier"])
            _storyboard = [AStoryboardLoading() retain];
        id table = [coder containsValueForKey:@"NSExternalObjectsTableForViewLoading"]
                       ? [coder decodeObjectForKey:@"NSExternalObjectsTableForViewLoading"]
                       : nil;
        if ([table isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *others = [NSMutableDictionary dictionary];
            NSMutableArray *names = [NSMutableArray array];
            for (id key in table) {
                id value = [table objectForKey:key];
                if (value == self)
                    [names addObject:key];
                else
                    [others setObject:value forKey:key];
            }
            _externals = [others copy];
            _selfNames = [names copy];
        }
        AStoryboardKeepSegues(self, coder);
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder
{
    [coder encodeObject:_nibName forKey:@"NSNibName"];
    [coder encodeObject:_title forKey:@"NSTitle"];
}

- (void)dealloc
{
    if ([_view _viewController] == self)
        [_view _setViewController:nil];
    [_view release];
    [_nibName release];
    [_title release];
    [_bundle release];
    [_represented release];
    [_topLevel release];
    [_storyboard release];
    [_externals release];
    [_selfNames release];
    for (NSViewController *c in _children)
        c->_parent = nil;
    [_children release];
    [super dealloc];
}

/* With no nib name, a nib named after the class is used if there is one. */
- (NSNibName)nibName
{
    if (_nibName)
        return _nibName;
    NSString *cls = NSStringFromClass([self class]);
    NSRange dot = [cls rangeOfString:@"." options:NSBackwardsSearch];   /* a Swift module prefix */
    if (dot.location != NSNotFound)
        cls = [cls substringFromIndex:dot.location + 1];
    else if ([cls hasPrefix:@"_TtC"]) {
        /* a Swift class keeps its mangled name here, "_TtC6Vienna27Tabbed…":
         * a run of lengths and names, the last of which is the class's own.
         * Vienna makes its browser with a bare init and gets its tab bar
         * from the nib named after the class (freemac 1.366) */
        const char *n = [cls UTF8String] + 3, *last = NULL;
        while (*n == 'C')   /* one C for each class it is nested in */
            n++;
        size_t lastLen = 0;
        while (*n >= '0' && *n <= '9') {
            size_t len = strtoul(n, (char **)&n, 10);
            if (strlen(n) < len)
                break;
            last = n, lastLen = len, n += len;
        }
        if (last && !*n)
            cls = [[[NSString alloc] initWithBytes:last length:lastLen encoding:NSUTF8StringEncoding] autorelease];
    }
    NSBundle *b = [self nibBundle];
    if ([b pathForResource:cls ofType:@"nib"])
        return cls;
    return nil;
}
- (NSBundle *)nibBundle { return _bundle ?: [NSBundle bundleForClass:[self class]]; }

/* A storyboard's view controller is woken with its view: its first
 * awakeFromNib comes when the nib of its view has connected its outlets,
 * not when the scene's nib made it. Rectangle's settings controller sets
 * up its check boxes in awakeFromNib and stopped on the first, still
 * unconnected (freemac 1.320). */
- (BOOL)_ferryAwakesWithItsView
{
    return _storyboard && !_view && _nibName && [_storyboard _pathForNibNamed:_nibName];
}

- (void)loadView
{
    NSString *name = [self nibName];
    if (!name) {
        /* with no nib, a plain empty view, as macOS 14 and later make
         * (freemac 1.280: CodeEdit's text view controller calls super first) */
        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 272)];
        /* placed by the constraints an app puts on it, without a fixed
         * frame of its own to break them: CodeEdit pins its find panel
         * controller's view to the edges of its text view controller's
         * without turning off the autoresizing mask, and on a Mac the view
         * fills it */
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        [self setView:v];
        [v release];
        return;
    }
    NSString *inStoryboard = _storyboard ? [_storyboard _pathForNibNamed:name] : nil;
    if (inStoryboard) {
        NSMutableDictionary *externals = [NSMutableDictionary dictionaryWithDictionary:_externals ?: @{}];
        for (NSString *n in _selfNames)
            [externals setObject:self forKey:n];
        [externals setObject:_storyboard forKey:@"NSStoryboardPlaceholder"];
        NSNib *nib = [[NSNib alloc] initWithContentsOfURL:[NSURL fileURLWithPath:inStoryboard]];
        NSArray *top = nil;
        BOOL ok = [nib _instantiateWithOwner:self externalObjects:externals topLevelObjects:&top];
        [nib release];
        if (ok) {
            [_topLevel release];
            _topLevel = [top ?: @[] retain];
            if (!_view)
                fprintf(stderr, "ferry: the storyboard's nib \"%s\" didn't connect a view to its %s\n",
                        [name UTF8String], object_getClassName(self));
            return;
        }
    }
    NSArray *top = load_nib(name, nil, [self nibBundle], self);
    if (!top && [self nibBundle] != [NSBundle mainBundle])
        top = load_nib(name, nil, [NSBundle mainBundle], self);
    if (!top) {
        fprintf(stderr, "ferry: a %s couldn't load its nib \"%s\"\n", object_getClassName(self), [name UTF8String]);
        return;
    }
    id wasTopLevel = _topLevel;
    _topLevel = [top retain];
    [wasTopLevel release];
    if (!_view)
        fprintf(stderr, "ferry: the nib \"%s\" didn't connect a view to its %s\n", [name UTF8String],
                object_getClassName(self));
}

- (NSView *)view
{
    if (!_loaded && !_loading) {
        _loading = YES;
        if (!_view)
            [self loadView];
        _loaded = YES;
        _loading = NO;
        if (_view) {
            /* embed segues put their controllers' views in before it
             * hears that its view loaded (freemac 1.278) */
            AStoryboardPerformTriggered(self, @"IBSegueTriggerViewDidLoad");
            [self viewDidLoad];
        }
    }
    return _view;
}
- (void)setView:(NSView *)view
{
    if (view == _view)
        return;
    if ([_view _viewController] == self)
        [_view _setViewController:nil];
    [view retain];
    [_view release];
    _view = view;
    [_view _setViewController:self];
    if (!_loading && _view)
        _loaded = YES;
}
- (BOOL)isViewLoaded { return _loaded && _view; }
- (void)loadViewIfNeeded { [self view]; }
- (NSView *)viewIfLoaded { return _loaded ? _view : nil; }

- (void)viewDidLoad {}
/* a storyboard's segues from it (freemac 1.278) */
- (void)prepareForSegue:(NSStoryboardSegue *)segue sender:(id)sender {}
- (BOOL)shouldPerformSegueWithIdentifier:(NSStoryboardSegueIdentifier)identifier sender:(id)sender { return YES; }
- (void)performSegueWithIdentifier:(NSStoryboardSegueIdentifier)identifier sender:(id)sender
{
    if (!AStoryboardPerformSegue(self, identifier, sender))
        [NSException raise:NSInvalidArgumentException
                    format:@"%@ has no segue with identifier '%@'", self, identifier];
}
- (void)viewWillAppear {}
- (void)viewDidAppear {}
- (void)viewWillDisappear {}
- (void)viewDidDisappear {}
/* Each step of appearing and disappearing is told once, however many ways
 * it comes about: the window showing, the view joining a window on
 * screen, or the window's content view changing (freemac 1.365). */
- (void)_noteAppear:(BOOL)did
{
    if (!did) {
        if (_shown == 1 || _shown == 2)
            return;
        _shown = 1;
        [self viewWillAppear];
        return;
    }
    if (_shown == 2)
        return;
    if (_shown != 1)
        [self viewWillAppear];
    _shown = 2;
    [self viewDidAppear];
}
- (void)_noteDisappear:(BOOL)did
{
    if (!did) {
        if (_shown == 0 || _shown == 3)
            return;
        _shown = 3;
        [self viewWillDisappear];
        return;
    }
    if (_shown == 0)
        return;
    if (_shown != 3)
        [self viewWillDisappear];
    _shown = 0;
    [self viewDidDisappear];
}
- (void)updateViewConstraints {}
- (void)viewWillLayout {}
- (void)viewDidLayout {}

- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)t
{
    id wasTitle = _title;
    _title = [t copy];
    [wasTitle release];
}
- (id)representedObject { return _represented; }
- (void)setRepresentedObject:(id)o
{
    [o retain];
    [_represented release];
    _represented = o;
}
- (NSSize)preferredContentSize { return _preferred; }
/* A view laid out by constraints takes the preferred size as a wish just
 * stronger than a window holding its size, so a window grows or shrinks
 * to fit it and anything firmer inside wins (freemac 1.232: Itsycal's
 * agenda sizes itself this way). A zero dimension is no wish. */
static char preferred_width_key, preferred_height_key;
static void prefer_dimension(NSView *v, char *key, NSLayoutDimension *d, CGFloat value)
{
    NSLayoutConstraint *c = objc_getAssociatedObject(v, key);
    if (value <= 0) {
        [c setActive:NO];
        return;
    }
    if (!c) {
        c = [d constraintEqualToConstant:value];
        [c setPriority:NSLayoutPriorityWindowSizeStayPut + 1];
        [c setIdentifier:@"NSViewController-preferredContentSize"];
        objc_setAssociatedObject(v, key, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if ([c constant] != value)
        [c setConstant:value];
    [c setActive:YES];
}
- (void)setPreferredContentSize:(NSSize)s
{
    _preferred = s;
    NSView *v = [self viewIfLoaded];
    if (!v || [v translatesAutoresizingMaskIntoConstraints] || [[v window] contentView] == v)
        return;
    prefer_dimension(v, &preferred_width_key, [v widthAnchor], s.width);
    prefer_dimension(v, &preferred_height_key, [v heightAnchor], s.height);
}

- (NSArray *)childViewControllers { return [[_children copy] autorelease]; }
- (void)setChildViewControllers:(NSArray *)children
{
    for (NSViewController *c in [[_children copy] autorelease])
        [c removeFromParentViewController];
    for (NSViewController *c in children)
        [self addChildViewController:c];
}
- (void)addChildViewController:(NSViewController *)child { [self insertChildViewController:child atIndex:_children.count]; }
- (void)insertChildViewController:(NSViewController *)child atIndex:(NSInteger)index
{
    if (!child || child->_parent == self)
        return;
    [child retain];
    [child removeFromParentViewController];
    [_children insertObject:child atIndex:(NSUInteger)MIN(index, (NSInteger)_children.count)];
    child->_parent = self;
    [child release];
}
- (void)removeChildViewControllerAtIndex:(NSInteger)index
{
    if (index < 0 || index >= (NSInteger)_children.count)
        return;
    ((NSViewController *)_children[(NSUInteger)index])->_parent = nil;
    [_children removeObjectAtIndex:(NSUInteger)index];
}
- (void)removeFromParentViewController
{
    NSViewController *p = _parent;
    if (!p)
        return;
    NSUInteger i = [p->_children indexOfObjectIdenticalTo:self];
    if (i != NSNotFound)
        [p removeChildViewControllerAtIndex:(NSInteger)i];
}
- (NSViewController *)parentViewController { return _parent; }
/* Who presented a view controller, and what a view controller presents, as
 * long as it is shown: MacPass's password generator closes itself through
 * its presenter when it has one, and otherwise closes its view's window,
 * which was the document's (freemac 1.364). */
static char presenter_key, presented_key;
- (NSViewController *)presentingViewController { return objc_getAssociatedObject(self, &presenter_key); }
- (NSArray *)presentedViewControllers
{
    NSArray *a = objc_getAssociatedObject(self, &presented_key);
    return a ? [[a copy] autorelease] : @[];
}
void ANotePresented(NSViewController *presenter, NSViewController *vc)
{
    if (!presenter || !vc)
        return;
    objc_setAssociatedObject(vc, &presenter_key, presenter, OBJC_ASSOCIATION_ASSIGN);
    NSMutableArray *a = objc_getAssociatedObject(presenter, &presented_key);
    if (!a) {
        a = [NSMutableArray array];
        objc_setAssociatedObject(presenter, &presented_key, a, OBJC_ASSOCIATION_RETAIN);
    }
    if ([a indexOfObjectIdenticalTo:vc] == NSNotFound)
        [a addObject:vc];
}
void ANoteDismissed(NSViewController *vc)
{
    NSViewController *presenter = objc_getAssociatedObject(vc, &presenter_key);
    if (!presenter)
        return;
    [[vc retain] autorelease];
    objc_setAssociatedObject(vc, &presenter_key, nil, OBJC_ASSOCIATION_ASSIGN);
    [(NSMutableArray *)objc_getAssociatedObject(presenter, &presented_key) removeObjectIdenticalTo:vc];
}

/* Swaps one child's view for another's where it is, as a tab view
 * controller and the Settings windows Swift apps make do (freemac 1.283,
 * Maccy's Preferences). Ferry doesn't animate it: the new view takes the
 * old one's place, its size and its place among its siblings at once, and
 * then the handler runs, as it does once a Mac's animation ends. */
- (void)transitionFromViewController:(NSViewController *)from
                    toViewController:(NSViewController *)to
                             options:(NSViewControllerTransitionOptions)options
                   completionHandler:(void (^)(void))completion
{
    (void)options;
    NSView *old = [from view], *replacement = [to view];
    NSView *superview = [old superview];
    if (superview && replacement && replacement != old) {
        [replacement setFrame:[old frame]];
        [superview replaceSubview:old with:replacement];
    }
    if (completion)
        completion();
}

/* Shown as a window of its own: Ferry has no sheets yet (a popover is an
 * NSPopover, NSPopover.m). */
- (void)_presentInWindow:(NSViewController *)vc
{
    ANotePresented(self, vc);
    NSWindow *w = [NSWindow windowWithContentViewController:vc];
    [w makeKeyAndOrderFront:nil];
}
- (void)presentViewControllerAsSheet:(NSViewController *)vc
{
    AWarnOnce("sheets (a view controller presented as a sheet gets a window of its own)");
    [self _presentInWindow:vc];
}
- (void)presentViewControllerAsModalWindow:(NSViewController *)vc { [self _presentInWindow:vc]; }
- (void)presentViewController:(NSViewController *)vc asPopoverRelativeToRect:(NSRect)rect ofView:(NSView *)view
                preferredEdge:(NSRectEdge)edge behavior:(NSInteger)behavior
{
    if ([view window]) {
        ANotePresented(self, vc);
        APresentAsPopover(vc, rect, view, edge, behavior);
    }
    else
        [self _presentInWindow:vc];
}
- (void)dismissViewController:(NSViewController *)vc
{
    if (!ADismissPopover(vc))
        [[[vc viewIfLoaded] window] close];
    ANoteDismissed(vc);
}
- (void)dismissController:(id)sender
{
    NSViewController *presenter = [self presentingViewController];
    if (presenter) {
        [presenter dismissViewController:self];
        return;
    }
    if (!ADismissPopover(self))
        [[[self viewIfLoaded] window] close];
}
- (NSStoryboard *)storyboard { return _storyboard; }
/* the storyboard's outlet to it (freemac 1.260) */
- (void)setStoryboard:(NSStoryboard *)s
{
    [s retain];
    [_storyboard release];
    _storyboard = s;
}
@end
