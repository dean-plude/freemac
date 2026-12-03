/* SPDX-License-Identifier: GPL-3.0-or-later
 * MetalKit for Ferry (freemac 1.310, UTM's virtual machine display), written
 * from Apple's public MetalKit documentation.
 *
 * MTKView is a layer-backed view whose layer is a CAMetalLayer. It hands its
 * delegate (or its own drawRect:) a drawable and a render pass that clears
 * to clearColor, with depth, stencil and multisample textures when asked,
 * and keeps the drawable as big as the view in pixels. It draws on a timer
 * at preferredFramesPerSecond unless it is paused or draws only when told
 * (enableSetNeedsDisplay).
 *
 * MTKTextureLoader makes 2D textures from pictures: a CGImage, a file, data
 * or a named image in a bundle, drawn into RGBA8 pixels. */
#import <MetalKit/MetalKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>

@interface MTKView () {
    id<MTKViewDelegate> _delegateRef;
    id<MTLDevice> _deviceRef;
    id<CAMetalDrawable> _drawable;
    MTLRenderPassDescriptor *_pass;
    id<MTLTexture> _depth, _msaa;
    NSTimer *_timer;
    CGSize _lastSize;
    BOOL _notifying;
}
@end

@implementation MTKView
@synthesize colorPixelFormat = _colorPixelFormat, depthStencilPixelFormat = _depthStencilPixelFormat,
            sampleCount = _sampleCount, clearColor = _clearColor, clearDepth = _clearDepth,
            clearStencil = _clearStencil, preferredFramesPerSecond = _preferredFramesPerSecond,
            paused = _paused, enableSetNeedsDisplay = _enableSetNeedsDisplay,
            autoResizeDrawable = _autoResizeDrawable, framebufferOnly = _framebufferOnly,
            presentsWithTransaction = _presentsWithTransaction,
            depthStencilAttachmentTextureUsage = _depthStencilAttachmentTextureUsage,
            multisampleColorAttachmentTextureUsage = _multisampleColorAttachmentTextureUsage,
            depthStencilStorageMode = _depthStencilStorageMode;

static void setup(MTKView *v)
{
    v->_colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    v->_depthStencilPixelFormat = MTLPixelFormatInvalid;
    v->_sampleCount = 1;
    v->_clearColor = MTLClearColorMake(0, 0, 0, 1);
    v->_clearDepth = 1.0;
    v->_preferredFramesPerSecond = 60;
    v->_autoResizeDrawable = YES;
    v->_framebufferOnly = YES;
    v->_depthStencilAttachmentTextureUsage = MTLTextureUsageRenderTarget;
    v->_multisampleColorAttachmentTextureUsage = MTLTextureUsageRenderTarget;
    v->_depthStencilStorageMode = MTLStorageModePrivate;
    [v setWantsLayer:YES];
    CAMetalLayer *l = v.metalLayer;
    l.pixelFormat = MTLPixelFormatBGRA8Unorm;
    l.framebufferOnly = YES;
}

- (CALayer *)makeBackingLayer { return [CAMetalLayer layer]; }

- (CAMetalLayer *)metalLayer
{
    CALayer *l = [self layer];
    return [l isKindOfClass:[CAMetalLayer class]] ? (CAMetalLayer *)l : nil;
}

- (instancetype)initWithFrame:(CGRect)frame device:(id<MTLDevice>)device
{
    if ((self = [super initWithFrame:NSRectFromCGRect(frame)])) {
        setup(self);
        self.device = device;
    }
    return self;
}

- (instancetype)initWithFrame:(NSRect)frame { return [self initWithFrame:NSRectToCGRect(frame) device:nil]; }

- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super initWithCoder:coder])) setup(self);
    return self;
}

- (void)dealloc
{
    [_timer invalidate];
    [_timer release];
    [_drawable release];
    [_pass release];
    [_depth release];
    [_msaa release];
    [_deviceRef release];
    [super dealloc];
}

- (id<MTKViewDelegate>)delegate { return _delegateRef; }
- (void)setDelegate:(id<MTKViewDelegate>)d { _delegateRef = d; }

