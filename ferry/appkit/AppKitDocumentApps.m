/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * What MacPass and MacDown, and the frameworks they bring, call besides the
 * rest of AppKit (freemac 1.225, Ferry 0.49.0): see AppKitDocumentApps.h.
 * Written from Apple's public documentation; no Apple code was read.
 *
 * Context menus: a right click on a view whose menuForEvent: gives a menu
 * opens it there as a pop-up menu (Ferry's in-window menu, as a pop-up
 * button's), and, as on a Mac, popUpContextMenu: and
 * popUpMenuPositioningItem: return only once the menu is closed, the
 * chosen item's action sent. A view with no menu passes the click on up
 * the responder chain. */
#import "AInternal.h"
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

static id assoc(id obj, const void *key) { return objc_getAssociatedObject(obj, key); }
static void set_assoc(id obj, const void *key, id value)
{
    objc_setAssociatedObject(obj, key, value, OBJC_ASSOCIATION_RETAIN);
}
static void set_assoc_copy(id obj, const void *key, id value)
{
    objc_setAssociatedObject(obj, key, value, OBJC_ASSOCIATION_COPY);
}

/* ---- context menus ------------------------------------------------------------------- */

static char menu_key;

@implementation NSResponder (NSMenu)
- (NSMenu *)menu { return assoc(self, &menu_key); }
- (void)setMenu:(NSMenu *)menu { set_assoc(self, &menu_key, menu); }
@end

/* Restoring windows at launch: Ferry keeps no saved state, so a responder
 * has nothing to write or read back (freemac 1.278, NetNewsWire's window
 * controller marks its state changed when a feed is picked). */
@implementation NSResponder (NSRestorableState)
- (void)invalidateRestorableState {}
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {}
- (void)restoreStateWithCoder:(NSCoder *)coder {}
+ (NSArray<NSString *> *)restorableStateKeyPaths { return @[]; }
@end
/* a document's state too, which CotEditor marks changed (freemac 1.288) */
@implementation NSDocument (NSRestorableState)
- (void)invalidateRestorableState {}
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {}
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder backgroundQueue:(NSOperationQueue *)queue {}
- (void)restoreStateWithCoder:(NSCoder *)coder {}
+ (NSArray<NSString *> *)restorableStateKeyPaths { return @[]; }
+ (NSArray<NSString *> *)allowedClassesForRestorableStateKeyPath:(NSString *)keyPath { return @[]; }
@end

/* Waits for a pop-up menu to close, then sends the chosen item's action. */
@interface AContextMenuOwner : NSObject <AMenuOwner> {
@public
    BOOL done;
    NSMenuItem *chosen;
}
@end
@implementation AContextMenuOwner
- (void)_menuView:(AMenuView *)menu didChooseItem:(NSMenuItem *)item
{
    done = YES;
    chosen = [item retain];
    if ([item action])
        [NSApp sendAction:[item action] to:[item target] from:item];
}
- (void)dealloc
{
    [chosen release];
    [super dealloc];
}
@end

/* The menu open with item number aligned at rect in view (or below it
 * for -1), until it is closed: the program's events are handled meanwhile,
 * as in a modal loop. YES when an item was chosen. */
static BOOL run_menu(NSMenu *menu, NSView *view, NSRect rect, NSInteger aligned, NSFont *font)
{
    if (!menu || ![view window])
        return NO;
    AContextMenuOwner *owner = [[[AContextMenuOwner alloc] init] autorelease];
    AMenuView *open = [AMenuView openMenu:menu forView:view rect:rect alignItem:aligned skipFirst:NO font:font
                                    owner:owner];
    if (!open)
        return NO;
    [open retain];
    while (!owner->done && [open window]) {
        @autoreleasepool {
            /* waking now and then, so a menu closed by a timer ends the wait */
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]
                                               inMode:NSEventTrackingRunLoopMode dequeue:YES];
            if (e)
                [NSApp sendEvent:e];
        }
    }
    [open release];
    return owner->chosen != nil;
}

NSMenuItem *AEnclosingMenuItem(NSView *v);

@implementation NSView (FerryContextMenu)
+ (NSMenu *)defaultMenu { return nil; }
- (NSMenuItem *)enclosingMenuItem { return AEnclosingMenuItem(self); }
- (NSMenu *)menuForEvent:(NSEvent *)event { return [self menu] ?: [[self class] defaultMenu]; }
- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)event {}
- (void)didCloseMenu:(NSMenu *)menu withEvent:(NSEvent *)event {}

- (void)rightMouseDown:(NSEvent *)event
{
    NSMenu *menu = [self menuForEvent:event];
    if (menu)
        [NSMenu popUpContextMenu:menu withEvent:event forView:self];
    else
        [[self nextResponder] rightMouseDown:event];
}

- (void)removeFromSuperviewWithoutNeedingDisplay { [self removeFromSuperview]; }

static char safe_area_key;
- (NSEdgeInsets)additionalSafeAreaInsets
{
    NSEdgeInsets insets = {0, 0, 0, 0};
    [(NSValue *)assoc(self, &safe_area_key) getValue:&insets size:sizeof insets];
    return insets;
}
- (void)setAdditionalSafeAreaInsets:(NSEdgeInsets)insets
{
    set_assoc(self, &safe_area_key, [NSValue valueWithBytes:&insets objCType:@encode(NSEdgeInsets)]);
    [self _safeAreaInsetsChanged];   /* the safe-area guide follows (AppKitNewer.m) */
}
/* no title bar or notch covers a view here: only what the program adds */
- (NSEdgeInsets)safeAreaInsets { return [self additionalSafeAreaInsets]; }
- (NSRect)safeAreaRect
{
    NSEdgeInsets i = [self safeAreaInsets];
    NSRect b = [self bounds];
    CGFloat low = [self isFlipped] ? i.top : i.bottom;   /* the inset at the smaller y */
    return NSMakeRect(NSMinX(b) + i.left, NSMinY(b) + low, MAX(0, b.size.width - i.left - i.right),
                      MAX(0, b.size.height - i.top - i.bottom));
}
@end

