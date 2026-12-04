/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Extended Audio File Services (freemac 1.317): an audio file read
 * and written as linear PCM in the program's own format, as Apple's public
 * documentation describes ExtendedAudioFile.h. The file's packets come from
 * Audio File Services (CAAudioFile.m) and pass through an audio converter
 * (CAConverter.m), which decodes or encodes them; the priming frames an
 * encoder adds are hidden, and a seek decodes a packet or two before the
 * frame asked for, so the sound picks up where it should. */
#import "CAInternal.h"
#import <AudioToolbox/ExtendedAudioFile.h>
#include <stdlib.h>
#include <string.h>

/* what the converter's input says when a write has given all it has */
#define EXT_MORE 0x6d6f7265

struct OpaqueExtAudioFile {
    AudioFileID file;
    int owns_file, writing;
    AudioStreamBasicDescription file_fmt, client_fmt;
    int client_set;
    AudioChannelLayout *client_layout;
    UInt32 client_layout_size, io_size;
    AudioConverterRef conv;
    int encoding, decoding;
    double ratio; /* client frames for each file frame */
    /* reading */
    SInt64 next_packet, packets, pos, length, discard;
    UInt32 priming;
    int eof;
    UInt8 *pbuf;
    UInt32 pbuf_cap, max_packet;
    AudioStreamPacketDescription descs[16];
    /* writing */
    const AudioBufferList *in_list;
    UInt32 in_frames, in_given;
    int in_end;
    SInt64 written_packets, frames_in;
    AudioFilePacketTableInfo pti;
    int pti_set;
};

static int lpcm(const AudioStreamBasicDescription *f) { return f->mFormatID == kAudioFormatLinearPCM; }

static UInt32 buffers_of(const AudioStreamBasicDescription *f)
{
    return f->mFormatFlags & kAudioFormatFlagIsNonInterleaved ? f->mChannelsPerFrame : 1;
}

static SInt64 file_frame_of_packet(ExtAudioFileRef x, SInt64 p)
{
    AudioFramePacketTranslation t = {0, p, 0};
    UInt32 size = sizeof t;
    if (AudioFileGetProperty(x->file, kAudioFilePropertyPacketToFrame, &size, &t))
        return p * (x->file_fmt.mFramesPerPacket ? x->file_fmt.mFramesPerPacket : 1);
    return t.mFrame;
}

/* the file's packets, for the converter */
static OSStatus feed(AudioConverterRef c, UInt32 *n, AudioBufferList *io, AudioStreamPacketDescription **d,
                     void *user)
{
    ExtAudioFileRef x = user;
    UInt32 want = *n;
    *n = 0;
    if (x->next_packet >= x->packets)
        return noErr;
    if (lpcm(&x->file_fmt)) {
        UInt32 bpf = x->file_fmt.mBytesPerPacket;
        if (!want || want > 4096)
            want = 4096;
        if (x->next_packet + want > x->packets)
            want = (UInt32)(x->packets - x->next_packet);
        UInt32 bytes = want * bpf;
        if (bytes > x->pbuf_cap) {
            UInt8 *p = realloc(x->pbuf, bytes);
            if (!p)
                return kAudio_MemFullError;
            x->pbuf = p;
            x->pbuf_cap = bytes;
        }
        OSStatus err = AudioFileReadPackets(x->file, false, &bytes, NULL, x->next_packet, &want, x->pbuf);
        if (err && err != kAudioFileEndOfFileError)
            return err;
        io->mNumberBuffers = 1;
        io->mBuffers[0].mNumberChannels = x->file_fmt.mChannelsPerFrame;
        io->mBuffers[0].mData = x->pbuf;
        io->mBuffers[0].mDataByteSize = want * bpf;
        x->next_packet += want;
        *n = want;
        if (d)
            *d = NULL;
        return noErr;
    }
    if (!want || want > 16)
        want = 16;
    UInt32 cap = want * x->max_packet;
    if (cap > x->pbuf_cap) {
        UInt8 *p = realloc(x->pbuf, cap);
        if (!p)
            return kAudio_MemFullError;
        x->pbuf = p;
        x->pbuf_cap = cap;
    }
    UInt32 bytes = cap;
    OSStatus err = AudioFileReadPacketData(x->file, false, &bytes, x->descs, x->next_packet, &want, x->pbuf);
    if (err)
        return err;
    io->mNumberBuffers = 1;
    io->mBuffers[0].mNumberChannels = x->file_fmt.mChannelsPerFrame;
    io->mBuffers[0].mData = x->pbuf;
    io->mBuffers[0].mDataByteSize = bytes;
    if (d)
        *d = x->descs;
    x->next_packet += want;
    *n = want;
    return noErr;
}

