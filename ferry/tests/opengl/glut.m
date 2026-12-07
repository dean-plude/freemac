/* SPDX-License-Identifier: GPL-3.0-or-later
 * GLUT's stroke font, as OpenToonz labels its cameras and pegbars with it
 * (freemac 1.391): a letter draws lines and moves on by its width, a space
 * draws nothing, and the widths and lengths a program lays text out by. */
#import <Foundation/Foundation.h>
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl.h>
#include <GLUT/glut.h>
#include <stdio.h>

static int lit(void)
{
    unsigned char px[32 * 32 * 4];
    glReadPixels(0, 0, 32, 32, GL_RGBA, GL_UNSIGNED_BYTE, px);
    int n = 0;
    for (int i = 0; i < 32 * 32; i++)
        n += px[i * 4] > 128;
    return n;
}

static int draw(int c)
{
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glutStrokeCharacter(GLUT_STROKE_ROMAN, c);
    GLfloat m[16];
    glGetFloatv(GL_MODELVIEW_MATRIX, m);
    printf("'%c' moves on %.0f\n", c, m[12]);
    return lit();
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        glutInit(&argc, argv);
        CGLPixelFormatAttribute attrs[] = {kCGLPFAColorSize, (CGLPixelFormatAttribute)24, kCGLPFAOpenGLProfile,
                                           (CGLPixelFormatAttribute)kCGLOGLPVersion_Legacy, (CGLPixelFormatAttribute)0};
        CGLPixelFormatObj pix = NULL;
        GLint npix = 0;
        CGLContextObj ctx = NULL;
        if (CGLChoosePixelFormat(attrs, &pix, &npix) || CGLCreateContext(pix, NULL, &ctx) || CGLSetCurrentContext(ctx)) {
            printf("no context\n");
            return 1;
        }
        CGLDestroyPixelFormat(pix);
        GLuint fb, rb;
        glGenRenderbuffers(1, &rb);
        glBindRenderbuffer(GL_RENDERBUFFER, rb);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, 32, 32);
        glGenFramebuffers(1, &fb);
        glBindFramebuffer(GL_FRAMEBUFFER, fb);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, rb);
        glViewport(0, 0, 32, 32);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 120, -40, 120, -1, 1);
        glColor3f(1, 1, 1);
        printf("H draws: %s\n", draw('H') > 10 ? "yes" : "no");
        printf("a space draws: %s\n", draw(' ') ? "yes" : "nothing");
        printf("width of A: %d\n", glutStrokeWidth(GLUT_STROKE_ROMAN, 'A'));
        printf("same in mono: %s\n",
               glutStrokeWidth(GLUT_STROKE_MONO_ROMAN, 'i') == glutStrokeWidth(GLUT_STROKE_MONO_ROMAN, 'W') ? "yes" : "no");
        printf("length of \"Camera1\": %d\n", glutStrokeLength(GLUT_STROKE_ROMAN, (const unsigned char *)"Camera1"));
        printf("longest line: %d\n", glutStrokeLength(GLUT_STROKE_ROMAN, (const unsigned char *)"ab\ncde\nf"));
        printf("error: %s\n", glGetError() == GL_NO_ERROR ? "none" : "yes");
        CGLSetCurrentContext(NULL);
        CGLDestroyContext(ctx);
    }
    return 0;
}
