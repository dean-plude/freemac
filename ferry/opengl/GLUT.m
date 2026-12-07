/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * Ferry's GLUT (freemac 1.391, Ferry 0.207.0, OpenToonz): see GLUT/glut.h.
 * glutInit has nothing to start, since a program that only borrows GLUT's
 * fonts makes its own windows and contexts. The stroke fonts draw each
 * character as lines in the current OpenGL context, then move the origin
 * to the next character, as GLUT's do.
 *
 * The letters are Ferry's own: plain sans-serif strokes on a small grid,
 * five columns (0 to 4) and ten rows, the baseline on row 2, the x-height
 * on row 5, capitals on row 8 and descenders down to row 0. Each glyph is a
 * list of strokes split by '|', each stroke a run of points written as two
 * digits, column then row; a stroke of one point is a dot. Every character
 * is six columns wide, each column about 17.5 units, so a capital stands
 * about 105 units high, as GLUT's Roman ones do. Built without ARC. */
#import <Foundation/Foundation.h>
#include <string.h>
#include <OpenGL/gl.h>
#include <GLUT/glut.h>

void *glutStrokeRoman;
void *glutStrokeMonoRoman;

static const char *const glyphs[95] = {
    /* space ! " # $ % & ' */
    "", "28 24|22", "18 17|38 37", "17 13|37 33|06 46|04 44",
    "47 38 18 07 06 15 35 44 43 32 12 03|29 21", "48 02|17|33",
    "43 32 12 03 04 26 37 28 18 07 06 42", "28 27",
    /* ( ) * + , - . / */
    "39 18 13 31", "19 38 33 11", "26 24|16 34|36 14", "26 22|04 44", "23 22 11", "04 44", "22", "02 48",
    /* 0-9 */
    "18 38 47 43 32 12 03 07 18", "07 28 22|02 42", "07 18 38 47 46 02 42", "07 18 38 47 46 35 15|35 44 43 32 12 03",
    "38 04 44|38 32", "48 08 05 35 44 43 32 12 03", "38 18 07 03 12 32 43 44 35 15 04", "08 48 22",
    "18 38 47 46 35 15 06 07 18|15 04 03 12 32 43 44 35", "44 35 15 06 07 18 38 47 43 32 12",
    /* : ; < = > ? @ */
    "25|22", "25|23 22 11", "46 04 42", "05 45|03 43", "06 44 02", "07 18 38 47 46 25 24|22",
    "33 34 25 15 14 23 33 43 46 37 17 06 03 12 42",
    /* A-Z */
    "02 06 28 46 42|04 44", "02 08 38 47 46 35 05|35 44 43 32 02", "47 38 18 07 03 12 32 43", "02 08 38 47 43 32 02",
    "48 08 02 42|05 35", "48 08 02|05 35", "47 38 18 07 03 12 32 43 45 25", "08 02|48 42|05 45", "18 38|28 22|12 32",
    "48 43 32 12 03", "08 02|48 04|15 42", "08 02 42", "02 08 25 48 42", "02 08 42 48", "18 38 47 43 32 12 03 07 18",
    "02 08 38 47 46 35 05", "18 38 47 43 32 12 03 07 18|24 41", "02 08 38 47 46 35 05|25 42",
    "47 38 18 07 06 15 35 44 43 32 12 03", "08 48|28 22", "08 03 12 32 43 48", "08 22 48", "08 12 25 32 48", "08 42|48 02",
    "08 25 48|25 22", "08 48 02 42",
    /* [ \ ] ^ _ ` */
    "39 19 11 31", "08 42", "19 39 31 11", "06 28 46", "01 41", "18 27",
    /* a-z */
    "45 42|44 35 15 04 03 12 32 43", "08 02|04 15 35 44 43 32 12 03", "44 35 15 04 03 12 32 43",
    "48 42|44 35 15 04 03 12 32 43", "04 44 35 15 04 03 12 32 43", "47 38 28 17 12|05 35",
    "45 41 30 10 01|44 35 15 04 03 12 32 43", "08 02|04 15 35 44 42", "25 22|27", "35 31 20 10 01|37",
    "08 02|45 03|14 42", "28 22", "05 02|04 15 24 22|24 35 44 42", "05 02|04 15 35 44 42", "15 35 44 43 32 12 03 04 15",
    "05 00|04 15 35 44 43 32 12 03", "45 40|44 35 15 04 03 12 32 43", "05 02|04 15 35 44", "45 15 04 43 32 02",
    "17 13 22 32|05 35", "05 03 12 32 43|45 42", "05 22 45", "05 12 24 32 45", "05 42|45 02", "05 22|45 10", "05 45 02 42",
    /* { | } ~ */
    "39 28 26 05 24 22 31", "29 21", "19 28 26 45 24 22 11", "05 16 25 34 45",
};

#define UNIT (104.76f / 6)
#define ADVANCE (6 * UNIT)

static int known_font(void *font)
{
    /* GLUT's own (&glutStrokeRoman), or the small numbers another GLUT uses */
    return font == &glutStrokeRoman || font == &glutStrokeMonoRoman || font == (void *)0 || font == (void *)1;
}

void glutInit(int *argcp, char **argv)
{
    (void)argcp, (void)argv;
}

void glutStrokeCharacter(void *font, int character)
{
    if (!known_font(font) || character < 32 || character > 126)
        return;
    const char *p = glyphs[character - 32];
    while (*p) {
        float x[12], y[12];
        int n = 0;
        while (*p && *p != '|') {
            if (*p >= '0' && *p <= '9' && p[1] >= '0' && p[1] <= '9') {
                if (n < 12) {
                    x[n] = (p[0] - '0' + 1) * UNIT;
                    y[n] = (p[1] - '0' - 2) * UNIT;
                    n++;
                }
                p += 2;
            } else
                p++;
        }
        if (*p == '|')
            p++;
        if (n == 1) {
            /* a dot: a short upright line, as a stroke font has no points */
            x[1] = x[0];
            y[1] = y[0] + UNIT / 3;
            n = 2;
        }
        if (n < 2)
            continue;
        glBegin(GL_LINE_STRIP);
        for (int i = 0; i < n; i++)
            glVertex2f(x[i], y[i]);
        glEnd();
    }
    glTranslatef(ADVANCE, 0, 0);
}

int glutStrokeWidth(void *font, int character)
{
    if (!known_font(font) || character < 32 || character > 126)
        return 0;
    return (int)(ADVANCE + 0.5f);
}

int glutStrokeLength(void *font, const unsigned char *string)
{
    if (!known_font(font) || !string)
        return 0;
    float width = 0, line = 0;
    for (; *string; string++) {
        if (*string == '\n') {
            width = line > width ? line : width;
            line = 0;
        } else if (*string >= 32 && *string <= 126)
            line += ADVANCE;
    }
    width = line > width ? line : width;
    return (int)(width + 0.5f);
}