/* the program's frames, for the converter when writing: given once, then
 * EXT_MORE until the next write; at the end, nothing */
static OSStatus wfeed(AudioConverterRef c, UInt32 *n, AudioBufferList *io, AudioStreamPacketDescription **d,
                      void *user)
{
    ExtAudioFileRef x = user;
    UInt32 want = *n;
    *n = 0;
    if (d)
        *d = NULL;
    if (x->in_end)
        return noErr;
    if (!x->in_list || x->in_given >= x->in_frames)
        return EXT_MORE;
    UInt32 left = x->in_frames - x->in_given;
    if (!want || want > left)
        want = left;
    UInt32 nb = buffers_of(&x->client_fmt), bpf = x->client_fmt.mBytesPerFrame;
    io->mNumberBuffers = nb;
    for (UInt32 b = 0; b < nb && b < x->in_list->mNumberBuffers; b++) {
        io->mBuffers[b].mNumberChannels = x->in_list->mBuffers[b].mNumberChannels;
        io->mBuffers[b].mData = (UInt8 *)x->in_list->mBuffers[b].mData + (size_t)x->in_given * bpf;
        io->mBuffers[b].mDataByteSize = want * bpf;
    }
    x->in_given += want;
    *n = want;
    return noErr;
}

static OSStatus make_converter(ExtAudioFileRef x)
{
    if (x->conv) {
        AudioConverterDispose(x->conv);
        x->conv = NULL;
    }
    OSStatus err = x->writing ? AudioConverterNew(&x->client_fmt, &x->file_fmt, &x->conv)
                              : AudioConverterNew(&x->file_fmt, &x->client_fmt, &x->conv);
    if (err)
        return err == kAudioConverterErr_FormatNotSupported ? kExtAudioFileError_InvalidDataFormat : err;
    x->encoding = x->writing && !lpcm(&x->file_fmt);
    x->decoding = !x->writing && !lpcm(&x->file_fmt);
    x->ratio = x->file_fmt.mSampleRate > 0 ? x->client_fmt.mSampleRate / x->file_fmt.mSampleRate : 1;
    if (x->decoding) {
        UInt32 size = 0, w = 0;
        if (!AudioFileGetPropertyInfo(x->file, kAudioFilePropertyMagicCookieData, &size, &w) && size) {
            void *cookie = malloc(size);
            if (cookie && !AudioFileGetProperty(x->file, kAudioFilePropertyMagicCookieData, &size, cookie))
                AudioConverterSetProperty(x->conv, kAudioConverterDecompressionMagicCookie, size, cookie);
            free(cookie);
        }
    }
    if (x->encoding) {
        /* the encoder fills in the format: the file takes it before any packet */
        AudioStreamBasicDescription out;
        UInt32 size = sizeof out;
        if (!AudioConverterGetProperty(x->conv, kAudioConverterCurrentOutputStreamDescription, &size, &out)) {
            if (!AudioFileSetProperty(x->file, kAudioFilePropertyDataFormat, sizeof out, &out))
                x->file_fmt = out;
        }
    }
    return noErr;
}

