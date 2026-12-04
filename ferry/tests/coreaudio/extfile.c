/* Audio File Services and Extended Audio File Services (freemac 1.317):
 * a second of a 440 Hz tone written to WAVE, AIFF, CAF with AAC, an .m4a
 * with AAC and one with Apple Lossless, then read back as the program's
 * floats; each must keep its length, its pitch and its place in time,
 * even after a seek. A native FLAC file and an ADTS stream, made here from
 * the encoder's own packets, are read too. */
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define RATE 44100
#define FRAMES 44100

static char dir[64];
static float tone[FRAMES * 2];

static CFURLRef url_for(const char *name)
{
    char path[256];
    snprintf(path, sizeof path, "%s/%s", dir, name);
    return CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, strlen(path), false);
}

static void float_format(AudioStreamBasicDescription *f, UInt32 channels, int non_interleaved)
{
    memset(f, 0, sizeof *f);
    f->mSampleRate = RATE;
    f->mFormatID = kAudioFormatLinearPCM;
    f->mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked |
                      (non_interleaved ? kAudioFormatFlagIsNonInterleaved : 0);
    f->mFramesPerPacket = 1;
    f->mChannelsPerFrame = channels;
    f->mBitsPerChannel = 32;
    f->mBytesPerFrame = f->mBytesPerPacket = non_interleaved ? 4 : 4 * channels;
}

static const char *fourcc(UInt32 v, char *s)
{
    s[0] = (char)(v >> 24);
    s[1] = (char)(v >> 16);
    s[2] = (char)(v >> 8);
    s[3] = (char)v;
    s[4] = 0;
    return s;
}

static OSStatus write_tone(const char *name, AudioFileTypeID type, const AudioStreamBasicDescription *file_fmt)
{
    CFURLRef url = url_for(name);
    ExtAudioFileRef x = NULL;
    OSStatus err = ExtAudioFileCreateWithURL(url, type, file_fmt, NULL, kAudioFileFlags_EraseFile, &x);
    CFRelease(url);
    if (err)
        return err;
    AudioStreamBasicDescription client;
    float_format(&client, 2, 0);
    err = ExtAudioFileSetProperty(x, kExtAudioFileProperty_ClientDataFormat, sizeof client, &client);
    /* in pieces of 1000 frames, as a recorder would */
    for (UInt32 at = 0; !err && at < FRAMES; at += 1000) {
        UInt32 n = FRAMES - at < 1000 ? FRAMES - at : 1000;
        AudioBufferList list = {1, {{2, n * 8, tone + at * 2}}};
        err = ExtAudioFileWrite(x, n, &list);
    }
    OSStatus e2 = ExtAudioFileDispose(x);
    return err ? err : e2;
}

/* how far a stretch of the left channel sits from the tone, in frames,
 * and how near it comes: -99 when it doesn't sound like it */
static int lag_of(const float *got, UInt32 frames, UInt32 at, double *err_out)
{
    int best = -99;
    double best_err = 1e9;
    for (int lag = -40; lag <= 40; lag++) {
        double e = 0;
        int n = 0;
        for (UInt32 i = 0; i < frames; i++) {
            long j = (long)at + (long)i - lag;
            if (j < 0 || j >= FRAMES)
                continue;
            double d = got[i * 2] - tone[j * 2];
            e += d * d;
            n++;
        }
        if (n && e / n < best_err) {
            best_err = e / n;
            best = lag;
        }
    }
    *err_out = sqrt(best_err);
    return best_err < 0.01 ? best : -99;
}

/* delay: the frames of silence a file holds first, when it can't say
 * (ADTS keeps no priming) */
