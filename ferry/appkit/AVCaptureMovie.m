/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * AVFoundation's screen inputs and movie file outputs (freemac 1.291,
 * Ferry 0.114.0): see AVFoundation/AVCaptureSession.h. Written for freemac
 * from Apple's public API documentation and the public ISO base media file
 * format (ISO/IEC 14496-12) and AVC file format (14496-15) descriptions.
 *
 * A screen input is a display, or the part of it its crop rect covers,
 * read through Ferry's screen capture (ACapture.h) at the input's frame
 * rate; the session (AVCaptureSession.m) runs that stream and hands each
 * frame to its outputs.
 *
 * A movie file output encodes the frames it is handed, while it records,
 * to H.264 with the system's FFmpeg (src/codec.c: libx264, or OpenH264),
 * and writes them to an MP4 file as they come: the file's type, then its
 * media data, and, once recording stops, the movie's description (its
 * track, the H.264 headers, and each frame's place, size and time). The
 * frames are timed by when they were grabbed; a pause leaves no gap.
 * Its recording delegate hears when the first frame is written, when it
 * pauses and resumes, and when the file is finished, on a queue of the
 * output's own. Any codec asked for is recorded as H.264: it is the one
 * this Ferry encodes. */
#import "AVCaptureInternal.h"
#import "ACapture.h"
#include <objc/message.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

NSString *const AVErrorRecordingSuccessfullyFinishedKey = @"AVErrorRecordingSuccessfullyFinishedKey";
NSString *const AVErrorDeviceKey = @"AVErrorDeviceKey";
NSString *const AVErrorTimeKey = @"AVErrorTimeKey";
NSString *const AVErrorFileSizeKey = @"AVErrorFileSizeKey";
AVVideoCodecType const AVVideoCodecTypeH264 = @"avc1";
AVVideoCodecType const AVVideoCodecTypeHEVC = @"hvc1";
AVVideoCodecType const AVVideoCodecTypeJPEG = @"jpeg";
AVVideoCodecType const AVVideoCodecTypeAppleProRes422 = @"apcn";
AVVideoCodecType const AVVideoCodecTypeAppleProRes4444 = @"ap4h";
NSString *const AVVideoCodecH264 = @"avc1";
NSString *const AVVideoCodecKey = @"AVVideoCodecKey";
NSString *const AVVideoWidthKey = @"AVVideoWidthKey";
NSString *const AVVideoHeightKey = @"AVVideoHeightKey";
NSString *const AVVideoCompressionPropertiesKey = @"AVVideoCompressionPropertiesKey";
NSString *const AVVideoAverageBitRateKey = @"AverageBitRate";
NSString *const AVVideoMaxKeyFrameIntervalKey = @"MaxKeyFrameInterval";
NSString *const AVVideoExpectedSourceFrameRateKey = @"ExpectedFrameRate";

/* the host's H.264 encoder (src/codec.c) */
struct ferry_vcodec;
struct ferry_vcodec *ferry_vcodec_open(int width, int height, int timescale, int fps, int bit_rate);
int ferry_vcodec_config(struct ferry_vcodec *h, uint8_t *out, int cap);
int ferry_vcodec_send(struct ferry_vcodec *h, const uint8_t *y, int ystride, const uint8_t *uv, int uvstride,
                      int64_t pts);
int ferry_vcodec_receive(struct ferry_vcodec *h, const uint8_t **data, int *size, int64_t *pts, int64_t *dts, int *key);
void ferry_vcodec_close(struct ferry_vcodec *h);

enum { TICKS = 90000 }; /* the video track's time scale */
enum { AVErrorFileAlreadyExistsCode = -11823 };

/* ---- screen inputs ------------------------------------------------------------------------------ */

@implementation AVCaptureScreenInput {
    CGDirectDisplayID _display;
    CMTime _minFrameDuration;
    CGRect _crop;
    CGFloat _scale;
    BOOL _cursor, _clicks, _dedupe;
    AVCaptureInputPort *_port;
}
- (instancetype)init { return [self initWithDisplayID:CGMainDisplayID()]; }
- (instancetype)initWithDisplayID:(CGDirectDisplayID)displayID
{
    if (!ACaptureDisplayNumbered(displayID)) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _display = displayID;
        _minFrameDuration = CMTimeMake(1, 60);
        _crop = CGRectZero;
        _scale = 1;
        _cursor = YES;
        _port = [[AVCaptureInputPort alloc] _initWithMediaType:AVMediaTypeVideo];
    }
    return self;
}
- (void)dealloc
{
    [_port release];
    [super dealloc];
}
- (NSArray<AVCaptureInputPort *> *)ports { return @[ _port ]; }
- (CGDirectDisplayID)displayID { return _display; }
- (void)setDisplayID:(CGDirectDisplayID)displayID { _display = displayID; }
- (CMTime)minFrameDuration { return _minFrameDuration; }
- (void)setMinFrameDuration:(CMTime)t { _minFrameDuration = t; }
- (CGRect)cropRect { return _crop; }
- (void)setCropRect:(CGRect)r { _crop = r; }
- (CGFloat)scaleFactor { return _scale; }
- (void)setScaleFactor:(CGFloat)s { _scale = s > 0 ? s : 1; }
- (BOOL)capturesCursor { return _cursor; }
- (void)setCapturesCursor:(BOOL)c { _cursor = c; }
- (BOOL)capturesMouseClicks { return _clicks; }
- (void)setCapturesMouseClicks:(BOOL)c { _clicks = c; }
- (BOOL)removesDuplicateFrames { return _dedupe; }
- (void)setRemovesDuplicateFrames:(BOOL)d { _dedupe = d; }