/* the file's length and priming, for reading */
static void read_lengths(ExtAudioFileRef x)
{
    UInt64 count = 0;
    UInt32 size = sizeof count;
    AudioFileGetProperty(x->file, kAudioFilePropertyAudioDataPacketCount, &size, &count);
    x->packets = (SInt64)count;
    AudioFilePacketTableInfo p = {0, 0, 0};
    size = sizeof p;
    AudioFileGetProperty(x->file, kAudioFilePropertyPacketTableInfo, &size, &p);
    x->priming = p.mPrimingFrames > 0 ? (UInt32)p.mPrimingFrames : 0;
    x->length = p.mNumberValidFrames;
    UInt32 m = 0;
    size = sizeof m;
    AudioFileGetProperty(x->file, kAudioFilePropertyPacketSizeUpperBound, &size, &m);
    x->max_packet = m ? m : 8192;
}

static SInt64 client_length(ExtAudioFileRef x) { return (SInt64)(x->length * x->ratio + 0.5); }

/* reading from a frame of the client's: the packet to start at, and the
 * frames to throw away */
static OSStatus seek_to(ExtAudioFileRef x, SInt64 frame)
{
    if (frame < 0)
        return kExtAudioFileError_InvalidSeek;
    SInt64 file_frame = (SInt64)(frame / x->ratio + 0.5);
    if (lpcm(&x->file_fmt)) {
        x->next_packet = file_frame;
        x->discard = 0;
    } else {
        SInt64 target = file_frame + x->priming;
        AudioFramePacketTranslation t = {target, 0, 0};
        UInt32 size = sizeof t;
        AudioFileGetProperty(x->file, kAudioFilePropertyFrameToPacket, &size, &t);
        UInt32 id = x->file_fmt.mFormatID;
        SInt64 roll = id == kAudioFormatMPEG4AAC || id == kAudioFormatMPEGLayer3 || id == kAudioFormatMPEGLayer2 ||
                              id == kAudioFormatMPEGLayer1 || id == kAudioFormatAC3 || id == kAudioFormatEnhancedAC3
                          ? 2
                          : 0;
        SInt64 start = t.mPacket - roll;
        if (start < 0)
            start = 0;
        x->next_packet = start;
        x->discard = (SInt64)((target - file_frame_of_packet(x, start)) * x->ratio + 0.5);
    }
    if (x->conv)
        AudioConverterReset(x->conv);
    x->pos = frame;
    x->eof = 0;
    return noErr;
}

static ExtAudioFileRef ext_new(AudioFileID f, int owns, int writing)
{
    ExtAudioFileRef x = calloc(1, sizeof *x);
    if (!x)
        return NULL;
    x->file = f;
    x->owns_file = owns;
    x->writing = writing;
    x->ratio = 1;
    x->io_size = 32768;
    UInt32 size = sizeof x->file_fmt;
    AudioFileGetProperty(f, kAudioFilePropertyDataFormat, &size, &x->file_fmt);
    if (lpcm(&x->file_fmt)) {
        x->client_fmt = x->file_fmt;
        x->client_set = 1;
    }
    return x;
}

static OSStatus ext_start(ExtAudioFileRef x)
{
    if (!x->writing) {
        read_lengths(x);
        if (x->client_set) {
            OSStatus err = make_converter(x);
            if (err)
                return err;
        }
        return seek_to(x, 0);
    }
    if (x->client_set)
        return make_converter(x);
    return noErr;
}

OSStatus ExtAudioFileWrapAudioFileID(AudioFileID f, Boolean writing, ExtAudioFileRef *out)
{
    if (!f || !out)
        return kAudio_ParamError;
    *out = NULL;
    ExtAudioFileRef x = ext_new(f, 0, writing != 0);
    if (!x)
        return kAudio_MemFullError;
    OSStatus err = ext_start(x);
    if (err) {
        ExtAudioFileDispose(x);
        return err;
    }
    *out = x;
    return noErr;
}