- (id<MTLDevice>)device { return _deviceRef; }
- (void)setDevice:(id<MTLDevice>)d
{
    if (d == _deviceRef) return;
    [_deviceRef release];
    _deviceRef = [(id)d retain];
    self.metalLayer.device = d;
    [self releaseDrawables];
}

- (id<MTLDevice>)preferredDevice { return self.metalLayer.preferredDevice ?: MTLCreateSystemDefaultDevice(); }

- (void)setColorPixelFormat:(MTLPixelFormat)f
{
    _colorPixelFormat = f;
    self.metalLayer.pixelFormat = f;
    [self releaseDrawables];
}

- (void)setFramebufferOnly:(BOOL)b
{
    _framebufferOnly = b;
    self.metalLayer.framebufferOnly = b;
}

- (void)setPresentsWithTransaction:(BOOL)b
{
    _presentsWithTransaction = b;
    self.metalLayer.presentsWithTransaction = b;
}

- (CGColorSpaceRef)colorspace { return self.metalLayer.colorspace; }
- (void)setColorspace:(CGColorSpaceRef)c { self.metalLayer.colorspace = c; }

- (void)setDepthStencilPixelFormat:(MTLPixelFormat)f { _depthStencilPixelFormat = f; [_depth release]; _depth = nil; }
- (void)setSampleCount:(NSUInteger)n { _sampleCount = n ? n : 1; [_msaa release]; _msaa = nil; [_depth release]; _depth = nil; }

/* ---- the drawable's size ---- */

- (CGSize)preferredDrawableSize
{
    NSRect b = [self convertRectToBacking:[self bounds]];
    return CGSizeMake(floor(b.size.width), floor(b.size.height));
}

- (CGSize)drawableSize { return self.metalLayer.drawableSize; }

- (void)setDrawableSize:(CGSize)size
{
    CAMetalLayer *l = self.metalLayer;
    if (size.width < 1) size.width = 1;
    if (size.height < 1) size.height = 1;
    if (CGSizeEqualToSize(l.drawableSize, size) && CGSizeEqualToSize(_lastSize, size)) return;
    l.drawableSize = size;
    _lastSize = size;
    [_depth release]; _depth = nil;
    [_msaa release]; _msaa = nil;
    if (!_notifying && [_delegateRef respondsToSelector:@selector(mtkView:drawableSizeWillChange:)]) {
        _notifying = YES;
        [_delegateRef mtkView:self drawableSizeWillChange:size];
        _notifying = NO;
    }
}

- (void)resizeDrawable
{
    if (!_autoResizeDrawable) return;
    CALayer *l = self.metalLayer;
    if (self.window) l.contentsScale = self.window.backingScaleFactor;
    [self setDrawableSize:[self preferredDrawableSize]];
}

- (void)setFrameSize:(NSSize)size { [super setFrameSize:size]; [self resizeDrawable]; }
- (void)setBoundsSize:(NSSize)size { [super setBoundsSize:size]; [self resizeDrawable]; }
- (void)viewDidChangeBackingProperties { [super viewDidChangeBackingProperties]; [self resizeDrawable]; }

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [self resizeDrawable];
    [self updateTimer];
}

/* ---- drawing ---- */

- (void)updateTimer
{
    BOOL want = self.window && !_paused && !_enableSetNeedsDisplay && _preferredFramesPerSecond > 0;
    if (!want) {
        [_timer invalidate];
        [_timer release];
        _timer = nil;
        return;
    }
    NSTimeInterval every = 1.0 / (double)_preferredFramesPerSecond;
    if (_timer && fabs([_timer timeInterval] - every) < 1e-6) return;
    [_timer invalidate];
    [_timer release];
    _timer = [[NSTimer timerWithTimeInterval:every target:self selector:@selector(tick:) userInfo:nil repeats:YES] retain];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)tick:(NSTimer *)t
{
    (void)t;
    if (!self.window || [self isHiddenOrHasHiddenAncestor]) return;
    [self draw];
}

- (void)setPaused:(BOOL)p { _paused = p; [self updateTimer]; }
- (void)setEnableSetNeedsDisplay:(BOOL)b { _enableSetNeedsDisplay = b; [self updateTimer]; }
- (void)setPreferredFramesPerSecond:(NSInteger)n { _preferredFramesPerSecond = n; [self updateTimer]; }