- (ACaptureConfig *)_configWithPixelFormat:(OSType)format
{
    ACaptureDisplay *d = ACaptureDisplayNumbered(_display);
    if (!d)
        return nil;
    ACaptureConfig *c = [[[ACaptureConfig alloc] init] autorelease];
    c->kind = ACaptureSourceDisplay;
    c->display = _display;
    CGSize size = d->frame.size; /* points */
    CGRect area = CGRectMake(0, 0, size.width, size.height);
    if (!CGRectIsEmpty(_crop)) {
        /* the crop rect is from the display's bottom left; the stream's from its top left */
        CGRect r = CGRectIntersection(CGRectIntegral(_crop), area);
        if (!CGRectIsEmpty(r)) {
            area = CGRectMake(r.origin.x, size.height - CGRectGetMaxY(r), r.size.width, r.size.height);
            c->sourceRect = area;
        }
    }
    CGFloat pixels = (d->scale > 0 ? d->scale : 1) * _scale;
    size_t w = (size_t)(area.size.width * pixels) & ~(size_t)1, h = (size_t)(area.size.height * pixels) & ~(size_t)1;
    c->width = w < 2 ? 2 : w;
    c->height = h < 2 ? 2 : h;
    c->pixelFormat = format;
    c->queueDepth = 6;
    c->showsCursor = _cursor;
    c->scalesToFit = YES;
    c->preservesAspectRatio = NO;
    c->ycbcr601 = NO;
    double seconds = CMTIME_IS_NUMERIC(_minFrameDuration) ? CMTimeGetSeconds(_minFrameDuration) : 0;
    c->minimumInterval = seconds > 0 ? (uint64_t)(seconds * 1e9) : 0;
    return c;
}
@end

/* ---- MP4 files ----------------------------------------------------------------------------------- */

struct buf {
    uint8_t *p;
    size_t n, cap;
};

static void put(struct buf *b, const void *d, size_t n)
{
    if (b->n + n > b->cap) {
        size_t cap = b->cap ? b->cap * 2 : 4096;
        while (cap < b->n + n)
            cap *= 2;
        uint8_t *p = realloc(b->p, cap);
        if (!p)
            abort();
        b->p = p;
        b->cap = cap;
    }
    memcpy(b->p + b->n, d, n);
    b->n += n;
}
static void u8(struct buf *b, uint8_t v) { put(b, &v, 1); }
static void u16(struct buf *b, uint16_t v) { u8(b, v >> 8), u8(b, v & 0xff); }
static void u32(struct buf *b, uint32_t v) { u16(b, v >> 16), u16(b, v & 0xffff); }
static void u64(struct buf *b, uint64_t v) { u32(b, (uint32_t)(v >> 32)), u32(b, (uint32_t)v); }
static void cc(struct buf *b, const char *four) { put(b, four, 4); }
static void zeros(struct buf *b, size_t n)
{
    while (n--)
        u8(b, 0);
}
/* a box: open returns where its size goes, close fills it in */
static size_t box(struct buf *b, const char *type)
{
    size_t at = b->n;
    u32(b, 0);
    cc(b, type);
    return at;
}
static size_t fullbox(struct buf *b, const char *type, uint8_t version, uint32_t flags)
{
    size_t at = box(b, type);
    u32(b, (uint32_t)version << 24 | flags);
    return at;
}
static void end(struct buf *b, size_t at)
{
    uint32_t n = (uint32_t)(b->n - at);
    b->p[at] = n >> 24, b->p[at + 1] = n >> 16, b->p[at + 2] = n >> 8, b->p[at + 3] = n;
}
static void matrix(struct buf *b)
{
    static const uint32_t m[9] = {0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000};
    for (int i = 0; i < 9; i++)
        u32(b, m[i]);
}

struct mp4 {
    FILE *f;
    int width, height;
    uint64_t mdat;        /* where the media data's box starts */
    uint64_t at;          /* the file's length so far */
    struct buf avcc;      /* the decoder configuration */
    uint64_t *offsets;
    uint32_t *sizes;
    int64_t *times;
    uint32_t *keys;       /* sample numbers, from 1 */
    size_t n, nkeys, cap;
    struct buf nal;       /* a sample being turned into length-prefixed NAL units */
};