static char min_width_key, font_key;

@implementation NSMenu (FerryContextMenu)
+ (void)popUpContextMenu:(NSMenu *)menu withEvent:(NSEvent *)event forView:(NSView *)view
{
    [self popUpContextMenu:menu withEvent:event forView:view withFont:nil];
}
+ (void)popUpContextMenu:(NSMenu *)menu withEvent:(NSEvent *)event forView:(NSView *)view withFont:(NSFont *)font
{
    if (!menu || !view)
        return;
    NSPoint p = [view convertPoint:[event locationInWindow] fromView:nil];
    [view willOpenMenu:menu withEvent:event];
    run_menu(menu, view, NSMakeRect(p.x, p.y, 0, 0), -1, font ?: [menu font]);
    [view didCloseMenu:menu withEvent:event];
}
- (BOOL)popUpMenuPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view
{
    if (!view) {
        /* a place on the screen: the key window's, as a program sees
         * only its own windows */
        NSWindow *w = [NSApp keyWindow] ?: [NSApp mainWindow];
        view = [w contentView];
        if (!view)
            return NO;
        location = [view convertPoint:[w convertPointFromScreen:location] fromView:nil];
    }
    NSInteger aligned = item ? [self indexOfItem:item] : -1;
    return run_menu(self, view, NSMakeRect(location.x, location.y, 0, 0), aligned, [self font]);
}
- (NSInteger)indexOfItemWithRepresentedObject:(id)object
{
    NSArray *items = [self itemArray];
    for (NSUInteger i = 0; i < items.count; i++) {
        id r = [items[i] representedObject];
        if (r == object || [r isEqual:object])
            return (NSInteger)i;
    }
    return -1;
}
- (NSInteger)indexOfItemWithTarget:(id)target andAction:(SEL)action
{
    NSArray *items = [self itemArray];
    for (NSUInteger i = 0; i < items.count; i++)
        if ([items[i] target] == target && (!action || [items[i] action] == action))
            return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithTag:(NSInteger)tag
{
    NSArray *items = [self itemArray];
    for (NSUInteger i = 0; i < items.count; i++)
        if ([items[i] tag] == tag)
            return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithSubmenu:(NSMenu *)submenu
{
    NSArray *items = [self itemArray];
    for (NSUInteger i = 0; i < items.count; i++)
        if ([items[i] submenu] == submenu)
            return (NSInteger)i;
    return -1;
}
- (NSMenuItem *)highlightedItem
{
    for (NSWindow *w in AAllWindows()) {
        id open = [w _overlayView];
        if ([open isKindOfClass:[AMenuView class]] && [(AMenuView *)open menu] == self) {
            NSInteger i = [(AMenuView *)open highlightedIndex];
            return i >= 0 && i < [self numberOfItems] ? [self itemAtIndex:i] : nil;
        }
    }
    return nil;
}
/* as Ferry's menu lays it out: a row for each item, half a row for a
 * separator */
- (NSSize)size
{
    CGFloat h = 10, w = [self minimumWidth];
    NSFont *font = [self font] ?: [NSFont menuFontOfSize:0];
    for (NSMenuItem *item in [self itemArray]) {
        if ([item isHidden])
            continue;
        h += [item isSeparatorItem] ? 11 : 22;
        NSSize t = [[item title] sizeWithAttributes:@{NSFontAttributeName : font}];
        CGFloat extra = 0;
        NSString *keys = [item hasSubmenu] ? nil : AMenuShortcut(item);
        if (keys)
            extra = 24 + [keys sizeWithAttributes:@{NSFontAttributeName : font}].width;
        w = MAX(w, t.width + 22 + 18 + 10 + extra);
    }
    return NSMakeSize(w, h);
}
- (CGFloat)minimumWidth { return [assoc(self, &min_width_key) doubleValue]; }
- (void)setMinimumWidth:(CGFloat)width { set_assoc(self, &min_width_key, @(width)); }
- (NSFont *)font { return assoc(self, &font_key); }
- (void)setFont:(NSFont *)font { set_assoc(self, &font_key, font); }
@end

/* ---- windows ------------------------------------------------------------------------- */

static char sharing_key, restorable_key, restoration_class_key, resize_indicator_key, accessories_key,
    animations_key, title_bar_key, title_bar_view_key;

/* The close, minimise and zoom buttons (freemac 1.360). freemac's window
 * manager draws a window's title bar and its buttons, so these never show;
 * but many apps ask for them as their window opens, to move them, hide them
 * or read where the title bar is, and stop when there are none (AppFlowy's
 * window unwraps all three). Each titled window gets three real buttons in
 * a title-bar view, itself in a view as wide as the window, laid out as a
 * Mac's are: 14 by 16 points, 20 apart from 7 points in. Pressed, a button
 * sends its window performClose:, performMiniaturize: or performZoom:. */
@interface FerryWindowButton : NSButton
@end
@implementation FerryWindowButton
- (void)drawRect:(NSRect)rect {}
@end

static const CGFloat title_bar_height = 28;

static NSButton *new_window_button(NSWindowButton which, NSWindowStyleMask mask)
{
    SEL action;
    BOOL enabled;
    switch (which) {
    case NSWindowCloseButton: action = @selector(performClose:); enabled = (mask & NSWindowStyleMaskClosable) != 0; break;
    case NSWindowMiniaturizeButton: action = @selector(performMiniaturize:); enabled = (mask & NSWindowStyleMaskMiniaturizable) != 0; break;
    case NSWindowZoomButton: action = @selector(performZoom:); enabled = (mask & NSWindowStyleMaskResizable) != 0; break;
    default: return nil;
    }
    NSRect frame = NSMakeRect(7 + 20 * (CGFloat)which, (title_bar_height - 16) / 2, 14, 16);
    FerryWindowButton *b = [[FerryWindowButton alloc] initWithFrame:frame];
    [b setTitle:@""];
    [b setBordered:NO];
    [b setAction:action];
    [b setEnabled:enabled];
    return [b autorelease];
}

@implementation NSWindow (FerryDocumentApps)
+ (NSArray<NSNumber *> *)windowNumbersWithOptions:(NSWindowNumberListOptions)options
{
    /* front to back, as the window server stacks them (freemac 1.333) */
    NSMutableArray *out = [NSMutableArray array];
    for (NSWindow *w in AWindowsFrontToBack())
        [out addObject:@([w windowNumber])];
    return out;
}
+ (NSInteger)windowNumberAtPoint:(NSPoint)point belowWindowWithWindowNumber:(NSInteger)windowNumber
{
    BOOL below = windowNumber == 0;
    for (NSNumber *n in [self windowNumbersWithOptions:0]) {
        if (!below) {
            below = [n integerValue] == windowNumber;
            continue;
        }
        NSWindow *w = [NSApp windowWithWindowNumber:[n integerValue]];
        if (NSPointInRect(point, [w frame]))
            return [n integerValue];
    }
    return 0;
}
/* a window's animator, as a view's (NSAnimationContext.m): its frame and
 * its alpha value move over the context's duration */
- (instancetype)animator { return AAnimatorFor(self); }
- (NSDictionary *)animations { return assoc(self, &animations_key) ?: @{}; }
- (void)setAnimations:(NSDictionary *)animations { set_assoc_copy(self, &animations_key, animations); }
- (id)animationForKey:(NSString *)key
{
    id a = [self animations][key];
    if (a)
        return a == [NSNull null] ? nil : a;
    return [[self class] defaultAnimationForKey:key];
}
+ (id)defaultAnimationForKey:(NSString *)key
{
    return [key isEqualToString:@"frame"] || [key isEqualToString:@"alphaValue"] ? [CABasicAnimation animation] : nil;
}
- (void)setIsVisible:(BOOL)flag
{
    AWindowOrderDirectly(self, flag);
}
- (NSWindowSharingType)sharingType
{
    NSNumber *n = assoc(self, &sharing_key);
    return n ? [n unsignedIntegerValue] : NSWindowSharingReadOnly;
}
- (void)setSharingType:(NSWindowSharingType)type { set_assoc(self, &sharing_key, @(type)); }
- (BOOL)isRestorable
{
    NSNumber *n = assoc(self, &restorable_key);
    return n ? [n boolValue] : YES;
}
- (void)setRestorable:(BOOL)flag { set_assoc(self, &restorable_key, @(flag)); }
- (Class)restorationClass { return assoc(self, &restoration_class_key); }
- (void)setRestorationClass:(Class)cls { set_assoc(self, &restoration_class_key, cls); }
- (void)invalidateRestorableState {}
- (BOOL)showsResizeIndicator
{
    NSNumber *n = assoc(self, &resize_indicator_key);
    return n ? [n boolValue] : YES;
}
- (void)setShowsResizeIndicator:(BOOL)flag { set_assoc(self, &resize_indicator_key, @(flag)); }
- (NSArray *)_ferryWindowButtons
{
    NSArray *buttons = assoc(self, &title_bar_key);
    if (buttons || !([self styleMask] & NSWindowStyleMaskTitled))
        return buttons;
    NSRect frame = [self frame];
    NSView *container = [[[NSView alloc] initWithFrame:NSMakeRect(0, frame.size.height - title_bar_height,
                                                                  frame.size.width, title_bar_height)] autorelease];
    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, title_bar_height)] autorelease];
    [container addSubview:bar];
    NSMutableArray *made = [NSMutableArray array];
    for (NSWindowButton which = NSWindowCloseButton; which <= NSWindowZoomButton; which++) {
        NSButton *b = new_window_button(which, [self styleMask]);
        [b setTarget:self];
        [bar addSubview:b];
        [made addObject:b];
    }
    set_assoc(self, &title_bar_view_key, container);   /* a view doesn't keep its superview */
    /* the views in it are in the window, as an accessory's view asks
     * (freemac 1.389: Pika's toolbar converts its sidebar button's frame
     * to the window's) */
    [container _setWindow:self];
    set_assoc(self, &title_bar_key, made);
    return made;
}
/* The title bar's accessories (freemac 1.389, Pika's palette toggle and
 * its Swap, View and Pick buttons): each controller's view sits in the
 * title bar, the leading ones after the window's buttons and the trailing
 * ones in from the right edge, in the order they were added, upright in
 * its middle, as on a Mac. Views at the bottom of the title bar aren't
 * shown yet. */
