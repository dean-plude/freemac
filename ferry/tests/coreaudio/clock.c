/* SPDX-License-Identifier: GPL-3.0-or-later */
/* A Core Audio clock, as Blender's sound library keeps one for its transport
 * (freemac 1.439): made, set, started and stopped, heard by a listener, and
 * asked to turn seconds into samples, beats, SMPTE times and bars. */
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int heard[8], nheard;
static void listener(void *user, CAClockMessage message, const void *param)
{
    (void)user; (void)param;
    if (nheard < 8)
        heard[nheard++] = (int)message;
}

static double now(CAClockRef c, CAClockTimeFormat f)
{
    CAClockTime t;
    if (CAClockGetCurrentTime(c, f, &t))
        return -1;
    return f == kCAClockTimeFormat_Samples ? t.time.samples : f == kCAClockTimeFormat_Beats ? t.time.beats
                                                                                             : t.time.seconds;
}

int main(void)
{
    CAClockRef c = NULL;
    printf("new: %d, a clock %s\n", (int)CAClockNew(0, &c), c ? "yes" : "no");

    UInt32 size = 0;
    Boolean writable = 0;
    printf("timebase info: %d, %u bytes, writable %d\n",
           (int)CAClockGetPropertyInfo(c, kCAClockProperty_InternalTimebase, &size, &writable), (unsigned)size, writable);
    UInt32 smpte = kSMPTETimeType25;
    printf("set SMPTE format: %d\n", (int)CAClockSetProperty(c, kCAClockProperty_SMPTEFormat, sizeof smpte, &smpte));
    smpte = 0;
    size = sizeof smpte;
    CAClockGetProperty(c, kCAClockProperty_SMPTEFormat, &size, &smpte);
    printf("SMPTE format is 25 frames: %s\n", smpte == kSMPTETimeType25 ? "yes" : "no");
    printf("an unknown property: %d\n", (int)CAClockGetProperty(c, 'zzzz', &size, &smpte));

    CAClockAddListener(c, listener, NULL);

    /* stopped: the time stays where it was put */
    CAClockTime at = {.format = kCAClockTimeFormat_Seconds};
    at.time.seconds = 10;
    printf("set time: %d\n", (int)CAClockSetCurrentTime(c, &at));
    usleep(30000);
    printf("stopped at %.3f s\n", now(c, kCAClockTimeFormat_Seconds));

    /* 120 beats a minute to begin with: 10 s is beat 20 */
    CAClockTempo tempo = 0;
    CAClockGetCurrentTempo(c, &tempo, NULL);
    printf("tempo %.0f, beat %.2f\n", tempo, now(c, kCAClockTimeFormat_Beats));
    printf("set tempo: %d\n", (int)CAClockSetCurrentTempo(c, 90, NULL));
    CAClockGetCurrentTempo(c, &tempo, NULL);
    printf("tempo %.0f\n", tempo);

    /* running: it moves, at the play rate */
    printf("start: %d\n", (int)CAClockStart(c));
    double a = now(c, kCAClockTimeFormat_Seconds);
    usleep(200000);
    double b = now(c, kCAClockTimeFormat_Seconds);
    printf("moved on by about 0.2 s: %s\n", b - a > 0.15 && b - a < 0.6 ? "yes" : "no");
    printf("play rate 2: %d\n", (int)CAClockSetPlayRate(c, 2));
    Float64 rate = 0;
    CAClockGetPlayRate(c, &rate);
    a = now(c, kCAClockTimeFormat_Seconds);
    usleep(200000);
    b = now(c, kCAClockTimeFormat_Seconds);
    printf("rate %.0f, moved on by about 0.4 s: %s\n", rate, b - a > 0.3 && b - a < 1.2 ? "yes" : "no");
    printf("stop: %d\n", (int)CAClockStop(c));
    a = now(c, kCAClockTimeFormat_Seconds);
    usleep(30000);
    printf("stays put once stopped: %s\n", now(c, kCAClockTimeFormat_Seconds) == a ? "yes" : "no");
    CAClockGetStartTime(c, kCAClockTimeFormat_Seconds, &at);
    printf("started from about 10.2 s: %s\n", at.time.seconds > 10.19 && at.time.seconds < 10.3 ? "yes" : "no");

    /* SMPTE and bars */
    SMPTETime st;
    printf("to SMPTE: %d\n", (int)CAClockSecondsToSMPTETime(c, 3725.5, 80, &st));
    printf("3725.5 s is %02d:%02d:%02d:%02d\n", st.mHours, st.mMinutes, st.mSeconds, st.mFrames);
    CAClockSeconds back = 0;
    CAClockSMPTETimeToSeconds(c, &st, &back);
    printf("and back: %.2f s\n", back);
    CABarBeatTime bar;
    printf("to bars: %d\n", (int)CAClockBeatsToBarBeatTime(c, 9.5, 480, &bar));
    printf("beat 9.5 is bar %d, beat %d, subbeat %d of %d\n", (int)bar.bar, bar.beat, bar.subbeat, bar.subbeatDivisor);
    CAClockBeats beats = 0;
    CAClockBarBeatTimeToBeats(c, &bar, &beats);
    printf("and back: %.2f\n", beats);

    int started = 0, stopped = 0;
    for (int i = 0; i < nheard; i++) {
        started += heard[i] == kCAClockMessage_Started;
        stopped += heard[i] == kCAClockMessage_Stopped;
    }
    printf("the listener heard start %d, stop %d\n", started, stopped);
    printf("dispose: %d\n", (int)CAClockDispose(c));
    return 0;
}