/* the next NAL unit of an Annex B stream at or after *i: its start and length */
static BOOL next_nal(const uint8_t *d, size_t n, size_t *i, const uint8_t **nal, size_t *len)
{
    size_t k = *i;
    while (k + 3 <= n && !(d[k] == 0 && d[k + 1] == 0 && d[k + 2] == 1))
        k++;
    if (k + 3 > n)
        return NO;
    size_t start = k + 3, e = start;
    while (e + 3 <= n && !(d[e] == 0 && d[e + 1] == 0 && (d[e + 2] == 1 || (d[e + 2] == 0 && e + 3 < n && d[e + 3] == 1))))
        e++;
    if (e + 3 > n)
        e = n;
    *nal = d + start;
    *len = e - start;
    *i = e;
    return *len > 0;
}

/* The decoder configuration (an avcC box's body) from the stream's SPS and
 * PPS; NO without both. */
static BOOL make_avcc(struct buf *out, const uint8_t *cfg, size_t n)
{
    const uint8_t *sps = NULL, *pps = NULL, *nal;
    size_t slen = 0, plen = 0, len, i = 0;
    while (next_nal(cfg, n, &i, &nal, &len)) {
        if ((nal[0] & 0x1f) == 7 && !sps)
            sps = nal, slen = len;
        else if ((nal[0] & 0x1f) == 8 && !pps)
            pps = nal, plen = len;
    }
    if (!sps || !pps || slen < 4)
        return NO;
    u8(out, 1);
    u8(out, sps[1]); /* profile */
    u8(out, sps[2]); /* its compatibility flags */
    u8(out, sps[3]); /* level */
    u8(out, 0xff);   /* four-byte lengths */
    u8(out, 0xe1);   /* one SPS */
    u16(out, (uint16_t)slen);
    put(out, sps, slen);
    u8(out, 1);
    u16(out, (uint16_t)plen);
    put(out, pps, plen);
    if (sps[1] == 100 || sps[1] == 110 || sps[1] == 122 || sps[1] == 144) {
        u8(out, 0xfc | 1); /* 4:2:0 */
        u8(out, 0xf8);     /* 8-bit luma */
        u8(out, 0xf8);     /* and chroma */
        u8(out, 0);
    }
    return YES;
}

static void mp4_free(struct mp4 *m)
{
    if (!m)
        return;
    if (m->f)
        fclose(m->f);
    free(m->avcc.p);
    free(m->nal.p);
    free(m->offsets);
    free(m->sizes);
    free(m->times);
    free(m->keys);
    free(m);
}

static struct mp4 *mp4_open(const char *path, int width, int height, const uint8_t *cfg, size_t cfglen, BOOL quicktime)
{
    struct mp4 *m = calloc(1, sizeof *m);
    if (!m)
        return NULL;
    m->width = width;
    m->height = height;
    if (!make_avcc(&m->avcc, cfg, cfglen) || !(m->f = fopen(path, "wb"))) {
        mp4_free(m);
        return NULL;
    }
    struct buf b = {0};
    size_t at = box(&b, "ftyp");
    if (quicktime) {
        cc(&b, "qt  ");
        u32(&b, 0);
        cc(&b, "qt  ");
    } else {
        cc(&b, "isom");
        u32(&b, 0x200);
        cc(&b, "isom"), cc(&b, "iso2"), cc(&b, "avc1"), cc(&b, "mp41");
    }
    end(&b, at);
    m->mdat = b.n;
    u32(&b, 1); /* the media data's size comes in 64 bits, filled in at the end */
    cc(&b, "mdat");
    u64(&b, 0);
    BOOL ok = fwrite(b.p, 1, b.n, m->f) == b.n;
    m->at = b.n;
    free(b.p);
    if (!ok) {
        mp4_free(m);
        return NULL;
    }
    return m;
}

/* one encoded frame, Annex B, at time t (in TICKS) */
static BOOL mp4_add(struct mp4 *m, const uint8_t *d, size_t n, int64_t t, BOOL key)
{
    m->nal.n = 0;
    const uint8_t *nal;
    size_t len, i = 0;
    while (next_nal(d, n, &i, &nal, &len)) {
        int type = nal[0] & 0x1f;
        if (type == 7 || type == 8 || type == 9) /* the headers are in the description; no access unit delimiters */
            continue;
        u32(&m->nal, (uint32_t)len);
        put(&m->nal, nal, len);
    }
    if (!m->nal.n)
        return YES;
    if (m->n == m->cap) {
        size_t cap = m->cap ? m->cap * 2 : 1024;
        uint64_t *o = realloc(m->offsets, cap * sizeof *o);
        if (o)
            m->offsets = o;
        uint32_t *s = realloc(m->sizes, cap * sizeof *s);
        if (s)
            m->sizes = s;
        int64_t *tt = realloc(m->times, cap * sizeof *tt);
        if (tt)
            m->times = tt;
        uint32_t *k = realloc(m->keys, cap * sizeof *k);
        if (k)
            m->keys = k;
        if (!o || !s || !tt || !k)
            return NO;
        m->cap = cap;
    }
    if (fwrite(m->nal.p, 1, m->nal.n, m->f) != m->nal.n)
        return NO;
    if (m->n && t <= m->times[m->n - 1])
        t = m->times[m->n - 1] + 1; /* times only go forward */
    m->offsets[m->n] = m->at;
    m->sizes[m->n] = (uint32_t)m->nal.n;
    m->times[m->n] = t;
    if (key)
        m->keys[m->nkeys++] = (uint32_t)m->n + 1;
    m->n++;
    m->at += m->nal.n;
    return YES;
}