static char accessory_views_key;
static void place_accessories(NSWindow *w, CGFloat width)
{
    NSArray *buttons = objc_getAssociatedObject(w, &title_bar_key);
    NSView *bar = [[buttons firstObject] superview];
    if (!bar)
        return;
    if ([bar frame].size.width != width)
        [bar setFrame:NSMakeRect(0, 0, width, title_bar_height)];
    NSMutableArray *shown = [NSMutableArray array];
    CGFloat lead = NSMaxX([[buttons lastObject] frame]) + 12, trail = width - 8;
    for (NSTitlebarAccessoryViewController *c in [w titlebarAccessoryViewControllers]) {
        NSView *v = [c view];
        NSLayoutAttribute at = [c layoutAttribute];
        if (!v || [c isHidden] || (at != NSLayoutAttributeLeading && at != NSLayoutAttributeLeft &&
                                   at != NSLayoutAttributeTrailing && at != NSLayoutAttributeRight))
            continue;
        [shown addObject:v];
        if ([v superview] != bar)
            [bar addSubview:v];
        NSSize vs = [v frame].size;
        CGFloat y = floor((title_bar_height - vs.height) / 2), x;
        if (at == NSLayoutAttributeLeading || at == NSLayoutAttributeLeft) {
            x = lead;
            lead += vs.width;
        } else {
            trail -= vs.width;
            x = trail;
        }
        if (!NSEqualPoints([v frame].origin, NSMakePoint(x, y)))
            [v setFrameOrigin:NSMakePoint(x, y)];
    }
    for (NSView *v in objc_getAssociatedObject(w, &accessory_views_key))
        if (![shown containsObject:v] && [v superview] == bar)
            [v removeFromSuperview];
    objc_setAssociatedObject(w, &accessory_views_key, shown, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* Whether a title-bar view holds a view the app put there: anything but
 * Ferry's own buttons and the plain views that hold them. */
static BOOL holds_app_views(NSView *view)
{
    for (NSView *v in [view subviews]) {
        if ([v isKindOfClass:[FerryWindowButton class]])
            continue;
        if ([v class] != [NSView class] || holds_app_views(v))
            return YES;
    }
    return NO;
}
/* The title bar's view, drawn (freemac 1.380, ONLYOFFICE). Apps that make
 * their title bar their own put views beside the window's buttons, in the
 * buttons' superview: ONLYOFFICE's home button and document tabs are there.
 * freemac's window manager draws the title bar itself, so Ferry shows these
 * views across the top of the window, over the strip the app's toolbar
 * keeps there (or, in a window whose content runs under its title bar, over
 * the content's top), where they sit on a Mac. A window whose title bar
 * holds only Ferry's buttons gets nothing drawn. */
- (NSView *)_ferryTitleBarRoot
{
    NSView *container = assoc(self, &title_bar_view_key);
    if (!container)
        return nil;
    NSView *toolbar = [self _toolbarView];
    BOOL strip = toolbar && ![toolbar isHidden] && [toolbar frame].size.height > 0;
    if (!strip && !([self styleMask] & NSWindowStyleMaskFullSizeContentView))
        return nil;
    NSSize size = [[self contentView] frame].size;
    place_accessories(self, size.width);
    if (!holds_app_views(container))
        return nil;
    if (strip)
        size.height += [toolbar frame].size.height;
    NSRect want = NSMakeRect(0, size.height - title_bar_height, size.width, title_bar_height);
    if (!NSEqualRects([container frame], want))
        [container setFrame:want];
    if ([container window] != self)
        [container _setWindow:self];
    return container;
}
- (NSButton *)standardWindowButton:(NSWindowButton)button
{
    NSArray *buttons = button <= NSWindowZoomButton ? [self _ferryWindowButtons] : nil;
    return buttons ? buttons[button] : nil;
}
+ (NSButton *)standardWindowButton:(NSWindowButton)button forStyleMask:(NSWindowStyleMask)styleMask
{
    return new_window_button(button, styleMask);
}

- (NSMutableArray *)_accessories
{
    NSMutableArray *a = assoc(self, &accessories_key);
    if (!a)
        set_assoc(self, &accessories_key, a = [NSMutableArray array]);
    return a;
}
- (NSArray *)titlebarAccessoryViewControllers { return [[[self _accessories] copy] autorelease]; }
- (void)setTitlebarAccessoryViewControllers:(NSArray *)controllers
{
    [[self _accessories] setArray:controllers ?: @[]];
}
- (void)addTitlebarAccessoryViewController:(NSTitlebarAccessoryViewController *)controller
{
    if (controller)
        [[self _accessories] addObject:controller];
    [self _ferryWindowButtons];   /* the title-bar view the accessories go in */
}
- (void)insertTitlebarAccessoryViewController:(NSTitlebarAccessoryViewController *)controller atIndex:(NSInteger)i
{
    NSMutableArray *a = [self _accessories];
    if (controller && i >= 0 && (NSUInteger)i <= a.count)
        [a insertObject:controller atIndex:(NSUInteger)i];
}
- (void)removeTitlebarAccessoryViewControllerAtIndex:(NSInteger)i
{
    NSMutableArray *a = [self _accessories];
    if (i >= 0 && (NSUInteger)i < a.count)
        [a removeObjectAtIndex:(NSUInteger)i];
}
@end

@implementation NSTitlebarAccessoryViewController
- (void)viewWillAppear {}
- (void)viewDidAppear {}
- (void)viewDidDisappear {}
@end

/* ---- editing ------------------------------------------------------------------------- */

@implementation NSViewController (FerryEditor)
- (BOOL)commitEditing { return YES; }
- (void)discardEditing {}
- (void)commitEditingWithDelegate:(id)delegate didCommitSelector:(SEL)sel contextInfo:(void *)contextInfo
{
    if (!delegate || !sel)
        return;
    /* delegate:didCommit:contextInfo: */
    void (*f)(id, SEL, id, BOOL, void *) = (void (*)(id, SEL, id, BOOL, void *))objc_msgSend;
    f(delegate, sel, self, YES, contextInfo);
}
- (BOOL)commitEditingAndReturnError:(NSError **)error { return YES; }
- (void)objectDidBeginEditing:(id<NSEditor>)editor {}
- (void)objectDidEndEditing:(id<NSEditor>)editor {}
@end

/* A document hears from the views editing its contents (NSEditorRegistration,
 * Skim's note editor) and asks them to finish before it saves or closes
 * (NSEditor). They are not retained; each says when it is done. (freemac 1.NEXT, Skim) */
static char editors_key;
static NSPointerArray *document_editors(NSDocument *doc, BOOL make)
{
    NSPointerArray *list = objc_getAssociatedObject(doc, &editors_key);
    if (!list && make) {
        list = [NSPointerArray pointerArrayWithOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality];
        objc_setAssociatedObject(doc, &editors_key, list, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return list;
}
static NSArray *editors_now(NSDocument *doc)
{
    NSPointerArray *list = document_editors(doc, NO);
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < list.count; i++)
        if ([list pointerAtIndex:i])
            [all addObject:(id)[list pointerAtIndex:i]];
    return all;
}

@implementation NSDocument (FerryEditorRegistration)
- (void)objectDidBeginEditing:(id)editor
{
    if (!editor)
        return;
    NSPointerArray *list = document_editors(self, YES);
    for (NSUInteger i = 0; i < list.count; i++)
        if ([list pointerAtIndex:i] == (void *)editor)
            return;
    [list addPointer:(void *)editor];
}
- (void)objectDidEndEditing:(id)editor
{
    NSPointerArray *list = document_editors(self, NO);
    for (NSUInteger i = list.count; i > 0; i--)
        if ([list pointerAtIndex:i - 1] == (void *)editor)
            [list removePointerAtIndex:i - 1];
}
- (BOOL)commitEditing
{
    for (id editor in editors_now(self))
        if ([editor respondsToSelector:@selector(commitEditing)] && ![editor commitEditing])
            return NO;
    return YES;
}
- (BOOL)commitEditingAndReturnError:(NSError **)error
{
    if (error)
        *error = nil;
    return [self commitEditing];
}
- (void)commitEditingWithDelegate:(id)delegate didCommitSelector:(SEL)sel contextInfo:(void *)contextInfo
{
    BOOL done = [self commitEditing];
    if (!delegate || !sel)
        return;
    void (*f)(id, SEL, id, BOOL, void *) = (void (*)(id, SEL, id, BOOL, void *))objc_msgSend;
    f(delegate, sel, self, done, contextInfo);
}
- (void)discardEditing
{
    for (id editor in editors_now(self))
        if ([editor respondsToSelector:@selector(discardEditing)])
            [editor discardEditing];
}
@end

/* ---- attributed strings ---------------------------------------------------------------- */

NSAttributedStringKey const NSStrikethroughColorAttributeName = @"NSStrikethroughColor";
NSAttributedStringKey const NSBaselineOffsetAttributeName = @"NSBaselineOffset";
NSAttributedStringKey const NSSuperscriptAttributeName = @"NSSuperScript";
NSAttributedStringKey const NSObliquenessAttributeName = @"NSObliqueness";
NSAttributedStringKey const NSExpansionAttributeName = @"NSExpansion";
NSAttributedStringKey const NSStrokeWidthAttributeName = @"NSStrokeWidth";
NSAttributedStringKey const NSStrokeColorAttributeName = @"NSStrokeColor";

@implementation NSAttributedString (FerryAttributeKinds)
static NSDictionary *attributes_of_kind(NSAttributedString *s, NSRange range, NSArray *keys)
{
    if (![s length] || range.location >= [s length])
        return @{};
    NSDictionary *all = [s attributesAtIndex:range.location effectiveRange:NULL];
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *k in keys)
        if (all[k])
            out[k] = all[k];
    return out;
}
- (NSDictionary *)fontAttributesInRange:(NSRange)range
{
    return attributes_of_kind(self, range, @[
        NSFontAttributeName, NSForegroundColorAttributeName, NSBackgroundColorAttributeName,
        NSUnderlineStyleAttributeName, NSUnderlineColorAttributeName, NSStrikethroughStyleAttributeName,
        NSStrikethroughColorAttributeName, NSShadowAttributeName, NSKernAttributeName, NSLigatureAttributeName,
        NSBaselineOffsetAttributeName, NSSuperscriptAttributeName, NSObliquenessAttributeName,
        NSExpansionAttributeName, NSStrokeWidthAttributeName, NSStrokeColorAttributeName
    ]);
}
- (NSDictionary *)rulerAttributesInRange:(NSRange)range
{
    return attributes_of_kind(self, range, @[ NSParagraphStyleAttributeName ]);
}
@end

@implementation NSMutableAttributedString (FerryFixing)
- (void)fixAttributesInRange:(NSRange)range
{
    [self fixFontAttributeInRange:range];
    [self fixParagraphStyleAttributeInRange:range];
    [self fixAttachmentAttributeInRange:range];
}
- (void)fixFontAttributeInRange:(NSRange)range
{
    NSUInteger len = [self length];
    if (range.location >= len)
        return;
    range.length = MIN(range.length, len - range.location);
    __block NSFont *last = range.location > 0 ? [self attribute:NSFontAttributeName atIndex:range.location - 1
                                                  effectiveRange:NULL]
                                               : nil;
    NSMutableArray *missing = [NSMutableArray array];
    [self enumerateAttribute:NSFontAttributeName inRange:range options:0
                  usingBlock:^(id font, NSRange r, BOOL *stop) {
                      if (font)
                          last = font;
                      else
                          [missing addObject:@[ [NSValue valueWithRange:r], last ?: [NSFont fontWithName:@"Helvetica" size:12] ?: [NSFont systemFontOfSize:12] ]];
                  }];
    for (NSArray *m in missing)
        [self addAttribute:NSFontAttributeName value:m[1] range:[m[0] rangeValue]];
}
/* a paragraph has one style, so each style is kept as it is */
- (void)fixParagraphStyleAttributeInRange:(NSRange)range {}
- (void)fixAttachmentAttributeInRange:(NSRange)range {}
@end

/* ---- text checking ------------------------------------------------------------------- */

static char checking_key;

@implementation NSTextView (FerryTextChecking)
- (NSTextCheckingTypes)enabledTextCheckingTypes
{
    NSTextCheckingTypes t = [assoc(self, &checking_key) unsignedLongLongValue];
    /* the kinds the settings give, besides any others it was set to */
    t &= ~(NSTextCheckingTypes)(NSTextCheckingTypeSpelling | NSTextCheckingTypeGrammar | NSTextCheckingTypeQuote |
                                NSTextCheckingTypeDash | NSTextCheckingTypeLink | NSTextCheckingTypeReplacement |
                                NSTextCheckingTypeCorrection);
    if ([self isContinuousSpellCheckingEnabled])
        t |= NSTextCheckingTypeSpelling;
    if ([self isGrammarCheckingEnabled])
        t |= NSTextCheckingTypeGrammar;
    if ([self isAutomaticQuoteSubstitutionEnabled])
        t |= NSTextCheckingTypeQuote;
    if ([self isAutomaticDashSubstitutionEnabled])
        t |= NSTextCheckingTypeDash;
    if ([self isAutomaticLinkDetectionEnabled])
        t |= NSTextCheckingTypeLink;
    if ([self isAutomaticTextReplacementEnabled])
        t |= NSTextCheckingTypeReplacement;
    if ([self isAutomaticSpellingCorrectionEnabled])
        t |= NSTextCheckingTypeCorrection;
    return t;
}
- (void)setEnabledTextCheckingTypes:(NSTextCheckingTypes)t
{
    set_assoc(self, &checking_key, @(t));
    [self setContinuousSpellCheckingEnabled:(t & NSTextCheckingTypeSpelling) != 0];
    [self setGrammarCheckingEnabled:(t & NSTextCheckingTypeGrammar) != 0];
    [self setAutomaticQuoteSubstitutionEnabled:(t & NSTextCheckingTypeQuote) != 0];
    [self setAutomaticDashSubstitutionEnabled:(t & NSTextCheckingTypeDash) != 0];
    [self setAutomaticLinkDetectionEnabled:(t & NSTextCheckingTypeLink) != 0];
    [self setAutomaticTextReplacementEnabled:(t & NSTextCheckingTypeReplacement) != 0];
    [self setAutomaticSpellingCorrectionEnabled:(t & NSTextCheckingTypeCorrection) != 0];
}
@end

/* ---- documents ------------------------------------------------------------------------ */

@implementation NSDocument (FerryDocumentApps)
- (void)unblockUserInteraction {}
@end

/* ---- cells --------------------------------------------------------------------------- */

static char truncates_key, image_scaling_key;

@implementation NSCell (FerryDocumentApps)
- (BOOL)truncatesLastVisibleLine { return [assoc(self, &truncates_key) boolValue]; }
- (void)setTruncatesLastVisibleLine:(BOOL)flag { set_assoc(self, &truncates_key, @(flag)); }
@end
@implementation NSButtonCell (FerryDocumentApps)
- (NSImageScaling)imageScaling
{
    NSNumber *n = assoc(self, &image_scaling_key);
    if (n)
        return [n integerValue];
    NSView *v = [self controlView];
    return [v isKindOfClass:[NSButton class]] ? [(NSButton *)v imageScaling] : NSImageScaleProportionallyDown;
}
- (void)setImageScaling:(NSImageScaling)scaling
{
    set_assoc(self, &image_scaling_key, @(scaling));
    NSView *v = [self controlView];
    if ([v isKindOfClass:[NSButton class]] && [(NSButton *)v cell] == self)
        [(NSButton *)v setImageScaling:scaling];
}
@end

static char bezel_key;

@implementation NSTextFieldCell (FerryDocumentApps)
- (NSTextFieldBezelStyle)bezelStyle
{
    NSView *v = [self controlView];
    if ([v isKindOfClass:[NSTextField class]] && [(NSTextField *)v cell] == self)
        return [(NSTextField *)v bezelStyle];
    return [assoc(self, &bezel_key) integerValue];
}
- (void)setBezelStyle:(NSTextFieldBezelStyle)style
{
    set_assoc(self, &bezel_key, @(style));
    NSView *v = [self controlView];
    if ([v isKindOfClass:[NSTextField class]] && [(NSTextField *)v cell] == self)
        [(NSTextField *)v setBezelStyle:style];
}
@end

/* ---- text views and images ---------------------------------------------------------------- */

@implementation NSTextView (FerryDocumentApps)
- (NSUInteger)characterIndexForPoint:(NSPoint)screenPoint
{
    NSWindow *w = [self window];
    if (!w)
        return NSNotFound;
    NSPoint p = [self convertPoint:[w convertPointFromScreen:screenPoint] fromView:nil];
    if (!NSPointInRect(p, [self bounds]))
        return NSNotFound;
    NSUInteger i = [self characterIndexForInsertionAtPoint:p];
    NSUInteger n = [[self string] length];
    if (n == 0)
        return NSNotFound;
    return i >= n ? n - 1 : i;
}
- (NSMenu *)menuForEvent:(NSEvent *)event
{
    NSMenu *menu = [self menu] ?: [[self class] defaultMenu];
    id<NSTextViewDelegate> d = (id)[self delegate];
    if ([d respondsToSelector:@selector(textView:menu:forEvent:atIndex:)]) {
        NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
        menu = [d textView:self menu:menu forEvent:event atIndex:[self characterIndexForInsertionAtPoint:p]];
    }
    return menu;
}
@end

@implementation NSBitmapImageRep (FerryFocusedView)
- (instancetype)initWithFocusedViewRect:(NSRect)rect
{
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext];
    size_t height = cg ? CGBitmapContextGetHeight(cg) : 0;
    CGImageRef all = height ? CGBitmapContextCreateImage(cg) : NULL;
    if (!all) {
        [self release];
        return nil;
    }
    /* the rectangle in the context's pixels, whose rows run top down in the image */
    CGRect d = CGRectIntegral(CGContextConvertRectToDeviceSpace(cg, NSRectToCGRect(rect)));
    d.origin.y = (CGFloat)height - CGRectGetMaxY(d);
    CGImageRef part = CGImageCreateWithImageInRect(all, d);
    CGImageRelease(all);
    if (!part) {
        [self release];
        return nil;
    }
    self = [self initWithCGImage:part];
    CGImageRelease(part);
    [self setSize:rect.size];
    return self;
}
@end

/* ---- the application ------------------------------------------------------------------ */

static BOOL customize_touch_bar_item = YES;

@implementation NSApplication (FerryDocumentApps)
/* the documents of the windows front to back, then the rest */
- (NSArray *)orderedDocuments
{
    NSMutableArray *out = [NSMutableArray array];
    for (NSWindow *w in [self orderedWindows]) {
        id doc = [[w windowController] document];
        if (doc && ![out containsObject:doc])
            [out addObject:doc];
    }
    for (id doc in [[NSDocumentController sharedDocumentController] documents])
        if (![out containsObject:doc])
            [out addObject:doc];
    return out;
}
- (NSArray<NSWindow *> *)orderedWindows
{
    NSMutableArray *out = [NSMutableArray array];
    for (NSNumber *n in [NSWindow windowNumbersWithOptions:0]) {
        NSWindow *w = [self windowWithWindowNumber:[n integerValue]];
        if (w)
            [out addObject:w];
    }
    return out;
}
- (BOOL)automaticCustomizeTouchBarMenuItemEnabled { return customize_touch_bar_item; }
- (void)setAutomaticCustomizeTouchBarMenuItemEnabled:(BOOL)flag { customize_touch_bar_item = flag; }
@end

/* ---- the workspace ----------------------------------------------------------------------- */

NSWorkspaceLaunchConfigurationKey const NSWorkspaceLaunchConfigurationAppleEvent =
    @"NSWorkspaceLaunchConfigurationAppleEvent";
NSWorkspaceLaunchConfigurationKey const NSWorkspaceLaunchConfigurationArchitecture =
    @"NSWorkspaceLaunchConfigurationArchitecture";

@implementation NSWorkspace (FerryLaunchOptions)
/* Each URL is opened as openURL: opens it (the desktop picks the
 * program); there is no Mac application to answer, so the answer is nil,
 * with an error when a URL couldn't be opened. */
- (NSRunningApplication *)openURLs:(NSArray<NSURL *> *)urls withApplicationAtURL:(NSURL *)applicationURL
                           options:(NSWorkspaceLaunchOptions)options
                     configuration:(NSDictionary<NSWorkspaceLaunchConfigurationKey, id> *)configuration
                             error:(NSError **)error
{
    for (NSURL *url in urls) {
        if (![self openURL:url]) {
            if (error)
                *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError
                                         userInfo:url ? @{NSURLErrorKey : url} : nil];
            return nil;
        }
    }
    if (error)
        *error = nil;
    return nil;
}
- (NSImage *)iconForContentType:(UTType *)contentType
{
    NSString *identifier = [contentType identifier];
    return [self iconForFileType:identifier ?: @"public.data"];
}
@end

