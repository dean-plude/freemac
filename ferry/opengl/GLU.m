/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's OpenGL framework: the few GLU utility calls programs make
 * without drawing (freemac 1.NEXT, JabRef). gluCheckExtension is the
 * OpenGL Utility Library's search of an extension list, written from the
 * GLU 1.3 specification: whether a name is one of the space-separated
 * words of a list, matched whole. Java's Prism asks it of glGetString's
 * answer before it picks its OpenGL pipeline. */
#import <Foundation/Foundation.h>
#include <string.h>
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
