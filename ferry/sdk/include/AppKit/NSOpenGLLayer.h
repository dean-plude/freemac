/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: NSOpenGLLayer (freemac 1.375, Ferry 0.191.0), a Core
 * Animation layer that an app draws with an NSOpenGLContext. Written for
 * freemac from Apple's public AppKit reference; not Apple's header.
 * Implemented in ferry/appkit/NSOpenGL.m. */
#ifndef _FERRY_APPKIT_NSOPENGLLAYER_H_
#define _FERRY_APPKIT_NSOPENGLLAYER_H_
#import <AppKit/NSOpenGL.h>
#import <QuartzCore/CAOpenGLLayer.h>

@class NSView;

@interface NSOpenGLLayer : CAOpenGLLayer
@property (assign) NSView *view;
@property (retain) NSOpenGLPixelFormat *openGLPixelFormat;
@property (retain) NSOpenGLContext *openGLContext;
- (NSOpenGLPixelFormat *)openGLPixelFormatForDisplayMask:(uint32_t)mask;
- (NSOpenGLContext *)openGLContextForPixelFormat:(NSOpenGLPixelFormat *)pixelFormat;
- (BOOL)canDrawInOpenGLContext:(NSOpenGLContext *)context pixelFormat:(NSOpenGLPixelFormat *)pixelFormat
                  forLayerTime:(CFTimeInterval)t displayTime:(const CVTimeStamp *)ts;
- (void)drawInOpenGLContext:(NSOpenGLContext *)context pixelFormat:(NSOpenGLPixelFormat *)pixelFormat
               forLayerTime:(CFTimeInterval)t displayTime:(const CVTimeStamp *)ts;
@end

#endif
