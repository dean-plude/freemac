/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSOpenGLLayer (freemac 1.375, Ferry 0.191.0) as Gephi's graph view uses
 * it through JOGL: a layer-backed view's layer, made from a subclass that
 * picks its own pixel format and context and draws through them; and a
 * context subclass whose setView:nil calls clearDrawable, which must not
 * go round in a loop. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include <OpenGL/gl.h>
#include <CFNetwork/CFNetwork.h>
#include <stdio.h>
#include <stdlib.h>

static int check(const char *what, int ok)
{
    printf("%s: %s\n", what, ok ? "yes" : "NO");
    return ok;
}

static NSOpenGLContext *made;

@interface GraphLayer : NSOpenGLLayer
@property int formats, contexts, draws;
@property BOOL rightContext, current;
@end

@implementation GraphLayer
- (NSOpenGLPixelFormat *)openGLPixelFormatForDisplayMask:(uint32_t)mask
{
    self.formats++;
    NSOpenGLPixelFormatAttribute attrs[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24,
                                            NSOpenGLPFADepthSize, 24, 0};
    return [[[NSOpenGLPixelFormat alloc] initWithAttributes:attrs] autorelease];
}
- (NSOpenGLContext *)openGLContextForPixelFormat:(NSOpenGLPixelFormat *)pixelFormat
{
    self.contexts++;
    made = [super openGLContextForPixelFormat:pixelFormat];
    return made;
}
- (void)drawInOpenGLContext:(NSOpenGLContext *)context pixelFormat:(NSOpenGLPixelFormat *)pixelFormat
               forLayerTime:(CFTimeInterval)t displayTime:(const CVTimeStamp *)ts
{
    self.draws++;
    self.rightContext = context == made && pixelFormat != nil;
    self.current = [NSOpenGLContext currentContext] == context;
    glClearColor(0.2f, 0.8f, 0.3f, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [super drawInOpenGLContext:context pixelFormat:pixelFormat forLayerTime:t displayTime:ts];
}
@end

@interface GraphView : NSView
@end
@implementation GraphView
- (CALayer *)makeBackingLayer
{
    GraphLayer *l = [GraphLayer layer];
    l.view = self;
    return l;
}
@end

/* JOGL's context: letting go of the view is clearDrawable */
@interface LoopingContext : NSOpenGLContext
@property int clears;
@end
@implementation LoopingContext
- (void)setView:(NSView *)view
{
    if (view == nil)
        [self clearDrawable];
    else
        [super setView:view];
}
- (void)clearDrawable
{
    self.clears++;
    [super clearDrawable];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 220, 140) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        GraphView *v = [[GraphView alloc] initWithFrame:NSMakeRect(10, 10, 200, 120)];
        [v setWantsLayer:YES];
        [[w contentView] addSubview:v];
        GraphLayer *layer = (GraphLayer *)[v layer];
        check("the view's layer is the subclass", [layer isKindOfClass:[GraphLayer class]]);
        check("an OpenGL layer of Core Animation's",
              [layer isKindOfClass:[NSOpenGLLayer class]] && [layer isKindOfClass:[CAOpenGLLayer class]]);
        check("it knows its view", layer.view == v);

        [layer setNeedsDisplay];
        [w display];
        check("asked once for a pixel format", layer.formats == 1);
        check("asked once for a context", layer.contexts == 1);
        check("the layer keeps both", layer.openGLPixelFormat != nil && layer.openGLContext == made);
        check("drawn", layer.draws == 1);
        check("drawn in the context it made, current", layer.rightContext && layer.current);
        check("its drawing is the layer's contents", [layer contents] != nil);

        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:[v bounds]];
        [v cacheDisplayInRect:[v bounds] toBitmapImageRep:rep];
        unsigned char *p = [rep bitmapData] + 60 * [rep bytesPerRow] + 100 * 4;
        check("green in the view", abs(p[0] - 51) < 24 && abs(p[1] - 204) < 24 && abs(p[2] - 77) < 24);

        [layer setNeedsDisplay];
        [w display];
        check("drawn again without asking again", layer.draws == 2 && layer.formats == 1 && layer.contexts == 1);

        /* the JOGL context: set on a view, then let go of it */
        NSOpenGLPixelFormatAttribute attrs[] = {NSOpenGLPFAColorSize, 24, 0};
        NSOpenGLPixelFormat *pf = [[NSOpenGLPixelFormat alloc] initWithAttributes:attrs];
        LoopingContext *c = [[LoopingContext alloc] initWithFormat:pf shareContext:nil];
        NSView *plain = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        [[w contentView] addSubview:plain];
        [c setView:plain];
        check("a context subclass on a view", [c view] == plain);
        [c setView:nil];
        check("setView:nil that calls clearDrawable returns", c.clears == 1);
        check("and the view is let go", [c view] == nil);
        [c clearDrawable];
        check("clearDrawable on its own too", c.clears == 2 && [c view] == nil);

        [c release];
        [pf release];
        [plain removeFromSuperview];
        [plain release];
        [v removeFromSuperview];
        [v release];

        /* NetBeans programs read the proxy settings this way (Gephi) */
        NSDictionary *proxies = CFBridgingRelease(CFNetworkCopySystemProxySettings());
        id discovery = proxies[(__bridge id)kCFNetworkProxiesProxyAutoDiscoveryEnable];
        check("proxy auto discovery is a setting, and off", [discovery isEqual:@0]);
    }
    return 0;
}