- (void)draw
{
    @autoreleasepool {
        if (_delegateRef) [_delegateRef drawInMTKView:self];
        else [self drawRect:[self bounds]];
        [_drawable release]; _drawable = nil;
        [_pass release]; _pass = nil;
    }
}

/* When the view is told it needs display (enableSetNeedsDisplay, or paused
 * with a window that shows again), drawing it draws the next frame. A
 * subclass that overrides drawRect: does its own drawing there. */
- (void)drawRect:(NSRect)r
{
    (void)r;
    if (_delegateRef && (_enableSetNeedsDisplay || _paused)) {
        [_delegateRef drawInMTKView:self];
        [_drawable release]; _drawable = nil;
        [_pass release]; _pass = nil;
    }
}

- (id<CAMetalDrawable>)currentDrawable
{
    if (!_drawable) {
        if (!self.metalLayer.device && _deviceRef) self.metalLayer.device = _deviceRef;
        if (CGSizeEqualToSize(self.metalLayer.drawableSize, CGSizeZero)) [self setDrawableSize:[self preferredDrawableSize]];
        _drawable = [(id)[self.metalLayer nextDrawable] retain];
    }
    return _drawable;
}

static BOOL has_stencil(MTLPixelFormat f)
{
    return f == MTLPixelFormatStencil8 || f == MTLPixelFormatDepth24Unorm_Stencil8 ||
           f == MTLPixelFormatDepth32Float_Stencil8 || f == MTLPixelFormatX32_Stencil8 ||
           f == MTLPixelFormatX24_Stencil8;
}
static BOOL has_depth(MTLPixelFormat f)
{
    return f != MTLPixelFormatInvalid && f != MTLPixelFormatStencil8 && f != MTLPixelFormatX32_Stencil8 &&
           f != MTLPixelFormatX24_Stencil8;
}

- (id<MTLTexture>)texture:(MTLPixelFormat)f usage:(MTLTextureUsage)u storage:(MTLStorageMode)s samples:(NSUInteger)n
{
    CGSize size = self.drawableSize;
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:(NSUInteger)size.width
                                                                                height:(NSUInteger)size.height
                                                                             mipmapped:NO];
    d.usage = u;
    d.storageMode = s;
    if (n > 1) { d.textureType = MTLTextureType2DMultisample; d.sampleCount = n; }
    return [_deviceRef newTextureWithDescriptor:d];
}

- (id<MTLTexture>)depthStencilTexture
{
    if (!_depth && _depthStencilPixelFormat != MTLPixelFormatInvalid && _deviceRef)
        _depth = [self texture:_depthStencilPixelFormat usage:_depthStencilAttachmentTextureUsage
                       storage:_depthStencilStorageMode samples:_sampleCount];
    return _depth;
}

- (id<MTLTexture>)multisampleColorTexture
{
    if (!_msaa && _sampleCount > 1 && _deviceRef)
        _msaa = [self texture:_colorPixelFormat usage:_multisampleColorAttachmentTextureUsage
                      storage:MTLStorageModePrivate samples:_sampleCount];
    return _msaa;
}

- (MTLRenderPassDescriptor *)currentRenderPassDescriptor
{
    if (_pass) return _pass;
    id<CAMetalDrawable> d = self.currentDrawable;
    if (!d) return nil;
    MTLRenderPassDescriptor *p = [[MTLRenderPassDescriptor renderPassDescriptor] retain];
    MTLRenderPassColorAttachmentDescriptor *c = p.colorAttachments[0];
    c.clearColor = _clearColor;
    c.loadAction = MTLLoadActionClear;
    if (_sampleCount > 1 && self.multisampleColorTexture) {
        c.texture = _msaa;
        c.resolveTexture = d.texture;
        c.storeAction = MTLStoreActionMultisampleResolve;
    } else {
        c.texture = d.texture;
        c.storeAction = MTLStoreActionStore;
    }
    id<MTLTexture> ds = self.depthStencilTexture;
    if (ds && has_depth(_depthStencilPixelFormat)) {
        p.depthAttachment.texture = ds;
        p.depthAttachment.loadAction = MTLLoadActionClear;
        p.depthAttachment.storeAction = MTLStoreActionDontCare;
        p.depthAttachment.clearDepth = _clearDepth;
    }
    if (ds && has_stencil(_depthStencilPixelFormat)) {
        p.stencilAttachment.texture = ds;
        p.stencilAttachment.loadAction = MTLLoadActionClear;
        p.stencilAttachment.storeAction = MTLStoreActionDontCare;
        p.stencilAttachment.clearStencil = _clearStencil;
    }
    _pass = p;
    return _pass;
}

