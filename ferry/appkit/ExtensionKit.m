/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AppKit: ExtensionKit.framework (freemac 1.280, Ferry 0.103.0),
 * served from AppKit's file under its own framework name. Written from
 * Apple's public EXHostViewController and EXAppExtensionBrowserViewController
 * documentation.
 *
 * A Mac runs an app extension in a process of its own and shows its scene
 * in the host's view. Ferry runs no app extensions, so a host view
 * controller only ever shows its placeholder view (an empty view unless
 * the app sets one), and asking it for a connection to the extension
 * fails. The browser, where a person turns extensions on and off, says
 * that there are none. Built without ARC. */
#import "AInternal.h"
#import <ExtensionKit/ExtensionKit.h>

static NSError *FerryNoExtensions(void) {
    return [NSError errorWithDomain:NSCocoaErrorDomain
                               code:3328 /* NSFeatureUnsupportedError */
                           userInfo:@{NSLocalizedDescriptionKey: @"App extensions don't run in Ferry yet."}];
}

@implementation EXHostViewController {
    id<EXHostViewControllerDelegate> _delegate;
    NSView *_placeholderView;
}

- (void)dealloc {
    [_placeholderView release];
    [super dealloc];
}

- (id<EXHostViewControllerDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<EXHostViewControllerDelegate>)delegate { _delegate = delegate; }

- (NSView *)placeholderView {
    if (!_placeholderView) _placeholderView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    return _placeholderView;
}

- (void)setPlaceholderView:(NSView *)view {
    if (view == _placeholderView) return;
    [_placeholderView removeFromSuperview];
    [_placeholderView release];
    _placeholderView = [view retain];
    if ([self isViewLoaded]) [self showPlaceholder];
}

- (void)loadView {
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [self setView:v];
    [v release];
    [self showPlaceholder];
}

- (void)showPlaceholder {
    NSView *p = [self placeholderView];
    NSView *v = [self view];
    [p setFrame:[v bounds]];
    [p setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    if ([p superview] != v) [v addSubview:p];
}

- (NSXPCConnection *)makeXPCConnectionWithError:(NSError **)error {
    if (error) *error = FerryNoExtensions();
    return nil;
}

@end

@implementation EXAppExtensionBrowserViewController

- (void)loadView {
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 240)];
    NSTextField *label = [NSTextField labelWithString:@"No extensions are installed."];
    [label setAlignment:NSTextAlignmentCenter];
    [label setTextColor:[NSColor secondaryLabelColor]];
    [label sizeToFit];
    NSRect f = [label frame];
    f.origin.x = (400 - f.size.width) / 2;
    f.origin.y = (240 - f.size.height) / 2;
    [label setFrame:f];
    [label setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin];
    [v addSubview:label];
    [self setView:v];
    [v release];
}

@end
