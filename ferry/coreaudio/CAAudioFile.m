/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Audio File Services (freemac 1.317): audio files read as their
 * packets and written from them, as Apple's public documentation describes
 * AudioFile.h. The containers are parsed here, from their published
 * specifications (RIFF WAVE and RF64, AIFF and AIFC, Apple's Core Audio
 * Format, MPEG audio frame headers with the Xing and LAME tags, ADTS,
 * ISO/IEC 14496-12 and -14 for MPEG-4 audio, and FLAC's format); what the
 * packets hold is decoded by the audio converters (CAConverter.m), through
 * this system's FFmpeg.
 *
 * Reading: WAVE (with RF64 and WAVE_FORMAT_EXTENSIBLE), AIFF, AIFC, CAF,
 * MP3 and MPEG layers 1 and 2, AAC in ADTS, MPEG-4 audio (.m4a, .mp4, .m4b:
 * AAC, Apple Lossless, MP3) and FLAC.
 * Writing: WAVE, AIFF and AIFC of linear PCM, CAF of anything, and MPEG-4
 * audio of AAC or Apple Lossless, whose sample table is written when the
 * file is closed. */
#import "CAInternal.h"
#import <AudioToolbox/AudioFile.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

struct OpaqueAudioFileID {
    /* where the bytes are: a file of our own, or the program's callbacks */
    int fd;
    void *client;
    AudioFile_ReadProc read_proc;
    AudioFile_WriteProc write_proc;
    AudioFile_GetSizeProc size_proc;
    AudioFile_SetSizeProc set_size_proc;
    int writable, creating, closed;
    AudioFileTypeID type;
    AudioStreamBasicDescription format;
    UInt8 *cookie;
    UInt32 cookie_size;
    AudioChannelLayout *layout;
    UInt32 layout_size;
    SInt64 data_offset, data_bytes;
    /* packets: counted, and for packets of varying size, each one's place */
    SInt64 packets, table_cap;
    SInt64 *offsets;
    UInt32 *sizes, *frames; /* frames: each packet's, when they vary */
    UInt32 max_packet;
    AudioFilePacketTableInfo pti;
    int has_pti;
    UInt32 bit_rate;
    SInt64 id3_size;
    /* writing: where the sizes go, filled in when the file is closed */
    SInt64 size_at, data_size_at, frames_at, end;
};

/* ---- bytes ----------------------------------------------------------------------------------- */

static UInt16 be16(const UInt8 *p) { return (UInt16)(p[0] << 8 | p[1]); }
static UInt32 be24(const UInt8 *p) { return (UInt32)p[0] << 16 | (UInt32)p[1] << 8 | p[2]; }
static UInt32 be32(const UInt8 *p) { return (UInt32)p[0] << 24 | (UInt32)p[1] << 16 | (UInt32)p[2] << 8 | p[3]; }
static UInt64 be64(const UInt8 *p) { return (UInt64)be32(p) << 32 | be32(p + 4); }
static UInt16 le16(const UInt8 *p) { return (UInt16)(p[0] | p[1] << 8); }
static UInt32 le32(const UInt8 *p) { return (UInt32)p[0] | (UInt32)p[1] << 8 | (UInt32)p[2] << 16 | (UInt32)p[3] << 24; }
static UInt64 le64(const UInt8 *p) { return (UInt64)le32(p) | (UInt64)le32(p + 4) << 32; }
static void put_be16(UInt8 *p, UInt32 v) { p[0] = v >> 8; p[1] = v; }
static void put_be32(UInt8 *p, UInt32 v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }
static void put_be64(UInt8 *p, UInt64 v) { put_be32(p, (UInt32)(v >> 32)); put_be32(p + 4, (UInt32)v); }
static void put_le16(UInt8 *p, UInt32 v) { p[0] = v; p[1] = v >> 8; }
static void put_le32(UInt8 *p, UInt32 v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }

static SInt64 file_size(AudioFileID af)
{
    if (af->size_proc)
        return af->size_proc(af->client);
    struct stat st;
    return fstat(af->fd, &st) ? 0 : st.st_size;
}

/* reads up to n bytes at pos: how many it read */
static UInt32 read_at(AudioFileID af, SInt64 pos, void *buf, UInt32 n)
{
    if (pos < 0 || !n)
        return 0;
    if (af->read_proc) {
        UInt32 got = 0;
        if (af->read_proc(af->client, pos, n, buf, &got))
            return 0;
        return got > n ? n : got;
    }
    UInt32 done = 0;
    while (done < n) {
        ssize_t r = pread(af->fd, (char *)buf + done, n - done, pos + done);
        if (r < 0 && errno == EINTR)
            continue;
        if (r <= 0)
            break;
        done += (UInt32)r;
    }
    return done;
}

static int write_at(AudioFileID af, SInt64 pos, const void *buf, UInt32 n)
{
    if (!n)
        return 0;
    if (af->write_proc) {
        UInt32 put = 0;
        return af->write_proc(af->client, pos, n, buf, &put) || put != n ? -1 : 0;
    }
    UInt32 done = 0;
    while (done < n) {
        ssize_t r = pwrite(af->fd, (const char *)buf + done, n - done, pos + done);
        if (r < 0 && errno == EINTR)
            continue;
        if (r <= 0)
            return -1;
        done += (UInt32)r;
    }
    return 0;
}

static int add_packet(AudioFileID af, SInt64 offset, UInt32 size, UInt32 frames)
{
    if (af->packets == af->table_cap) {
        SInt64 cap = af->table_cap ? af->table_cap * 2 : 1024;
        SInt64 *o = realloc(af->offsets, cap * sizeof *o);
        if (!o)
            return -1;
        af->offsets = o;
        UInt32 *s = realloc(af->sizes, cap * sizeof *s);
        if (!s)
            return -1;
        af->sizes = s;
        if (af->frames) {
            UInt32 *f = realloc(af->frames, cap * sizeof *f);
            if (!f)
                return -1;
            af->frames = f;
        }
        af->table_cap = cap;
    }
    if (!af->frames && af->format.mFramesPerPacket && frames != af->format.mFramesPerPacket && af->packets) {
        /* packets of varying frames: keep each one's from now on */
        af->frames = malloc(af->table_cap * sizeof *af->frames);
        if (!af->frames)
            return -1;
        for (SInt64 i = 0; i < af->packets; i++)
            af->frames[i] = af->format.mFramesPerPacket;
    }
    af->offsets[af->packets] = offset;
    af->sizes[af->packets] = size;
    if (af->frames)
        af->frames[af->packets] = frames;
    af->packets++;
    if (size > af->max_packet)
        af->max_packet = size;
    return 0;
}

static UInt32 packet_frames(AudioFileID af, SInt64 p)
{
    if (af->frames && p < af->packets)
        return af->frames[p];
    return af->format.mFramesPerPacket ? af->format.mFramesPerPacket : 1;
}

static SInt64 total_frames(AudioFileID af)
{
    if (!af->frames)
        return af->packets * (af->format.mFramesPerPacket ? af->format.mFramesPerPacket : 1);
    SInt64 t = 0;
    for (SInt64 i = 0; i < af->packets; i++)
        t += af->frames[i];
    return t;
}

static int is_lpcm(const AudioStreamBasicDescription *f) { return f->mFormatID == kAudioFormatLinearPCM; }

/* an MPEG-4 ES descriptor holding an AudioSpecificConfig, as Core Audio
 * gives AAC's magic cookie */
static UInt32 make_esds(const UInt8 *asc, UInt32 asc_len, UInt8 *out)
{
    UInt8 *p = out;
    UInt32 dsi = 2 + asc_len, dcd = 13 + dsi, es = 3 + 2 + dcd + 3;
    *p++ = 0x03;
    *p++ = (UInt8)es;
    *p++ = 0;
    *p++ = 0; /* ES_ID */
    *p++ = 0; /* flags */
    *p++ = 0x04;
    *p++ = (UInt8)dcd;
    *p++ = 0x40; /* MPEG-4 audio */
    *p++ = 0x15; /* an audio stream */
    *p++ = 0;
    *p++ = 0x18;
    *p++ = 0; /* buffer size */
    memset(p, 0, 8);
    p += 8; /* bit rates */
    *p++ = 0x05;
    *p++ = (UInt8)asc_len;
    memcpy(p, asc, asc_len);
    p += asc_len;
    *p++ = 0x06;
    *p++ = 1;
    *p++ = 2;
    return (UInt32)(p - out);
}

/* the AudioSpecificConfig inside an ES descriptor (tag 5), or NULL */
static const UInt8 *esds_find_asc(const UInt8 *d, UInt32 size, UInt32 *len)
{
    for (UInt32 i = 0; i + 2 < size; i++)
        if (d[i] == 0x05) {
            UInt32 j = i + 1, n = 0;
            for (int k = 0; k < 4 && j < size; k++) {
                UInt8 b = d[j++];
                n = n << 7 | (b & 0x7f);
                if (!(b & 0x80))
                    break;
            }
            if (n >= 2 && n <= 64 && j + n <= size && (d[j] >> 3) > 0 && (d[j] >> 3) < 32) {
                *len = n;
                return d + j;
            }
        }
    return NULL;
}

static const UInt32 aac_rates[] = {96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050,
                                   16000, 12000, 11025, 8000,  7350};

/* ---- WAVE ------------------------------------------------------------------------------------ */

static OSStatus parse_wave(AudioFileID af)
{
    UInt8 h[12];
    if (read_at(af, 0, h, 12) != 12)
        return kAudioFileInvalidFileError;
    int rf64 = !memcmp(h, "RF64", 4) || !memcmp(h, "BW64", 4);
    SInt64 size = file_size(af), pos = 12, data64 = -1;
    int have_fmt = 0;
    UInt16 tag = 0, ch = 0, align = 0, bits = 0, valid = 0;
    UInt32 rate = 0, mask = 0;
    while (pos + 8 <= size) {
        UInt8 c[8];
        if (read_at(af, pos, c, 8) != 8)
            break;
        UInt64 n = le32(c + 4);
        if (!memcmp(c, "ds64", 4)) {
            UInt8 d[28];
            if (read_at(af, pos + 8, d, 28) == 28)
                data64 = (SInt64)le64(d + 8);
        } else if (!memcmp(c, "fmt ", 4)) {
            UInt8 f[40] = {0};
            read_at(af, pos + 8, f, n < 40 ? (UInt32)n : 40);
            tag = le16(f);
            ch = le16(f + 2);
            rate = le32(f + 4);
            align = le16(f + 12);
            bits = le16(f + 14);
            valid = bits;
            if (tag == 0xFFFE && n >= 40) {
                valid = le16(f + 18) ? le16(f + 18) : bits;
                mask = le32(f + 20);
                tag = le16(f + 24);
            }
            have_fmt = 1;
        } else if (!memcmp(c, "data", 4)) {
            af->data_offset = pos + 8;
            af->data_size_at = pos + 4;
            if (rf64 && n == 0xFFFFFFFF && data64 >= 0)
                n = (UInt64)data64;
            if ((SInt64)n > size - af->data_offset)
                n = (UInt64)(size - af->data_offset);
            af->data_bytes = (SInt64)n;
            if (have_fmt)
                break;
        }
        pos += 8 + n + (n & 1);
    }
    if (!have_fmt || !af->data_offset || !ch || !rate || !align)
        return kAudioFileInvalidFileError;
    AudioStreamBasicDescription *f = &af->format;
    f->mSampleRate = rate;
    f->mChannelsPerFrame = ch;
    f->mFramesPerPacket = 1;
    f->mBytesPerPacket = f->mBytesPerFrame = align;
    if (tag == 1 || tag == 3) {
        f->mFormatID = kAudioFormatLinearPCM;
        f->mBitsPerChannel = valid;
        f->mFormatFlags = tag == 3 ? kAudioFormatFlagIsFloat : bits > 8 ? kAudioFormatFlagIsSignedInteger : 0;
        if ((UInt32)bits * ch == (UInt32)align * 8 && valid == bits)
            f->mFormatFlags |= kAudioFormatFlagIsPacked;
        else
            f->mFormatFlags |= kAudioFormatFlagIsAlignedHigh;
    } else if (tag == 6 || tag == 7) {
        f->mFormatID = tag == 6 ? kAudioFormatALaw : kAudioFormatULaw;
        f->mBitsPerChannel = 8;
    } else
        return kAudioFileUnsupportedDataFormatError;
    af->packets = af->data_bytes / align;
    af->max_packet = align;
    if (mask) {
        af->layout_size = sizeof(AudioChannelLayout);
        af->layout = calloc(1, af->layout_size);
        if (af->layout) {
            af->layout->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelBitmap;
            af->layout->mChannelBitmap = mask;
        }
    }
    af->type = rf64 ? kAudioFileRF64Type : kAudioFileWAVEType;
    af->size_at = 4;
    return noErr;
}

/* ---- AIFF and AIFC --------------------------------------------------------------------------- */

static double extended80(const UInt8 *p)
{
    int e = be16(p) & 0x7fff;
    UInt64 m = be64(p + 2);
    if (!e && !m)
        return 0;
    double v = ldexp((double)m, e - 16383 - 63);
    return p[0] & 0x80 ? -v : v;
}

static void put_extended80(UInt8 *p, double v)
{
    memset(p, 0, 10);
    if (v <= 0)
        return;
    int e;
    double m = frexp(v, &e); /* v = m * 2^e, m in [0.5, 1) */
    put_be16(p, (UInt32)(e - 1 + 16383));
    put_be64(p + 2, (UInt64)ldexp(m, 64));
}

static OSStatus parse_aiff(AudioFileID af)
{
    UInt8 h[12];
    if (read_at(af, 0, h, 12) != 12)
        return kAudioFileInvalidFileError;
    int aifc = !memcmp(h + 8, "AIFC", 4);
    SInt64 size = file_size(af), pos = 12;
    UInt32 ch = 0, nframes = 0, bits = 0, comp = 'NONE';
    double rate = 0;
    int have_comm = 0;
    while (pos + 8 <= size) {
        UInt8 c[8];
        if (read_at(af, pos, c, 8) != 8)
            break;
        UInt32 n = be32(c + 4);
        if (!memcmp(c, "COMM", 4)) {
            UInt8 m[22] = {0};
            read_at(af, pos + 8, m, n < 22 ? n : 22);
            ch = be16(m);
            nframes = be32(m + 2);
            bits = be16(m + 6);
            rate = extended80(m + 8);
            if (aifc && n >= 22)
                comp = be32(m + 18);
            have_comm = 1;
        } else if (!memcmp(c, "SSND", 4)) {
            UInt8 s[8];
            if (read_at(af, pos + 8, s, 8) == 8) {
                af->data_offset = pos + 16 + be32(s);
                af->data_size_at = pos + 4;
                SInt64 d = (SInt64)n - 8 - be32(s);
                if (d > size - af->data_offset)
                    d = size - af->data_offset;
                af->data_bytes = d < 0 ? 0 : d;
            }
        }
        pos += 8 + (SInt64)n + (n & 1);
    }
    if (!have_comm || !af->data_offset || !ch || rate <= 0)
        return kAudioFileInvalidFileError;
    AudioStreamBasicDescription *f = &af->format;
    f->mSampleRate = rate;
    f->mChannelsPerFrame = ch;
    f->mFramesPerPacket = 1;
    f->mFormatID = kAudioFormatLinearPCM;
    UInt32 bytes = (bits + 7) / 8;
    switch (comp) {
    case 'NONE':
    case 'twos':
        f->mFormatFlags = kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger;
        break;
    case 'sowt': f->mFormatFlags = kAudioFormatFlagIsSignedInteger; break;
    case 'raw ': f->mFormatFlags = 0; bits = 8; bytes = 1; break;
    case 'in24': f->mFormatFlags = kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger; bits = 24; bytes = 3; break;
    case 'in32': f->mFormatFlags = kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger; bits = 32; bytes = 4; break;
    case 'fl32':
    case 'FL32': f->mFormatFlags = kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsFloat; bits = 32; bytes = 4; break;
    case 'fl64':
    case 'FL64': f->mFormatFlags = kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsFloat; bits = 64; bytes = 8; break;
    case 'ulaw':
    case 'ULAW':
    case 'alaw':
    case 'ALAW':
        f->mFormatID = comp == 'ulaw' || comp == 'ULAW' ? kAudioFormatULaw : kAudioFormatALaw;
        bits = 8;
        bytes = 1;
        break;
    case 'ima4':
        f->mFormatID = kAudioFormatAppleIMA4;
        f->mFramesPerPacket = 64;
        f->mBytesPerPacket = 34 * ch;
        af->packets = nframes;
        if (af->packets * f->mBytesPerPacket > af->data_bytes)
            af->packets = af->data_bytes / f->mBytesPerPacket;
        af->max_packet = f->mBytesPerPacket;
        af->type = kAudioFileAIFCType;
        return noErr;
    default: return kAudioFileUnsupportedDataFormatError;
    }
    if (is_lpcm(f))
        f->mFormatFlags |= kAudioFormatFlagIsPacked;
    f->mBitsPerChannel = bits;
    f->mBytesPerPacket = f->mBytesPerFrame = bytes * ch;
    af->packets = nframes;
    if (af->packets * f->mBytesPerPacket > af->data_bytes)
        af->packets = af->data_bytes / f->mBytesPerPacket;
    af->max_packet = f->mBytesPerPacket;
    af->type = aifc ? kAudioFileAIFCType : kAudioFileAIFFType;
    af->size_at = 4;
    return noErr;
}

/* ---- CAF ------------------------------------------------------------------------------------- */

static int caf_varint(const UInt8 **p, const UInt8 *end, UInt64 *out)
{
    UInt64 v = 0;
    for (int i = 0; i < 10; i++) {
        if (*p >= end)
            return -1;
        UInt8 b = *(*p)++;
        v = v << 7 | (b & 0x7f);
        if (!(b & 0x80)) {
            *out = v;
            return 0;
        }
    }
    return -1;
}

static OSStatus parse_caf(AudioFileID af)
{
    SInt64 size = file_size(af), pos = 8;
    int have_desc = 0;
    UInt8 *pakt = NULL;
    UInt64 pakt_size = 0;
    while (pos + 12 <= size) {
        UInt8 c[12];
        if (read_at(af, pos, c, 12) != 12)
            break;
        SInt64 n = (SInt64)be64(c + 4);
        SInt64 body = pos + 12;
        if (!memcmp(c, "desc", 4)) {
            UInt8 d[32];
            if (read_at(af, body, d, 32) != 32)
                return kAudioFileInvalidFileError;
            AudioStreamBasicDescription *f = &af->format;
            union {
                UInt64 i;
                double d;
            } r = {be64(d)};
            f->mSampleRate = r.d;
            f->mFormatID = be32(d + 8);
            f->mFormatFlags = be32(d + 12);
            f->mBytesPerPacket = be32(d + 16);
            f->mFramesPerPacket = be32(d + 20);
            f->mChannelsPerFrame = be32(d + 24);
            f->mBitsPerChannel = be32(d + 28);
            if (is_lpcm(f)) {
                UInt32 cf = f->mFormatFlags;
                f->mFormatFlags = kAudioFormatFlagIsPacked | (cf & 1 ? kAudioFormatFlagIsFloat
                                                                     : kAudioFormatFlagIsSignedInteger) |
                                  (cf & 2 ? 0 : kAudioFormatFlagIsBigEndian);
                f->mBytesPerFrame = f->mBytesPerPacket;
            }
            have_desc = 1;
        } else if (!memcmp(c, "data", 4)) {
            af->data_offset = body + 4;
            af->data_size_at = pos + 4;
            af->data_bytes = n < 0 ? size - af->data_offset : n - 4;
            if (af->data_bytes > size - af->data_offset)
                af->data_bytes = size - af->data_offset;
            if (n < 0)
                break; /* to the end of the file */
        } else if (!memcmp(c, "pakt", 4) && n >= 24 && n < (1 << 30)) {
            pakt = malloc((size_t)n);
            if (pakt && read_at(af, body, pakt, (UInt32)n) == (UInt32)n)
                pakt_size = (UInt64)n;
        } else if (!memcmp(c, "kuki", 4) && n > 0 && n < (1 << 24)) {
            free(af->cookie);
            af->cookie = malloc((size_t)n);
            if (af->cookie && read_at(af, body, af->cookie, (UInt32)n) == (UInt32)n)
                af->cookie_size = (UInt32)n;
        } else if (!memcmp(c, "chan", 4) && n >= 12 && n < 4096) {
            UInt8 l[4096];
            if (read_at(af, body, l, (UInt32)n) == (UInt32)n) {
                UInt32 k = be32(l + 8);
                if (12 + (UInt64)k * 20 <= (UInt64)n) {
                    af->layout_size = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) +
                                               (k ? k : 1) * sizeof(AudioChannelDescription));
                    af->layout = calloc(1, af->layout_size);
                    if (af->layout) {
                        af->layout->mChannelLayoutTag = be32(l);
                        af->layout->mChannelBitmap = be32(l + 4);
                        af->layout->mNumberChannelDescriptions = k;
                        for (UInt32 i = 0; i < k; i++) {
                            const UInt8 *e = l + 12 + i * 20;
                            AudioChannelDescription *cd = &af->layout->mChannelDescriptions[i];
                            cd->mChannelLabel = be32(e);
                            cd->mChannelFlags = be32(e + 4);
                            for (int j = 0; j < 3; j++) {
                                union {
                                    UInt32 i;
                                    float f;
                                } v = {be32(e + 8 + 4 * j)};
                                cd->mCoordinates[j] = v.f;
                            }
                        }
                    }
                }
            }
        }
        if (n < 0)
            break;
        pos = body + n;
    }
    if (!have_desc || !af->data_offset || af->format.mSampleRate <= 0) {
        free(pakt);
        return kAudioFileInvalidFileError;
    }
    AudioStreamBasicDescription *f = &af->format;
    /* AAC's cookie in a CAF file is an 'esds' box's body, with its version
     * and flags: programs get the ES descriptor, as from a converter */
    if (f->mFormatID == kAudioFormatMPEG4AAC && af->cookie_size > 5 && !be32(af->cookie) && af->cookie[4] == 0x03) {
        memmove(af->cookie, af->cookie + 4, af->cookie_size - 4);
        af->cookie_size -= 4;
    }
    if (pakt_size) {
        af->pti.mNumberValidFrames = (SInt64)be64(pakt + 8);
        af->pti.mPrimingFrames = (SInt32)be32(pakt + 16);
        af->pti.mRemainderFrames = (SInt32)be32(pakt + 20);
        af->has_pti = 1;
    }
    if (f->mBytesPerPacket) {
        af->packets = af->data_bytes / f->mBytesPerPacket;
        af->max_packet = f->mBytesPerPacket;
    } else if (pakt_size) {
        UInt64 count = be64(pakt);
        const UInt8 *p = pakt + 24, *end = pakt + pakt_size;
        SInt64 at = af->data_offset;
        for (UInt64 i = 0; i < count; i++) {
            UInt64 bytes = 0, frames = f->mFramesPerPacket;
            if (caf_varint(&p, end, &bytes) || (!f->mFramesPerPacket && caf_varint(&p, end, &frames)))
                break;
            if (at + (SInt64)bytes > af->data_offset + af->data_bytes)
                break;
            if (!f->mFramesPerPacket && !af->frames && !af->packets) {
                af->frames = malloc(sizeof *af->frames); /* grown with the table */
                af->table_cap = 0;
            }
            if (add_packet(af, at, (UInt32)bytes, (UInt32)frames))
                break;
            at += (SInt64)bytes;
        }
    }
    free(pakt);
    if (!f->mBytesPerPacket && !af->offsets && af->data_bytes)
        return kAudioFileInvalidFileError;
    af->type = kAudioFileCAFType;
    return noErr;
}

