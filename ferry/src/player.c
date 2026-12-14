/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Movies for Ferry's AVFoundation (freemac 1.410, Ferry 0.226.0): the
 * player behind AVPlayer, AVPlayerItem and AVAsset (appkit/AVPlayer.m).
 * A Mac plays a movie in AVFoundation; Ferry hands it to this system's
 * GStreamer, which freemac already carries for its own music and video
 * apps, with its FFmpeg decoders (gstreamer1.0-libav).
 *
 * Each movie is a GStreamer "playbin". Its pictures go to an app sink as
 * 32-bit BGRA, which is the byte order of a Mac's premultiplied-first
 * little-endian bitmaps, and AppKit takes the newest one when it draws.
 * Its sound goes to the system's sound server (autoaudiosink); where no
 * server answers, the sound is dropped at the pace it would have played,
 * so the pictures keep their time. Subtitles are drawn into the pictures
 * by GStreamer when one is chosen.
 *
 * Nothing here calls back into the app: AppKit asks for what changed (the
 * movie being ready, a seek done, the end, an error) from its own main
 * thread. Looking a movie over for AVAsset (its length, tracks and size)
 * is a separate, short-lived playbin that stops after the first picture;
 * it may be called from any thread.
 *
 * GStreamer's and GLib's headers aren't part of the build: the calls are
 * declared here from their published API documentation, and the few
 * structures read (GError, GstMapInfo) have been the same since
 * GStreamer 1.0. GStreamer is opened the first time a movie is asked
 * for, so a program that plays none doesn't load it, and Ferry runs on a
 * system without it (movies then aren't playable). FERRY_NO_GSTREAMER=1
 * stands for such a system in the tests.
 */
#define _GNU_SOURCE
#include "ferry.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint32_t domain; int code; char *message; } GErr;
/* GstMapInfo: memory, flags, data, size, maxsize, user_data[4], reserved[4] */
typedef struct { void *memory; int flags; uint8_t *data; size_t size, maxsize; void *user[4], *reserved[4]; } GMap;

enum { ST_NULL = 1, ST_READY = 2, ST_PAUSED = 3, ST_PLAYING = 4 };
enum { CHANGE_FAILURE = 0, CHANGE_SUCCESS = 1, CHANGE_ASYNC = 2, CHANGE_NO_PREROLL = 3 };
enum { FMT_TIME = 3 };
enum { SEEK_FLUSH = 1, SEEK_ACCURATE = 2, SEEK_KEY_UNIT = 4 };
enum { SEEKTYPE_NONE = 0, SEEKTYPE_SET = 1 };
/* the start of a GstMessage, as GStreamer 1.x's headers lay it out: its
 * GstMiniObject, then the message's kind */
typedef struct {
    size_t gtype;
    int refcount, lockstate;
    unsigned flags;
    void *copy, *dispose, *free;
    unsigned priv_uint;
    void *priv_pointer;
    int type;
} GMessage;
enum { MSG_EOS = 1 << 0, MSG_ERROR = 1 << 1, MSG_DURATION = 1 << 18, MSG_ASYNC_DONE = 1 << 21 };
/* playbin's flags: video, audio, text, then soft volume */
enum { PLAY_VIDEO = 1, PLAY_AUDIO = 2, PLAY_TEXT = 4, PLAY_SOFT_VOLUME = 16 };
#define GST_SECOND 1000000000LL

static struct {
    int ok;
    int (*init_check)(int *, char ***, void **);
    void *(*make)(const char *, const char *);
    void *(*caps_from_string)(const char *);
    void (*caps_unref)(void *);
    int (*set_state)(void *, int);
    int (*get_state)(void *, int *, int *, uint64_t);
    void *(*get_bus)(void *);
    void *(*bus_pop_filtered)(void *, int);
    void (*mini_unref)(void *);
    void (*parse_error)(void *, GErr **, char **);
    int (*query_position)(void *, int, int64_t *);
    int (*query_duration)(void *, int, int64_t *);
    int (*seek)(void *, double, int, int, int, int64_t, int, int64_t);
    void *(*pull_sample)(void *, uint64_t);
    void *(*pull_preroll)(void *, uint64_t);
    void *(*sample_buffer)(void *);
    void *(*sample_caps)(void *);
    void *(*caps_structure)(void *, unsigned);
    int (*structure_int)(void *, const char *, int *);
    int (*structure_fraction)(void *, const char *, int *, int *);
    int (*buffer_map)(void *, GMap *, int);
    void (*buffer_unmap)(void *, GMap *);
    void (*object_unref)(void *);
    void *(*pad_caps)(void *);
    int (*tag_string)(void *, const char *, char **);
    void (*g_object_set)(void *, const char *, ...);
    void (*g_object_get)(void *, const char *, ...);
    void (*g_signal_emit_by_name)(void *, const char *, ...);
    void (*g_error_free)(GErr *);
    void (*g_free)(void *);
    /* optional: libgsttag's language names */
    const char *(*iso_639_2t)(const char *);
} gs;

static void open_gstreamer(void)
{
    const char *off = getenv("FERRY_NO_GSTREAMER");
    if (off && *off && strcmp(off, "0"))
        return;
    void *core = dlopen("libgstreamer-1.0.so.0", RTLD_NOW | RTLD_LOCAL);
    void *app = dlopen("libgstapp-1.0.so.0", RTLD_NOW | RTLD_LOCAL);
    void *gobject = dlopen("libgobject-2.0.so.0", RTLD_NOW | RTLD_LOCAL);
    void *glib = dlopen("libglib-2.0.so.0", RTLD_NOW | RTLD_LOCAL);
    if (!core || !app || !gobject || !glib)
        return;
#define C(f, n) *(void **)&gs.f = dlsym(core, n)
    C(init_check, "gst_init_check");
    C(make, "gst_element_factory_make");
    C(caps_from_string, "gst_caps_from_string");
    C(caps_unref, "gst_mini_object_unref");
    C(set_state, "gst_element_set_state");
    C(get_state, "gst_element_get_state");
    C(get_bus, "gst_element_get_bus");
    C(bus_pop_filtered, "gst_bus_pop_filtered");
    C(mini_unref, "gst_mini_object_unref");
    C(parse_error, "gst_message_parse_error");
    C(query_position, "gst_element_query_position");
    C(query_duration, "gst_element_query_duration");
    C(seek, "gst_element_seek");
    C(sample_buffer, "gst_sample_get_buffer");
    C(sample_caps, "gst_sample_get_caps");
    C(caps_structure, "gst_caps_get_structure");
    C(structure_int, "gst_structure_get_int");
    C(structure_fraction, "gst_structure_get_fraction");
    C(buffer_map, "gst_buffer_map");
    C(buffer_unmap, "gst_buffer_unmap");
    C(object_unref, "gst_object_unref");
    C(pad_caps, "gst_pad_get_current_caps");
    C(tag_string, "gst_tag_list_get_string");
#undef C
    *(void **)&gs.pull_sample = dlsym(app, "gst_app_sink_try_pull_sample");
    *(void **)&gs.pull_preroll = dlsym(app, "gst_app_sink_try_pull_preroll");
    *(void **)&gs.g_object_set = dlsym(gobject, "g_object_set");
    *(void **)&gs.g_object_get = dlsym(gobject, "g_object_get");
    *(void **)&gs.g_signal_emit_by_name = dlsym(gobject, "g_signal_emit_by_name");
    *(void **)&gs.g_error_free = dlsym(glib, "g_error_free");
    *(void **)&gs.g_free = dlsym(glib, "g_free");
    void **all = (void **)&gs.init_check;
    for (size_t i = 0; i < (offsetof(__typeof__(gs), iso_639_2t) - offsetof(__typeof__(gs), init_check)) / sizeof(void *); i++)
        if (!all[i])
            return;
    if (!gs.init_check(NULL, NULL, NULL))
        return;
    void *tag = dlopen("libgsttag-1.0.so.0", RTLD_NOW | RTLD_LOCAL);
    if (tag)
        *(void **)&gs.iso_639_2t = dlsym(tag, "gst_tag_get_language_code_iso_639_2T");
    gs.ok = 1;
}

static int ready(void)
{
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, open_gstreamer);
    return gs.ok;
}