- (void)releaseDrawables
{
    [_drawable release]; _drawable = nil;
    [_pass release]; _pass = nil;
    [_depth release]; _depth = nil;
    [_msaa release]; _msaa = nil;
}

- (BOOL)isOpaque { return YES; }
@end

/* ---- MTKTextureLoader ---- */

MTKTextureLoaderOption const MTKTextureLoaderOptionAllocateMipmaps = @"MTKTextureLoaderOptionAllocateMipmaps";
MTKTextureLoaderOption const MTKTextureLoaderOptionGenerateMipmaps = @"MTKTextureLoaderOptionGenerateMipmaps";
MTKTextureLoaderOption const MTKTextureLoaderOptionSRGB = @"MTKTextureLoaderOptionSRGB";
MTKTextureLoaderOption const MTKTextureLoaderOptionTextureUsage = @"MTKTextureLoaderOptionTextureUsage";
MTKTextureLoaderOption const MTKTextureLoaderOptionTextureCPUCacheMode = @"MTKTextureLoaderOptionTextureCPUCacheMode";
MTKTextureLoaderOption const MTKTextureLoaderOptionTextureStorageMode = @"MTKTextureLoaderOptionTextureStorageMode";
MTKTextureLoaderOption const MTKTextureLoaderOptionCubeLayout = @"MTKTextureLoaderOptionCubeLayout";
MTKTextureLoaderOption const MTKTextureLoaderOptionOrigin = @"MTKTextureLoaderOptionOrigin";
MTKTextureLoaderOption const MTKTextureLoaderOptionLoadAsArray = @"MTKTextureLoaderOptionLoadAsArray";
MTKTextureLoaderOrigin const MTKTextureLoaderOriginTopLeft = @"MTKTextureLoaderOriginTopLeft";
MTKTextureLoaderOrigin const MTKTextureLoaderOriginBottomLeft = @"MTKTextureLoaderOriginBottomLeft";
MTKTextureLoaderOrigin const MTKTextureLoaderOriginFlippedVertically = @"MTKTextureLoaderOriginFlippedVertically";
NSString *const MTKTextureLoaderErrorDomain = @"MTKTextureLoaderErrorDomain";
NSString *const MTKTextureLoaderErrorKey = @"MTKTextureLoaderErrorKey";

static NSError *loader_error(NSString *why)
{
    return [NSError errorWithDomain:MTKTextureLoaderErrorDomain code:0
                           userInfo:@{NSLocalizedDescriptionKey: why, MTKTextureLoaderErrorKey: why}];
}