/* ---- MPEG audio ------------------------------------------------------------------------------ */

typedef struct mpa {
    int version; /* 1, 2 or 25 */
    int layer, rate, channels, size, frames;
} mpa;

static int mpa_header(const UInt8 *h, mpa *m)
{
    static const short br[2][3][15] = {
        {{0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448},
         {0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384},
         {0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320}},
        {{0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256},
         {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160},
         {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160}}};
    static const int rates[3] = {44100, 48000, 32000};
    if (h[0] != 0xFF || (h[1] & 0xE0) != 0xE0)
        return 0;
    int v = (h[1] >> 3) & 3, l = (h[1] >> 1) & 3, bi = h[2] >> 4, si = (h[2] >> 2) & 3, pad = (h[2] >> 1) & 1;
    if (v == 1 || !l || !bi || bi == 15 || si == 3)
        return 0;
    m->version = v == 3 ? 1 : v == 2 ? 2 : 25;
    m->layer = 4 - l;
    m->rate = rates[si] / (m->version == 1 ? 1 : m->version == 2 ? 2 : 4);
    m->channels = (h[3] >> 6) == 3 ? 1 : 2;
    int kbps = br[m->version == 1 ? 0 : 1][m->layer - 1][bi];
    if (m->layer == 1) {
        m->size = (12 * kbps * 1000 / m->rate + pad) * 4;
        m->frames = 384;
    } else {
        int k = m->layer == 3 && m->version != 1 ? 72 : 144;
        m->size = k * kbps * 1000 / m->rate + pad;
        m->frames = m->layer == 3 && m->version != 1 ? 576 : 1152;
    }
    return m->size > 4;
}

static SInt64 id3_skip(AudioFileID af)
{
    UInt8 h[10];
    SInt64 pos = 0;
    while (read_at(af, pos, h, 10) == 10 && !memcmp(h, "ID3", 3)) {
        SInt64 n = (h[6] & 0x7f) << 21 | (h[7] & 0x7f) << 14 | (h[8] & 0x7f) << 7 | (h[9] & 0x7f);
        pos += 10 + n + (h[5] & 0x10 ? 10 : 0);
    }
    return pos;
}

/* reads a file forward in a window, for the parsers that walk frames */
typedef struct window {
    AudioFileID af;
    SInt64 at, end;
    UInt8 *buf;
    UInt32 len, cap;
} window;

/* at least n bytes from pos in w->buf (fewer at the end): a pointer, or NULL */
static const UInt8 *window_get(window *w, SInt64 pos, UInt32 n)
{
    if (pos < w->at || pos + n > w->at + w->len) {
        if (pos >= w->end)
            return NULL;
        w->at = pos;
        SInt64 left = w->end - pos;
        w->len = read_at(w->af, pos, w->buf, left < w->cap ? (UInt32)left : w->cap);
    }
    if (pos + n > w->at + w->len)
        return NULL;
    return w->buf + (pos - w->at);
}