OSStatus ExtAudioFileOpenURL(CFURLRef url, ExtAudioFileRef *out)
{
    if (!out)
        return kAudio_ParamError;
    *out = NULL;
    AudioFileID f = NULL;
    OSStatus err = AudioFileOpenURL(url, kAudioFileReadPermission, 0, &f);
    if (err)
        return err;
    ExtAudioFileRef x = ext_new(f, 1, 0);
    if (!x) {
        AudioFileClose(f);
        return kAudio_MemFullError;
    }
    err = ext_start(x);
    if (err) {
        ExtAudioFileDispose(x);
        return err;
    }
    *out = x;
    return noErr;
}

OSStatus ExtAudioFileCreateWithURL(CFURLRef url, AudioFileTypeID type, const AudioStreamBasicDescription *fmt,
                                   const AudioChannelLayout *layout, UInt32 flags, ExtAudioFileRef *out)
{
    if (!out || !fmt)
        return kAudio_ParamError;
    *out = NULL;
    AudioFileID f = NULL;
    OSStatus err = AudioFileCreateWithURL(url, type, fmt, flags, &f);
    if (err)
        return err;
    if (layout) {
        UInt32 size = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) +
                               layout->mNumberChannelDescriptions * sizeof(AudioChannelDescription));
        AudioFileSetProperty(f, kAudioFilePropertyChannelLayout, size, layout);
    }
    ExtAudioFileRef x = ext_new(f, 1, 1);
    if (!x) {
        AudioFileClose(f);
        return kAudio_MemFullError;
    }
    if (!lpcm(&x->file_fmt) && !x->file_fmt.mSampleRate)
        x->file_fmt.mSampleRate = fmt->mSampleRate;
    err = ext_start(x);
    if (err) {
        ExtAudioFileDispose(x);
        return err;
    }
    *out = x;
    return noErr;
}

/* every packet the converter makes now, into the file */
static OSStatus drain(ExtAudioFileRef x)
{
    for (;;) {
        UInt32 n;
        OSStatus err;
        if (x->encoding) {
            UInt32 cap = 16 * (x->max_packet ? x->max_packet : 8192);
            if (cap > x->pbuf_cap) {
                UInt8 *p = realloc(x->pbuf, cap);
                if (!p)
                    return kAudio_MemFullError;
                x->pbuf = p;
                x->pbuf_cap = cap;
            }
            struct {
                UInt32 n;
                AudioBuffer b[1];
            } list = {1, {{x->file_fmt.mChannelsPerFrame, cap, x->pbuf}}};
            n = 16;
            err = AudioConverterFillComplexBuffer(x->conv, wfeed, x, &n, (AudioBufferList *)&list, x->descs);
            if (n) {
                UInt32 k = n;
                OSStatus w = AudioFileWritePackets(x->file, false, list.b[0].mDataByteSize, x->descs,
                                                   x->written_packets, &k, x->pbuf);
                if (w)
                    return w;
                x->written_packets += k;
            }
        } else {
            UInt32 bpf = x->file_fmt.mBytesPerPacket, frames = 4096, cap = frames * bpf;
            if (cap > x->pbuf_cap) {
                UInt8 *p = realloc(x->pbuf, cap);
                if (!p)
                    return kAudio_MemFullError;
                x->pbuf = p;
                x->pbuf_cap = cap;
            }
            struct {
                UInt32 n;
                AudioBuffer b[1];
            } list = {1, {{x->file_fmt.mChannelsPerFrame, cap, x->pbuf}}};
            n = frames;
            err = AudioConverterFillComplexBuffer(x->conv, wfeed, x, &n, (AudioBufferList *)&list, NULL);
            if (n) {
                UInt32 k = n;
                OSStatus w = AudioFileWritePackets(x->file, false, n * bpf, NULL, x->written_packets, &k, x->pbuf);
                if (w)
                    return w;
                x->written_packets += k;
            }
        }
        if (err == EXT_MORE)
            return noErr;
        if (err)
            return err;
        if (!n)
            return noErr;
    }
}