@implementation MTKTextureLoader {
    id<MTLDevice> _dev;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
{
    if ((self = [super init])) _dev = [(id)device retain];
    return self;
}

- (void)dealloc { [_dev release]; [super dealloc]; }
- (id<MTLDevice>)device { return _dev; }

- (id<MTLTexture>)newTextureWithCGImage:(CGImageRef)image options:(NSDictionary *)options error:(NSError **)error
{
    if (!image || !_dev) {
        if (error) *error = loader_error(image ? @"No Metal device" : @"No image");
        return nil;
    }
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    if (!w || !h) {
        if (error) *error = loader_error(@"The image is empty");
        return nil;
    }
    size_t row = w * 4;
    unsigned char *px = calloc(h, row);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef cx = CGBitmapContextCreate(px, w, h, 8, row, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!cx) {
        free(px);
        if (error) *error = loader_error(@"Could not read the image's pixels");
        return nil;
    }
    CGContextDrawImage(cx, CGRectMake(0, 0, w, h), image);
    CGContextRelease(cx);

    /* the pixels come top row first; Bottom-left and flipped origins put
     * the bottom row first instead */
    NSString *origin = options[MTKTextureLoaderOptionOrigin];
    if ([origin isEqual:MTKTextureLoaderOriginBottomLeft] || [origin isEqual:MTKTextureLoaderOriginFlippedVertically]) {
        unsigned char *tmp = malloc(row);
        for (size_t y = 0; y < h / 2; y++) {
            memcpy(tmp, px + y * row, row);
            memcpy(px + y * row, px + (h - 1 - y) * row, row);
            memcpy(px + (h - 1 - y) * row, tmp, row);
        }
        free(tmp);
    }

    BOOL srgb = [options[MTKTextureLoaderOptionSRGB] boolValue];
    BOOL mips = [options[MTKTextureLoaderOptionAllocateMipmaps] boolValue] ||
                [options[MTKTextureLoaderOptionGenerateMipmaps] boolValue];
    MTLTextureDescriptor *d = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:srgb ? MTLPixelFormatRGBA8Unorm_sRGB : MTLPixelFormatRGBA8Unorm
                                     width:w height:h mipmapped:mips];
    NSNumber *usage = options[MTKTextureLoaderOptionTextureUsage];
    d.usage = usage ? [usage unsignedIntegerValue] : MTLTextureUsageShaderRead;
    NSNumber *storage = options[MTKTextureLoaderOptionTextureStorageMode];
    /* the pixels are copied in from here, so a private texture is kept shared */
    d.storageMode = (storage && [storage unsignedIntegerValue] != MTLStorageModePrivate)
                        ? (MTLStorageMode)[storage unsignedIntegerValue] : MTLStorageModeShared;
    id<MTLTexture> t = [_dev newTextureWithDescriptor:d];
    if (t) [t replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:px bytesPerRow:row];
    free(px);
    if (t && [options[MTKTextureLoaderOptionGenerateMipmaps] boolValue] && d.mipmapLevelCount > 1) {
        id<MTLCommandQueue> q = [_dev newCommandQueue];
        id<MTLCommandBuffer> cb = [q commandBuffer];
        id<MTLBlitCommandEncoder> b = [cb blitCommandEncoder];
        [b generateMipmapsForTexture:t];
        [b endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        [q release];
    }
    if (!t && error) *error = loader_error(@"Could not make the texture");
    return t;
}

- (void)newTextureWithCGImage:(CGImageRef)image options:(NSDictionary *)options
            completionHandler:(MTKTextureLoaderCallback)done
{
    NSError *e = nil;
    id<MTLTexture> t = [self newTextureWithCGImage:image options:options error:&e];
    if (done) done(t, e);
    [(id)t release];
}

- (id<MTLTexture>)newTextureWithData:(NSData *)data options:(NSDictionary *)options error:(NSError **)error
{
    CGImageSourceRef src = data ? CGImageSourceCreateWithData((CFDataRef)data, NULL) : NULL;
    CGImageRef image = src ? CGImageSourceCreateImageAtIndex(src, 0, NULL) : NULL;
    if (src) CFRelease(src);
    if (!image) {
        if (error) *error = loader_error(@"Could not read the picture");
        return nil;
    }
    id<MTLTexture> t = [self newTextureWithCGImage:image options:options error:error];
    CGImageRelease(image);
    return t;
}

- (id<MTLTexture>)newTextureWithContentsOfURL:(NSURL *)url options:(NSDictionary *)options error:(NSError **)error
{
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    return [self newTextureWithData:data options:options error:error];
}

- (id<MTLTexture>)newTextureWithName:(NSString *)name scaleFactor:(CGFloat)scale bundle:(NSBundle *)bundle
                             options:(NSDictionary *)options error:(NSError **)error
{
    (void)scale;
    NSImage *img = bundle ? [bundle imageForResource:name] : [NSImage imageNamed:name];
    CGImageRef cg = [img CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cg) {
        if (error) *error = loader_error([NSString stringWithFormat:@"No image named %@", name]);
        return nil;
    }
    return [self newTextureWithCGImage:cg options:options error:error];
}
@end