static void read_back(const char *name, int delay)
{
    CFURLRef url = url_for(name);
    ExtAudioFileRef x = NULL;
    OSStatus err = ExtAudioFileOpenURL(url, &x);
    CFRelease(url);
    if (err) {
        printf("%s: opened %d\n", name, (int)err);
        return;
    }
    AudioStreamBasicDescription ff;
    UInt32 size = sizeof ff;
    ExtAudioFileGetProperty(x, kExtAudioFileProperty_FileDataFormat, &size, &ff);
    SInt64 length = 0;
    size = sizeof length;
    ExtAudioFileGetProperty(x, kExtAudioFileProperty_FileLengthFrames, &size, &length);
    AudioFileID af = NULL;
    size = sizeof af;
    ExtAudioFileGetProperty(x, kExtAudioFileProperty_AudioFile, &size, &af);
    AudioFileTypeID type = 0;
    size = sizeof type;
    AudioFileGetProperty(af, kAudioFilePropertyFileFormat, &size, &type);
    char a[5], b[5];
    printf("%s: a %s file of %s, %u channels at %.0f Hz, %lld frames\n", name, fourcc(type, a),
           fourcc(ff.mFormatID, b), (unsigned)ff.mChannelsPerFrame, ff.mSampleRate, (long long)length);
    AudioStreamBasicDescription client;
    float_format(&client, 2, 0);
    err = ExtAudioFileSetProperty(x, kExtAudioFileProperty_ClientDataFormat, sizeof client, &client);
    if (err)
        printf("  client format: %d\n", (int)err);
    float *got = calloc(FRAMES * 2 + 8192, sizeof(float));
    UInt32 total = 0;
    for (;;) {
        UInt32 n = 4096;
        AudioBufferList list = {1, {{2, n * 8, got + total * 2}}};
        err = ExtAudioFileRead(x, &n, &list);
        if (err || !n)
            break;
        total += n;
        if (total > FRAMES + 4096)
            break;
    }
    double e = 0;
    int lag = lag_of(got + (4410 + delay) * 2, 2000, 4410, &e);
    int start_lag = lag_of(got + delay * 2, 1500, 0, &e);
    printf("  read %u frames (error %d); in time: %s; from the start: %s\n", (unsigned)total, (int)err,
           lag == 0 ? "yes" : "no", start_lag == 0 ? "yes" : "no");
    if (lag != 0 || start_lag != 0)
        printf("    (lags %d and %d)\n", lag, start_lag);
    /* a seek to half a second, and a little read there */
    err = ExtAudioFileSeek(x, 22050);
    SInt64 tell = 0;
    ExtAudioFileTell(x, &tell);
    UInt32 n = 2000;
    AudioBufferList list = {1, {{2, n * 8, got}}};
    OSStatus r = ExtAudioFileRead(x, &n, &list);
    lag = lag_of(got, n, 22050 - delay, &e);
    printf("  seek: %d, at %lld, read %u (%d), in time: %s\n", (int)err, (long long)tell, (unsigned)n, (int)r,
           lag == 0 ? "yes" : "no");
    if (lag != 0)
        printf("    (lag %d)\n", lag);
    free(got);
    ExtAudioFileDispose(x);
}

/* the AAC encoder's packets and cookie, for files made by hand */
typedef struct packets {
    UInt8 *data;
    UInt32 size, count, sizes[256];
    UInt8 cookie[128];
    UInt32 cookie_size;
} packets;

static OSStatus give_tone(AudioConverterRef c, UInt32 *n, AudioBufferList *io, AudioStreamPacketDescription **d,
                          void *user)
{
    UInt32 *at = user;
    UInt32 left = FRAMES - *at;
    if (*n > left)
        *n = left;
    io->mBuffers[0].mData = tone + *at * 2;
    io->mBuffers[0].mDataByteSize = *n * 8;
    io->mBuffers[0].mNumberChannels = 2;
    *at += *n;
    return noErr;
}