OSStatus ExtAudioFileWrite(ExtAudioFileRef x, UInt32 frames, const AudioBufferList *list)
{
    if (!x)
        return kAudio_ParamError;
    if (!x->writing)
        return kExtAudioFileError_InvalidOperationOrder;
    if (!frames)
        return noErr;
    if (!list || !x->client_set)
        return kExtAudioFileError_InvalidOperationOrder;
    if (!x->conv) {
        OSStatus err = make_converter(x);
        if (err)
            return err;
    }
    if (x->encoding && !x->max_packet) {
        UInt32 m = 0, size = sizeof m;
        AudioConverterGetProperty(x->conv, kAudioConverterPropertyMaximumOutputPacketSize, &size, &m);
        x->max_packet = m ? m : 8192;
    }
    x->in_list = list;
    x->in_frames = frames;
    x->in_given = 0;
    OSStatus err = drain(x);
    x->in_list = NULL;
    x->frames_in += frames;
    return err;
}

OSStatus ExtAudioFileWriteAsync(ExtAudioFileRef x, UInt32 frames, const AudioBufferList *list)
{
    /* written at once: the first call, with no frames, only gets ready */
    if (!x)
        return kAudio_ParamError;
    if (!frames && !list)
        return noErr;
    return ExtAudioFileWrite(x, frames, list);
}

static void finish_writing(ExtAudioFileRef x)
{
    if (!x->conv)
        return;
    x->in_end = 1;
    drain(x);
    if (!x->encoding)
        return;
    UInt32 size = 0;
    Boolean w = 0;
    if (!AudioConverterGetPropertyInfo(x->conv, kAudioConverterCompressionMagicCookie, &size, &w) && size) {
        void *cookie = malloc(size);
        if (cookie && !AudioConverterGetProperty(x->conv, kAudioConverterCompressionMagicCookie, &size, cookie))
            AudioFileSetProperty(x->file, kAudioFilePropertyMagicCookieData, size, cookie);
        free(cookie);
    }
    AudioFilePacketTableInfo p = x->pti;
    if (!x->pti_set) {
        AudioConverterPrimeInfo prime = {0, 0};
        size = sizeof prime;
        AudioConverterGetProperty(x->conv, kAudioConverterPrimeInfo, &size, &prime);
        SInt64 all = file_frame_of_packet(x, x->written_packets);
        p.mPrimingFrames = (SInt32)prime.leadingFrames;
        p.mNumberValidFrames = (SInt64)(x->frames_in / x->ratio + 0.5);
        SInt64 rem = all - p.mPrimingFrames - p.mNumberValidFrames;
        p.mRemainderFrames = rem > 0 ? (SInt32)rem : 0;
    }
    AudioFileSetProperty(x->file, kAudioFilePropertyPacketTableInfo, sizeof p, &p);
}

OSStatus ExtAudioFileDispose(ExtAudioFileRef x)
{
    if (!x)
        return kAudio_ParamError;
    if (x->writing)
        finish_writing(x);
    if (x->conv)
        AudioConverterDispose(x->conv);
    OSStatus err = noErr;
    if (x->owns_file && x->file)
        err = AudioFileClose(x->file);
    free(x->client_layout);
    free(x->pbuf);
    free(x);
    return err;
}

