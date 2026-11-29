/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: NSStoryboard (freemac 1.260). Our own code, written from
 * Apple's public documentation of NSStoryboard and from what a compiled
 * storyboard in an app's own bundle holds.
 *
 * Xcode compiles a storyboard into a folder, Name.storyboardc, with an
 * Info.plist and one nib for each scene. The Info.plist names the nib of
 * each controller ("NSViewControllerIdentifiersToNibNames", by the
 * controller's storyboard identifier) and of the main menu
 * ("NSStoryboardMainMenu"). A scene's nib has a plain object as File's
 * Owner whose "sceneController" outlet is the controller, and is handed the
 * storyboard as the outside object "NSStoryboardPlaceholder". A view
 * controller's view is in a nib of its own, which the controller loads as
 * File's Owner when its view is first asked for, handing it the outside
 * objects in its "NSExternalObjectsTableForViewLoading" (itself, by name).
 * Built without ARC. */
#import "AInternal.h"

/* File's Owner of a scene's nib. */
@interface AStoryboardScene : NSObject {
@public
    id _sceneController;
}
@end
@implementation AStoryboardScene
- (void)setSceneController:(id)c
{
    [c retain];
    [_sceneController release];
    _sceneController = c;
}
- (id)sceneController { return _sceneController; }
- (void)dealloc
{
    [_sceneController release];
    [super dealloc];
}
@end

static NSStoryboard *loading; /* the storyboard whose scene is being loaded */
static const char scene_objects_key = 0;

NSStoryboard *AStoryboardLoading(void) { return loading; }

@implementation NSStoryboard {
    NSString *_path;   /* the .storyboardc folder */
    NSDictionary *_info;
    NSBundle *_bundle;
}

static NSStoryboard *main_storyboard;

+ (instancetype)storyboardWithName:(NSStoryboardName)name bundle:(NSBundle *)bundle
{
    bundle = bundle ?: [NSBundle mainBundle];
    if (![name isKindOfClass:[NSString class]] || ![name length])
        return nil;
    if ([[name pathExtension] isEqualToString:@"storyboardc"] || [[name pathExtension] isEqualToString:@"storyboard"])
        name = [name stringByDeletingPathExtension];
    NSString *path = [name isAbsolutePath] ? [name stringByAppendingPathExtension:@"storyboardc"]
                                           : [bundle pathForResource:name ofType:@"storyboardc"];
    NSDictionary *info = path ? [NSDictionary dictionaryWithContentsOfFile:
                                                  [path stringByAppendingPathComponent:@"Info.plist"]]
                              : nil;
    if (![info isKindOfClass:[NSDictionary class]]) {
        /* On a Mac this is an exception the app is expected not to cause. */
        [NSException raise:NSInvalidArgumentException
                    format:@"Storyboard (%@) doesn't exist in bundle %@", name, [bundle bundlePath]];
        return nil;
    }
    NSStoryboard *s = [[[self alloc] init] autorelease];
    s->_path = [path copy];
    s->_info = [info retain];
    s->_bundle = [bundle retain];
    return s;
}

+ (NSStoryboard *)mainStoryboard
{
    if (!main_storyboard) {
        NSString *name = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"NSMainStoryboardFile"];
        if ([name isKindOfClass:[NSString class]] && [name length]) {
            @try {
                main_storyboard = [[self storyboardWithName:name bundle:[NSBundle mainBundle]] retain];
            } @catch (NSException *e) {
                main_storyboard = nil;
            }
        }
    }
    return main_storyboard;
}

- (void)dealloc
{
    [_path release];
    [_info release];
    [_bundle release];
    [super dealloc];
}

- (NSString *)description { return [NSString stringWithFormat:@"<NSStoryboard %@>", [_path lastPathComponent]]; }

- (NSString *)_pathForNibNamed:(NSString *)name
{
    if (![name length])
        return nil;
    NSString *p = [_path stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"nib"]];
    return [[NSFileManager defaultManager] fileExistsAtPath:p] ? p : nil;
}

/* Loads one of the storyboard's nibs; the scene's controller, or nil. */
- (id)_loadNib:(NSString *)nibName owner:(id)owner
{
    NSString *path = [self _pathForNibNamed:nibName];
    if (!path) {
        fprintf(stderr, "ferry: the storyboard %s has no nib %s\n", [[_path lastPathComponent] UTF8String],
                [nibName UTF8String]);
        return nil;
    }
    NSNib *nib = [[NSNib alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path]];
    NSStoryboard *outer = loading;
    loading = self;
    NSArray *top = nil;
    BOOL ok = [nib _instantiateWithOwner:owner
                          externalObjects:[NSDictionary dictionaryWithObject:self forKey:@"NSStoryboardPlaceholder"]
                          topLevelObjects:&top];
    loading = outer;
    [nib release];
    return ok ? (top ?: @[]) : nil;
}