/* the movie's description, at the end; the end time is where the last frame
 * stops showing. YES when the file was finished. */
static BOOL mp4_finish(struct mp4 *m, int64_t end_time)
{
    if (!m->n)
        return NO;
    int64_t first = m->times[0];
    int64_t last_end = end_time > m->times[m->n - 1] ? end_time : m->times[m->n - 1] + TICKS / 30;
    uint64_t duration = (uint64_t)(last_end - first);
    uint64_t ms = duration * 1000 / TICKS;
    BOOL wide = duration > 0xffffffffu;
    struct buf b = {0};
    size_t moov = box(&b, "moov");

    size_t mvhd = fullbox(&b, "mvhd", wide, 0);
    if (wide)
        u64(&b, 0), u64(&b, 0), u32(&b, 1000), u64(&b, ms);
    else
        u32(&b, 0), u32(&b, 0), u32(&b, 1000), u32(&b, (uint32_t)ms);
    u32(&b, 0x10000); /* rate */
    u16(&b, 0x100);   /* volume */
    zeros(&b, 10);
    matrix(&b);
    zeros(&b, 24);
    u32(&b, 2); /* the next track's number */
    end(&b, mvhd);

    size_t trak = box(&b, "trak");
    size_t tkhd = fullbox(&b, "tkhd", wide, 3); /* enabled, in the movie */
    if (wide)
        u64(&b, 0), u64(&b, 0), u32(&b, 1), u32(&b, 0), u64(&b, ms);
    else
        u32(&b, 0), u32(&b, 0), u32(&b, 1), u32(&b, 0), u32(&b, (uint32_t)ms);
    zeros(&b, 8);
    u16(&b, 0), u16(&b, 0), u16(&b, 0), u16(&b, 0); /* layer, group, volume, reserved */
    matrix(&b);
    u32(&b, (uint32_t)m->width << 16);
    u32(&b, (uint32_t)m->height << 16);
    end(&b, tkhd);

    size_t mdia = box(&b, "mdia");
    size_t mdhd = fullbox(&b, "mdhd", wide, 0);
    if (wide)
        u64(&b, 0), u64(&b, 0), u32(&b, TICKS), u64(&b, duration);
    else
        u32(&b, 0), u32(&b, 0), u32(&b, TICKS), u32(&b, (uint32_t)duration);
    u16(&b, 0x55c4); /* "und" */
    u16(&b, 0);
    end(&b, mdhd);
    size_t hdlr = fullbox(&b, "hdlr", 0, 0);
    u32(&b, 0);
    cc(&b, "vide");
    zeros(&b, 12);
    put(&b, "VideoHandler", 13);
    end(&b, hdlr);

    size_t minf = box(&b, "minf");
    size_t vmhd = fullbox(&b, "vmhd", 0, 1);
    zeros(&b, 8);
    end(&b, vmhd);
    size_t dinf = box(&b, "dinf");
    size_t dref = fullbox(&b, "dref", 0, 0);
    u32(&b, 1);
    size_t url = fullbox(&b, "url ", 0, 1); /* the data is in this file */
    end(&b, url);
    end(&b, dref);
    end(&b, dinf);

    size_t stbl = box(&b, "stbl");
    size_t stsd = fullbox(&b, "stsd", 0, 0);
    u32(&b, 1);
    size_t avc1 = box(&b, "avc1");
    zeros(&b, 6);
    u16(&b, 1); /* the data reference */
    zeros(&b, 16);
    u16(&b, (uint16_t)m->width);
    u16(&b, (uint16_t)m->height);
    u32(&b, 0x480000), u32(&b, 0x480000); /* 72 dpi */
    u32(&b, 0);
    u16(&b, 1); /* frames to a sample */
    static const char name[32] = "\x04H264";
    put(&b, name, 32);
    u16(&b, 0x18);
    u16(&b, 0xffff);
    size_t avcc = box(&b, "avcC");
    put(&b, m->avcc.p, m->avcc.n);
    end(&b, avcc);
    end(&b, avc1);
    end(&b, stsd);

    /* each frame lasts until the next one */
    size_t stts = fullbox(&b, "stts", 0, 0);
    size_t count_at = b.n;
    u32(&b, 0);
    uint32_t runs = 0, run = 0, run_delta = 0;
    for (size_t i = 0; i < m->n; i++) {
        int64_t next = i + 1 < m->n ? m->times[i + 1] : last_end;
        uint32_t delta = next > m->times[i] ? (uint32_t)(next - m->times[i]) : 1;
        if (run && delta == run_delta) {
            run++;
            continue;
        }
        if (run)
            u32(&b, run), u32(&b, run_delta), runs++;
        run = 1, run_delta = delta;
    }
    u32(&b, run), u32(&b, run_delta), runs++;
    b.p[count_at] = runs >> 24, b.p[count_at + 1] = runs >> 16, b.p[count_at + 2] = runs >> 8, b.p[count_at + 3] = runs;
    end(&b, stts);
    if (m->nkeys < m->n) {
        size_t stss = fullbox(&b, "stss", 0, 0);
        u32(&b, (uint32_t)m->nkeys);
        for (size_t i = 0; i < m->nkeys; i++)
            u32(&b, m->keys[i]);
        end(&b, stss);
    }
    size_t stsc = fullbox(&b, "stsc", 0, 0); /* a frame to each chunk */
    u32(&b, 1);
    u32(&b, 1), u32(&b, 1), u32(&b, 1);
    end(&b, stsc);
    size_t stsz = fullbox(&b, "stsz", 0, 0);
    u32(&b, 0);
    u32(&b, (uint32_t)m->n);
    for (size_t i = 0; i < m->n; i++)
        u32(&b, m->sizes[i]);
    end(&b, stsz);
    size_t co64 = fullbox(&b, "co64", 0, 0);
    u32(&b, (uint32_t)m->n);
    for (size_t i = 0; i < m->n; i++)
        u64(&b, m->offsets[i]);
    end(&b, co64);
    end(&b, stbl);
    end(&b, minf);
    end(&b, mdia);
    end(&b, trak);
    end(&b, moov);

    BOOL ok = fwrite(b.p, 1, b.n, m->f) == b.n;
    free(b.p);
    uint64_t mdat_size = m->at - m->mdat;
    uint8_t size[8];
    for (int i = 0; i < 8; i++)
        size[i] = (uint8_t)(mdat_size >> (56 - 8 * i));
    ok = ok && fseeko(m->f, (off_t)m->mdat + 8, SEEK_SET) == 0 && fwrite(size, 1, 8, m->f) == 8;
    ok = fclose(m->f) == 0 && ok;
    m->f = NULL;
    return ok;
}