OSStatus ExtAudioFileRead(ExtAudioFileRef x, UInt32 *io, AudioBufferList *list)
{
    if (!x || !io || !list)
        return kAudio_ParamError;
    if (x->writing)
        return kExtAudioFileError_InvalidOperationOrder;
    if (!x->client_set || !lpcm(&x->client_fmt))
        return kExtAudioFileError_NonPCMClientFormat;
    if (!x->conv) {
        OSStatus err = make_converter(x);
        if (err)
            return err;
    }
    UInt32 nb = buffers_of(&x->client_fmt), bpf = x->client_fmt.mBytesPerFrame;
    if (list->mNumberBuffers < nb || !bpf)
        return kAudio_ParamError;
    UInt32 want = *io;
    *io = 0;
    /* what the buffers hold */
    UInt32 caps[64], room = want;
    void *bases[64];
    if (nb > 64)
        return kAudio_ParamError;
    for (UInt32 b = 0; b < nb; b++) {
        caps[b] = list->mBuffers[b].mDataByteSize;
        bases[b] = list->mBuffers[b].mData;
        if (caps[b] / bpf < room)
            room = caps[b] / bpf;
    }
    want = room;
    SInt64 left = client_length(x) - x->pos;
    if (left < want)
        want = left > 0 ? (UInt32)left : 0;
    OSStatus err = noErr;
    /* the priming, and the frames before a seek's own, thrown away */
    while (x->discard > 0 && !x->eof && room) {
        UInt32 n = x->discard < room ? (UInt32)x->discard : room;
        for (UInt32 b = 0; b < nb; b++)
            list->mBuffers[b].mDataByteSize = n * bpf;
        err = AudioConverterFillComplexBuffer(x->conv, feed, x, &n, list, NULL);
        if (err)
            break;
        if (!n)
            x->eof = 1;
        x->discard -= n;
    }
    UInt32 got = 0;
    while (!err && got < want && !x->eof) {
        UInt32 n = want - got;
        for (UInt32 b = 0; b < nb; b++) {
            list->mBuffers[b].mData = (UInt8 *)bases[b] + (size_t)got * bpf;
            list->mBuffers[b].mDataByteSize = n * bpf;
        }
        err = AudioConverterFillComplexBuffer(x->conv, feed, x, &n, list, NULL);
        if (!n)
            x->eof = 1;
        got += n;
    }
    for (UInt32 b = 0; b < nb; b++) {
        list->mBuffers[b].mData = bases[b];
        list->mBuffers[b].mDataByteSize = got * bpf;
    }
    x->pos += got;
    *io = got;
    return err;
}

OSStatus ExtAudioFileSeek(ExtAudioFileRef x, SInt64 frame)
{
    if (!x)
        return kAudio_ParamError;
    if (x->writing)
        return frame == (SInt64)x->frames_in ? noErr : kExtAudioFileError_InvalidSeek;
    return seek_to(x, frame);
}

OSStatus ExtAudioFileTell(ExtAudioFileRef x, SInt64 *frame)
{
    if (!x || !frame)
        return kAudio_ParamError;
    *frame = x->writing ? x->frames_in : x->pos;
    return noErr;
}

/* ---- properties ------------------------------------------------------------------------------ */

static UInt32 layout_size(const AudioChannelLayout *l)
{
    return (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) +
                    l->mNumberChannelDescriptions * sizeof(AudioChannelDescription));
}

static OSStatus info(ExtAudioFileRef x, ExtAudioFilePropertyID id, UInt32 *size, Boolean *writable)
{
    UInt32 n = 0, w = 0;
    Boolean wr = 0;
    switch (id) {
    case kExtAudioFileProperty_FileDataFormat:
    case kExtAudioFileProperty_ClientDataFormat:
        n = sizeof(AudioStreamBasicDescription);
        wr = id == kExtAudioFileProperty_ClientDataFormat;
        break;
    case kExtAudioFileProperty_FileChannelLayout:
        if (AudioFileGetPropertyInfo(x->file, kAudioFilePropertyChannelLayout, &n, &w))
            n = sizeof(AudioChannelLayout);
        wr = x->writing;
        break;
    case kExtAudioFileProperty_ClientChannelLayout:
        n = x->client_layout ? x->client_layout_size : sizeof(AudioChannelLayout);
        wr = 1;
        break;
    case kExtAudioFileProperty_CodecManufacturer:
    case kExtAudioFileProperty_FileMaxPacketSize:
    case kExtAudioFileProperty_ClientMaxPacketSize:
    case kExtAudioFileProperty_IOBufferSizeBytes:
        n = 4;
        wr = id == kExtAudioFileProperty_CodecManufacturer || id == kExtAudioFileProperty_IOBufferSizeBytes;
        break;
    case kExtAudioFileProperty_AudioConverter: n = sizeof(AudioConverterRef); break;
    case kExtAudioFileProperty_AudioFile: n = sizeof(AudioFileID); break;
    case kExtAudioFileProperty_FileLengthFrames: n = sizeof(SInt64); wr = x->writing; break;
    case kExtAudioFileProperty_ConverterConfig: n = sizeof(CFArrayRef); wr = 1; break;
    case kExtAudioFileProperty_IOBuffer: n = sizeof(void *); wr = 1; break;
    case kExtAudioFileProperty_PacketTable: n = sizeof(AudioFilePacketTableInfo); wr = x->writing; break;
    default: return kExtAudioFileError_InvalidProperty;
    }
    if (size)
        *size = n;
    if (writable)
        *writable = wr;
    return noErr;
}