- (id)instantiateControllerWithIdentifier:(NSStoryboardSceneIdentifier)identifier
{
    return [self instantiateControllerWithIdentifier:identifier creator:nil];
}
- (id)instantiateControllerWithIdentifier:(NSStoryboardSceneIdentifier)identifier
                                  creator:(NSStoryboardControllerCreator)block
{
    NSDictionary *nibs = [_info objectForKey:@"NSViewControllerIdentifiersToNibNames"];
    NSString *nibName = [nibs isKindOfClass:[NSDictionary class]] ? [nibs objectForKey:identifier] : nil;
    if (![nibName isKindOfClass:[NSString class]]) {
        [NSException raise:NSInvalidArgumentException
                    format:@"Storyboard (%@) doesn't contain a controller with identifier '%@'",
                           [_path lastPathComponent], identifier];
        return nil;
    }
    if (block) {
        static BOOL told;
        if (!told) {
            told = YES;
            fprintf(stderr, "ferry: a storyboard was asked to make a controller with the app's own creator; "
                            "Ferry makes it the usual way\n");
        }
    }
    AStoryboardScene *scene = [[AStoryboardScene alloc] init];
    NSArray *top = [self _loadNib:nibName owner:scene];
    id controller = [[scene->_sceneController retain] autorelease];
    [scene release];
    /* the scene's other top-level objects live as long as its controller */
    if (controller && [top count])
        objc_setAssociatedObject(controller, &scene_objects_key, top, OBJC_ASSOCIATION_RETAIN);
    if (!controller)
        fprintf(stderr, "ferry: the storyboard scene %s made no controller\n", [identifier UTF8String]);
    if ([controller isKindOfClass:[NSWindowController class]])
        [controller _storyboardSceneDidLoad];
    return controller;
}

/* The scene to start with. The compiled storyboard names it under a key
 * of its Info.plist about the entry point or initial controller; any such
 * key naming one of its scenes is taken. */
- (NSString *)_initialIdentifier
{
    NSDictionary *nibs = [_info objectForKey:@"NSViewControllerIdentifiersToNibNames"];
    if (![nibs isKindOfClass:[NSDictionary class]])
        return nil;
    for (NSString *key in _info) {
        id value = [_info objectForKey:key];
        if (![value isKindOfClass:[NSString class]] || ![nibs objectForKey:value])
            continue;
        if ([key rangeOfString:@"EntryPoint"].location != NSNotFound ||
            [key rangeOfString:@"Initial"].location != NSNotFound)
            return value;
    }
    return nil;
}
- (id)instantiateInitialController { return [self instantiateInitialControllerWithCreator:nil]; }
- (id)instantiateInitialControllerWithCreator:(NSStoryboardControllerCreator)block
{
    NSString *identifier = [self _initialIdentifier];
    return identifier ? [self instantiateControllerWithIdentifier:identifier creator:block] : nil;
}

/* At launch: the main menu, then the first scene, shown. */
- (void)_loadForApplication
{
    NSString *menu = [_info objectForKey:@"NSStoryboardMainMenu"];
    if ([menu isKindOfClass:[NSString class]] && [menu length]) {
        NSDictionary *nibs = [_info objectForKey:@"NSViewControllerIdentifiersToNibNames"];
        NSString *nibName = [nibs isKindOfClass:[NSDictionary class]] ? [nibs objectForKey:menu] : nil;
        NSArray *top = [self _loadNib:[nibName isKindOfClass:[NSString class]] ? nibName : menu owner:NSApp];
        if (!top)
            fprintf(stderr, "ferry: the main storyboard's menu couldn't be loaded\n");
        for (id o in top) /* the app delegate and the rest stay, as the main nib's do */
            [o retain];
    }
    id first = [self instantiateInitialController];
    if ([first isKindOfClass:[NSWindowController class]]) {
        [first retain]; /* kept, as the shown window is */
        [first showWindow:nil];
    } else if ([first isKindOfClass:[NSViewController class]]) {
        NSWindow *w = [[NSWindow windowWithContentViewController:first] retain];
        [w makeKeyAndOrderFront:nil];
    }
}
@end

void ALoadMainStoryboard(void)
{
    @try {
        NSStoryboard *s = [NSStoryboard mainStoryboard];
        if (s)
            [s _loadForApplication];
        else
            fprintf(stderr, "ferry: the app's main storyboard couldn't be found\n");
    } @catch (NSException *e) {
        fprintf(stderr, "ferry: the app's main storyboard couldn't be loaded: %s\n", [[e reason] UTF8String]);
    }
}