/* ---- file promises ------------------------------------------------------------------------- */

@implementation NSFilePromiseProvider {
    NSString *_fileType;
    id _userInfo;
    id<NSFilePromiseProviderDelegate> _delegate;   /* not retained */
}
- (id<NSFilePromiseProviderDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSFilePromiseProviderDelegate>)delegate { _delegate = delegate; }
- (instancetype)initWithFileType:(NSString *)fileType delegate:(id<NSFilePromiseProviderDelegate>)delegate
{
    if ((self = [super init])) {
        _fileType = [fileType copy];
        _delegate = delegate;
    }
    return self;
}
- (void)dealloc
{
    [_fileType release];
    [_userInfo release];
    [super dealloc];
}
- (NSString *)fileType { return _fileType; }
- (void)setFileType:(NSString *)type
{
    [_fileType autorelease];
    _fileType = [type copy];
}
- (id)userInfo { return _userInfo; }
- (void)setUserInfo:(id)info
{
    [_userInfo autorelease];
    _userInfo = [info retain];
}
- (NSArray *)writableTypesForPasteboard:(NSPasteboard *)pasteboard { return @[ NSPasteboardTypeFileURL ]; }

/* The promise kept: the file, written by the delegate into a new folder
 * of the temporary folder, is the pasteboard's file URL. */