struct fplayer {
    void *bin, *vsink, *bus;
    int playing, prerolled, seeking, ended;
    double rate;
    char error[256];
    uint8_t *frame;
    size_t frame_cap;
    int width, height, stride;
};

/* Where sound can't be heard (no sound server), the movie still keeps
 * time: a fake sink that plays at the clock's pace stands in. */
static void *audio_sink(void)
{
    const char *want = getenv("FERRY_PLAYER_AUDIO");
    void *sink = (!want || strcmp(want, "none")) ? gs.make("autoaudiosink", NULL) : NULL;
    if (sink) {
        if (gs.set_state(sink, ST_READY) != CHANGE_FAILURE) {
            gs.set_state(sink, ST_NULL);
            return sink;
        }
        gs.set_state(sink, ST_NULL);
        gs.object_unref(sink);
    }
    sink = gs.make("fakesink", NULL);
    if (sink)
        gs.g_object_set(sink, "sync", 1, NULL);
    return sink;
}

static void take_error(void *bin, char *out, size_t cap)
{
    void *bus = gs.get_bus(bin);
    void *msg = bus ? gs.bus_pop_filtered(bus, MSG_ERROR) : NULL;
    if (msg) {
        GErr *err = NULL;
        char *debug = NULL;
        gs.parse_error(msg, &err, &debug);
        snprintf(out, cap, "%s", err && err->message ? err->message : "The movie can't be played.");
        if (err)
            gs.g_error_free(err);
        if (debug)
            gs.g_free(debug);
        gs.mini_unref(msg);
    } else if (!*out)
        snprintf(out, cap, "The movie can't be played.");
    if (bus)
        gs.object_unref(bus);
}