static OSStatus parse_mpeg(AudioFileID af)
{
    SInt64 size = file_size(af), pos = id3_skip(af);
    af->id3_size = pos;
    window w = {af, 0, size, malloc(1 << 20), 0, 1 << 20};
    if (!w.buf)
        return kAudio_MemFullError;
    /* ID3v1 at the end isn't audio */
    UInt8 tag[3];
    if (size >= 128 && read_at(af, size - 128, tag, 3) == 3 && !memcmp(tag, "TAG", 3))
        w.end = size - 128;
    /* the first frame: one whose next frame follows it */
    mpa m = {0}, first = {0};
    SInt64 limit = pos + 65536;
    for (; pos + 4 <= w.end && pos < limit; pos++) {
        const UInt8 *h = window_get(&w, pos, 4);
        if (!h)
            break;
        if (!mpa_header(h, &first))
            continue;
        const UInt8 *n = window_get(&w, pos + first.size, 4);
        if (pos + first.size >= w.end || (n && mpa_header(n, &m) && m.layer == first.layer && m.rate == first.rate))
            break;
    }
    if (!first.size || pos + 4 > w.end || pos >= limit) {
        free(w.buf);
        return kAudioFileInvalidFileError;
    }
    AudioStreamBasicDescription *f = &af->format;
    f->mSampleRate = first.rate;
    f->mFormatID = first.layer == 3 ? kAudioFormatMPEGLayer3 : first.layer == 2 ? kAudioFormatMPEGLayer2
                                                                                : kAudioFormatMPEGLayer1;
    f->mFramesPerPacket = first.frames;
    f->mChannelsPerFrame = first.channels;
    af->data_offset = pos;
    /* a Xing, Info or VBRI frame first: no sound, and the LAME tag's delay */
    const UInt8 *x = window_get(&w, pos, first.size < 200 ? (UInt32)first.size : 200);
    if (x && first.layer == 3) {
        int side = first.version == 1 ? (first.channels == 1 ? 17 : 32) : (first.channels == 1 ? 9 : 17);
        const UInt8 *t = x + 4 + side;
        UInt32 avail = (first.size < 200 ? (UInt32)first.size : 200);
        if (4 + side + 8 <= avail && (!memcmp(t, "Xing", 4) || !memcmp(t, "Info", 4))) {
            UInt32 flags = be32(t + 4), off = 8;
            off += (flags & 1 ? 4 : 0) + (flags & 2 ? 4 : 0) + (flags & 4 ? 100 : 0) + (flags & 8 ? 4 : 0);
            const UInt8 *lame = window_get(&w, pos + 4 + side + off, 24);
            if (lame && (!memcmp(lame, "LAME", 4) || !memcmp(lame, "Lavf", 4) || !memcmp(lame, "Lavc", 4))) {
                UInt32 dp = be24(lame + 21);
                af->pti.mPrimingFrames = (SInt32)((dp >> 12) + 529);
                SInt32 rem = (SInt32)(dp & 0xFFF) - 529;
                af->pti.mRemainderFrames = rem > 0 ? rem : 0;
                af->has_pti = 1;
            }
            pos += first.size;
        } else if (avail >= 4 + 32 + 4 && !memcmp(x + 36, "VBRI", 4))
            pos += first.size;
    }
    af->data_offset = pos;
    while (pos + 4 <= w.end) {
        const UInt8 *h = window_get(&w, pos, 4);
        if (!h || !mpa_header(h, &m) || m.layer != first.layer || m.rate != first.rate)
            break;
        if (pos + m.size > w.end)
            break;
        if (add_packet(af, pos, (UInt32)m.size, (UInt32)m.frames)) {
            free(w.buf);
            return kAudio_MemFullError;
        }
        pos += m.size;
    }
    free(w.buf);
    if (!af->packets)
        return kAudioFileInvalidFileError;
    af->data_bytes = pos - af->data_offset;
    if (af->has_pti) {
        SInt64 t = total_frames(af) - af->pti.mPrimingFrames - af->pti.mRemainderFrames;
        af->pti.mNumberValidFrames = t > 0 ? t : 0;
    }
    af->type = first.layer == 3 ? kAudioFileMP3Type : first.layer == 2 ? kAudioFileMP2Type : kAudioFileMP1Type;
    return noErr;
}

/* ---- AAC in ADTS ----------------------------------------------------------------------------- */

static OSStatus parse_adts(AudioFileID af)
{
    SInt64 size = file_size(af), pos = id3_skip(af);
    window w = {af, 0, size, malloc(1 << 20), 0, 1 << 20};
    if (!w.buf)
        return kAudio_MemFullError;
    int object = 0, rate_index = 0, chcfg = 0;
    while (pos + 7 <= size) {
        const UInt8 *h = window_get(&w, pos, 7);
        if (!h || h[0] != 0xFF || (h[1] & 0xF6) != 0xF0)
            break;
        UInt32 len = ((h[3] & 3) << 11) | (h[4] << 3) | (h[5] >> 5), hdr = h[1] & 1 ? 7 : 9;
        if (len <= hdr || pos + len > size)
            break;
        if (!af->packets) {
            object = (h[2] >> 6) + 1;
            rate_index = (h[2] >> 2) & 0xF;
            chcfg = ((h[2] & 1) << 2) | (h[3] >> 6);
            af->data_offset = pos;
        }
        if (add_packet(af, pos + hdr, len - hdr, 1024)) {
            free(w.buf);
            return kAudio_MemFullError;
        }
        pos += len;
    }
    free(w.buf);
    if (!af->packets || rate_index > 12)
        return kAudioFileInvalidFileError;
    af->data_bytes = pos - af->data_offset;
    AudioStreamBasicDescription *f = &af->format;
    f->mSampleRate = aac_rates[rate_index];
    f->mFormatID = kAudioFormatMPEG4AAC;
    f->mFormatFlags = (UInt32)object;
    f->mFramesPerPacket = 1024;
    f->mChannelsPerFrame = chcfg ? (chcfg == 7 ? 8 : (UInt32)chcfg) : 2;
    UInt8 asc[2] = {(UInt8)(object << 3 | rate_index >> 1), (UInt8)((rate_index & 1) << 7 | chcfg << 3)};
    af->cookie = malloc(64);
    if (af->cookie)
        af->cookie_size = make_esds(asc, 2, af->cookie);
    af->type = kAudioFileAAC_ADTSType;
    return noErr;
}

/* ---- FLAC ------------------------------------------------------------------------------------ */

static UInt8 crc8(const UInt8 *p, UInt32 n)
{
    UInt8 c = 0;
    for (UInt32 i = 0; i < n; i++) {
        c ^= p[i];
        for (int b = 0; b < 8; b++)
            c = c & 0x80 ? (UInt8)(c << 1 ^ 0x07) : (UInt8)(c << 1);
    }
    return c;
}

/* a FLAC frame header at h (at least 16 bytes): its block size, or 0 */
static UInt32 flac_frame(const UInt8 *h, UInt32 rate_code_ok)
{
    if (h[0] != 0xFF || (h[1] & 0xFE) != 0xF8)
        return 0;
    UInt32 bs = h[2] >> 4, rc = h[2] & 0xF, chan = h[3] >> 4, ss = (h[3] >> 1) & 7;
    if (!bs || rc == 15 || chan > 10 || ss == 3 || ss == 7 || (h[3] & 1))
        return 0;
    (void)rate_code_ok;
    UInt32 i = 4;
    /* the frame or sample number, UTF-8 style */
    UInt8 b = h[i++];
    int more = b < 0x80 ? 0 : b < 0xC0 ? -1 : b < 0xE0 ? 1 : b < 0xF0 ? 2 : b < 0xF8 ? 3 : b < 0xFC ? 4 : b < 0xFE ? 5 : b == 0xFE ? 6 : -1;
    if (more < 0)
        return 0;
    for (int k = 0; k < more; k++)
        if ((h[i++] & 0xC0) != 0x80)
            return 0;
    UInt32 size = bs == 1 ? 192 : bs <= 5 ? 576u << (bs - 2) : bs >= 8 ? 256u << (bs - 8) : 0;
    if (bs == 6)
        size = h[i++] + 1;
    else if (bs == 7) {
        size = be16(h + i) + 1;
        i += 2;
    }
    if (rc == 12)
        i++;
    else if (rc == 13 || rc == 14)
        i += 2;
    if (crc8(h, i) != h[i])
        return 0;
    return size;
}

static OSStatus parse_flac(AudioFileID af)
{
    SInt64 size = file_size(af), pos = id3_skip(af);
    UInt8 sig[4];
    if (read_at(af, pos, sig, 4) != 4 || memcmp(sig, "fLaC", 4))
        return kAudioFileInvalidFileError;
    SInt64 start = pos;
    pos += 4;
    UInt8 info[34];
    int have_info = 0;
    for (;;) {
        UInt8 b[4];
        if (read_at(af, pos, b, 4) != 4)
            return kAudioFileInvalidFileError;
        UInt32 n = be24(b + 1);
        if ((b[0] & 0x7f) == 0 && n == 34 && read_at(af, pos + 4, info, 34) == 34)
            have_info = 1;
        pos += 4 + n;
        if (b[0] & 0x80)
            break;
    }
    if (!have_info)
        return kAudioFileInvalidFileError;
    UInt32 min_block = be16(info), max_block = be16(info + 2);
    UInt32 rate = be24(info + 10) >> 4, channels = ((info[12] >> 1) & 7) + 1, bits = (((info[12] & 1) << 4) | (info[13] >> 4)) + 1;
    UInt64 total = ((UInt64)(info[13] & 0xF) << 32) | be32(info + 14);
    if (!rate)
        return kAudioFileInvalidFileError;
    AudioStreamBasicDescription *f = &af->format;
    f->mSampleRate = rate;
    f->mFormatID = kAudioFormatFLAC;
    f->mFormatFlags = bits <= 16 ? 1 : bits <= 20 ? 2 : bits <= 24 ? 3 : 4;
    f->mChannelsPerFrame = channels;
    f->mFramesPerPacket = min_block == max_block ? max_block : 0;
    /* the cookie: the stream's marker and its STREAMINFO */
    af->cookie = malloc(42);
    if (af->cookie) {
        memcpy(af->cookie, "fLaC", 4);
        af->cookie[4] = 0x80;
        af->cookie[5] = 0;
        af->cookie[6] = 0;
        af->cookie[7] = 34;
        memcpy(af->cookie + 8, info, 34);
        af->cookie_size = 42;
    }
    (void)start;
    /* the frames: each frame header found by its sync code and checksum */
    window w = {af, 0, size, malloc(1 << 20), 0, 1 << 20};
    if (!w.buf)
        return kAudio_MemFullError;
    SInt64 frame_at = -1;
    UInt32 frame_size = 0;
    if (!f->mFramesPerPacket)
        af->frames = malloc(sizeof *af->frames), af->table_cap = 0;
    af->data_offset = pos;
    UInt32 min_frame = be24(info + 4) ? be24(info + 4) : 10;
    for (SInt64 p = pos; p + 2 <= size; p++) {
        const UInt8 *h = window_get(&w, p, 16);
        if (!h) {
            h = window_get(&w, p, (UInt32)(size - p));
            if (!h)
                break;
            if (size - p < 16)
                break;
        }
        if (h[0] != 0xFF || (h[1] & 0xFE) != 0xF8)
            continue;
        if (frame_at >= 0 && (UInt32)(p - frame_at) < min_frame)
            continue;
        UInt32 bs = flac_frame(h, 1);
        if (!bs || bs > (max_block ? max_block : 65535))
            continue;
        if (frame_at >= 0 && add_packet(af, frame_at, (UInt32)(p - frame_at), frame_size))
            break;
        frame_at = p;
        frame_size = bs;
    }
    free(w.buf);
    if (frame_at >= 0)
        add_packet(af, frame_at, (UInt32)(size - frame_at), frame_size);
    if (!af->packets)
        return kAudioFileInvalidFileError;
    af->data_bytes = size - af->data_offset;
    if (total) {
        SInt64 all = total_frames(af);
        af->pti.mNumberValidFrames = (SInt64)total;
        af->pti.mRemainderFrames = all > (SInt64)total ? (SInt32)(all - (SInt64)total) : 0;
        af->has_pti = 1;
    }
    af->type = kAudioFileFLACType;
    return noErr;
}

/* ---- MPEG-4 audio ---------------------------------------------------------------------------- */

typedef struct box {
    const UInt8 *body;
    UInt64 size;
} box;

/* the first child box of this type within [p, end), or {NULL} */
static box find_box(const UInt8 *p, const UInt8 *end, const char *type)
{
    while (p + 8 <= end) {
        UInt64 n = be32(p), h = 8;
        if (n == 1 && p + 16 <= end) {
            n = be64(p + 8);
            h = 16;
        } else if (n == 0)
            n = (UInt64)(end - p);
        if (n < h || n > (UInt64)(end - p))
            break;
        if (!memcmp(p + 4, type, 4))
            return (box){p + h, n - h};
        p += n;
    }
    return (box){NULL, 0};
}

static box child(box b, const char *type) { return b.body ? find_box(b.body, b.body + b.size, type) : b; }