- (id)pasteboardPropertyListForType:(NSPasteboardType)type
{
    id<NSFilePromiseProviderDelegate> delegate = _delegate;
    if (![type isEqualToString:NSPasteboardTypeFileURL] || !delegate)
        return nil;
    NSString *name = [delegate filePromiseProvider:self fileNameForType:_fileType];
    if (![name length])
        return nil;
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                [NSString stringWithFormat:@"ferry-promise-%@",
                                                                           [[NSUUID UUID] UUIDString]]];
    if (![[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil
                                                         error:NULL])
        return nil;
    NSURL *url = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:[name lastPathComponent]]];
    __block BOOL done = NO, ok = NO;
    [delegate filePromiseProvider:self writePromiseToURL:url completionHandler:^(NSError *error) {
        ok = !error;
        done = YES;
    }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!done && [limit timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    return ok ? [url absoluteString] : nil;
}
@end

/* No other program here makes promises: there are none to receive. */
@implementation NSFilePromiseReceiver
+ (NSArray *)readableDraggedTypes { return @[]; }
+ (NSArray *)readableTypesForPasteboard:(NSPasteboard *)pasteboard { return @[]; }
- (id)initWithPasteboardPropertyList:(id)propertyList ofType:(NSPasteboardType)type
{
    [self release];
    return nil;
}
- (NSArray *)fileTypes { return @[]; }
- (NSArray *)fileNames { return @[]; }
- (void)receivePromisedFilesAtDestination:(NSURL *)destinationDir options:(NSDictionary *)options
                           operationQueue:(NSOperationQueue *)operationQueue
                                   reader:(void (^)(NSURL *, NSError *))reader
{
}
@end

/* ---- images ------------------------------------------------------------------------------- */

/* imageWithSystemSymbolName:accessibilityDescription: is in AppKitNewer.m
 * (freemac 1.232), with the few symbol images Ferry draws itself. */

/* ---- colour spaces ------------------------------------------------------------------------- */

@implementation NSColorSpace {
    CGColorSpaceRef _space;
    NSString *_name;
}
+ (BOOL)supportsSecureCoding { return YES; }

static NSColorSpace *named_space(NSColorSpace **slot, CGColorSpaceRef cg, NSString *name)
{
    if (!*slot) {
        *slot = [[NSColorSpace alloc] initWithCGColorSpace:cg];
        (*slot)->_name = [name copy];
    }
    CGColorSpaceRelease(cg);
    return *slot;
}
#define SPACE(sel, make, label)                                                                                        \
    +(NSColorSpace *)sel                                                                                               \
    {                                                                                                                  \
        static NSColorSpace *space;                                                                                    \
        return space ?: named_space(&space, make, label);                                                              \
    }
SPACE(sRGBColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceSRGB), @"sRGB IEC61966-2.1")
SPACE(genericRGBColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB), @"Generic RGB")
SPACE(deviceRGBColorSpace, CGColorSpaceCreateDeviceRGB(), @"Device RGB")
SPACE(extendedSRGBColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB), @"Extended sRGB")
SPACE(displayP3ColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3), @"Display P3")
SPACE(adobeRGB1998ColorSpace, CGColorSpaceCreateDeviceRGB(), @"Adobe RGB (1998)")
SPACE(genericGrayColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceGenericGray), @"Generic Gray")
SPACE(genericGamma22GrayColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2),
      @"Generic Gray Gamma 2.2")
