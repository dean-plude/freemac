/* SPDX-License-Identifier: GPL-3.0-or-later
 * MetalKit, from Apple's public documentation (freemac 1.310, UTM): MTKView,
 * a view that draws with Metal into a CAMetalLayer, and MTKTextureLoader,
 * which makes textures from pictures. */
#ifndef FERRY_METALKIT_H
#define FERRY_METALKIT_H
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <AppKit/AppKit.h>

@class MTKView;

@protocol MTKViewDelegate <NSObject>
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size;
- (void)drawInMTKView:(MTKView *)view;
@end

@interface MTKView : NSView <CALayerDelegate>
- (instancetype)initWithFrame:(CGRect)frameRect device:(id<MTLDevice>)device;
- (instancetype)initWithCoder:(NSCoder *)coder;
@property (nonatomic, weak) id<MTKViewDelegate> delegate;
@property (nonatomic, retain) id<MTLDevice> device;
@property (nonatomic, readonly) id<CAMetalDrawable> currentDrawable;
@property (nonatomic, readonly) MTLRenderPassDescriptor *currentRenderPassDescriptor;
@property (nonatomic, readonly) id<MTLTexture> depthStencilTexture;
@property (nonatomic, readonly) id<MTLTexture> multisampleColorTexture;
@property (nonatomic, readonly) id<MTLDevice> preferredDevice;
@property (nonatomic) BOOL framebufferOnly;
@property (nonatomic) BOOL presentsWithTransaction;
@property (nonatomic) MTLPixelFormat colorPixelFormat;
@property (nonatomic) MTLPixelFormat depthStencilPixelFormat;
@property (nonatomic) MTLTextureUsage depthStencilAttachmentTextureUsage;
@property (nonatomic) MTLTextureUsage multisampleColorAttachmentTextureUsage;
@property (nonatomic) MTLStorageMode depthStencilStorageMode;
@property (nonatomic) NSUInteger sampleCount;
@property (nonatomic) MTLClearColor clearColor;
@property (nonatomic) double clearDepth;
@property (nonatomic) uint32_t clearStencil;
@property (nonatomic) NSInteger preferredFramesPerSecond;
@property (nonatomic, getter=isPaused) BOOL paused;
@property (nonatomic) BOOL enableSetNeedsDisplay;
@property (nonatomic) BOOL autoResizeDrawable;
@property (nonatomic) CGSize drawableSize;
@property (nonatomic, readonly) CGSize preferredDrawableSize;
@property (nonatomic) CGColorSpaceRef colorspace;
- (void)releaseDrawables;
- (void)draw;
@end

typedef NSString *MTKTextureLoaderOption;
typedef NSString *MTKTextureLoaderOrigin;
FOUNDATION_EXPORT MTKTextureLoaderOption const MTKTextureLoaderOptionAllocateMipmaps, MTKTextureLoaderOptionGenerateMipmaps,
    MTKTextureLoaderOptionSRGB, MTKTextureLoaderOptionTextureUsage, MTKTextureLoaderOptionTextureCPUCacheMode,
    MTKTextureLoaderOptionTextureStorageMode, MTKTextureLoaderOptionCubeLayout, MTKTextureLoaderOptionOrigin,
    MTKTextureLoaderOptionLoadAsArray;
FOUNDATION_EXPORT MTKTextureLoaderOrigin const MTKTextureLoaderOriginTopLeft, MTKTextureLoaderOriginBottomLeft,
    MTKTextureLoaderOriginFlippedVertically;
FOUNDATION_EXPORT NSString *const MTKTextureLoaderErrorDomain, *const MTKTextureLoaderErrorKey;

typedef void (^MTKTextureLoaderCallback)(id<MTLTexture> texture, NSError *error);

@interface MTKTextureLoader : NSObject
@property (readonly) id<MTLDevice> device;
- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (id<MTLTexture>)newTextureWithCGImage:(CGImageRef)cgImage options:(NSDictionary<MTKTextureLoaderOption, id> *)options
                                  error:(NSError **)error;
- (void)newTextureWithCGImage:(CGImageRef)cgImage options:(NSDictionary<MTKTextureLoaderOption, id> *)options
            completionHandler:(MTKTextureLoaderCallback)completionHandler;
- (id<MTLTexture>)newTextureWithContentsOfURL:(NSURL *)URL options:(NSDictionary<MTKTextureLoaderOption, id> *)options
                                        error:(NSError **)error;
- (id<MTLTexture>)newTextureWithData:(NSData *)data options:(NSDictionary<MTKTextureLoaderOption, id> *)options
                               error:(NSError **)error;
- (id<MTLTexture>)newTextureWithName:(NSString *)name scaleFactor:(CGFloat)scaleFactor bundle:(NSBundle *)bundle
                             options:(NSDictionary<MTKTextureLoaderOption, id> *)options error:(NSError **)error;
@end

#endif