static OSStatus parse_mp4(AudioFileID af)
{
    SInt64 size = file_size(af), pos = 0;
    UInt8 *moov = NULL;
    UInt64 moov_size = 0;
    while (pos + 8 <= size) {
        UInt8 h[16];
        if (read_at(af, pos, h, 16) < 8)
            break;
        UInt64 n = be32(h), hdr = 8;
        if (n == 1) {
            n = be64(h + 8);
            hdr = 16;
        } else if (n == 0)
            n = (UInt64)(size - pos);
        if (n < hdr)
            break;
        if (!memcmp(h + 4, "moov", 4) && n - hdr < (64u << 20)) {
            moov_size = n - hdr;
            moov = malloc(moov_size);
            if (!moov || read_at(af, pos + (SInt64)hdr, moov, (UInt32)moov_size) != moov_size) {
                free(moov);
                return kAudioFileInvalidFileError;
            }
            break;
        }
        pos += (SInt64)n;
    }
    if (!moov)
        return kAudioFileInvalidFileError;
    OSStatus err = kAudioFileInvalidFileError;
    box root = {moov, moov_size};
    box mvhd = child(root, "mvhd");
    UInt32 movie_scale = mvhd.body && mvhd.size >= 24 ? be32(mvhd.body + (mvhd.body[0] == 1 ? 20 : 12)) : 0;
    /* the first sound track */
    const UInt8 *p = moov, *end = moov + moov_size;
    box trak = {NULL, 0};
    while ((trak = find_box(p, end, "trak")).body) {
        box hdlr = child(child(trak, "mdia"), "hdlr");
        if (hdlr.body && hdlr.size >= 12 && !memcmp(hdlr.body + 8, "soun", 4))
            break;
        p = trak.body + trak.size;
        trak.body = NULL;
    }
    if (!trak.body)
        goto out;
    box mdia = child(trak, "mdia"), mdhd = child(mdia, "mdhd");
    UInt32 media_scale = mdhd.body && mdhd.size >= 24 ? be32(mdhd.body + (mdhd.body[0] == 1 ? 20 : 12)) : 0;
    box stbl = child(child(mdia, "minf"), "stbl");
    box stsd = child(stbl, "stsd"), stsz = child(stbl, "stsz"), stsc = child(stbl, "stsc"),
        stco = child(stbl, "stco"), co64 = child(stbl, "co64"), stts = child(stbl, "stts");
    if (!stsd.body || stsd.size < 16 || !stsz.body || !stsc.body || (!stco.body && !co64.body))
        goto out;
    const UInt8 *entry = stsd.body + 8;
    UInt32 entry_size = be32(entry);
    if (entry_size < 36 || entry + entry_size > stsd.body + stsd.size)
        goto out;
    UInt32 kind = be32(entry + 4);
    UInt32 version = be16(entry + 16), channels = be16(entry + 24);
    double rate = be32(entry + 32) / 65536.0;
    UInt32 fields = version == 1 ? 28 + 16 : version == 2 ? 28 + 36 : 28;
    if (version == 2 && entry_size >= 64) {
        union {
            UInt64 i;
            double d;
        } r = {be64(entry + 8 + 28 + 4)};
        rate = r.d;
        channels = be32(entry + 8 + 28 + 12);
    }
    const UInt8 *kids = entry + 8 + fields, *kids_end = entry + entry_size;
    AudioStreamBasicDescription *f = &af->format;
    f->mChannelsPerFrame = channels;
    f->mSampleRate = rate > 0 ? rate : media_scale;
    if (kind == 'mp4a') {
        box esds = find_box(kids, kids_end, "esds");
        if (!esds.body) {
            box wave = find_box(kids, kids_end, "wave");
            esds = child(wave, "esds");
        }
        if (!esds.body || esds.size < 8)
            goto out;
        f->mFormatID = kAudioFormatMPEG4AAC;
        f->mFramesPerPacket = 1024;
        UInt32 asc_len = 0;
        const UInt8 *asc = esds_find_asc(esds.body + 4, (UInt32)esds.size - 4, &asc_len);
        /* an MPEG-1 audio stream in MPEG-4 */
        const UInt8 *dcd = esds.body + 4;
        for (UInt32 i = 0; i + 2 < esds.size - 4; i++)
            if (dcd[i] == 0x04 && i + 3 < esds.size - 4) {
                UInt32 j = i + 1;
                while (j < esds.size - 4 && (dcd[j] & 0x80))
                    j++;
                if (dcd[j + 1] == 0x6B || dcd[j + 1] == 0x69) {
                    f->mFormatID = kAudioFormatMPEGLayer3;
                    f->mFramesPerPacket = 1152;
                    asc = NULL;
                }
                break;
            }
        if (asc) {
            f->mFormatFlags = asc[0] >> 3;
            int ri = ((asc[0] & 7) << 1) | (asc[1] >> 7);
            if (ri < 13 && !rate)
                f->mSampleRate = aac_rates[ri];
            if (media_scale && media_scale != (UInt32)f->mSampleRate && ri < 13)
                f->mSampleRate = media_scale;
            af->cookie_size = (UInt32)esds.size - 4;
            af->cookie = malloc(af->cookie_size);
            if (af->cookie)
                memcpy(af->cookie, esds.body + 4, af->cookie_size);
        }
    } else if (kind == 'alac') {
        box conf = find_box(kids, kids_end, "alac");
        if (!conf.body || conf.size < 28)
            goto out;
        const UInt8 *c = conf.body + 4;
        f->mFormatID = kAudioFormatAppleLossless;
        f->mFramesPerPacket = be32(c);
        UInt32 depth = c[5];
        f->mFormatFlags = depth == 16 ? 1 : depth == 20 ? 2 : depth == 24 ? 3 : 4;
        f->mChannelsPerFrame = c[9];
        f->mSampleRate = be32(c + 20);
        af->cookie = malloc(24);
        if (af->cookie) {
            memcpy(af->cookie, c, 24);
            af->cookie_size = 24;
        }
    } else if (kind == '.mp3' || kind == 'mp3 ') {
        f->mFormatID = kAudioFormatMPEGLayer3;
        f->mFramesPerPacket = 1152;
    } else if (kind == 'ac-3' || kind == 'ec-3') {
        f->mFormatID = kind == 'ac-3' ? kAudioFormatAC3 : kAudioFormatEnhancedAC3;
        f->mFramesPerPacket = 1536;
    } else {
        err = kAudioFileUnsupportedDataFormatError;
        goto out;
    }
    /* frames per packet, from the time-to-sample table */
    if (stts.body && stts.size >= 16 && be32(stts.body + 4) >= 1) {
        UInt32 delta = be32(stts.body + 12);
        if (media_scale && f->mSampleRate > 0 && media_scale != (UInt32)f->mSampleRate)
            delta = (UInt32)llround(delta * f->mSampleRate / media_scale);
        if (delta)
            f->mFramesPerPacket = delta;
    }
    /* each packet's place: chunks, the packets in each, and their sizes */
    UInt32 fixed = be32(stsz.body + 4), count = be32(stsz.body + 8);
    if (!fixed && stsz.size < 12 + (UInt64)count * 4)
        goto out;
    UInt32 nchunks = co64.body ? be32(co64.body + 4) : be32(stco.body + 4);
    UInt32 nmap = be32(stsc.body + 4);
    if ((co64.body ? co64.size < 8 + (UInt64)nchunks * 8 : stco.size < 8 + (UInt64)nchunks * 4) ||
        stsc.size < 8 + (UInt64)nmap * 12 || !nmap)
        goto out;
    UInt32 sample = 0, m = 0;
    for (UInt32 c = 0; c < nchunks && sample < count; c++) {
        while (m + 1 < nmap && be32(stsc.body + 8 + (m + 1) * 12) <= c + 1)
            m++;
        UInt32 per = be32(stsc.body + 8 + m * 12 + 4);
        SInt64 at = co64.body ? (SInt64)be64(co64.body + 8 + (UInt64)c * 8) : be32(stco.body + 8 + (UInt64)c * 4);
        for (UInt32 k = 0; k < per && sample < count; k++, sample++) {
            UInt32 s = fixed ? fixed : be32(stsz.body + 12 + (UInt64)sample * 4);
            if (at + s > size)
                break;
            if (add_packet(af, at, s, f->mFramesPerPacket)) {
                err = kAudio_MemFullError;
                goto out;
            }
            at += s;
        }
    }
    if (!af->packets)
        goto out;
    af->data_offset = af->offsets[0];
    af->data_bytes = 0;
    for (SInt64 i = 0; i < af->packets; i++)
        af->data_bytes += af->sizes[i];
    /* the priming and the length: an edit list, or iTunes' iTunSMPB */
    box elst = child(child(trak, "edts"), "elst");
    if (elst.body && elst.size >= 8 && be32(elst.body + 4) >= 1) {
        int v1 = elst.body[0] == 1;
        UInt32 n = be32(elst.body + 4);
        const UInt8 *e = elst.body + 8;
        UInt32 step = v1 ? 20 : 12;
        for (UInt32 i = 0; i < n && e + step <= elst.body + elst.size; i++, e += step) {
            SInt64 dur = v1 ? (SInt64)be64(e) : be32(e), mt = v1 ? (SInt64)be64(e + 8) : (SInt32)be32(e + 4);
            if (mt < 0)
                continue; /* an empty edit */
            double to_frames = media_scale ? f->mSampleRate / media_scale : 1;
            af->pti.mPrimingFrames = (SInt32)llround(mt * to_frames);
            if (movie_scale && dur)
                af->pti.mNumberValidFrames = llround(dur * f->mSampleRate / movie_scale);
            af->has_pti = af->pti.mPrimingFrames > 0 || af->pti.mNumberValidFrames > 0;
            break;
        }
    }
    for (UInt64 i = 0; i + 8 < moov_size; i++)
        if (!memcmp(moov + i, "iTunSMPB", 8)) {
            box data = find_box(moov + i + 8, end, "data");
            if (data.body && data.size > 8 && data.size < 200) {
                char s[200];
                memcpy(s, data.body + 8, data.size - 8);
                s[data.size - 8] = 0;
                unsigned long long v[4] = {0};
                if (sscanf(s, " %llx %llx %llx %llx", &v[0], &v[1], &v[2], &v[3]) == 4) {
                    af->pti.mPrimingFrames = (SInt32)v[1];
                    af->pti.mRemainderFrames = (SInt32)v[2];
                    af->pti.mNumberValidFrames = (SInt64)v[3];
                    af->has_pti = 1;
                }
            }
            break;
        }
    if (af->has_pti) {
        SInt64 all = total_frames(af);
        if (!af->pti.mNumberValidFrames || af->pti.mNumberValidFrames > all - af->pti.mPrimingFrames)
            af->pti.mNumberValidFrames = all - af->pti.mPrimingFrames;
        if (!af->pti.mRemainderFrames)
            af->pti.mRemainderFrames = (SInt32)(all - af->pti.mPrimingFrames - af->pti.mNumberValidFrames);
    }
    af->type = kAudioFileM4AType;
    err = noErr;
out:
    free(moov);
    return err;
}

/* ---- opening --------------------------------------------------------------------------------- */

static AudioFileTypeID sniff(AudioFileID af, AudioFileTypeID hint)
{
    UInt8 h[16] = {0};
    UInt32 n = read_at(af, 0, h, 16);
    if (n >= 12 && (!memcmp(h, "RIFF", 4) || !memcmp(h, "RF64", 4) || !memcmp(h, "BW64", 4)) && !memcmp(h + 8, "WAVE", 4))
        return kAudioFileWAVEType;
    if (n >= 12 && !memcmp(h, "FORM", 4) && (!memcmp(h + 8, "AIFF", 4) || !memcmp(h + 8, "AIFC", 4)))
        return kAudioFileAIFFType;
    if (n >= 8 && !memcmp(h, "caff", 4))
        return kAudioFileCAFType;
    if (n >= 8 && (!memcmp(h + 4, "ftyp", 4) || !memcmp(h + 4, "moov", 4) || !memcmp(h + 4, "mdat", 4) ||
                   !memcmp(h + 4, "wide", 4) || !memcmp(h + 4, "free", 4)))
        return kAudioFileM4AType;
    SInt64 at = id3_skip(af);
    if (read_at(af, at, h, 4) == 4) {
        if (!memcmp(h, "fLaC", 4))
            return kAudioFileFLACType;
        if (h[0] == 0xFF && (h[1] & 0xF6) == 0xF0)
            return kAudioFileAAC_ADTSType;
    }
    if (hint == kAudioFileAAC_ADTSType)
        return hint;
    return kAudioFileMP3Type; /* MPEG audio is found by its frames */
}

static void af_free(AudioFileID af)
{
    if (!af)
        return;
    if (af->fd >= 0)
        close(af->fd);
    free(af->cookie);
    free(af->layout);
    free(af->offsets);
    free(af->sizes);
    free(af->frames);
    free(af);
}

static AudioFileID af_new(void)
{
    AudioFileID af = calloc(1, sizeof *af);
    if (af)
        af->fd = -1;
    return af;
}

static OSStatus af_parse(AudioFileID af, AudioFileTypeID hint)
{
    AudioFileTypeID t = sniff(af, hint);
    switch (t) {
    case kAudioFileWAVEType: return parse_wave(af);
    case kAudioFileAIFFType: return parse_aiff(af);
    case kAudioFileCAFType: return parse_caf(af);
    case kAudioFileM4AType: {
        OSStatus err = parse_mp4(af);
        if (!err && (hint == kAudioFileMPEG4Type || hint == kAudioFileM4BType))
            af->type = hint;
        return err;
    }
    case kAudioFileFLACType: return parse_flac(af);
    case kAudioFileAAC_ADTSType: return parse_adts(af);
    default: return parse_mpeg(af);
    }
}

static int url_path(CFURLRef url, char *path, size_t cap)
{
    return url && CFURLGetFileSystemRepresentation(url, true, (UInt8 *)path, (CFIndex)cap);
}