/* ---- movie file outputs --------------------------------------------------------------------------- */

@implementation AVCaptureFileOutput
- (id<AVCaptureFileOutputDelegate>)delegate { return nil; }
- (void)setDelegate:(id<AVCaptureFileOutputDelegate>)delegate {}
- (NSURL *)outputFileURL { return nil; }
- (void)startRecordingToOutputFileURL:(NSURL *)url recordingDelegate:(id<AVCaptureFileOutputRecordingDelegate>)d {}
- (void)stopRecording {}
- (BOOL)isRecording { return NO; }
- (BOOL)isRecordingPaused { return NO; }
- (void)pauseRecording {}
- (void)resumeRecording {}
- (CMTime)recordedDuration { return kCMTimeZero; }
- (int64_t)recordedFileSize { return 0; }
- (CMTime)maxRecordedDuration { return kCMTimeInvalid; }
- (void)setMaxRecordedDuration:(CMTime)t {}
- (int64_t)maxRecordedFileSize { return 0; }
- (void)setMaxRecordedFileSize:(int64_t)n {}
- (int64_t)minFreeDiskSpaceLimit { return 0; }
- (void)setMinFreeDiskSpaceLimit:(int64_t)n {}
@end

@interface AVCaptureOutput ()
- (BOOL)_takesVideo;
@end

@implementation AVCaptureMovieFileOutput {
    pthread_mutex_t _lock;
    dispatch_queue_t _queue;          /* writing, and the recording delegate's calls */
    id<AVCaptureFileOutputDelegate> _fileDelegate;
    /* under the lock */
    NSURL *_url;
    id<AVCaptureFileOutputRecordingDelegate> _recordingDelegate;
    BOOL _recording, _stopping, _paused;
    int _starting;                    /* starts not yet on the queue */
    CMTime _maxDuration, _fragmentInterval;
    int64_t _maxSize, _minFree;
    NSDictionary *_settings;
    NSArray *_metadata;
    int64_t _ticks, _bytes;           /* recorded so far */
    atomic_int _pending;              /* frames waiting on the queue */
    /* on the queue */
    struct ferry_vcodec *_codec;
    struct mp4 *_mp4;
    uint64_t _start;                  /* the first frame's host time */
    int64_t _offset;                  /* time taken out by pauses, in TICKS */
    int64_t _last, _lastDelta;
    BOOL _resumed, _started, _failed;
}