/* ---- segues (freemac 1.278) ------------------------------------------------------------------
 * A storyboard controller keeps its segues as templates under
 * "NSStoryboardSegueTemplates". Each names its destination by storyboard
 * identifier ("NSDestinationControllerIdentifier"), its own identifier
 * ("NSIdentifier") and, for one that runs by itself, when ("NSTrigger", such
 * as "IBSegueTriggerViewDidLoad"). The nib connects its "controller" and
 * "storyboard" outlets. An embed segue's "containerView" outlet is the view
 * the destination's view goes in; the nib of the source's view connects it,
 * reaching the template as one of the outside objects it is handed. */

@implementation NSStoryboardSegue {
    NSString *_identifier;
    id _source, _destination;
    void (^_handler)(void);
}
+ (instancetype)segueWithIdentifier:(NSStoryboardSegueIdentifier)identifier source:(id)source
                        destination:(id)destination performHandler:(void (^)(void))handler
{
    NSStoryboardSegue *s = [[[self alloc] initWithIdentifier:identifier source:source destination:destination]
        autorelease];
    s->_handler = [handler copy];
    return s;
}
- (instancetype)initWithIdentifier:(NSStoryboardSegueIdentifier)identifier source:(id)source
                       destination:(id)destination
{
    if ((self = [super init])) {
        _identifier = [identifier copy];
        _source = [source retain];
        _destination = [destination retain];
    }
    return self;
}
- (void)dealloc
{
    [_identifier release];
    [_source release];
    [_destination release];
    [_handler release];
    [super dealloc];
}
- (NSStoryboardSegueIdentifier)identifier { return _identifier; }
- (id)sourceController { return _source; }
- (id)destinationController { return _destination; }
- (void)perform
{
    if (_handler) {
        _handler();
        return;
    }
    /* a show segue: a window controller's window is shown, a view
     * controller is shown in a window of its own */
    if ([_destination isKindOfClass:[NSWindowController class]])
        [_destination showWindow:_source];
    else if ([_destination isKindOfClass:[NSViewController class]]) {
        if ([_source isKindOfClass:[NSViewController class]])
            [_source presentViewControllerAsModalWindow:_destination];
        else
            [[NSWindow windowWithContentViewController:_destination] makeKeyAndOrderFront:nil];
    }
}
@end

