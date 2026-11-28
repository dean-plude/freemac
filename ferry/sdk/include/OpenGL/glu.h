/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: the OpenGL Utility Library calls Ferry's OpenGL framework has
 * (freemac 1.NEXT). Written for freemac from the GLU 1.3 specification;
 * not Apple's header. */
#ifndef _FERRY_OPENGL_GLU_H_
#define _FERRY_OPENGL_GLU_H_
#include <OpenGL/gl.h>

__FERRY_BEGIN

GLboolean gluCheckExtension(const GLubyte *extName, const GLubyte *extString);
const GLubyte *gluErrorString(GLenum error);

__FERRY_END

#endif
