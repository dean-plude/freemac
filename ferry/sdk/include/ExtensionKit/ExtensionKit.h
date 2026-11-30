/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: ExtensionKit (freemac 1.280, Ferry 0.103.0), written for
 * freemac from Apple's public documentation; not Apple's header. The view
 * controllers an app shows an app extension's view in, and the one that
 * lists the extensions a person can turn on. Ferry runs no app extensions,
 * so the host shows its placeholder view and the browser an empty list.
 * Served from AppKit's file. */
#ifndef _FERRY_EXTENSIONKIT_H_
#define _FERRY_EXTENSIONKIT_H_
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@class EXHostViewController;

@protocol EXHostViewControllerDelegate <NSObject>
@optional
- (BOOL)shouldAcceptXPCConnection:(NSXPCConnection *)connection;
- (void)hostViewControllerDidActivate:(EXHostViewController *)viewController;
- (void)hostViewControllerWillDeactivate:(EXHostViewController *)viewController error:(nullable NSError *)error;
@end

/* Shows an app extension's scene in the app's own window. */
@interface EXHostViewController : NSViewController
@property (nullable, weak) id<EXHostViewControllerDelegate> delegate;
/* Shown while there's no extension view; Ferry always shows it. */
@property (strong) NSView *placeholderView;
- (nullable NSXPCConnection *)makeXPCConnectionWithError:(NSError **)error;
@end

/* Lists the app's extensions, for a person to turn them on or off. */
@interface EXAppExtensionBrowserViewController : NSViewController
@end

NS_ASSUME_NONNULL_END

#endif