OSStatus ExtAudioFileGetPropertyInfo(ExtAudioFileRef x, ExtAudioFilePropertyID id, UInt32 *size, Boolean *writable)
{
    if (!x)
        return kAudio_ParamError;
    return info(x, id, size, writable);
}

#define GIVE(type, value)                                                                                          \
    do {                                                                                                           \
        if (*io < sizeof(type))                                                                                    \
            return kExtAudioFileError_InvalidPropertySize;                                                         \
        *(type *)data = (value);                                                                                   \
        *io = sizeof(type);                                                                                        \
        return noErr;                                                                                              \
    } while (0)

OSStatus ExtAudioFileGetProperty(ExtAudioFileRef x, ExtAudioFilePropertyID id, UInt32 *io, void *data)
{
    if (!x || !io || !data)
        return kAudio_ParamError;
    switch (id) {
    case kExtAudioFileProperty_FileDataFormat: GIVE(AudioStreamBasicDescription, x->file_fmt);
    case kExtAudioFileProperty_ClientDataFormat: GIVE(AudioStreamBasicDescription, x->client_fmt);
    case kExtAudioFileProperty_FileChannelLayout: {
        OSStatus err = AudioFileGetProperty(x->file, kAudioFilePropertyChannelLayout, io, data);
        if (!err)
            return noErr;
        AudioChannelLayout l = {0};
        l.mChannelLayoutTag = x->file_fmt.mChannelsPerFrame == 1   ? kAudioChannelLayoutTag_Mono
                              : x->file_fmt.mChannelsPerFrame == 2 ? kAudioChannelLayoutTag_Stereo
                                                                   : kAudioChannelLayoutTag_Unknown |
                                                                         x->file_fmt.mChannelsPerFrame;
        GIVE(AudioChannelLayout, l);
    }
    case kExtAudioFileProperty_ClientChannelLayout:
        if (x->client_layout) {
            if (*io < x->client_layout_size)
                return kExtAudioFileError_InvalidPropertySize;
            memcpy(data, x->client_layout, x->client_layout_size);
            *io = x->client_layout_size;
            return noErr;
        }
        return ExtAudioFileGetProperty(x, kExtAudioFileProperty_FileChannelLayout, io, data);
    case kExtAudioFileProperty_CodecManufacturer: GIVE(UInt32, 'appl');
    case kExtAudioFileProperty_AudioConverter: GIVE(AudioConverterRef, x->conv);
    case kExtAudioFileProperty_AudioFile: GIVE(AudioFileID, x->file);
    case kExtAudioFileProperty_FileMaxPacketSize: {
        UInt32 m = 0, size = sizeof m;
        AudioFileGetProperty(x->file, kAudioFilePropertyPacketSizeUpperBound, &size, &m);
        GIVE(UInt32, m);
    }
    case kExtAudioFileProperty_ClientMaxPacketSize: GIVE(UInt32, x->client_fmt.mBytesPerPacket);
    case kExtAudioFileProperty_FileLengthFrames:
        GIVE(SInt64, x->writing ? (SInt64)(x->frames_in / x->ratio + 0.5) : x->length);
    case kExtAudioFileProperty_ConverterConfig: GIVE(CFArrayRef, NULL);
    case kExtAudioFileProperty_IOBufferSizeBytes: GIVE(UInt32, x->io_size);
    case kExtAudioFileProperty_IOBuffer: GIVE(void *, x->pbuf);
    case kExtAudioFileProperty_PacketTable:
        if (x->writing && x->pti_set)
            GIVE(AudioFilePacketTableInfo, x->pti);
        return AudioFileGetProperty(x->file, kAudioFilePropertyPacketTableInfo, io, data);
    default: return kExtAudioFileError_InvalidProperty;
    }
}

