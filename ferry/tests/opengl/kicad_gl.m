/* SPDX-License-Identifier: GPL-3.0-or-later
 * OpenGL as KiCad 10 uses it (freemac 1.296): its 3D viewer asks for a
 * multisampled pixel format, whose frames must still show (on Mesa's
 * llvmpipe a multisampled drawable can't be read back, so Ferry uses one
 * without samples there, rather than show black); GLU's tessellator cuts
 * a board outline with a notch into triangles; and a new frame flushed
 * outside drawRect: shows without the window drawing the views around
 * the OpenGL view again, which had KiCad's windows redrawn without end. */
#import <Cocoa/Cocoa.h>
#include <OpenGL/gl.h>
#include <OpenGL/glu.h>
#include <stdio.h>

static int check(const char *what, int ok)
{
    printf("%s: %s\n", what, ok ? "yes" : "NO");
    return ok;
}

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

@interface BoardView : NSOpenGLView
@property int draws;
@end
@implementation BoardView
- (void)drawRect:(NSRect)r
{
    self.draws++;
    glViewport(0, 0, 120, 90);
    glClearColor(0.2f, 0.2f, 0.6f, 1);
    glClearDepth(1);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glEnable(GL_DEPTH_TEST);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glColor3f(0.4f, 0.3f, 0.2f);
    glRectf(-0.5f, -0.5f, 0.5f, 0.5f);
    glDisable(GL_DEPTH_TEST);
    [[self openGLContext] flushBuffer];
}
@end

@interface CountingView : NSView
@property int draws;
@end
@implementation CountingView
- (void)drawRect:(NSRect)r
{
    self.draws++;
    [[NSColor whiteColor] set];
    NSRectFill(r);
}
@end

static int tess_vertices, tess_begins, tess_errors;
static void tess_begin(GLenum mode) { tess_begins++; }
static void tess_vertex(void *data) { tess_vertices++; }
static void tess_end(void) {}
static void tess_error(GLenum e) { tess_errors++; }
static void tess_edge(GLboolean flag) {}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 120) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSOpenGLPixelFormatAttribute attrs[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24,
                                                NSOpenGLPFADepthSize, 16, NSOpenGLPFAStencilSize, 8,
                                                NSOpenGLPFASampleBuffers, 1, NSOpenGLPFASamples, 4,
                                                NSOpenGLPFAOpenGLProfile, NSOpenGLProfileVersionLegacy, 0};
        NSOpenGLPixelFormat *pf = [[[NSOpenGLPixelFormat alloc] initWithAttributes:attrs] autorelease];
        if (!check("a multisampled pixel format", pf != nil))
            return 1;
        GLint depth = 0;
        [pf getValues:&depth forAttribute:NSOpenGLPFADepthSize forVirtualScreen:0];
        check("with a depth buffer", depth >= 16);
        BoardView *bv = [[BoardView alloc] initWithFrame:NSMakeRect(10, 15, 120, 90) pixelFormat:pf];
        CountingView *side = [[CountingView alloc] initWithFrame:NSMakeRect(150, 15, 120, 90)];
        [[w contentView] addSubview:bv];
        [[w contentView] addSubview:side];
        [w display];
        NSBitmapImageRep *rep = [bv bitmapImageRepForCachingDisplayInRect:[bv bounds]];
        [bv cacheDisplayInRect:[bv bounds] toBitmapImageRep:rep];
        unsigned char *mid = [rep bitmapData] + (NSInteger)45 * [rep bytesPerRow] + 60 * 4;
        unsigned char *edge = [rep bitmapData] + (NSInteger)5 * [rep bytesPerRow] + 5 * 4;
        check("its picture shows the board in the middle (not black)", mid[0] > 80 && mid[1] > 60 && mid[2] < 80);
        check("and the blue around it", edge[2] > 130 && edge[0] < 80);

        /* a new frame flushed outside drawRect: */
        int gl_draws = bv.draws, side_draws = side.draws;
        [[bv openGLContext] makeCurrentContext];
        glClearColor(0, 1, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [[bv openGLContext] flushBuffer];
        [NSOpenGLContext clearCurrentContext];
        spin(0.1);
        [w displayIfNeeded];
        check("a new frame shows without drawRect:", bv.draws == gl_draws);
        check("and without the views beside it drawn again", side.draws == side_draws);
        [side setNeedsDisplay:YES];
        [w displayIfNeeded];
        check("a view beside it marked is still drawn", side.draws == side_draws + 1);

        /* GLU's tessellator: a board outline with a notch cut in its top */
        [[bv openGLContext] makeCurrentContext];
        GLUtesselator *t = gluNewTess();
        check("a tessellator", t != NULL);
        gluTessCallback(t, GLU_TESS_BEGIN, (_GLUfuncptr)tess_begin);
        gluTessCallback(t, GLU_TESS_VERTEX, (_GLUfuncptr)tess_vertex);
        gluTessCallback(t, GLU_TESS_END, (_GLUfuncptr)tess_end);
        gluTessCallback(t, GLU_TESS_ERROR, (_GLUfuncptr)tess_error);
        /* with an edge flag callback, as KiCad gives, only triangles */
        gluTessCallback(t, GLU_TESS_EDGE_FLAG, (_GLUfuncptr)tess_edge);
        gluTessProperty(t, GLU_TESS_WINDING_RULE, GLU_TESS_WINDING_ODD);
        GLdouble pts[][3] = {{0, 0, 0}, {10, 0, 0}, {10, 6, 0}, {6, 6, 0}, {5, 3, 0}, {4, 6, 0}, {0, 6, 0}};
        gluTessBeginPolygon(t, NULL);
        gluTessBeginContour(t);
        for (int i = 0; i < 7; i++)
            gluTessVertex(t, pts[i], pts[i]);
        gluTessEndContour(t);
        gluTessEndPolygon(t);
        gluDeleteTess(t);
        check("the outline cut into triangles, 5 of them", tess_begins > 0 && tess_vertices == 15 && !tess_errors);
        GLdouble model[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1}, x, y, z;
        GLint view[4] = {0, 0, 100, 100};
        check("gluProject puts the origin in the middle",
              gluProject(0, 0, 0, model, model, view, &x, &y, &z) == GL_TRUE && fabs(x - 50) < 0.01 && fabs(y - 50) < 0.01);
        [NSOpenGLContext clearCurrentContext];
        [bv removeFromSuperview];
        [bv release];
    }
    return 0;
}