static void stream_size(void *bin, int *w, int *h, double *fps)
{
    void *pad = NULL;
    gs.g_signal_emit_by_name(bin, "get-video-pad", 0, &pad);
    if (!pad)
        return;
    void *caps = gs.pad_caps(pad);
    if (caps) {
        void *s = gs.caps_structure(caps, 0);
        int n = 0, d = 0;
        if (s) {
            gs.structure_int(s, "width", w);
            gs.structure_int(s, "height", h);
            if (fps && gs.structure_fraction(s, "framerate", &n, &d) && d > 0)
                *fps = (double)n / d;
        }
        gs.caps_unref(caps);
    }
    gs.object_unref(pad);
}

static void fill_info(void *bin, struct ferry_movie_info *info)
{
    memset(info, 0, sizeof *info);
    int64_t d = -1;
    if (gs.query_duration(bin, FMT_TIME, &d) && d >= 0)
        info->duration = d;
    else
        info->duration = -1;
    gs.g_object_get(bin, "n-video", &info->n_video, "n-audio", &info->n_audio, "n-text", &info->n_text, NULL);
    if (info->n_video > 0)
        stream_size(bin, &info->width, &info->height, &info->fps);
}

/* The language of a stream (kind 0 video, 1 audio, 2 text), as its tags
 * give it (an ISO 639 code), or "" */
static void stream_language(void *bin, int kind, int index, char *out, int cap)
{
    static const char *const signals[] = {"get-video-tags", "get-audio-tags", "get-text-tags"};
    void *tags = NULL;
    *out = 0;
    if (kind < 0 || kind > 2)
        return;
    gs.g_signal_emit_by_name(bin, signals[kind], index, &tags);
    if (!tags)
        return;
    char *s = NULL;
    if (gs.tag_string(tags, "language-code", &s) && s) {
        /* a Mac gives a track's language in ISO 639-2 (three letters) */
        const char *three = gs.iso_639_2t ? gs.iso_639_2t(s) : NULL;
        snprintf(out, cap, "%s", three && *three ? three : s);
    }
    if (s)
        gs.g_free(s);
    gs.mini_unref(tags);
}

static void *new_bin(const char *uri, void *vsink, void *asink)
{
    void *bin = gs.make("playbin", NULL);
    if (!bin)
        return NULL;
    gs.g_object_set(bin, "uri", uri, NULL);
    if (vsink)
        gs.g_object_set(bin, "video-sink", vsink, NULL);
    if (asink)
        gs.g_object_set(bin, "audio-sink", asink, NULL);
    int flags = 0;
    gs.g_object_get(bin, "flags", &flags, NULL);
    gs.g_object_set(bin, "flags", (flags | PLAY_SOFT_VOLUME) & ~PLAY_TEXT, NULL);
    return bin;
}

/* Looks a movie over, waiting up to timeout_ms for it to be ready. 0 and
 * info filled in, or -1 and why in err. */
