/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Movies, between Ferry's AVFoundation (appkit/AVPlayer.m, built for the
 * Mac side) and this system's GStreamer (src/player.c, built for Linux):
 * the calls ferry_movie_symbol() serves, and what they share. Written for
 * freemac (1.410, Ferry 0.226.0).
 *
 * available()                     1 when movies can be played here
 * probe(uri, info, langs, langs_cap, err, err_cap, timeout_ms)
 *                                 looks a movie over: 0, or -1 and why;
 *                                 langs gets "kind:index:code" lines
 * open(uri)                       a player, paused at the start
 * poll(p, info, &position)        FERRY_MOVIE_* bits since the last ask
 * frame(p, &w, &h, &stride)       the newest picture (BGRA), or NULL
 * play(p, playing)                plays or pauses
 * seek(p, ns, exact, rate)        moves, then plays on at rate
 * volume(p, volume, muted)
 * choose(p, kind, index)          the audio (1) or text (2) stream; -1 off
 * language(p, kind, index, out, cap)
 * error(p)                        why it failed, or NULL
 * close(p)
 *
 * Kinds are 0 video, 1 audio, 2 text. Times are nanoseconds.
 */
#ifndef FERRY_MOVIE_H
#define FERRY_MOVIE_H
#include <stdint.h>

struct ferry_movie_info {
    int64_t duration; /* -1 when not known */
    int n_video, n_audio, n_text;
    int width, height;
    double fps;
};

enum {
    FERRY_MOVIE_READY = 1,  /* the first picture is in: the movie can play */
    FERRY_MOVIE_SEEKED = 2, /* a seek has landed */
    FERRY_MOVIE_ENDED = 4,  /* it has played to its end */
    FERRY_MOVIE_FAILED = 8, /* it can't be played: see error() */
};

void *ferry_movie_symbol(const char *name);
#endif