OSStatus ExtAudioFileSetProperty(ExtAudioFileRef x, ExtAudioFilePropertyID id, UInt32 size, const void *data)
{
    if (!x)
        return kAudio_ParamError;
    switch (id) {
    case kExtAudioFileProperty_ClientDataFormat: {
        if (!data || size < sizeof(AudioStreamBasicDescription))
            return kExtAudioFileError_InvalidPropertySize;
        const AudioStreamBasicDescription *f = data;
        if (!lpcm(f))
            return kExtAudioFileError_NonPCMClientFormat;
        ca_pcm p;
        if (ca_pcm_parse(f, &p) || f->mSampleRate <= 0)
            return kExtAudioFileError_InvalidDataFormat;
        if (x->writing && x->written_packets)
            return kExtAudioFileError_InvalidOperationOrder;
        AudioStreamBasicDescription old = x->client_fmt;
        int was = x->client_set;
        x->client_fmt = *f;
        x->client_set = 1;
        SInt64 at = x->pos;
        OSStatus err = make_converter(x);
        if (err) {
            x->client_fmt = old;
            x->client_set = was;
            if (was)
                make_converter(x);
            return err;
        }
        if (!x->writing) {
            /* the same place, in the new format's frames */
            SInt64 frame = (SInt64)(at * x->ratio + 0.5);
            if (old.mSampleRate > 0 && was)
                frame = (SInt64)(at * f->mSampleRate / old.mSampleRate + 0.5);
            seek_to(x, frame);
        }
        return noErr;
    }
    case kExtAudioFileProperty_ClientChannelLayout: {
        if (!data || size < offsetof(AudioChannelLayout, mChannelDescriptions))
            return kExtAudioFileError_InvalidPropertySize;
        AudioChannelLayout *l = malloc(size);
        if (!l)
            return kAudio_MemFullError;
        memcpy(l, data, size);
        free(x->client_layout);
        x->client_layout = l;
        x->client_layout_size = size;
        return noErr;
    }
    case kExtAudioFileProperty_FileChannelLayout:
        if (!x->writing)
            return kExtAudioFileError_InvalidOperationOrder;
        if (!data || size < offsetof(AudioChannelLayout, mChannelDescriptions) ||
            size < layout_size((const AudioChannelLayout *)data))
            return kExtAudioFileError_InvalidPropertySize;
        return AudioFileSetProperty(x->file, kAudioFilePropertyChannelLayout, size, data);
    case kExtAudioFileProperty_CodecManufacturer:
    case kExtAudioFileProperty_ConverterConfig:
    case kExtAudioFileProperty_IOBuffer: return noErr;
    case kExtAudioFileProperty_IOBufferSizeBytes:
        if (!data || size < 4)
            return kExtAudioFileError_InvalidPropertySize;
        x->io_size = *(const UInt32 *)data;
        return noErr;
    case kExtAudioFileProperty_PacketTable:
        if (!x->writing)
            return kExtAudioFileError_InvalidOperationOrder;
        if (!data || size < sizeof(AudioFilePacketTableInfo))
            return kExtAudioFileError_InvalidPropertySize;
        x->pti = *(const AudioFilePacketTableInfo *)data;
        x->pti_set = 1;
        return noErr;
    case kExtAudioFileProperty_FileLengthFrames:
        return x->writing ? noErr : kExtAudioFileError_InvalidOperationOrder;
    default: return kExtAudioFileError_InvalidProperty;
    }
}
