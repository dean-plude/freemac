/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's OpenGL framework: the few GLU utility calls programs make
 * without drawing (freemac 1.NEXT, JabRef). gluCheckExtension is the
 * OpenGL Utility Library's search of an extension list, written from the
 * GLU 1.3 specification: whether a name is one of the space-separated
 * words of a list, matched whole. Java's Prism asks it of glGetString's
 * answer before it picks its OpenGL pipeline. */
#import <Foundation/Foundation.h>
#include <string.h>
#include <stdio.h>
#include "GLInternal.h"

GLboolean gluCheckExtension(const GLubyte *extName, const GLubyte *extString)
{
    if (!extName || !extString || !*extName || strchr((const char *)extName, ' '))
        return 0;
    size_t n = strlen((const char *)extName);
    const char *p = (const char *)extString;
    while (*p) {
        while (*p == ' ')
            p++;
        size_t w = strcspn(p, " ");
        if (w == n && !memcmp(p, extName, n))
            return 1;
        p += w;
    }
    return 0;
}

const GLubyte *gluErrorString(GLenum error)
{
    switch (error) {
    case 0: return (const GLubyte *)"no error";
    case 0x0500: return (const GLubyte *)"invalid enumerant";
    case 0x0501: return (const GLubyte *)"invalid value";
    case 0x0502: return (const GLubyte *)"invalid operation";
    case 0x0503: return (const GLubyte *)"stack overflow";
    case 0x0504: return (const GLubyte *)"stack underflow";
    case 0x0505: return (const GLubyte *)"out of memory";
    case 0x0506: return (const GLubyte *)"invalid framebuffer operation";
    default: return NULL;
    }
}

/* ---- the rest: this system's GLU (freemac 1.296) -------------------------------------
 * The tessellator, matrices, quadrics and mipmaps are this system's OpenGL
 * Utility Library's (libGLU.so.1, through src/host.c), whose calls, types
 * and numbers are the same on a Mac and on Linux, as the OpenGL calls are
 * (GLForward.m): each call is passed on as it stands, and the program's
 * tessellator and quadric callbacks are called back as a Mac calls them.
 * KiCad's board and 3D views tessellate its outlines this way. Where this
 * system has no GLU, a call warns once and does nothing (returns 0). */
#include <OpenGL/glu.h>

static void *glu_lookup(void **slot, const char *name)
{
    void *p = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (!p) {
        p = ferry_gl_symbol(name);
        if (!p) {
            static int warned;
            if (!warned++)
                fprintf(stderr, "Ferry: this system has no OpenGL Utility Library (libGLU.so.1) for %s\n", name);
            return NULL;
        }
        __atomic_store_n(slot, p, __ATOMIC_RELEASE);
    }
    return p;
}