OSStatus AudioFileOpenURL(CFURLRef url, AudioFilePermissions perms, AudioFileTypeID hint, AudioFileID *out)
{
    if (!out)
        return kAudio_ParamError;
    *out = NULL;
    char path[4096];
    if (!url_path(url, path, sizeof path))
        return kAudioFileFileNotFoundError;
    AudioFileID af = af_new();
    if (!af)
        return kAudio_MemFullError;
    af->writable = (perms & kAudioFileWritePermission) != 0;
    af->fd = open(path, af->writable ? O_RDWR : O_RDONLY);
    if (af->fd < 0) {
        int e = errno;
        af_free(af);
        return e == ENOENT ? kAudioFileFileNotFoundError : kAudioFilePermissionsError;
    }
    OSStatus err = af_parse(af, hint);
    if (err) {
        af_free(af);
        return err;
    }
    af->end = file_size(af);
    *out = af;
    return noErr;
}

OSStatus AudioFileOpenWithCallbacks(void *client, AudioFile_ReadProc rd, AudioFile_WriteProc wr,
                                    AudioFile_GetSizeProc gs, AudioFile_SetSizeProc ss, AudioFileTypeID hint,
                                    AudioFileID *out)
{
    if (!out || !rd || !gs)
        return kAudio_ParamError;
    *out = NULL;
    AudioFileID af = af_new();
    if (!af)
        return kAudio_MemFullError;
    af->client = client;
    af->read_proc = rd;
    af->write_proc = wr;
    af->size_proc = gs;
    af->set_size_proc = ss;
    af->writable = wr != NULL;
    OSStatus err = af_parse(af, hint);
    if (err) {
        af_free(af);
        return err;
    }
    af->end = file_size(af);
    *out = af;
    return noErr;
}

/* ---- writing --------------------------------------------------------------------------------- */

static OSStatus check_writable(AudioFileTypeID type, const AudioStreamBasicDescription *f)
{
    if (!f || f->mSampleRate <= 0 || !f->mChannelsPerFrame)
        return kAudioFileUnsupportedDataFormatError;
    ca_pcm p;
    int lpcm = is_lpcm(f) && !ca_pcm_parse(f, &p) && !p.non_interleaved && !p.aligned_high;
    switch (type) {
    case kAudioFileWAVEType:
    case kAudioFileRF64Type:
        if (!lpcm || p.big_endian || (p.bits == 8 && p.is_signed) || (p.bits > 8 && !p.is_signed && !p.is_float))
            return kAudioFileUnsupportedDataFormatError;
        return noErr;
    case kAudioFileAIFFType:
        if (!lpcm || p.is_float || !p.big_endian || (!p.is_signed && p.bits > 8))
            return kAudioFileUnsupportedDataFormatError;
        return noErr;
    case kAudioFileAIFCType:
        if (!lpcm || (!p.is_float && !p.is_signed && p.bits > 8) || (p.is_float && !p.big_endian))
            return kAudioFileUnsupportedDataFormatError;
        return noErr;
    case kAudioFileCAFType:
        if (is_lpcm(f) && (!lpcm || (!p.is_float && !p.is_signed && p.bits > 8)))
            return kAudioFileUnsupportedDataFormatError;
        return noErr;
    case kAudioFileM4AType:
    case kAudioFileMPEG4Type:
    case kAudioFileM4BType:
        return f->mFormatID == kAudioFormatMPEG4AAC || f->mFormatID == kAudioFormatAppleLossless
                   ? noErr
                   : kAudioFileUnsupportedDataFormatError;
    default: return kAudioFileUnsupportedFileTypeError;
    }
}

/* the file's header, written when it is made and again when it is closed */
static int write_header(AudioFileID af)
{
    UInt8 h[128];
    memset(h, 0, sizeof h);
    AudioStreamBasicDescription *f = &af->format;
    switch (af->type) {
    case kAudioFileWAVEType: {
        int ext = f->mChannelsPerFrame > 2 || f->mBitsPerChannel > 16 || af->layout;
        UInt32 fmt = ext ? 40 : 16, len = 12 + 8 + fmt + 8;
        memcpy(h, "RIFF", 4);
        put_le32(h + 4, (UInt32)(len - 8 + af->data_bytes + (af->data_bytes & 1)));
        memcpy(h + 8, "WAVEfmt ", 8);
        put_le32(h + 16, fmt);
        UInt32 tag = f->mFormatFlags & kAudioFormatFlagIsFloat ? 3 : 1;
        put_le16(h + 20, ext ? 0xFFFE : tag);
        put_le16(h + 22, f->mChannelsPerFrame);
        put_le32(h + 24, (UInt32)f->mSampleRate);
        put_le32(h + 28, (UInt32)(f->mSampleRate * f->mBytesPerFrame));
        put_le16(h + 32, f->mBytesPerFrame);
        put_le16(h + 34, f->mBytesPerFrame / f->mChannelsPerFrame * 8);
        if (ext) {
            put_le16(h + 36, 22);
            put_le16(h + 38, f->mBitsPerChannel);
            UInt32 mask = 0;
            if (af->layout && af->layout->mChannelLayoutTag == kAudioChannelLayoutTag_UseChannelBitmap)
                mask = af->layout->mChannelBitmap;
            else if (f->mChannelsPerFrame <= 2)
                mask = f->mChannelsPerFrame == 1 ? 4 : 3;
            put_le32(h + 40, mask);
            put_le16(h + 44, tag);
            /* the rest of the KSDATAFORMAT_SUBTYPE GUID */
            static const UInt8 guid[14] = {0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71};
            memcpy(h + 46, guid, 14);
        }
        memcpy(h + 20 + fmt, "data", 4);
        put_le32(h + 24 + fmt, (UInt32)af->data_bytes);
        af->data_offset = len;
        return write_at(af, 0, h, len);
    }
    case kAudioFileAIFFType:
    case kAudioFileAIFCType: {
        int aifc = af->type == kAudioFileAIFCType;
        UInt32 comm = aifc ? 24 : 18, len = 12 + (aifc ? 12 : 0) + 8 + comm + 16;
        memcpy(h, "FORM", 4);
        put_be32(h + 4, (UInt32)(len - 8 + af->data_bytes + (af->data_bytes & 1)));
        memcpy(h + 8, aifc ? "AIFC" : "AIFF", 4);
        UInt8 *p = h + 12;
        if (aifc) {
            memcpy(p, "FVER", 4);
            put_be32(p + 4, 4);
            put_be32(p + 8, 0xA2805140);
            p += 12;
        }
        memcpy(p, "COMM", 4);
        put_be32(p + 4, comm);
        put_be16(p + 8, f->mChannelsPerFrame);
        put_be32(p + 10, (UInt32)af->packets);
        put_be16(p + 14, f->mBitsPerChannel);
        put_extended80(p + 16, f->mSampleRate);
        if (aifc) {
            UInt32 c = f->mFormatFlags & kAudioFormatFlagIsFloat ? (f->mBitsPerChannel == 64 ? 'fl64' : 'fl32')
                       : f->mFormatFlags & kAudioFormatFlagIsBigEndian ? 'NONE' : 'sowt';
            put_be32(p + 26, c);
            /* an empty name, padded */
        }
        af->frames_at = p - h + 10;
        p += 8 + comm;
        memcpy(p, "SSND", 4);
        put_be32(p + 4, (UInt32)(8 + af->data_bytes));
        af->data_offset = len;
        return write_at(af, 0, h, len);
    }
    case kAudioFileCAFType: {
        memcpy(h, "caff", 4);
        put_be16(h + 4, 1);
        memcpy(h + 8, "desc", 4);
        put_be64(h + 12, 32);
        union {
            double d;
            UInt64 i;
        } r = {f->mSampleRate};
        put_be64(h + 20, r.i);
        put_be32(h + 28, f->mFormatID);
        UInt32 flags = f->mFormatFlags;
        if (is_lpcm(f))
            flags = (f->mFormatFlags & kAudioFormatFlagIsFloat ? 1 : 0) |
                    (f->mFormatFlags & kAudioFormatFlagIsBigEndian ? 0 : 2);
        put_be32(h + 32, flags);
        put_be32(h + 36, f->mBytesPerPacket);
        put_be32(h + 40, f->mFramesPerPacket);
        put_be32(h + 44, f->mChannelsPerFrame);
        put_be32(h + 48, f->mBitsPerChannel);
        memcpy(h + 52, "data", 4);
        put_be64(h + 56, (UInt64)-1);
        /* the edit count */
        af->data_size_at = 56;
        af->data_offset = 68;
        return write_at(af, 0, h, 68);
    }
    default: { /* MPEG-4: ftyp, then mdat; the sample table comes when it's closed */
        static const UInt8 ftyp[] = {0, 0, 0, 28, 'f', 't', 'y', 'p', 'M', '4', 'A', ' ', 0, 0, 2, 0,
                                     'M', '4', 'A', ' ', 'm', 'p', '4', '2', 'i', 's', 'o', 'm'};
        memcpy(h, ftyp, sizeof ftyp);
        UInt8 *p = h + sizeof ftyp;
        put_be32(p, 1);
        memcpy(p + 4, "mdat", 4);
        put_be64(p + 8, 16);
        af->data_size_at = (SInt64)(sizeof ftyp + 8);
        af->data_offset = sizeof ftyp + 16;
        return write_at(af, 0, h, (UInt32)af->data_offset);
    }
    }
}

static OSStatus af_create(AudioFileID af, AudioFileTypeID type, const AudioStreamBasicDescription *f)
{
    OSStatus err = check_writable(type, f);
    if (err)
        return err;
    af->type = type;
    af->format = *f;
    if (is_lpcm(f)) {
        ca_pcm p;
        ca_pcm_parse(f, &p);
        af->format.mFramesPerPacket = 1;
        af->format.mBytesPerFrame = af->format.mBytesPerPacket = p.bytes_per_frame;
        af->format.mFormatFlags |= kAudioFormatFlagIsPacked;
        af->max_packet = p.bytes_per_frame;
    }
    if (type == kAudioFileAIFFType || type == kAudioFileAIFCType)
        af->format.mFormatFlags |= 0; /* as given: checked above */
    af->creating = af->writable = 1;
    if (af->type == kAudioFileRF64Type)
        af->type = kAudioFileWAVEType;
    if (write_header(af))
        return kAudioFilePermissionsError;
    af->end = af->data_offset;
    return noErr;
}