SPACE(deviceGrayColorSpace, CGColorSpaceCreateDeviceGray(), @"Device Gray")
SPACE(genericCMYKColorSpace, CGColorSpaceCreateWithName(kCGColorSpaceGenericCMYK), @"Generic CMYK")
SPACE(deviceCMYKColorSpace, CGColorSpaceCreateDeviceCMYK(), @"Device CMYK")
#undef SPACE

- (instancetype)initWithCGColorSpace:(CGColorSpaceRef)cg
{
    if (!cg) {
        [self release];
        return nil;
    }
    if ((self = [super init]))
        _space = CGColorSpaceRetain(cg);
    return self;
}
- (void)dealloc
{
    CGColorSpaceRelease(_space);
    [_name release];
    [super dealloc];
}
- (CGColorSpaceRef)CGColorSpace { return _space; }
- (NSColorSpaceModel)colorSpaceModel
{
    switch (CGColorSpaceGetModel(_space)) {
    case kCGColorSpaceModelMonochrome: return NSColorSpaceModelGray;
    case kCGColorSpaceModelRGB: return NSColorSpaceModelRGB;
    case kCGColorSpaceModelCMYK: return NSColorSpaceModelCMYK;
    case kCGColorSpaceModelLab: return NSColorSpaceModelLAB;
    case kCGColorSpaceModelDeviceN: return NSColorSpaceModelDeviceN;
    case kCGColorSpaceModelIndexed: return NSColorSpaceModelIndexed;
    case kCGColorSpaceModelPattern: return NSColorSpaceModelPatterned;
    default: return NSColorSpaceModelUnknown;
    }
}
- (NSInteger)numberOfColorComponents { return (NSInteger)CGColorSpaceGetNumberOfComponents(_space); }
- (NSString *)localizedName
{
    if (_name)
        return _name;
    NSString *cg = [(NSString *)CGColorSpaceCopyName(_space) autorelease];
    return cg ?: @"";
}
- (BOOL)isEqual:(id)other
{
    return other == self || ([other isKindOfClass:[NSColorSpace class]] &&
                             [other colorSpaceModel] == [self colorSpaceModel] &&
                             [[other localizedName] isEqualToString:[self localizedName]]);
}
- (NSUInteger)hash { return (NSUInteger)[self colorSpaceModel] ^ [[self localizedName] hash]; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@: %p> %@", [self class], self, [self localizedName]];
}