static int encode(UInt32 format, packets *p)
{
    AudioStreamBasicDescription in, out = {0};
    float_format(&in, 2, 0);
    out.mSampleRate = RATE;
    out.mFormatID = format;
    out.mChannelsPerFrame = 2;
    if (format == kAudioFormatFLAC)
        out.mFormatFlags = 1; /* 16-bit source */
    AudioConverterRef c = NULL;
    if (AudioConverterNew(&in, &out, &c))
        return -1;
    memset(p, 0, sizeof *p);
    p->data = malloc(1 << 20);
    UInt32 at = 0;
    for (;;) {
        AudioStreamPacketDescription d[16];
        UInt8 buf[65536];
        AudioBufferList list = {1, {{2, sizeof buf, buf}}};
        UInt32 n = 16;
        OSStatus err = AudioConverterFillComplexBuffer(c, give_tone, &at, &n, &list, d);
        for (UInt32 i = 0; i < n && p->count < 256; i++) {
            memcpy(p->data + p->size, buf + d[i].mStartOffset, d[i].mDataByteSize);
            p->size += d[i].mDataByteSize;
            p->sizes[p->count++] = d[i].mDataByteSize;
        }
        if (err || !n)
            break;
    }
    UInt32 size = sizeof p->cookie;
    if (AudioConverterGetProperty(c, kAudioConverterCompressionMagicCookie, &size, p->cookie))
        size = 0;
    p->cookie_size = size;
    AudioConverterDispose(c);
    return 0;
}

static void write_file(const char *name, const void *a, UInt32 an, const void *b, UInt32 bn)
{
    char path[256];
    snprintf(path, sizeof path, "%s/%s", dir, name);
    FILE *f = fopen(path, "wb");
    fwrite(a, 1, an, f);
    if (bn)
        fwrite(b, 1, bn, f);
    fclose(f);
}

static void make_adts(void)
{
    packets p;
    if (encode(kAudioFormatMPEG4AAC, &p)) {
        printf("adts: no encoder\n");
        return;
    }
    UInt8 *out = malloc(p.size + p.count * 7);
    UInt32 len = 0, off = 0;
    for (UInt32 i = 0; i < p.count; i++) {
        UInt32 fl = p.sizes[i] + 7;
        UInt8 *h = out + len;
        /* AAC LC, 44.1 kHz (index 4), two channels */
        h[0] = 0xFF;
        h[1] = 0xF1;
        h[2] = (1 << 6) | (4 << 2);
        h[3] = (UInt8)((2 << 6) | (fl >> 11));
        h[4] = (UInt8)(fl >> 3);
        h[5] = (UInt8)((fl & 7) << 5 | 0x1F);
        h[6] = 0xFC;
        memcpy(h + 7, p.data + off, p.sizes[i]);
        len += fl;
        off += p.sizes[i];
    }
    write_file("tone.aac", out, len, NULL, 0);
    free(out);
    free(p.data);
}

static void make_flac(void)
{
    packets p;
    if (encode(kAudioFormatFLAC, &p) || p.cookie_size < 38) {
        printf("flac: no encoder\n");
        return;
    }
    UInt8 head[64];
    memcpy(head, "fLaC", 4);
    memcpy(head + 4, p.cookie + p.cookie_size - 38, 38);
    head[4] |= 0x80;
    write_file("tone.flac", head, 42, p.data, p.size);
    free(p.data);
}

/* Audio File Services on its own: the WAVE file's packets */
static void plain_read(void)
{
    CFURLRef url = url_for("tone.wav");
    AudioFileID f = NULL;
    OSStatus err = AudioFileOpenURL(url, kAudioFileReadPermission, 0, &f);
    CFRelease(url);
    UInt64 packets = 0;
    UInt32 size = sizeof packets;
    AudioFileGetProperty(f, kAudioFilePropertyAudioDataPacketCount, &size, &packets);
    AudioStreamBasicDescription fmt;
    size = sizeof fmt;
    AudioFileGetProperty(f, kAudioFilePropertyDataFormat, &size, &fmt);
    Float64 seconds = 0;
    size = sizeof seconds;
    AudioFileGetProperty(f, kAudioFilePropertyEstimatedDuration, &size, &seconds);
    SInt16 s[200];
    UInt32 bytes = sizeof s, n = 100;
    OSStatus r = AudioFileReadPacketData(f, false, &bytes, NULL, 22050, &n, s);
    double e = 0;
    for (UInt32 i = 0; i < n; i++)
        e += fabs(s[i * 2] / 32768.0 - tone[(22050 + i) * 2]);
    printf("AudioFile: open %d, %llu packets of %u bytes, %u bits, %.2f seconds\n", (int)err,
           (unsigned long long)packets, (unsigned)fmt.mBytesPerPacket, (unsigned)fmt.mBitsPerChannel, seconds);
    printf("  read 100 packets at 22050: %d, %u packets, %u bytes, the tone: %s\n", (int)r, (unsigned)n,
           (unsigned)bytes, e / n < 0.001 ? "yes" : "no");
    n = 10;
    bytes = sizeof s;
    r = AudioFileReadPacketData(f, false, &bytes, NULL, FRAMES, &n, s);
    printf("  past the end: %d, %u packets\n", (int)r, (unsigned)n);
    AudioFileClose(f);
    UInt32 types[32];
    size = sizeof types;
    AudioFileGetGlobalInfo(kAudioFileGlobalInfo_ReadableTypes, 0, NULL, &size, types);
    printf("  readable types: %u\n", (unsigned)(size / 4));
    CFStringRef ext = CFSTR("m4a");
    size = sizeof types;
    AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForExtension, sizeof ext, &ext, &size, types);
    char a[5];
    printf("  .m4a is %s\n", size ? fourcc(types[0], a) : "unknown");
}