- (instancetype)init
{
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        _queue = dispatch_queue_create("com.apple.avfoundation.moviefileoutput", DISPATCH_QUEUE_SERIAL);
        _maxDuration = kCMTimeInvalid;
        _fragmentInterval = CMTimeMake(10, 1);
    }
    return self;
}
- (void)dealloc
{
    dispatch_sync(_queue, ^{
        [self _closeWithError:nil notify:NO];
    });
    dispatch_release(_queue);
    [_url release];
    [(id)_recordingDelegate release];
    [_settings release];
    [_metadata release];
    pthread_mutex_destroy(&_lock);
    [super dealloc];
}
- (BOOL)_takesVideo { return YES; }

- (id<AVCaptureFileOutputDelegate>)delegate { return _fileDelegate; }
- (void)setDelegate:(id<AVCaptureFileOutputDelegate>)delegate { _fileDelegate = delegate; }
- (NSURL *)outputFileURL
{
    pthread_mutex_lock(&_lock);
    NSURL *u = [[_url retain] autorelease];
    pthread_mutex_unlock(&_lock);
    return u;
}
- (BOOL)isRecording
{
    pthread_mutex_lock(&_lock);
    BOOL r = _recording;
    pthread_mutex_unlock(&_lock);
    return r;
}
- (BOOL)isRecordingPaused
{
    pthread_mutex_lock(&_lock);
    BOOL r = _recording && _paused;
    pthread_mutex_unlock(&_lock);
    return r;
}
- (CMTime)recordedDuration
{
    pthread_mutex_lock(&_lock);
    int64_t t = _ticks;
    pthread_mutex_unlock(&_lock);
    return CMTimeMake(t, TICKS);
}
- (int64_t)recordedFileSize
{
    pthread_mutex_lock(&_lock);
    int64_t n = _bytes;
    pthread_mutex_unlock(&_lock);
    return n;
}
- (CMTime)maxRecordedDuration { return _maxDuration; }
- (void)setMaxRecordedDuration:(CMTime)t { _maxDuration = t; }
- (int64_t)maxRecordedFileSize { return _maxSize; }
- (void)setMaxRecordedFileSize:(int64_t)n { _maxSize = n; }
- (int64_t)minFreeDiskSpaceLimit { return _minFree; }
- (void)setMinFreeDiskSpaceLimit:(int64_t)n { _minFree = n; }
- (CMTime)movieFragmentInterval { return _fragmentInterval; }
- (void)setMovieFragmentInterval:(CMTime)t { _fragmentInterval = t; }
- (NSArray *)metadata { return _metadata; }
- (void)setMetadata:(NSArray *)metadata
{
    NSArray *copy = [metadata copy];
    [_metadata release];
    _metadata = copy;
}
- (NSArray<AVVideoCodecType> *)availableVideoCodecTypes { return @[ AVVideoCodecTypeH264 ]; }
- (NSDictionary<NSString *, id> *)outputSettingsForConnection:(AVCaptureConnection *)connection
{
    pthread_mutex_lock(&_lock);
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:_settings ?: @{}];
    pthread_mutex_unlock(&_lock);
    d[AVVideoCodecKey] = AVVideoCodecTypeH264;
    return d;
}
- (void)setOutputSettings:(NSDictionary<NSString *, id> *)settings forConnection:(AVCaptureConnection *)connection
{
    id codec = settings[AVVideoCodecKey];
    if ([codec isKindOfClass:[NSString class]] && ![codec isEqualToString:AVVideoCodecTypeH264] &&
        [codec caseInsensitiveCompare:@"h264"] != NSOrderedSame)
        ACaptureSayOnce("a movie file output was asked for a codec other than H.264; it records H.264, the one "
                        "this Ferry encodes");
    NSDictionary *copy = [settings copy];
    pthread_mutex_lock(&_lock);
    [_settings release];
    _settings = copy;
    pthread_mutex_unlock(&_lock);
}
- (NSArray<NSString *> *)supportedOutputSettingsKeysForConnection:(AVCaptureConnection *)connection
{
    return @[ AVVideoCodecKey, AVVideoCompressionPropertiesKey ];
}

static NSError *recording_error(NSInteger code, NSString *what, BOOL finished)
{
    return [NSError errorWithDomain:AVFoundationErrorDomain
                               code:code
                           userInfo:@{
                               NSLocalizedDescriptionKey : what,
                               AVErrorRecordingSuccessfullyFinishedKey : @(finished),
                           }];
}

- (void)startRecordingToOutputFileURL:(NSURL *)url recordingDelegate:(id<AVCaptureFileOutputRecordingDelegate>)delegate
{
    if (!url || ![url isFileURL] || !delegate) {
        [NSException raise:NSInvalidArgumentException
                    format:@"startRecordingToOutputFileURL:recordingDelegate: needs a file URL and a delegate"];
        return;
    }
    pthread_mutex_lock(&_lock);
    if (_recording && !_stopping) { /* a new file: the old one is finished first */
        _stopping = YES;
        dispatch_async(_queue, ^{
            [self _closeWithError:nil notify:YES];
        });
    }
    _starting++;
    pthread_mutex_unlock(&_lock);
    [url retain];
    [(id)delegate retain];
    dispatch_async(_queue, ^{
        pthread_mutex_lock(&self->_lock);
        self->_starting--;
        [self->_url release];
        self->_url = url;
        [(id)self->_recordingDelegate release];
        self->_recordingDelegate = delegate;
        self->_recording = YES;
        self->_paused = NO;
        self->_ticks = 0;
        self->_bytes = 0;
        pthread_mutex_unlock(&self->_lock);
        self->_started = NO;
        self->_failed = NO;
        self->_resumed = NO;
        self->_offset = 0;
        self->_lastDelta = 0;
        struct stat st;
        if (stat(url.fileSystemRepresentation, &st) == 0) /* as on a Mac, a file already there isn't replaced */
            [self _closeWithError:recording_error(AVErrorFileAlreadyExistsCode, @"Cannot Record", NO) notify:YES];
    });
}