@interface NSStoryboardSegueTemplate : NSObject <NSCoding> {
@public
    NSString *_identifier, *_destinationIdentifier, *_trigger;
    id _controller;            /* not retained: it keeps the template */
    NSStoryboard *_storyboard;
    NSInteger _kind;           /* how a show segue shows */
}
@end
@implementation NSStoryboardSegueTemplate
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super init])) {
        id v;
        if ((v = [coder decodeObjectForKey:@"NSIdentifier"]) && [v isKindOfClass:[NSString class]])
            _identifier = [v copy];
        if ((v = [coder decodeObjectForKey:@"NSDestinationControllerIdentifier"]) &&
            [v isKindOfClass:[NSString class]])
            _destinationIdentifier = [v copy];
        if ((v = [coder decodeObjectForKey:@"NSTrigger"]) && [v isKindOfClass:[NSString class]])
            _trigger = [v copy];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {}
- (void)dealloc
{
    [_identifier release];
    [_destinationIdentifier release];
    [_trigger release];
    [_storyboard release];
    [super dealloc];
}
- (void)setController:(id)c { _controller = c; }
- (id)controller { return _controller; }
- (void)setStoryboard:(NSStoryboard *)s
{
    [s retain];
    [_storyboard release];
    _storyboard = s;
}
- (NSStoryboard *)storyboard { return _storyboard; }
- (NSString *)identifier { return _identifier; }

- (id)_destination
{
    NSStoryboard *sb = _storyboard ?: ([_controller respondsToSelector:@selector(storyboard)]
                                           ? [_controller storyboard] : nil);
    if (!sb || !_destinationIdentifier)
        return nil;
    @try {
        return [sb instantiateControllerWithIdentifier:_destinationIdentifier];
    } @catch (NSException *e) {
        fprintf(stderr, "ferry: a storyboard segue's destination couldn't be made: %s\n", [[e reason] UTF8String]);
        return nil;
    }
}
- (NSStoryboardSegue *)_segueTo:(id)destination
{
    return [[[NSStoryboardSegue alloc] initWithIdentifier:_identifier source:_controller destination:destination]
        autorelease];
}
- (void)_performWithSender:(id)sender
{
    id dest = [self _destination];
    if (!dest)
        return;
    NSStoryboardSegue *segue = [self _segueTo:dest];
    if ([_controller respondsToSelector:@selector(prepareForSegue:sender:)])
        [_controller prepareForSegue:segue sender:sender];
    [segue perform];
}
@end

/* The destination is the source's child, its view filling the container. */
@interface NSStoryboardEmbedSegueTemplate : NSStoryboardSegueTemplate {
    NSView *_containerView;    /* not retained: in the source's view */
}
@end
@implementation NSStoryboardEmbedSegueTemplate
- (void)setContainerView:(NSView *)v { _containerView = v; }
- (NSView *)containerView { return _containerView; }
- (void)_performWithSender:(id)sender
{
    id dest = [self _destination];
    if (![dest isKindOfClass:[NSViewController class]] || ![_controller isKindOfClass:[NSViewController class]])
        return;
    NSViewController *parent = _controller;
    NSView *container = _containerView ?: [parent view];
    NSView *view = nil;
    NSStoryboardSegue *segue =
        [NSStoryboardSegue segueWithIdentifier:_identifier source:parent destination:dest performHandler:^{
          [parent addChildViewController:dest];
        }];
    if ([parent respondsToSelector:@selector(prepareForSegue:sender:)])
        [parent prepareForSegue:segue sender:sender];
    [segue perform];
    view = [dest view];
    if (!view)
        return;
    [view setFrame:[container bounds]];
    [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [view setTranslatesAutoresizingMaskIntoConstraints:YES];
    [container addSubview:view];
}
@end

/* The other kinds a storyboard compiles: each shows its destination. */
@interface NSStoryboardShowSegueTemplate : NSStoryboardSegueTemplate
@end
@implementation NSStoryboardShowSegueTemplate
@end
@interface NSStoryboardModalSegueTemplate : NSStoryboardSegueTemplate
@end
@implementation NSStoryboardModalSegueTemplate
@end
@interface NSStoryboardSheetSegueTemplate : NSStoryboardSegueTemplate
@end
@implementation NSStoryboardSheetSegueTemplate
- (void)_performWithSender:(id)sender
{
    id dest = [self _destination];
    if (!dest)
        return;
    NSStoryboardSegue *segue;
    if ([dest isKindOfClass:[NSViewController class]] && [_controller isKindOfClass:[NSViewController class]]) {
        id parent = _controller;
        segue = [NSStoryboardSegue segueWithIdentifier:_identifier source:parent destination:dest performHandler:^{
          [parent presentViewControllerAsSheet:dest];
        }];
    } else
        segue = [self _segueTo:dest];
    if ([_controller respondsToSelector:@selector(prepareForSegue:sender:)])
        [_controller prepareForSegue:segue sender:sender];
    [segue perform];
}
@end
@interface NSStoryboardPopoverSegueTemplate : NSStoryboardSheetSegueTemplate
@end
@implementation NSStoryboardPopoverSegueTemplate
@end

static const char segues_key = 0;

void AStoryboardKeepSegues(id controller, NSCoder *coder)
{
    if (![coder containsValueForKey:@"NSStoryboardSegueTemplates"])
        return;
    id list = [coder decodeObjectForKey:@"NSStoryboardSegueTemplates"];
    if (![list isKindOfClass:[NSArray class]] || ![list count])
        return;
    for (id t in list)
        if ([t isKindOfClass:[NSStoryboardSegueTemplate class]] && !((NSStoryboardSegueTemplate *)t)->_controller)
            ((NSStoryboardSegueTemplate *)t)->_controller = controller;
    objc_setAssociatedObject(controller, &segues_key, list, OBJC_ASSOCIATION_RETAIN);
}

void AStoryboardPerformTriggered(id controller, NSString *trigger)
{
    NSArray *list = objc_getAssociatedObject(controller, &segues_key);
    for (NSStoryboardSegueTemplate *t in [[list copy] autorelease])
        if ([t isKindOfClass:[NSStoryboardSegueTemplate class]] && [t->_trigger isEqualToString:trigger])
            [t _performWithSender:controller];
}

BOOL AStoryboardPerformSegue(id controller, NSString *identifier, id sender)
{
    NSArray *list = objc_getAssociatedObject(controller, &segues_key);
    for (NSStoryboardSegueTemplate *t in list)
        if ([t isKindOfClass:[NSStoryboardSegueTemplate class]] && [t->_identifier isEqualToString:identifier]) {
            if ([controller respondsToSelector:@selector(shouldPerformSegueWithIdentifier:sender:)] &&
                ![controller shouldPerformSegueWithIdentifier:identifier sender:sender])
                return YES;
            [t _performWithSender:sender];
            return YES;
        }
    return NO;
}