#define GLU_CALL(ret, name, params, args)                          \
    ret name params                                                \
    {                                                              \
        static void *slot;                                         \
        ret (*fn_) params = (ret(*) params)glu_lookup(&slot, #name); \
        return fn_ ? fn_ args : (ret)0;                                \
    }
#define GLU_VOID(name, params, args)                               \
    void name params                                               \
    {                                                              \
        static void *slot;                                         \
        void (*fn_) params = (void(*) params)glu_lookup(&slot, #name); \
        if (fn_)                                                   \
            fn_ args;                                                \
    }

GLU_CALL(const GLubyte *, gluGetString, (GLenum n), (n))

GLU_CALL(GLUtesselator *, gluNewTess, (void), ())
GLU_VOID(gluDeleteTess, (GLUtesselator *t), (t))
GLU_VOID(gluTessBeginPolygon, (GLUtesselator *t, GLvoid *d), (t, d))
GLU_VOID(gluTessBeginContour, (GLUtesselator *t), (t))
GLU_VOID(gluTessVertex, (GLUtesselator *t, GLdouble *l, GLvoid *d), (t, l, d))
GLU_VOID(gluTessEndContour, (GLUtesselator *t), (t))
GLU_VOID(gluTessEndPolygon, (GLUtesselator *t), (t))
GLU_VOID(gluTessCallback, (GLUtesselator *t, GLenum w, _GLUfuncptr c), (t, w, c))
GLU_VOID(gluTessProperty, (GLUtesselator *t, GLenum w, GLdouble v), (t, w, v))
GLU_VOID(gluGetTessProperty, (GLUtesselator *t, GLenum w, GLdouble *v), (t, w, v))
GLU_VOID(gluTessNormal, (GLUtesselator *t, GLdouble x, GLdouble y, GLdouble z), (t, x, y, z))
GLU_VOID(gluBeginPolygon, (GLUtesselator *t), (t))
GLU_VOID(gluNextContour, (GLUtesselator *t, GLenum k), (t, k))
GLU_VOID(gluEndPolygon, (GLUtesselator *t), (t))

GLU_VOID(gluOrtho2D, (GLdouble l, GLdouble r, GLdouble b, GLdouble t), (l, r, b, t))
GLU_VOID(gluPerspective, (GLdouble f, GLdouble a, GLdouble n, GLdouble z), (f, a, n, z))
GLU_VOID(gluLookAt,
         (GLdouble ex, GLdouble ey, GLdouble ez, GLdouble cx, GLdouble cy, GLdouble cz, GLdouble ux, GLdouble uy,
          GLdouble uz),
         (ex, ey, ez, cx, cy, cz, ux, uy, uz))
GLU_VOID(gluPickMatrix, (GLdouble x, GLdouble y, GLdouble dx, GLdouble dy, GLint *v), (x, y, dx, dy, v))
GLU_CALL(GLint, gluProject,
         (GLdouble x, GLdouble y, GLdouble z, const GLdouble *m, const GLdouble *p, const GLint *v, GLdouble *wx,
          GLdouble *wy, GLdouble *wz),
         (x, y, z, m, p, v, wx, wy, wz))
GLU_CALL(GLint, gluUnProject,
         (GLdouble x, GLdouble y, GLdouble z, const GLdouble *m, const GLdouble *p, const GLint *v, GLdouble *ox,
          GLdouble *oy, GLdouble *oz),
         (x, y, z, m, p, v, ox, oy, oz))

GLU_CALL(GLUquadric *, gluNewQuadric, (void), ())
GLU_VOID(gluDeleteQuadric, (GLUquadric *q), (q))
GLU_VOID(gluQuadricDrawStyle, (GLUquadric *q, GLenum d), (q, d))
GLU_VOID(gluQuadricNormals, (GLUquadric *q, GLenum n), (q, n))
GLU_VOID(gluQuadricOrientation, (GLUquadric *q, GLenum o), (q, o))
GLU_VOID(gluQuadricTexture, (GLUquadric *q, GLboolean t), (q, t))
GLU_VOID(gluQuadricCallback, (GLUquadric *q, GLenum w, _GLUfuncptr c), (q, w, c))
GLU_VOID(gluSphere, (GLUquadric *q, GLdouble r, GLint sl, GLint st), (q, r, sl, st))
GLU_VOID(gluCylinder, (GLUquadric *q, GLdouble b, GLdouble t, GLdouble h, GLint sl, GLint st), (q, b, t, h, sl, st))
GLU_VOID(gluDisk, (GLUquadric *q, GLdouble i, GLdouble o, GLint sl, GLint lo), (q, i, o, sl, lo))
GLU_VOID(gluPartialDisk, (GLUquadric *q, GLdouble i, GLdouble o, GLint sl, GLint lo, GLdouble s, GLdouble w),
         (q, i, o, sl, lo, s, w))

GLU_CALL(GLint, gluScaleImage,
         (GLenum f, GLsizei wi, GLsizei hi, GLenum ti, const void *di, GLsizei wo, GLsizei ho, GLenum to, GLvoid *dout),
         (f, wi, hi, ti, di, wo, ho, to, dout))
GLU_CALL(GLint, gluBuild1DMipmaps, (GLenum t, GLint i, GLsizei w, GLenum f, GLenum ty, const void *d),
         (t, i, w, f, ty, d))
GLU_CALL(GLint, gluBuild2DMipmaps, (GLenum t, GLint i, GLsizei w, GLsizei h, GLenum f, GLenum ty, const void *d),
         (t, i, w, h, f, ty, d))