- (void)stopRecording
{
    pthread_mutex_lock(&_lock);
    BOOL go = (_recording || _starting) && !_stopping;
    if (go)
        _stopping = YES;
    pthread_mutex_unlock(&_lock);
    if (go)
        dispatch_async(_queue, ^{
            [self _closeWithError:nil notify:YES];
        });
}

- (void)_sessionStopped
{
    pthread_mutex_lock(&_lock);
    BOOL go = _recording && !_stopping;
    if (go)
        _stopping = YES;
    pthread_mutex_unlock(&_lock);
    if (go)
        dispatch_async(_queue, ^{
            [self _closeWithError:recording_error(AVErrorSessionNotRunning, @"Recording Stopped", YES) notify:YES];
        });
}

- (void)pauseRecording
{
    pthread_mutex_lock(&_lock);
    BOOL go = _recording && !_stopping && !_paused;
    if (go)
        _paused = YES;
    pthread_mutex_unlock(&_lock);
    if (go)
        dispatch_async(_queue, ^{
            [self _tell:@selector(captureOutput:didPauseRecordingToOutputFileAtURL:fromConnections:)];
        });
}

- (void)resumeRecording
{
    pthread_mutex_lock(&_lock);
    BOOL go = _recording && !_stopping && _paused;
    if (go)
        _paused = NO;
    pthread_mutex_unlock(&_lock);
    if (go)
        dispatch_async(_queue, ^{
            self->_resumed = YES;
            [self _tell:@selector(captureOutput:didResumeRecordingToOutputFileAtURL:fromConnections:)];
        });
}

/* on the queue: a delegate method that takes the URL and the connections */
- (void)_tell:(SEL)what
{
    pthread_mutex_lock(&_lock);
    id d = [[(id)_recordingDelegate retain] autorelease];
    NSURL *url = [[_url retain] autorelease];
    pthread_mutex_unlock(&_lock);
    if ([d respondsToSelector:what])
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(d, what, self, url, self.connections);
}

- (void)_appendPixelBuffer:(CVPixelBufferRef)pb time:(uint64_t)hostTime
{
    pthread_mutex_lock(&_lock);
    BOOL take = _recording && !_stopping && !_paused;
    pthread_mutex_unlock(&_lock);
    if (!take || atomic_load(&_pending) >= 4) /* the encoder is behind: this frame is dropped */
        return;
    atomic_fetch_add(&_pending, 1);
    CVPixelBufferRetain(pb);
    [self retain];
    dispatch_async(_queue, ^{
        @autoreleasepool {
            [self _write:pb time:hostTime];
        }
        CVPixelBufferRelease(pb);
        atomic_fetch_sub(&self->_pending, 1);
        [self release];
    });
}

- (int)_bitRate
{
    pthread_mutex_lock(&_lock);
    id rate = _settings[AVVideoCompressionPropertiesKey][AVVideoAverageBitRateKey];
    pthread_mutex_unlock(&_lock);
    return [rate isKindOfClass:[NSNumber class]] ? [rate intValue] : 0;
}

/* on the queue: packets the encoder has ready, into the file */
- (BOOL)_drain
{
    const uint8_t *data;
    int size, key, r;
    int64_t pts, dts;
    while ((r = ferry_vcodec_receive(_codec, &data, &size, &pts, &dts, &key)) > 0)
        if (!mp4_add(_mp4, data, (size_t)size, pts, key))
            return NO;
    return YES;
}