/* kept by its model: grey, CMYK or RGB */
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeInteger:[self colorSpaceModel] forKey:@"NSModel"]; }
- (instancetype)initWithCoder:(NSCoder *)coder
{
    NSInteger model = [coder decodeIntegerForKey:@"NSModel"];
    NSColorSpace *s = model == NSColorSpaceModelGray   ? [NSColorSpace genericGrayColorSpace]
                      : model == NSColorSpaceModelCMYK ? [NSColorSpace genericCMYKColorSpace]
                                                       : [NSColorSpace sRGBColorSpace];
    [self release];
    return [s retain];
}
@end

NSColor *FerryColorWithComponents(NSColorSpace *space, const CGFloat *k, NSInteger count);

@interface NSColor (FerryLab)
- (NSColorSpace *)_ferryColorSpace;
@end

@implementation NSColor (FerryColorSpaces)
- (NSColorSpace *)colorSpace { return [self _ferryColorSpace] ?: [NSColorSpace sRGBColorSpace]; }
+ (NSColor *)colorWithColorSpace:(NSColorSpace *)space components:(const CGFloat *)c count:(NSInteger)count
{
    if (!c || count < 1)
        return nil;
    switch ([space colorSpaceModel]) {
    case NSColorSpaceModelLAB:
        return FerryColorWithComponents(space, c, count);
    case NSColorSpaceModelGray:
        return [NSColor colorWithWhite:c[0] alpha:count > 1 ? c[1] : 1];
    case NSColorSpaceModelCMYK:
        if (count < 4)
            return nil;
        return [NSColor colorWithRed:(1 - c[0]) * (1 - c[3]) green:(1 - c[1]) * (1 - c[3])
                                blue:(1 - c[2]) * (1 - c[3]) alpha:count > 4 ? c[4] : 1];
    default:
        if (count < 3)
            return nil;
        return [NSColor colorWithRed:c[0] green:c[1] blue:c[2] alpha:count > 3 ? c[3] : 1];
    }
}
@end