static int movie_probe(const char *uri, struct ferry_movie_info *info, char *langs, int langs_cap, char *err,
                       int err_cap, int timeout_ms)
{
    if (err_cap > 0)
        *err = 0;
    if (!ready()) {
        snprintf(err, err_cap, "This system can't play movies (GStreamer isn't installed).");
        return -1;
    }
    void *vs = gs.make("fakesink", NULL), *as = gs.make("fakesink", NULL);
    void *bin = new_bin(uri, vs, as);
    if (!bin) {
        snprintf(err, err_cap, "This system can't play movies (GStreamer's playbin is missing).");
        return -1;
    }
    int r = gs.set_state(bin, ST_PAUSED);
    int st = 0, pending = 0;
    if (r != CHANGE_FAILURE)
        r = gs.get_state(bin, &st, &pending, (uint64_t)timeout_ms * 1000000ULL);
    int ok = r == CHANGE_SUCCESS || r == CHANGE_NO_PREROLL;
    if (ok) {
        fill_info(bin, info);
        if (langs && langs_cap > 0) {
            /* "kind:index:code\n" for each stream that has a language */
            int at = 0;
            langs[0] = 0;
            int counts[3] = {info->n_video, info->n_audio, info->n_text};
            for (int k = 0; k < 3; k++)
                for (int i = 0; i < counts[k] && at < langs_cap - 32; i++) {
                    char code[16];
                    stream_language(bin, k, i, code, sizeof code);
                    if (*code)
                        at += snprintf(langs + at, langs_cap - at, "%d:%d:%s\n", k, i, code);
                }
        }
    } else
        take_error(bin, err, err_cap);
    gs.set_state(bin, ST_NULL);
    gs.object_unref(bin);
    return ok ? 0 : -1;
}

static struct fplayer *movie_open(const char *uri)
{
    if (!ready())
        return NULL;
    struct fplayer *p = calloc(1, sizeof *p);
    if (!p)
        return NULL;
    p->vsink = gs.make("appsink", NULL);
    void *caps = gs.caps_from_string("video/x-raw,format=BGRA");
    if (p->vsink && caps)
        gs.g_object_set(p->vsink, "caps", caps, "max-buffers", 2, "drop", 1, "sync", 1, NULL);
    if (caps)
        gs.caps_unref(caps);
    p->bin = new_bin(uri, p->vsink, audio_sink());
    if (!p->bin) {
        free(p);
        return NULL;
    }
    p->bus = gs.get_bus(p->bin);
    p->rate = 1;
    if (gs.set_state(p->bin, ST_PAUSED) == CHANGE_FAILURE)
        take_error(p->bin, p->error, sizeof p->error);
    return p;
}

static void movie_close(struct fplayer *p)
{
    if (!p)
        return;
    gs.set_state(p->bin, ST_NULL);
    if (p->bus)
        gs.object_unref(p->bus);
    gs.object_unref(p->bin);
    free(p->frame);
    free(p);
}

/* What happened since the last ask: FERRY_MOVIE_* bits. info is filled
 * in when the movie has just become ready; position is where it is. */
static int movie_poll(struct fplayer *p, struct ferry_movie_info *info, int64_t *position)
{
    int ev = 0;
    void *msg;
    if (!p)
        return 0;
    /* Every message waiting, each looked at by its kind (a filtered pop
     * throws away the messages it doesn't keep). Done changing state and a
     * new length need nothing: the state is asked below. */
    while ((msg = gs.bus_pop_filtered(p->bus, MSG_EOS | MSG_ERROR | MSG_DURATION | MSG_ASYNC_DONE))) {
        int kind = ((GMessage *)msg)->type;
        if (kind == MSG_EOS) {
            if (!p->ended)
                ev |= FERRY_MOVIE_ENDED;
            p->ended = 1;
        } else if (kind == MSG_ERROR && !*p->error) {
            GErr *err = NULL;
            char *debug = NULL;
            gs.parse_error(msg, &err, &debug);
            snprintf(p->error, sizeof p->error, "%s",
                     err && err->message ? err->message : "The movie can't be played.");
            if (err)
                gs.g_error_free(err);
            if (debug)
                gs.g_free(debug);
        }
        gs.mini_unref(msg);
    }
    if (*p->error)
        ev |= FERRY_MOVIE_FAILED;
    int st = 0, pending = 0;
    int r = gs.get_state(p->bin, &st, &pending, 0);
    int settled = r == CHANGE_SUCCESS || r == CHANGE_NO_PREROLL;
    if (settled && !p->prerolled && !*p->error) {
        p->prerolled = 1;
        ev |= FERRY_MOVIE_READY;
        if (info)
            fill_info(p->bin, info);
    }
    if (settled && p->seeking) {
        p->seeking = 0;
        ev |= FERRY_MOVIE_SEEKED;
    }
    if (position) {
        int64_t at = -1;
        *position = gs.query_position(p->bin, FMT_TIME, &at) ? at : -1;
    }
    return ev;
}

/* The language of stream index of a kind (1 audio, 2 text) */
static void movie_language(struct fplayer *p, int kind, int index, char *out, int cap)
{
    if (p && cap > 0)
        stream_language(p->bin, kind, index, out, cap);
}

