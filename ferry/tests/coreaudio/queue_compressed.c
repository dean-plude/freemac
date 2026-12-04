/* SPDX-License-Identifier: GPL-3.0-or-later
 * An output queue of compressed packets (freemac 1.317): a second of AAC,
 * made by Ferry's own encoder, given to the queue as a player of AAC files
 * gives it, a few packets a buffer with their descriptions and the magic
 * cookie, and heard back through the null device's loopback as the tone it
 * was. Also a queue stopped and given its packets again, which plays them
 * again from the start, and a format no decoder knows, which is refused. */
#include <AudioToolbox/AudioToolbox.h>
#include <dispatch/dispatch.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { RATE = 48000, CH = 2, FRAMES = RATE, PER_BUFFER = 8 /* packets */ };

typedef struct {
    const float *tone;
    UInt32 pos;
} source;

static OSStatus pcm_in(AudioConverterRef c, UInt32 *n, AudioBufferList *io, AudioStreamPacketDescription **d, void *u)
{
    source *s = u;
    UInt32 left = FRAMES - s->pos, give = *n < left ? *n : left;
    io->mBuffers[0].mData = (void *)(s->tone + (size_t)s->pos * CH);
    io->mBuffers[0].mDataByteSize = give * CH * sizeof(float);
    s->pos += give;
    *n = give;
    return noErr;
}

static UInt8 *bytes;
static AudioStreamPacketDescription *descs;
static UInt32 count, total;

/* ---- the input: what the null device hears --------------------------------------------- */

typedef struct {
    SInt16 *samples;
    UInt32 got, wanted;
    dispatch_semaphore_t done, recording;
    int started;
} recorder;

static void input_callback(void *data, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *start,
                           UInt32 packets, const AudioStreamPacketDescription *d)
{
    recorder *r = data;
    if (!r->started++)
        dispatch_semaphore_signal(r->recording);
    UInt32 frames = b->mAudioDataByteSize / 4;
    for (UInt32 i = 0; i < frames && r->got < r->wanted; i++, r->got++)
        memcpy(r->samples + r->got * 2, (SInt16 *)b->mAudioData + i * 2, 4);
    if (r->got >= r->wanted)
        dispatch_semaphore_signal(r->done);
    else
        AudioQueueEnqueueBuffer(q, b, 0, NULL);
}

/* ---- the output: AAC packets, a few to a buffer ---------------------------------------- */

typedef struct {
    UInt32 next, callbacks;
} player;

static void fill(player *p, AudioQueueRef q, AudioQueueBufferRef b)
{
    UInt32 n = 0, size = 0;
    while (p->next + n < count && n < PER_BUFFER) {
        AudioStreamPacketDescription d = descs[p->next + n];
        memcpy((UInt8 *)b->mAudioData + size, bytes + d.mStartOffset, d.mDataByteSize);
        b->mPacketDescriptions[n] = d;
        b->mPacketDescriptions[n].mStartOffset = size;
        size += d.mDataByteSize;
        n++;
    }
    if (!n)
        return;
    b->mAudioDataByteSize = size;
    b->mPacketDescriptionCount = n;
    AudioQueueEnqueueBuffer(q, b, n, b->mPacketDescriptions);
    p->next += n;
}

static void output_callback(void *data, AudioQueueRef q, AudioQueueBufferRef b)
{
    player *p = data;
    p->callbacks++;
    fill(p, q, b);
}

/* how much of the left channel is a 440 Hz tone, and for how long */
static void listen(const char *what, recorder *r)
{
    UInt32 first = 0, last = 0, crossings = 0;
    for (UInt32 i = 0; i < r->got; i++)
        if (abs(r->samples[i * 2]) > 300) {
            if (!first)
                first = i;
            last = i;
        }
    for (UInt32 i = first + 1; i <= last; i++)
        if ((r->samples[(i - 1) * 2] < 0) != (r->samples[i * 2] < 0))
            crossings++;
    double secs = (last - first + 1) / (double)RATE;
    printf("%s: %s of sound, about %.0f Hz on the left\n", what,
           secs > 0.95 && secs < 1.1 ? "a second" : "the wrong amount", 10 * round(crossings / 2.0 / secs / 10));
}