int main(void)
{
    strcpy(dir, "/tmp/ferry-extfile-XXXXXX");
    if (!mkdtemp(dir))
        return 1;
    for (UInt32 i = 0; i < FRAMES; i++) {
        /* a sweep from 440 to 880 Hz, so no stretch of it looks like another */
        double t = (double)i / RATE;
        float v = (float)(0.5 * sin(2 * M_PI * (440 * t + 220 * t * t)));
        tone[i * 2] = v;
        tone[i * 2 + 1] = -v;
    }
    AudioStreamBasicDescription wav = {RATE, kAudioFormatLinearPCM,
                                       kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    AudioStreamBasicDescription aiff = wav;
    aiff.mFormatFlags |= kAudioFormatFlagIsBigEndian;
    AudioStreamBasicDescription aac = {RATE, kAudioFormatMPEG4AAC, 0, 0, 0, 0, 2, 0, 0};
    AudioStreamBasicDescription alac = {RATE, kAudioFormatAppleLossless, 1, 0, 0, 0, 2, 0, 0};
    printf("WAVE written: %d\n", (int)write_tone("tone.wav", kAudioFileWAVEType, &wav));
    printf("AIFF written: %d\n", (int)write_tone("tone.aiff", kAudioFileAIFFType, &aiff));
    printf("CAF with AAC written: %d\n", (int)write_tone("tone.caf", kAudioFileCAFType, &aac));
    printf("M4A with AAC written: %d\n", (int)write_tone("tone.m4a", kAudioFileM4AType, &aac));
    printf("M4A with Apple Lossless written: %d\n", (int)write_tone("lossless.m4a", kAudioFileM4AType, &alac));
    make_adts();
    make_flac();
    read_back("tone.wav", 0);
    read_back("tone.aiff", 0);
    read_back("tone.caf", 0);
    read_back("tone.m4a", 0);
    read_back("lossless.m4a", 0);
    read_back("tone.aac", 1024); /* the encoder's priming */
    read_back("tone.flac", 0);
    plain_read();
    /* AIFF can't hold floats, and a missing file is missing */
    AudioStreamBasicDescription fl;
    float_format(&fl, 2, 0);
    AudioFileID f = NULL;
    CFURLRef url = url_for("floats.aiff");
    printf("AIFF of floats: %d\n", (int)AudioFileCreateWithURL(url, kAudioFileAIFFType, &fl, 0, &f));
    CFRelease(url);
    url = url_for("nothing.wav");
    printf("no such file: %d\n", (int)AudioFileOpenURL(url, kAudioFileReadPermission, 0, &f));
    CFRelease(url);
    const char *names[] = {"tone.wav", "tone.aiff", "tone.caf", "tone.m4a", "lossless.m4a", "tone.aac", "tone.flac"};
    for (int i = 0; i < 7; i++) {
        char path[256];
        snprintf(path, sizeof path, "%s/%s", dir, names[i]);
        unlink(path);
    }
    rmdir(dir);
    return 0;
}