/* on the queue: one frame */
- (void)_write:(CVPixelBufferRef)pb time:(uint64_t)hostTime
{
    pthread_mutex_lock(&_lock);
    BOOL take = _recording && !_stopping && !_paused && !_failed;
    NSURL *url = [[_url retain] autorelease];
    pthread_mutex_unlock(&_lock);
    if (!take || CVPixelBufferGetPixelFormatType(pb) != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        return;
    int w = (int)CVPixelBufferGetWidth(pb) & ~1, h = (int)CVPixelBufferGetHeight(pb) & ~1;
    if (!_codec) {
        _codec = ferry_vcodec_open(w, h, TICKS, 30, [self _bitRate]);
        uint8_t cfg[1024];
        int n = _codec ? ferry_vcodec_config(_codec, cfg, sizeof cfg) : -1;
        NSString *ext = url.pathExtension.lowercaseString;
        _mp4 = n > 0 && n <= (int)sizeof cfg
                   ? mp4_open(url.fileSystemRepresentation, w, h, cfg, (size_t)n, [ext isEqualToString:@"mov"])
                   : NULL;
        if (!_codec || !_mp4) {
            ACaptureSayOnce(_codec ? "the movie file couldn't be written"
                                   : "this system's FFmpeg has no H.264 encoder (libx264 or OpenH264), so movies "
                                     "can't be recorded");
            [self _closeWithError:recording_error(AVErrorUnknown, @"Cannot Record", NO) notify:YES];
            return;
        }
        _start = hostTime;
    }
    if (w != _mp4->width || h != _mp4->height) /* the size can't change in a file */
        return;
    double seconds = CMTimeGetSeconds(CMClockMakeHostTimeFromSystemUnits(hostTime)) -
                     CMTimeGetSeconds(CMClockMakeHostTimeFromSystemUnits(_start));
    int64_t t = (int64_t)(seconds * TICKS + 0.5) - _offset;
    if (_resumed) { /* a pause leaves no gap: this frame follows the last one */
        _resumed = NO;
        int64_t want = _last + (_lastDelta > 0 ? _lastDelta : TICKS / 30);
        _offset += t - want;
        t = want;
    }
    if (_started && t <= _last)
        return;
    CVPixelBufferLockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    int sent = ferry_vcodec_send(_codec, CVPixelBufferGetBaseAddressOfPlane(pb, 0),
                                 (int)CVPixelBufferGetBytesPerRowOfPlane(pb, 0), CVPixelBufferGetBaseAddressOfPlane(pb, 1),
                                 (int)CVPixelBufferGetBytesPerRowOfPlane(pb, 1), t);
    CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    if (sent < 0 || ![self _drain]) {
        [self _closeWithError:recording_error(AVErrorDiskFull, @"Cannot Record", _mp4->n > 0) notify:YES];
        return;
    }
    if (_started)
        _lastDelta = t - _last;
    _last = t;
    pthread_mutex_lock(&_lock);
    _ticks = t + (_lastDelta > 0 ? _lastDelta : 0);
    _bytes = (int64_t)_mp4->at;
    int64_t ticks = _ticks, bytes = _bytes;
    CMTime max = _maxDuration;
    int64_t maxSize = _maxSize;
    pthread_mutex_unlock(&_lock);
    if (!_started) {
        _started = YES;
        [self _tell:@selector(captureOutput:didStartRecordingToOutputFileAtURL:fromConnections:)];
    }
    if (CMTIME_IS_NUMERIC(max) && max.value > 0 && ticks >= (int64_t)(CMTimeGetSeconds(max) * TICKS))
        [self _closeWithError:recording_error(AVErrorMaximumDurationReached, @"Recording Stopped", YES) notify:YES];
    else if (maxSize > 0 && bytes >= maxSize)
        [self _closeWithError:recording_error(AVErrorMaximumFileSizeReached, @"Recording Stopped", YES) notify:YES];
}

/* on the queue: the file finished, and the delegate told */
- (void)_closeWithError:(NSError *)error notify:(BOOL)notify
{
    pthread_mutex_lock(&_lock);
    BOOL was = _recording;
    _recording = NO;
    _stopping = NO;
    _paused = NO;
    id delegate = [(id)_recordingDelegate autorelease];
    _recordingDelegate = nil;
    NSURL *url = [[_url retain] autorelease];
    pthread_mutex_unlock(&_lock);
    BOOL wrote = NO;
    if (_codec && _mp4) {
        ferry_vcodec_send(_codec, NULL, 0, NULL, 0, 0);
        BOOL drained = [self _drain];
        wrote = _mp4->n > 0;
        BOOL ok = mp4_finish(_mp4, _last + (_lastDelta > 0 ? _lastDelta : TICKS / 30)) && drained;
        if (!ok && !error)
            error = recording_error(AVErrorDiskFull, @"Cannot Record", NO);
    }
    if (_mp4)
        mp4_free(_mp4);
    _mp4 = NULL;
    if (_codec)
        ferry_vcodec_close(_codec);
    _codec = NULL;
    if (!wrote && !error && was)
        error = recording_error(AVErrorNoDataCaptured, @"Cannot Record", NO);
    _started = NO;
    if (!notify || !was || !delegate)
        return;
    NSArray *connections = self.connections;
    if ([delegate respondsToSelector:@selector(captureOutput:willFinishRecordingToOutputFileAtURL:fromConnections:error:)])
        [delegate captureOutput:self willFinishRecordingToOutputFileAtURL:url fromConnections:connections error:error];
    if ([delegate respondsToSelector:@selector(captureOutput:didFinishRecordingToOutputFileAtURL:fromConnections:error:)])
        [delegate captureOutput:self didFinishRecordingToOutputFileAtURL:url fromConnections:connections error:error];
}
@end