static void play(const char *what, AudioQueueRef out, player *p, int again)
{
    AudioStreamBasicDescription s16 = {RATE, kAudioFormatLinearPCM,
                                       kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    recorder r = {calloc((size_t)RATE * 2 * 2, 2), 0, RATE * 2, dispatch_semaphore_create(0),
                  dispatch_semaphore_create(0), 0};
    AudioQueueRef in = NULL;
    AudioQueueNewInput(&s16, input_callback, &r, NULL, NULL, 0, &in);
    for (int i = 0; i < 3; i++) {
        AudioQueueBufferRef b;
        AudioQueueAllocateBuffer(in, 4800 * 4, &b);
        AudioQueueEnqueueBuffer(in, b, 0, NULL);
    }
    AudioQueueStart(in, NULL);
    dispatch_semaphore_wait(r.recording, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    OSStatus err = AudioQueueStart(out, NULL);
    long waited = dispatch_semaphore_wait(r.done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
    AudioQueueStop(out, true);
    AudioQueueStop(in, true);
    printf("%s: started %d, %s\n", what, (int)err, waited ? "timed out" : "listened for two seconds");
    listen(what, &r);
    AudioQueueDispose(in, true);
    free(r.samples);
    (void)again;
    (void)p;
}

int main(void)
{
    float *tone = malloc(sizeof(float) * FRAMES * CH);
    for (int i = 0; i < FRAMES; i++)
        tone[i * CH] = tone[i * CH + 1] = 0.4f * sinf(2 * (float)M_PI * 440 * i / RATE);
    AudioStreamBasicDescription fl = {RATE, kAudioFormatLinearPCM,
                                      kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, CH, 32, 0};
    AudioStreamBasicDescription aac = {RATE, kAudioFormatMPEG4AAC, 0, 0, 1024, 0, CH, 0, 0};
    AudioConverterRef enc = NULL;
    if (AudioConverterNew(&fl, &aac, &enc)) {
        printf("no AAC encoder\n");
        return 1;
    }
    UInt32 max_packet = 0, size = 4;
    AudioConverterGetProperty(enc, kAudioConverterPropertyMaximumOutputPacketSize, &size, &max_packet);
    UInt8 cookie[256];
    UInt32 cookie_size = sizeof cookie;
    AudioConverterGetProperty(enc, kAudioConverterCompressionMagicCookie, &cookie_size, cookie);
    source src = {tone, 0};
    UInt8 *buf = malloc(max_packet);
    for (;;) {
        UInt32 n = 1;
        AudioStreamPacketDescription d;
        AudioBufferList out = {1, {{CH, max_packet, buf}}};
        if (AudioConverterFillComplexBuffer(enc, pcm_in, &src, &n, &out, &d) || !n)
            break;
        bytes = realloc(bytes, total + d.mDataByteSize);
        memcpy(bytes + total, buf, d.mDataByteSize);
        descs = realloc(descs, (count + 1) * sizeof *descs);
        descs[count] = d;
        descs[count].mStartOffset = total;
        total += d.mDataByteSize;
        count++;
    }
    AudioConverterDispose(enc);
    printf("encoded: %s\n", count >= FRAMES / 1024 ? "a second of AAC" : "too little");

    player p = {0, 0};
    AudioQueueRef out = NULL;
    OSStatus err = AudioQueueNewOutput(&aac, output_callback, &p, NULL, NULL, 0, &out);
    printf("AAC queue: %d\n", (int)err);
    if (err)
        return 1;
    printf("cookie given: %d\n", (int)AudioQueueSetProperty(out, kAudioQueueProperty_MagicCookie, cookie, cookie_size));
    AudioStreamBasicDescription f;
    size = sizeof f;
    AudioQueueGetProperty(out, kAudioQueueProperty_StreamDescription, &f, &size);
    printf("its format: %s\n", f.mFormatID == kAudioFormatMPEG4AAC ? "AAC, as asked" : "changed");
    AudioQueueBufferRef bufs[3];
    for (int i = 0; i < 3; i++) {
        AudioQueueAllocateBufferWithPacketDescriptions(out, max_packet * PER_BUFFER, PER_BUFFER, &bufs[i]);
        fill(&p, out, bufs[i]);
    }
    play("played", out, &p, 0);
    printf("every packet given: %d\n", p.next == count);

    /* stopped, and the same packets given again */
    p.next = 0;
    for (int i = 0; i < 3; i++)
        fill(&p, out, bufs[i]);
    play("played again", out, &p, 1);
    AudioQueueDispose(out, true);

    /* buffers without descriptions, for a format whose packets vary in size */
    p.next = 0;
    AudioQueueNewOutput(&aac, output_callback, &p, NULL, NULL, 0, &out);
    AudioQueueBufferRef b;
    AudioQueueAllocateBuffer(out, max_packet, &b);
    memcpy(b->mAudioData, bytes, descs[0].mDataByteSize);
    b->mAudioDataByteSize = descs[0].mDataByteSize;
    err = AudioQueueEnqueueBuffer(out, b, 0, NULL);
    printf("AAC without descriptions: %s\n", err == kAudioQueueErr_InvalidParameter ? "refused" : "taken");
    AudioQueueDispose(out, true);

    AudioStreamBasicDescription qd = {RATE, kAudioFormatQDesign, 0, 0, 0, 0, CH, 0, 0};
    err = AudioQueueNewOutput(&qd, output_callback, &p, NULL, NULL, 0, &out);
    printf("QDesign: %s\n", err == kAudioFormatUnsupportedDataFormatError ? "unsupported" : "?");
    return 0;
}
