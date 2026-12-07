/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * A part of GLUT (freemac 1.391, OpenToonz): starting it, and its stroke
 * fonts, drawn as lines in the current OpenGL context. Ferry's strokes are
 * its own simple sans-serif letters, one width for every character, the
 * size of GLUT's: a capital about 105 units high, 105 units apart. */
#ifndef FERRY_GLUT_H
#define FERRY_GLUT_H
#include <OpenGL/gl.h>

#ifdef __cplusplus
extern "C" {
#endif
extern void *glutStrokeRoman;
extern void *glutStrokeMonoRoman;
#define GLUT_STROKE_ROMAN (&glutStrokeRoman)
#define GLUT_STROKE_MONO_ROMAN (&glutStrokeMonoRoman)

void glutInit(int *argcp, char **argv);
void glutStrokeCharacter(void *font, int character);
int glutStrokeWidth(void *font, int character);
int glutStrokeLength(void *font, const unsigned char *string);
#ifdef __cplusplus
}
#endif
#endif