OSStatus AudioFileCreateWithURL(CFURLRef url, AudioFileTypeID type, const AudioStreamBasicDescription *f,
                                AudioFileFlags flags, AudioFileID *out)
{
    if (!out)
        return kAudio_ParamError;
    *out = NULL;
    OSStatus err = check_writable(type, f);
    if (err)
        return err;
    char path[4096];
    if (!url_path(url, path, sizeof path))
        return kAudioFileFileNotFoundError;
    AudioFileID af = af_new();
    if (!af)
        return kAudio_MemFullError;
    af->fd = open(path, O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (af->fd < 0) {
        af_free(af);
        return kAudioFilePermissionsError;
    }
    (void)flags;
    err = af_create(af, type, f);
    if (err) {
        af_free(af);
        unlink(path);
        return err;
    }
    *out = af;
    return noErr;
}

OSStatus AudioFileInitializeWithCallbacks(void *client, AudioFile_ReadProc rd, AudioFile_WriteProc wr,
                                          AudioFile_GetSizeProc gs, AudioFile_SetSizeProc ss, AudioFileTypeID type,
                                          const AudioStreamBasicDescription *f, AudioFileFlags flags,
                                          AudioFileID *out)
{
    if (!out || !wr)
        return kAudio_ParamError;
    *out = NULL;
    AudioFileID af = af_new();
    if (!af)
        return kAudio_MemFullError;
    af->client = client;
    af->read_proc = rd;
    af->write_proc = wr;
    af->size_proc = gs;
    af->set_size_proc = ss;
    if (ss)
        ss(client, 0);
    (void)flags;
    OSStatus err = af_create(af, type, f);
    if (err) {
        af_free(af);
        return err;
    }
    *out = af;
    return noErr;
}

/* MPEG-4's sample table, from the packets written */
typedef struct buf {
    UInt8 *p;
    size_t len, cap;
    int failed;
} buf;

static void put(buf *b, const void *d, size_t n)
{
    if (b->len + n > b->cap) {
        size_t cap = (b->len + n) * 2 + 256;
        UInt8 *p = realloc(b->p, cap);
        if (!p) {
            b->failed = 1;
            return;
        }
        b->p = p;
        b->cap = cap;
    }
    memcpy(b->p + b->len, d, n);
    b->len += n;
}
static void put32(buf *b, UInt32 v)
{
    UInt8 x[4];
    put_be32(x, v);
    put(b, x, 4);
}
static void put16(buf *b, UInt32 v)
{
    UInt8 x[2];
    put_be16(x, v);
    put(b, x, 2);
}
static size_t open_box(buf *b, const char *type)
{
    size_t at = b->len;
    put32(b, 0);
    put(b, type, 4);
    return at;
}
static void close_box(buf *b, size_t at)
{
    if (!b->failed)
        put_be32(b->p + at, (UInt32)(b->len - at));
}
static void full_box(buf *b, UInt32 version_flags) { put32(b, version_flags); }

static int write_mp4_tail(AudioFileID af)
{
    AudioStreamBasicDescription *f = &af->format;
    UInt32 rate = (UInt32)f->mSampleRate, fpp = f->mFramesPerPacket ? f->mFramesPerPacket : 1024;
    SInt64 all = total_frames(af);
    SInt64 valid = af->has_pti && af->pti.mNumberValidFrames ? af->pti.mNumberValidFrames
                                                              : all - (af->has_pti ? af->pti.mPrimingFrames : 0);
    buf b = {0};
    size_t moov = open_box(&b, "moov");
    size_t mvhd = open_box(&b, "mvhd");
    full_box(&b, 0);
    put32(&b, 0);
    put32(&b, 0);
    put32(&b, rate);
    put32(&b, (UInt32)valid);
    put32(&b, 0x00010000);
    put16(&b, 0x0100);
    put16(&b, 0);
    put32(&b, 0);
    put32(&b, 0);
    static const UInt32 matrix[9] = {0x00010000, 0, 0, 0, 0x00010000, 0, 0, 0, 0x40000000};
    for (int i = 0; i < 9; i++)
        put32(&b, matrix[i]);
    for (int i = 0; i < 6; i++)
        put32(&b, 0);
    put32(&b, 2);
    close_box(&b, mvhd);
    size_t trak = open_box(&b, "trak");
    size_t tkhd = open_box(&b, "tkhd");
    full_box(&b, 7);
    put32(&b, 0);
    put32(&b, 0);
    put32(&b, 1);
    put32(&b, 0);
    put32(&b, (UInt32)valid);
    put32(&b, 0);
    put32(&b, 0);
    put16(&b, 0);
    put16(&b, 0);
    put16(&b, 0x0100);
    put16(&b, 0);
    for (int i = 0; i < 9; i++)
        put32(&b, matrix[i]);
    put32(&b, 0);
    put32(&b, 0);
    close_box(&b, tkhd);
    if (af->has_pti && (af->pti.mPrimingFrames > 0 || valid != all)) {
        size_t edts = open_box(&b, "edts"), elst = open_box(&b, "elst");
        full_box(&b, 0);
        put32(&b, 1);
        put32(&b, (UInt32)valid);
        put32(&b, (UInt32)af->pti.mPrimingFrames);
        put32(&b, 0x00010000);
        close_box(&b, elst);
        close_box(&b, edts);
    }
    size_t mdia = open_box(&b, "mdia");
    size_t mdhd = open_box(&b, "mdhd");
    full_box(&b, 0);
    put32(&b, 0);
    put32(&b, 0);
    put32(&b, rate);
    put32(&b, (UInt32)all);
    put16(&b, 0x55C4); /* undetermined language */
    put16(&b, 0);
    close_box(&b, mdhd);
    size_t hdlr = open_box(&b, "hdlr");
    full_box(&b, 0);
    put32(&b, 0);
    put(&b, "soun", 4);
    put32(&b, 0);
    put32(&b, 0);
    put32(&b, 0);
    put(&b, "SoundHandler", 13);
    close_box(&b, hdlr);
    size_t minf = open_box(&b, "minf");
    size_t smhd = open_box(&b, "smhd");
    full_box(&b, 0);
    put32(&b, 0);
    close_box(&b, smhd);
    size_t dinf = open_box(&b, "dinf"), dref = open_box(&b, "dref");
    full_box(&b, 0);
    put32(&b, 1);
    size_t url = open_box(&b, "url ");
    full_box(&b, 1);
    close_box(&b, url);
    close_box(&b, dref);
    close_box(&b, dinf);
    size_t stbl = open_box(&b, "stbl");
    size_t stsd = open_box(&b, "stsd");
    full_box(&b, 0);
    put32(&b, 1);
    int alac = f->mFormatID == kAudioFormatAppleLossless;
    size_t entry = open_box(&b, alac ? "alac" : "mp4a");
    put32(&b, 0);
    put16(&b, 0);
    put16(&b, 1); /* data reference */
    put32(&b, 0);
    put32(&b, 0);
    put16(&b, f->mChannelsPerFrame);
    put16(&b, alac ? (f->mFormatFlags == 2 ? 20 : f->mFormatFlags == 3 ? 24 : f->mFormatFlags == 4 ? 32 : 16) : 16);
    put16(&b, 0);
    put16(&b, 0);
    put32(&b, rate < 65536 ? rate << 16 : 0);
    if (alac) {
        size_t conf = open_box(&b, "alac");
        full_box(&b, 0);
        if (af->cookie_size >= 24)
            put(&b, af->cookie_size == 24 ? af->cookie : af->cookie + af->cookie_size - 24, 24);
        else {
            UInt8 c[24] = {0};
            put_be32(c, fpp);
            c[5] = 16;
            c[9] = (UInt8)f->mChannelsPerFrame;
            put_be32(c + 20, rate);
            put(&b, c, 24);
        }
        close_box(&b, conf);
    } else {
        size_t esds = open_box(&b, "esds");
        full_box(&b, 0);
        UInt8 made[64];
        UInt32 asc_len = 0;
        const UInt8 *asc = af->cookie ? esds_find_asc(af->cookie, af->cookie_size, &asc_len) : NULL;
        if (!asc) {
            int ri = 4;
            for (int i = 0; i < 13; i++)
                if (aac_rates[i] == rate)
                    ri = i;
            static UInt8 a[2];
            UInt32 object = f->mFormatFlags ? f->mFormatFlags : 2;
            a[0] = (UInt8)(object << 3 | ri >> 1);
            a[1] = (UInt8)((ri & 1) << 7 | (f->mChannelsPerFrame > 7 ? 7 : f->mChannelsPerFrame) << 3);
            asc = a;
            asc_len = 2;
        }
        put(&b, made, make_esds(asc, asc_len, made));
        close_box(&b, esds);
    }
    close_box(&b, entry);
    close_box(&b, stsd);
    /* time to sample: runs of equal frame counts */
    size_t stts = open_box(&b, "stts");
    full_box(&b, 0);
    size_t count_at = b.len;
    put32(&b, 0);
    UInt32 runs = 0;
    for (SInt64 i = 0; i < af->packets;) {
        UInt32 n = packet_frames(af, i);
        SInt64 j = i;
        while (j < af->packets && packet_frames(af, j) == n)
            j++;
        put32(&b, (UInt32)(j - i));
        put32(&b, n);
        runs++;
        i = j;
    }
    if (!b.failed)
        put_be32(b.p + count_at, runs);
    close_box(&b, stts);
    /* one chunk holds every packet: they follow each other in mdat */
    size_t stsc = open_box(&b, "stsc");
    full_box(&b, 0);
    put32(&b, 1);
    put32(&b, 1);
    put32(&b, (UInt32)af->packets);
    put32(&b, 1);
    close_box(&b, stsc);
    size_t stsz = open_box(&b, "stsz");
    full_box(&b, 0);
    put32(&b, 0);
    put32(&b, (UInt32)af->packets);
    for (SInt64 i = 0; i < af->packets; i++)
        put32(&b, af->sizes[i]);
    close_box(&b, stsz);
    size_t stco = open_box(&b, "stco");
    full_box(&b, 0);
    put32(&b, 1);
    put32(&b, (UInt32)af->data_offset);
    close_box(&b, stco);
    close_box(&b, stbl);
    close_box(&b, minf);
    close_box(&b, mdia);
    close_box(&b, trak);
    close_box(&b, moov);
    int r = b.failed ? -1 : write_at(af, af->end, b.p, (UInt32)b.len);
    free(b.p);
    /* mdat's size, now known */
    UInt8 n[8];
    put_be64(n, (UInt64)(af->end - af->data_offset + 16));
    if (!r)
        r = write_at(af, af->data_size_at, n, 8);
    return r;
}

static int write_caf_tail(AudioFileID af)
{
    UInt8 n[8];
    put_be64(n, (UInt64)(af->end - af->data_offset + 4));
    if (write_at(af, af->data_size_at, n, 8))
        return -1;
    SInt64 at = af->end;
    if (af->cookie_size) {
        UInt8 h[16] = {0};
        UInt32 pre = af->format.mFormatID == kAudioFormatMPEG4AAC && af->cookie[0] == 0x03 ? 4 : 0;
        memcpy(h, "kuki", 4);
        put_be64(h + 4, af->cookie_size + pre);
        if (write_at(af, at, h, 12 + pre) || write_at(af, at + 12 + pre, af->cookie, af->cookie_size))
            return -1;
        at += 12 + pre + af->cookie_size;
    }
    if (af->layout && af->layout_size >= offsetof(AudioChannelLayout, mChannelDescriptions)) {
        UInt32 k = af->layout->mNumberChannelDescriptions, len = 12 + k * 20;
        UInt8 *c = calloc(1, 12 + len);
        if (c) {
            memcpy(c, "chan", 4);
            put_be64(c + 4, len);
            put_be32(c + 12, af->layout->mChannelLayoutTag);
            put_be32(c + 16, af->layout->mChannelBitmap);
            put_be32(c + 20, k);
            for (UInt32 i = 0; i < k; i++) {
                AudioChannelDescription *d = &af->layout->mChannelDescriptions[i];
                put_be32(c + 24 + i * 20, d->mChannelLabel);
                put_be32(c + 28 + i * 20, d->mChannelFlags);
                for (int j = 0; j < 3; j++) {
                    union {
                        float f;
                        UInt32 i;
                    } v = {d->mCoordinates[j]};
                    put_be32(c + 32 + i * 20 + 4 * j, v.i);
                }
            }
            int r = write_at(af, at, c, 12 + len);
            free(c);
            if (r)
                return -1;
            at += 12 + len;
        }
    }
    AudioStreamBasicDescription *f = &af->format;
    if (!f->mBytesPerPacket || !f->mFramesPerPacket || af->has_pti) {
        buf b = {0};
        put(&b, "pakt", 4);
        UInt8 z[8] = {0};
        put(&b, z, 8);
        UInt8 x[8];
        put_be64(x, f->mBytesPerPacket ? 0 : (UInt64)af->packets);
        put(&b, x, 8);
        SInt64 all = total_frames(af);
        SInt64 valid = af->has_pti && af->pti.mNumberValidFrames ? af->pti.mNumberValidFrames
                                                                  : all - (af->has_pti ? af->pti.mPrimingFrames : 0);
        put_be64(x, (UInt64)valid);
        put(&b, x, 8);
        put32(&b, af->has_pti ? (UInt32)af->pti.mPrimingFrames : 0);
        put32(&b, (UInt32)(all - valid - (af->has_pti ? af->pti.mPrimingFrames : 0)));
        for (SInt64 i = 0; !f->mBytesPerPacket && i < af->packets; i++) {
            UInt64 vals[2] = {af->sizes[i], packet_frames(af, i)};
            for (int k = 0; k < (f->mFramesPerPacket ? 1 : 2); k++) {
                UInt8 v[10];
                int len = 0;
                UInt64 val = vals[k];
                do {
                    v[len++] = val & 0x7f;
                    val >>= 7;
                } while (val);
                for (int j = len - 1; j >= 0; j--) {
                    UInt8 byte = v[j] | (j ? 0x80 : 0);
                    put(&b, &byte, 1);
                }
            }
        }
        if (!b.failed)
            put_be64(b.p + 4, b.len - 12);
        int r = b.failed ? -1 : write_at(af, at, b.p, (UInt32)b.len);
        free(b.p);
        if (r)
            return -1;
    }
    return 0;
}

static int finish(AudioFileID af)
{
    switch (af->type) {
    case kAudioFileWAVEType:
    case kAudioFileAIFFType:
    case kAudioFileAIFCType:
        af->data_bytes = af->end - af->data_offset;
        if (af->data_bytes & 1) {
            UInt8 pad = 0;
            write_at(af, af->end, &pad, 1);
        }
        return write_header(af);
    case kAudioFileCAFType: return write_caf_tail(af);
    default: return write_mp4_tail(af);
    }
}

OSStatus AudioFileClose(AudioFileID af)
{
    if (!af)
        return kAudio_ParamError;
    int err = 0;
    if (af->creating)
        err = finish(af);
    af_free(af);
    return err ? kAudioFileUnspecifiedError : noErr;
}

OSStatus AudioFileOptimize(AudioFileID af) { return af ? noErr : kAudio_ParamError; }

OSStatus AudioFileReadBytes(AudioFileID af, Boolean cache, SInt64 start, UInt32 *io, void *out)
{
    if (!af || !io || !out || start < 0)
        return kAudio_ParamError;
    SInt64 left = af->data_bytes - start;
    if (af->creating)
        left = af->end - af->data_offset - start;
    UInt32 want = *io;
    if (left <= 0) {
        *io = 0;
        return kAudioFileEndOfFileError;
    }
    if ((SInt64)want > left)
        want = (UInt32)left;
    *io = read_at(af, af->data_offset + start, out, want);
    return *io < want || want < *io ? kAudioFileEndOfFileError : noErr;
}

OSStatus AudioFileWriteBytes(AudioFileID af, Boolean cache, SInt64 start, UInt32 *io, const void *in)
{
    if (!af || !io || !in || start < 0)
        return kAudio_ParamError;
    if (!af->creating)
        return kAudioFilePermissionsError;
    if (write_at(af, af->data_offset + start, in, *io))
        return kAudioFilePermissionsError;
    if (af->data_offset + start + *io > af->end)
        af->end = af->data_offset + start + *io;
    if (af->format.mBytesPerPacket)
        af->packets = (af->end - af->data_offset) / af->format.mBytesPerPacket;
    return noErr;
}

static void packet_place(AudioFileID af, SInt64 p, SInt64 *offset, UInt32 *size)
{
    if (af->format.mBytesPerPacket) {
        *offset = af->data_offset + p * af->format.mBytesPerPacket;
        *size = af->format.mBytesPerPacket;
    } else {
        *offset = af->offsets[p];
        *size = af->sizes[p];
    }
}

static OSStatus read_packets(AudioFileID af, UInt32 *io_bytes, AudioStreamPacketDescription *descs, SInt64 start,
                             UInt32 *io_packets, void *out, int limit_bytes)
{
    if (!af || !io_packets || !out || start < 0)
        return kAudio_ParamError;
    UInt32 want = *io_packets, room = limit_bytes && io_bytes ? *io_bytes : 0xFFFFFFFF, used = 0, got = 0;
    *io_packets = 0;
    if (io_bytes)
        *io_bytes = 0;
    if (start >= af->packets)
        return limit_bytes ? kAudioFileEndOfFileError : noErr;
    if (!af->format.mBytesPerPacket && !descs)
        return kAudioFileInvalidPacketOffsetError;
    while (got < want && start + got < af->packets) {
        SInt64 off;
        UInt32 size;
        packet_place(af, start + got, &off, &size);
        if (used + size > room)
            break;
        /* the packets that follow it in the file, read at once */
        UInt32 run = 1, run_bytes = size;
        while (got + run < want && start + got + run < af->packets) {
            SInt64 o2;
            UInt32 s2;
            packet_place(af, start + got + run, &o2, &s2);
            if (o2 != off + run_bytes || used + run_bytes + s2 > room)
                break;
            run_bytes += s2;
            run++;
        }
        if (read_at(af, off, (UInt8 *)out + used, run_bytes) != run_bytes)
            break;
        for (UInt32 i = 0; i < run; i++) {
            SInt64 o;
            UInt32 s;
            packet_place(af, start + got + i, &o, &s);
            if (descs) {
                descs[got + i].mStartOffset = used + (o - off);
                descs[got + i].mDataByteSize = s;
                descs[got + i].mVariableFramesInPacket = af->frames ? af->frames[start + got + i] : 0;
            }
        }
        used += run_bytes;
        got += run;
    }
    *io_packets = got;
    if (io_bytes)
        *io_bytes = used;
    return noErr;
}

OSStatus AudioFileReadPacketData(AudioFileID af, Boolean cache, UInt32 *io_bytes, AudioStreamPacketDescription *descs,
                                 SInt64 start, UInt32 *io_packets, void *out)
{
    if (!io_bytes)
        return kAudio_ParamError;
    OSStatus err = read_packets(af, io_bytes, descs, start, io_packets, out, 1);
    return err == kAudioFileEndOfFileError ? noErr : err;
}

OSStatus AudioFileReadPackets(AudioFileID af, Boolean cache, UInt32 *out_bytes, AudioStreamPacketDescription *descs,
                              SInt64 start, UInt32 *io_packets, void *out)
{
    return read_packets(af, out_bytes, descs, start, io_packets, out, 0);
}

OSStatus AudioFileWritePackets(AudioFileID af, Boolean cache, UInt32 bytes, const AudioStreamPacketDescription *descs,
                               SInt64 start, UInt32 *io_packets, const void *in)
{
    if (!af || !io_packets || (!in && *io_packets))
        return kAudio_ParamError;
    if (!af->creating)
        return kAudioFilePermissionsError;
    AudioStreamBasicDescription *f = &af->format;
    UInt32 n = *io_packets;
    if (f->mBytesPerPacket) {
        if (start > af->packets)
            return kAudioFileInvalidPacketOffsetError;
        UInt32 len = n * f->mBytesPerPacket;
        if (len > bytes)
            len = bytes - bytes % f->mBytesPerPacket;
        SInt64 at = af->data_offset + start * f->mBytesPerPacket;
        if (write_at(af, at, in, len))
            return kAudioFilePermissionsError;
        if (at + len > af->end)
            af->end = at + len;
        af->packets = (af->end - af->data_offset) / f->mBytesPerPacket;
        *io_packets = len / f->mBytesPerPacket;
        return noErr;
    }
    if (!descs)
        return kAudioFileInvalidPacketOffsetError;
    if (start != af->packets)
        return kAudioFileInvalidPacketOffsetError;
    for (UInt32 i = 0; i < n; i++) {
        const AudioStreamPacketDescription *d = &descs[i];
        if (d->mStartOffset + d->mDataByteSize > bytes)
            return kAudioFileInvalidPacketOffsetError;
        if (write_at(af, af->end, (const UInt8 *)in + d->mStartOffset, d->mDataByteSize))
            return kAudioFilePermissionsError;
        UInt32 frames = d->mVariableFramesInPacket ? d->mVariableFramesInPacket : f->mFramesPerPacket;
        if (add_packet(af, af->end, d->mDataByteSize, frames))
            return kAudio_MemFullError;
        af->end += d->mDataByteSize;
    }
    af->data_bytes = af->end - af->data_offset;
    return noErr;
}

/* ---- user data: none kept ---- */

OSStatus AudioFileCountUserData(AudioFileID af, UInt32 id, UInt32 *n)
{
    if (!af || !n)
        return kAudio_ParamError;
    *n = 0;
    return noErr;
}
OSStatus AudioFileGetUserDataSize(AudioFileID af, UInt32 id, UInt32 index, UInt32 *size)
{
    return kAudioFileInvalidChunkError;
}
OSStatus AudioFileGetUserData(AudioFileID af, UInt32 id, UInt32 index, UInt32 *size, void *data)
{
    return kAudioFileInvalidChunkError;
}
OSStatus AudioFileSetUserData(AudioFileID af, UInt32 id, UInt32 index, UInt32 size, const void *data)
{
    return kAudioFileOperationNotSupportedError;
}
OSStatus AudioFileRemoveUserData(AudioFileID af, UInt32 id, UInt32 index) { return kAudioFileInvalidChunkError; }

/* ---- properties ------------------------------------------------------------------------------ */

static double duration(AudioFileID af)
{
    if (af->format.mSampleRate <= 0)
        return 0;
    SInt64 frames = af->has_pti && af->pti.mNumberValidFrames ? af->pti.mNumberValidFrames : total_frames(af);
    return frames / af->format.mSampleRate;
}

static UInt32 property_size(AudioFileID af, AudioFilePropertyID id, int *writable)
{
    *writable = 0;
    switch (id) {
    case kAudioFilePropertyFileFormat: return 4;
    case kAudioFilePropertyDataFormat: *writable = af->creating && !af->packets; return sizeof(AudioStreamBasicDescription);
    case kAudioFilePropertyFormatList: return sizeof(AudioFormatListItem);
    case kAudioFilePropertyIsOptimized: return 4;
    case kAudioFilePropertyMagicCookieData: *writable = af->creating; return af->cookie_size;
    case kAudioFilePropertyAudioDataByteCount:
    case kAudioFilePropertyAudioDataPacketCount:
    case kAudioFilePropertyDataOffset: return 8;
    case kAudioFilePropertyMaximumPacketSize:
    case kAudioFilePropertyPacketSizeUpperBound:
    case kAudioFilePropertyBitRate:
    case kAudioFilePropertySourceBitDepth:
    case kAudioFilePropertyDeferSizeUpdates:
    case kAudioFilePropertyAudioTrackCount:
    case kAudioFilePropertyRestrictsRandomAccess: return 4;
    case kAudioFilePropertyChannelLayout: *writable = af->creating; return af->layout_size;
    case kAudioFilePropertyPacketTableInfo: *writable = af->creating; return sizeof(AudioFilePacketTableInfo);
    case kAudioFilePropertyEstimatedDuration: return sizeof(Float64);
    case kAudioFilePropertyInfoDictionary: return sizeof(CFDictionaryRef);
    case kAudioFilePropertyPacketToFrame:
    case kAudioFilePropertyFrameToPacket: return sizeof(AudioFramePacketTranslation);
    case kAudioFilePropertyPacketToByte:
    case kAudioFilePropertyByteToPacket: return sizeof(AudioBytePacketTranslation);
    case kAudioFilePropertyPacketToRollDistance: return sizeof(AudioPacketRollDistanceTranslation);
    case kAudioFilePropertyPreviousIndependentPacket:
    case kAudioFilePropertyNextIndependentPacket: return sizeof(AudioIndependentPacketTranslation);
    case kAudioFilePropertyReserveDuration: *writable = af->creating; return sizeof(Float64);
    case kAudioFilePropertyChunkIDs: return 0;
    default: return 0xFFFFFFFF;
    }
}

OSStatus AudioFileGetPropertyInfo(AudioFileID af, AudioFilePropertyID id, UInt32 *size, UInt32 *writable)
{
    if (!af)
        return kAudio_ParamError;
    int w = 0;
    UInt32 n = property_size(af, id, &w);
    if (n == 0xFFFFFFFF)
        return kAudioFileUnsupportedPropertyError;
    if ((id == kAudioFilePropertyMagicCookieData || id == kAudioFilePropertyChannelLayout) && !n && !w)
        return kAudioFileUnsupportedPropertyError;
    if (size)
        *size = n;
    if (writable)
        *writable = (UInt32)w;
    return noErr;
}

#define OUT(type, value)                                                                                            \
    do {                                                                                                           \
        if (*io < sizeof(type))                                                                                    \
            return kAudioFileBadPropertySizeError;                                                                 \
        *(type *)data = (value);                                                                                   \
        *io = sizeof(type);                                                                                        \
        return noErr;                                                                                              \
    } while (0)

OSStatus AudioFileGetProperty(AudioFileID af, AudioFilePropertyID id, UInt32 *io, void *data)
{
    if (!af || !io || !data)
        return kAudio_ParamError;
    AudioStreamBasicDescription *f = &af->format;
    switch (id) {
    case kAudioFilePropertyFileFormat: OUT(UInt32, af->type);
    case kAudioFilePropertyDataFormat: OUT(AudioStreamBasicDescription, *f);
    case kAudioFilePropertyFormatList: {
        AudioFormatListItem item = {*f, af->layout ? af->layout->mChannelLayoutTag
                                                   : kAudioChannelLayoutTag_Unknown | f->mChannelsPerFrame};
        OUT(AudioFormatListItem, item);
    }
    case kAudioFilePropertyIsOptimized: OUT(UInt32, 1);
    case kAudioFilePropertyMagicCookieData:
        if (!af->cookie_size)
            return kAudioFileUnsupportedPropertyError;
        if (*io < af->cookie_size)
            return kAudioFileBadPropertySizeError;
        memcpy(data, af->cookie, af->cookie_size);
        *io = af->cookie_size;
        return noErr;
    case kAudioFilePropertyAudioDataByteCount:
        OUT(UInt64, (UInt64)(af->creating ? af->end - af->data_offset : af->data_bytes));
    case kAudioFilePropertyAudioDataPacketCount: OUT(UInt64, (UInt64)af->packets);
    case kAudioFilePropertyDataOffset: OUT(SInt64, af->data_offset);
    case kAudioFilePropertyMaximumPacketSize:
    case kAudioFilePropertyPacketSizeUpperBound: {
        UInt32 m = af->max_packet;
        if (!m)
            m = f->mBytesPerPacket ? f->mBytesPerPacket : f->mFormatID == kAudioFormatMPEG4AAC ? 1536 * f->mChannelsPerFrame : 8192;
        OUT(UInt32, m);
    }
    case kAudioFilePropertyBitRate: {
        double d = duration(af);
        UInt32 br = d > 0 ? (UInt32)llround((af->creating ? af->end - af->data_offset : af->data_bytes) * 8 / d) : 0;
        if (f->mBytesPerPacket && f->mFramesPerPacket)
            br = (UInt32)(f->mSampleRate * f->mBytesPerPacket * 8 / f->mFramesPerPacket);
        OUT(UInt32, br);
    }
    case kAudioFilePropertySourceBitDepth: {
        SInt32 bits = (SInt32)f->mBitsPerChannel;
        if (!bits && (f->mFormatID == kAudioFormatAppleLossless || f->mFormatID == kAudioFormatFLAC))
            bits = f->mFormatFlags == 2 ? 20 : f->mFormatFlags == 3 ? 24 : f->mFormatFlags == 4 ? 32 : 16;
        if (f->mFormatFlags & kAudioFormatFlagIsFloat && is_lpcm(f))
            bits = -bits;
        OUT(SInt32, bits);
    }
    case kAudioFilePropertyDeferSizeUpdates: OUT(UInt32, 0);
    case kAudioFilePropertyAudioTrackCount: OUT(UInt32, 1);
    case kAudioFilePropertyRestrictsRandomAccess: OUT(UInt32, 0);
    case kAudioFilePropertyChannelLayout:
        if (!af->layout)
            return kAudioFileUnsupportedPropertyError;
        if (*io < af->layout_size)
            return kAudioFileBadPropertySizeError;
        memcpy(data, af->layout, af->layout_size);
        *io = af->layout_size;
        return noErr;
    case kAudioFilePropertyPacketTableInfo: {
        AudioFilePacketTableInfo p = af->pti;
        if (!af->has_pti) {
            p.mNumberValidFrames = total_frames(af);
            p.mPrimingFrames = p.mRemainderFrames = 0;
        }
        OUT(AudioFilePacketTableInfo, p);
    }
    case kAudioFilePropertyEstimatedDuration: OUT(Float64, duration(af));
    case kAudioFilePropertyReserveDuration: OUT(Float64, 0);
    case kAudioFilePropertyInfoDictionary: {
        CFMutableDictionaryRef d = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                             &kCFTypeDictionaryValueCallBacks);
        char s[64];
        snprintf(s, sizeof s, "%.3f", duration(af));
        CFStringRef v = CFStringCreateWithCString(NULL, s, kCFStringEncodingUTF8);
        CFDictionarySetValue(d, CFSTR("approximate duration in seconds"), v);
        CFRelease(v);
        OUT(CFDictionaryRef, d);
    }
    case kAudioFilePropertyPacketToFrame: {
        if (*io < sizeof(AudioFramePacketTranslation))
            return kAudioFileBadPropertySizeError;
        AudioFramePacketTranslation *t = data;
        if (!af->frames)
            t->mFrame = t->mPacket * (f->mFramesPerPacket ? f->mFramesPerPacket : 1);
        else {
            SInt64 fr = 0;
            for (SInt64 i = 0; i < t->mPacket && i < af->packets; i++)
                fr += af->frames[i];
            t->mFrame = fr;
        }
        t->mFrameOffsetInPacket = 0;
        return noErr;
    }
    case kAudioFilePropertyFrameToPacket: {
        if (*io < sizeof(AudioFramePacketTranslation))
            return kAudioFileBadPropertySizeError;
        AudioFramePacketTranslation *t = data;
        if (!af->frames) {
            UInt32 fpp = f->mFramesPerPacket ? f->mFramesPerPacket : 1;
            t->mPacket = t->mFrame / fpp;
            t->mFrameOffsetInPacket = (UInt32)(t->mFrame % fpp);
        } else {
            SInt64 fr = 0, i = 0;
            while (i < af->packets && fr + af->frames[i] <= t->mFrame)
                fr += af->frames[i++];
            t->mPacket = i;
            t->mFrameOffsetInPacket = (UInt32)(t->mFrame - fr);
        }
        return noErr;
    }
    case kAudioFilePropertyPacketToByte: {
        if (*io < sizeof(AudioBytePacketTranslation))
            return kAudioFileBadPropertySizeError;
        AudioBytePacketTranslation *t = data;
        if (t->mPacket < 0 || (!f->mBytesPerPacket && t->mPacket >= af->packets))
            return kAudioFileInvalidPacketOffsetError;
        SInt64 o;
        UInt32 s;
        if (f->mBytesPerPacket || t->mPacket < af->packets) {
            packet_place(af, t->mPacket, &o, &s);
            t->mByte = o - af->data_offset;
        }
        t->mFlags = 0;
        return noErr;
    }
    case kAudioFilePropertyByteToPacket: {
        if (*io < sizeof(AudioBytePacketTranslation))
            return kAudioFileBadPropertySizeError;
        AudioBytePacketTranslation *t = data;
        if (f->mBytesPerPacket) {
            t->mPacket = t->mByte / f->mBytesPerPacket;
            t->mByteOffsetInPacket = (UInt32)(t->mByte % f->mBytesPerPacket);
            t->mFlags = 0;
            return noErr;
        }
        SInt64 lo = 0, hi = af->packets;
        while (lo + 1 < hi) {
            SInt64 mid = (lo + hi) / 2;
            if (af->offsets[mid] - af->data_offset <= t->mByte)
                lo = mid;
            else
                hi = mid;
        }
        t->mPacket = lo;
        t->mByteOffsetInPacket = af->packets ? (UInt32)(t->mByte - (af->offsets[lo] - af->data_offset)) : 0;
        t->mFlags = 0;
        return noErr;
    }
    case kAudioFilePropertyPacketToRollDistance: {
        if (*io < sizeof(AudioPacketRollDistanceTranslation))
            return kAudioFileBadPropertySizeError;
        ((AudioPacketRollDistanceTranslation *)data)->mRollDistance =
            f->mFormatID == kAudioFormatMPEGLayer3 ? 1 : 0;
        return noErr;
    }
    case kAudioFilePropertyPreviousIndependentPacket:
    case kAudioFilePropertyNextIndependentPacket: {
        if (*io < sizeof(AudioIndependentPacketTranslation))
            return kAudioFileBadPropertySizeError;
        AudioIndependentPacketTranslation *t = data;
        t->mIndependentlyDecodablePacket = t->mPacket + (id == kAudioFilePropertyNextIndependentPacket ? 1 : -1);
        return noErr;
    }
    case kAudioFilePropertyChunkIDs: *io = 0; return noErr;
    default: return kAudioFileUnsupportedPropertyError;
    }
}

