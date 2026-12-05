/* SPDX-License-Identifier: GPL-3.0-or-later
 * Calls Surge XT 1.3.4 (a JUCE app) makes that are outside AppKit: vDSP
 * element-wise and FFT, Unicode to text conversion, interval timers, MIDI 2.0
 * event lists, audio work groups and the page size (freemac 1.333). */
#import <Foundation/Foundation.h>
#include <Accelerate/Accelerate.h>
#include <CoreServices/CoreServices.h>
#include <signal.h>
#include <sys/time.h>

#pragma pack(push, 4)
typedef struct { uint64_t timeStamp; uint32_t wordCount; uint32_t words[64]; } MIDIEventPacket;
typedef struct { int32_t protocol; uint32_t numPackets; MIDIEventPacket packet[1]; } MIDIEventList;
#pragma pack(pop)
MIDIEventPacket *MIDIEventListInit(MIDIEventList *list, int32_t protocol);
MIDIEventPacket *MIDIEventListAdd(MIDIEventList *list, size_t size, MIDIEventPacket *cur, uint64_t time,
                                  size_t words, const uint32_t *data);
int os_workgroup_join(void *wg, void *token);
void os_workgroup_leave(void *wg, void *token);
int os_workgroup_max_parallel_threads(void *wg, void *attr);

static volatile int ticks;
static void on_alarm(int sig) { (void)sig; ticks++; }

int main(void)
{
    @autoreleasepool {
        /* vDSP */
        float a[4] = {1, -2, 3, -4}, b[4] = {4, 3, 2, 1}, c[4];
        vDSP_vabs(a, 1, c, 1, 4);
        printf("vabs %g %g %g %g\n", c[0], c[1], c[2], c[3]);
        vDSP_vmax(a, 1, b, 1, c, 1, 4);
        printf("vmax %g %g %g %g\n", c[0], c[1], c[2], c[3]);
        double da[3] = {1, 2, 3}, db[3] = {10, 20, 30}, dc[3], s = 2, lo = 15, hi = 50;
        vDSP_vsubD(da, 1, db, 1, dc, 1, 3);
        printf("vsubD %g %g %g\n", dc[0], dc[1], dc[2]);
        vDSP_vsmaD(da, 1, &s, db, 1, dc, 1, 3);
        printf("vsmaD %g %g %g\n", dc[0], dc[1], dc[2]);
        vDSP_vclipD(db, 1, &lo, &hi, dc, 1, 3);
        printf("vclipD %g %g %g\n", dc[0], dc[1], dc[2]);
        /* an out-of-place FFT of an impulse is flat */
        FFTSetup setup = vDSP_create_fftsetup(3, kFFTRadix2);
        float ir[8] = {1}, ii[8] = {0}, or_[8], oi[8];
        DSPSplitComplex in = {ir, ii}, out = {or_, oi};
        vDSP_fft_zop(setup, &in, 1, &out, 1, 3, kFFTDirection_Forward);
        printf("fft_zop %g %g %g %g\n", or_[0], or_[3], oi[5], or_[7]);
        vDSP_destroy_fftsetup(setup);

        /* Unicode to Mac Roman */
        UnicodeMapping map = {CreateTextEncoding(kTextEncodingUnicodeDefault, kTextEncodingDefaultVariant,
                                                 kUnicode16BitFormat),
                              CreateTextEncoding(kTextEncodingMacRoman, kTextEncodingDefaultVariant,
                                                 kTextEncodingDefaultFormat),
                              kUnicodeUseLatestMapping};
        UnicodeToTextInfo info = NULL;
        OSStatus st = CreateUnicodeToTextInfo(&map, &info);
        UniChar text[] = {'C', 0xe9, 'l', 'l', 'o'};
        char outb[16] = {0};
        ByteCount read = 0, wrote = 0;
        st |= ConvertFromUnicodeToText(info, sizeof text, text, 0, 0, NULL, NULL, NULL, sizeof outb, &read, &wrote,
                                       outb);
        printf("unicode to text %d: read %lu wrote %lu, %02x\n", (int)st, (unsigned long)read, (unsigned long)wrote,
               (unsigned char)outb[1]);
        DisposeUnicodeToTextInfo(&info);

        /* interval timers */
        signal(SIGALRM, on_alarm);
        struct itimerval t = {{0, 20000}, {0, 20000}}, got;
        setitimer(ITIMER_REAL, &t, NULL);
        getitimer(ITIMER_REAL, &got);
        printf("getitimer interval %ld us, running %d\n", (long)got.it_interval.tv_usec, got.it_value.tv_usec > 0);
        while (ticks < 3)
            pause();
        struct itimerval off = {{0, 0}, {0, 0}};
        setitimer(ITIMER_REAL, &off, NULL);
        printf("alarms %s\n", ticks >= 3 ? "came" : "missing");

        /* MIDI 2.0 event lists: events at one time share a packet */
        char buf[1024];
        MIDIEventList *list = (MIDIEventList *)buf;
        MIDIEventPacket *p = MIDIEventListInit(list, 1);
        uint32_t note_on = 0x20903c64, note_off = 0x20803c00;
        p = MIDIEventListAdd(list, sizeof buf, p, 100, 1, &note_on);
        p = MIDIEventListAdd(list, sizeof buf, p, 100, 1, &note_off);
        p = MIDIEventListAdd(list, sizeof buf, p, 200, 1, &note_on);
        printf("event list: %u packets, first has %u words, second at %llu\n", list->numPackets,
               list->packet[0].wordCount, p ? (unsigned long long)p->timeStamp : 0);

        /* work groups and pages */
        printf("workgroup join %d, threads %s\n", os_workgroup_join((void *)1, buf),
               os_workgroup_max_parallel_threads((void *)1, NULL) > 0 ? "some" : "none");
        os_workgroup_leave((void *)1, buf);
        printf("page size %s, rounded %s\n", NSPageSize() >= 4096 ? "ok" : "bad",
               NSRoundUpToMultipleOfPageSize(1) == NSPageSize() && NSRoundDownToMultipleOfPageSize(NSPageSize() + 1) ==
                       NSPageSize()
                   ? "ok"
                   : "bad");
    }
    return 0;
}