/* ---- the Touch Bar ---------------------------------------------------------------------- */

/* There is no Touch Bar: the item keeps what it is given. */
@implementation NSPopoverTouchBarItem
@synthesize popoverTouchBar = _popoverTouchBar, customizationLabel = _label,
            collapsedRepresentation = _collapsed, collapsedRepresentationImage = _collapsedImage,
            collapsedRepresentationLabel = _collapsedLabel, pressAndHoldTouchBar = _pressAndHold,
            showsCloseButton = _showsClose;
- (void)dealloc
{
    [_popoverTouchBar release];
    [_label release];
    [_collapsed release];
    [_collapsedImage release];
    [_collapsedLabel release];
    [_pressAndHold release];
    [super dealloc];
}
- (void)showPopover:(id)sender {}
- (void)dismissPopover:(id)sender {}
@end

/* ---- the secure text view ------------------------------------------------------------- */

/* The text view that edits a secure text field on a Mac. It has no public
 * interface (HNHUi declares one, to subclass it), so none is in Ferry's
 * headers; in Ferry a text field edits its own text, and this is a text
 * view whose text can't be copied or cut out of it. */
@interface NSSecureTextView : NSTextView
@end
@implementation NSSecureTextView
- (void)copy:(id)sender { NSBeep(); }
- (void)cut:(id)sender { NSBeep(); }
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if ([item action] == @selector(copy:) || [item action] == @selector(cut:))
        return NO;
    return [super validateMenuItem:item];
}
@end