OSStatus AudioFileSetProperty(AudioFileID af, AudioFilePropertyID id, UInt32 size, const void *data)
{
    if (!af || (!data && size))
        return kAudio_ParamError;
    switch (id) {
    case kAudioFilePropertyMagicCookieData: {
        if (!af->creating)
            return kAudioFilePermissionsError;
        UInt8 *c = size ? malloc(size) : NULL;
        if (size && !c)
            return kAudio_MemFullError;
        if (size)
            memcpy(c, data, size);
        free(af->cookie);
        af->cookie = c;
        af->cookie_size = size;
        return noErr;
    }
    case kAudioFilePropertyChannelLayout: {
        if (!af->creating)
            return kAudioFilePermissionsError;
        if (size < offsetof(AudioChannelLayout, mChannelDescriptions))
            return kAudioFileBadPropertySizeError;
        AudioChannelLayout *l = malloc(size);
        if (!l)
            return kAudio_MemFullError;
        memcpy(l, data, size);
        free(af->layout);
        af->layout = l;
        af->layout_size = size;
        if (af->type == kAudioFileWAVEType && !af->packets)
            write_header(af);
        return noErr;
    }
    case kAudioFilePropertyPacketTableInfo:
        if (!af->creating)
            return kAudioFilePermissionsError;
        if (size < sizeof(AudioFilePacketTableInfo))
            return kAudioFileBadPropertySizeError;
        af->pti = *(const AudioFilePacketTableInfo *)data;
        af->has_pti = 1;
        return noErr;
    case kAudioFilePropertyDataFormat:
        /* a format filled in before the first packet: an encoder's own */
        if (!af->creating || af->packets)
            return kAudioFilePermissionsError;
        if (size < sizeof(AudioStreamBasicDescription))
            return kAudioFileBadPropertySizeError;
        if (check_writable(af->type, data))
            return kAudioFileUnsupportedDataFormatError;
        af->format = *(const AudioStreamBasicDescription *)data;
        return write_header(af) ? kAudioFilePermissionsError : noErr;
    case kAudioFilePropertyDeferSizeUpdates:
    case kAudioFilePropertyReserveDuration:
    case kAudioFilePropertyUseAudioTrack: return noErr;
    default: return kAudioFileUnsupportedPropertyError;
    }
}