/* The newest picture, if one came since the last ask: its pixels (BGRA,
 * premultiplied), held until the next ask. */
static const uint8_t *movie_frame(struct fplayer *p, int *width, int *height, int *stride)
{
    if (!p || !p->vsink)
        return NULL;
    void *sample = NULL, *s;
    if (p->playing)
        while ((s = gs.pull_sample(p->vsink, 0))) {
            if (sample)
                gs.mini_unref(sample);
            sample = s;
        }
    if (!sample)
        sample = gs.pull_preroll(p->vsink, 0);
    if (!sample)
        return NULL;
    const uint8_t *out = NULL;
    void *caps = gs.sample_caps(sample), *buf = gs.sample_buffer(sample);
    int w = 0, h = 0;
    void *st = caps ? gs.caps_structure(caps, 0) : NULL;
    if (st) {
        gs.structure_int(st, "width", &w);
        gs.structure_int(st, "height", &h);
    }
    GMap map;
    memset(&map, 0, sizeof map);
    if (buf && w > 0 && h > 0 && gs.buffer_map(buf, &map, 1 /* GST_MAP_READ */)) {
        int row = (int)(map.size / (size_t)h);
        if (row >= w * 4) {
            if (p->frame_cap < map.size) {
                free(p->frame);
                p->frame = malloc(map.size);
                p->frame_cap = p->frame ? map.size : 0;
            }
            if (p->frame) {
                memcpy(p->frame, map.data, map.size);
                p->width = w;
                p->height = h;
                p->stride = row;
                out = p->frame;
            }
        }
        gs.buffer_unmap(buf, &map);
    }
    gs.mini_unref(sample);
    if (out) {
        *width = p->width;
        *height = p->height;
        *stride = p->stride;
    }
    return out;
}

static void movie_play(struct fplayer *p, int playing)
{
    if (!p)
        return;
    p->playing = playing;
    gs.set_state(p->bin, playing ? ST_PLAYING : ST_PAUSED);
}

/* Moves to at (nanoseconds); exact asks for the very picture there rather
 * than the key picture before it. rate is the speed to go on at. */
static void movie_seek(struct fplayer *p, int64_t at, int exact, double rate)
{
    if (!p)
        return;
    if (rate <= 0)
        rate = p->rate > 0 ? p->rate : 1;
    if (at < 0)
        at = 0;
    p->rate = rate;
    p->ended = 0;
    if (gs.seek(p->bin, rate, FMT_TIME, SEEK_FLUSH | (exact ? SEEK_ACCURATE : SEEK_KEY_UNIT), SEEKTYPE_SET, at, SEEKTYPE_NONE,
                -1))
        p->seeking = 1;
}

static void movie_volume(struct fplayer *p, double volume, int muted)
{
    if (p)
        gs.g_object_set(p->bin, "volume", volume, "mute", muted, NULL);
}

/* Chooses the audio (kind 1) or text (kind 2) stream to play; -1 turns
 * that kind off. */
static void movie_choose(struct fplayer *p, int kind, int index)
{
    if (!p || kind < 1 || kind > 2)
        return;
    int flags = 0, bit = kind == 1 ? PLAY_AUDIO : PLAY_TEXT;
    gs.g_object_get(p->bin, "flags", &flags, NULL);
    if (index >= 0) {
        gs.g_object_set(p->bin, kind == 1 ? "current-audio" : "current-text", index, NULL);
        flags |= bit;
    } else
        flags &= ~bit;
    gs.g_object_set(p->bin, "flags", flags, NULL);
}

static const char *movie_error(struct fplayer *p)
{
    return p && *p->error ? p->error : NULL;
}

static int movie_available(void)
{
    return ready();
}

void *ferry_movie_symbol(const char *name)
{
    static const struct { const char *name; void *fn; } calls[] = {
        {"available", (void *)movie_available}, {"probe", (void *)movie_probe}, {"open", (void *)movie_open},
        {"close", (void *)movie_close},         {"poll", (void *)movie_poll},   {"language", (void *)movie_language},
        {"frame", (void *)movie_frame},         {"play", (void *)movie_play},   {"seek", (void *)movie_seek},
        {"volume", (void *)movie_volume},       {"choose", (void *)movie_choose}, {"error", (void *)movie_error},
    };
    for (size_t i = 0; name && i < sizeof calls / sizeof *calls; i++)
        if (!strcmp(calls[i].name, name))
            return calls[i].fn;
    return NULL;
}