/* ---- what this Audio File Services reads and writes ---- */

static const AudioFileTypeID readable[] = {kAudioFileWAVEType, kAudioFileRF64Type, kAudioFileAIFFType,
                                           kAudioFileAIFCType, kAudioFileCAFType,  kAudioFileMP3Type,
                                           kAudioFileMP2Type,  kAudioFileMP1Type,  kAudioFileAAC_ADTSType,
                                           kAudioFileM4AType,  kAudioFileMPEG4Type, kAudioFileM4BType,
                                           kAudioFileFLACType};
static const AudioFileTypeID writable_types[] = {kAudioFileWAVEType, kAudioFileAIFFType, kAudioFileAIFCType,
                                                 kAudioFileCAFType,  kAudioFileM4AType,  kAudioFileMPEG4Type,
                                                 kAudioFileM4BType};

static const char *const *extensions_for(AudioFileTypeID t)
{
    static const char *const wav[] = {"wav", "wave", NULL}, *const aif[] = {"aif", "aiff", NULL},
                             *const aifc[] = {"aifc", "aif", NULL}, *const caf[] = {"caf", NULL},
                             *const mp3[] = {"mp3", NULL}, *const mp2[] = {"mp2", NULL}, *const mp1[] = {"mp1", NULL},
                             *const adts[] = {"aac", "adts", NULL}, *const m4a[] = {"m4a", "m4r", NULL},
                             *const mp4[] = {"mp4", NULL}, *const m4b[] = {"m4b", NULL}, *const flac[] = {"flac", NULL},
                             *const none[] = {NULL};
    switch (t) {
    case kAudioFileWAVEType:
    case kAudioFileRF64Type: return wav;
    case kAudioFileAIFFType: return aif;
    case kAudioFileAIFCType: return aifc;
    case kAudioFileCAFType: return caf;
    case kAudioFileMP3Type: return mp3;
    case kAudioFileMP2Type: return mp2;
    case kAudioFileMP1Type: return mp1;
    case kAudioFileAAC_ADTSType: return adts;
    case kAudioFileM4AType: return m4a;
    case kAudioFileMPEG4Type: return mp4;
    case kAudioFileM4BType: return m4b;
    case kAudioFileFLACType: return flac;
    default: return none;
    }
}

static CFArrayRef string_array(const char *const *list)
{
    CFMutableArrayRef a = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (; list && *list; list++) {
        CFStringRef s = CFStringCreateWithCString(NULL, *list, kCFStringEncodingUTF8);
        CFArrayAppendValue(a, s);
        CFRelease(s);
    }
    return a;
}

static OSStatus global_info(AudioFilePropertyID id, UInt32 spec_size, const void *spec, UInt32 *io, void *data)
{
    UInt32 need;
    switch (id) {
    case kAudioFileGlobalInfo_ReadableTypes:
        need = sizeof readable;
        if (data) {
            if (*io < need)
                return kAudioFileBadPropertySizeError;
            memcpy(data, readable, need);
        }
        *io = need;
        return noErr;
    case kAudioFileGlobalInfo_WritableTypes:
        need = sizeof writable_types;
        if (data) {
            if (*io < need)
                return kAudioFileBadPropertySizeError;
            memcpy(data, writable_types, need);
        }
        *io = need;
        return noErr;
    case kAudioFileGlobalInfo_ExtensionsForType:
    case kAudioFileGlobalInfo_FileTypeName:
    case kAudioFileGlobalInfo_AllExtensions:
        if (!data) {
            *io = sizeof(CFTypeRef);
            return noErr;
        }
        if (*io < sizeof(CFTypeRef))
            return kAudioFileBadPropertySizeError;
        if (id == kAudioFileGlobalInfo_AllExtensions) {
            static const char *const all[] = {"wav", "aif", "aiff", "aifc", "caf", "mp3", "mp2", "mp1",
                                              "aac", "m4a", "m4r",  "mp4",  "m4b", "flac", NULL};
            *(CFArrayRef *)data = string_array(all);
        } else {
            if (spec_size < 4 || !spec)
                return kAudio_ParamError;
            AudioFileTypeID t = *(const AudioFileTypeID *)spec;
            if (id == kAudioFileGlobalInfo_ExtensionsForType)
                *(CFArrayRef *)data = string_array(extensions_for(t));
            else {
                const char *name = t == kAudioFileWAVEType ? "WAVE" : t == kAudioFileAIFFType ? "AIFF"
                                   : t == kAudioFileAIFCType ? "AIFC" : t == kAudioFileCAFType ? "CAF"
                                   : t == kAudioFileMP3Type ? "MPEG Layer 3" : t == kAudioFileAAC_ADTSType ? "AAC ADTS"
                                   : t == kAudioFileM4AType ? "Apple MPEG-4 Audio" : t == kAudioFileMPEG4Type ? "MPEG-4 Audio"
                                   : t == kAudioFileFLACType ? "FLAC" : NULL;
                if (!name)
                    return kAudioFileUnsupportedFileTypeError;
                *(CFStringRef *)data = CFStringCreateWithCString(NULL, name, kCFStringEncodingUTF8);
            }
        }
        *io = sizeof(CFTypeRef);
        return noErr;
    case kAudioFileGlobalInfo_TypesForExtension: {
        if (spec_size < sizeof(CFStringRef) || !spec)
            return kAudio_ParamError;
        char ext[16] = {0};
        CFStringGetCString(*(const CFStringRef *)spec, ext, sizeof ext, kCFStringEncodingUTF8);
        for (char *c = ext; *c; c++)
            if (*c >= 'A' && *c <= 'Z')
                *c += 32;
        AudioFileTypeID found[4];
        UInt32 n = 0;
        for (size_t i = 0; i < sizeof readable / sizeof *readable && n < 4; i++)
            for (const char *const *e = extensions_for(readable[i]); *e; e++)
                if (!strcmp(*e, ext)) {
                    found[n++] = readable[i];
                    break;
                }
        need = n * 4;
        if (data) {
            if (*io < need)
                return kAudioFileBadPropertySizeError;
            memcpy(data, found, need);
        }
        *io = need;
        return noErr;
    }
    case kAudioFileGlobalInfo_AvailableFormatIDs: {
        if (spec_size < 4 || !spec)
            return kAudio_ParamError;
        AudioFileTypeID t = *(const AudioFileTypeID *)spec;
        UInt32 ids[2] = {kAudioFormatLinearPCM, 0}, n = 1;
        if (t == kAudioFileCAFType || t == kAudioFileM4AType || t == kAudioFileMPEG4Type || t == kAudioFileM4BType) {
            if (t != kAudioFileCAFType)
                n = 0;
            ids[n++] = kAudioFormatMPEG4AAC;
            ids[n++ % 2] = kAudioFormatAppleLossless;
        } else if (t != kAudioFileWAVEType && t != kAudioFileAIFFType && t != kAudioFileAIFCType)
            return kAudioFileUnsupportedFileTypeError;
        need = n * 4;
        if (data) {
            if (*io < need)
                return kAudioFileBadPropertySizeError;
            memcpy(data, ids, need);
        }
        *io = need;
        return noErr;
    }
    default: return kAudioFileUnsupportedPropertyError;
    }
}

OSStatus AudioFileGetGlobalInfoSize(AudioFilePropertyID id, UInt32 spec_size, void *spec, UInt32 *size)
{
    if (!size)
        return kAudio_ParamError;
    *size = 0;
    return global_info(id, spec_size, spec, size, NULL);
}

OSStatus AudioFileGetGlobalInfo(AudioFilePropertyID id, UInt32 spec_size, void *spec, UInt32 *io, void *data)
{
    if (!io || !data)
        return kAudio_ParamError;
    return global_info(id, spec_size, spec, io, data);
}
