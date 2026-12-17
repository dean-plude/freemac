/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Core Audio Clock (freemac 1.439, Ferry 0.255.0). Written from Apple's
 * public documentation of Core Audio Clock; not Apple's header.
 *
 * A clock has a place on a timeline of the program's own. Stopped, it
 * stands at its start time, which the program sets; started, it moves on
 * from there at its play rate, and stopping it leaves it where it began.
 * The same place can be read in seconds, samples, beats (through a tempo
 * map), SMPTE time, or as the host time at which the clock is there.
 * Blender's sound (Audaspace) keeps its playhead with one.
 *
 * The clock follows the host's time, whatever timebase it is given: an
 * audio device or output unit here plays at the host's rate. Following a
 * MIDI clock or MIDI time code from another device is not done: such a
 * clock can be set up and armed, and stays where it is.
 */
#import "CAInternal.h"
#import <Foundation/Foundation.h>
#include <AudioToolbox/CoreAudioClock.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define MAX_LISTENERS 16

struct listener {
    CAClockListenerProc proc;
    void *user;
};

struct OpaqueCAClock {
    UInt32 magic;
    pthread_mutex_t lock;
    CAClockTimebase timebase;
    UInt64 timebase_source;   /* an AudioDeviceID or an AudioUnit, as given */
    UInt32 timebase_source_size;
    CAClockSyncMode sync_mode;
    UInt64 sync_source;
    UInt32 sync_source_size;
    SMPTETimeType smpte_format;
    CAClockSeconds smpte_offset;
    CAClockSeconds freewheel;
    UInt32 send_spp;
    CFStringRef name;
    CFArrayRef midi_clock_destinations, mtc_destinations;
    CATempoMapEntry *tempo;
    UInt32 tempo_count;
    CAMeterTrackEntry *meter;
    UInt32 meter_count;
    Float64 sample_rate;
    int running, armed;
    CAClockSeconds start;     /* the start time, in seconds on the timeline */
    UInt64 started_at;        /* host time when the clock was started */
    Float64 rate;
    struct listener listeners[MAX_LISTENERS];
    int listener_count;
};
#define CLOCK_MAGIC 0x43416b6c

static int valid(CAClockRef c)
{
    return c && c->magic == CLOCK_MAGIC;
}

static void tell(CAClockRef c, CAClockMessage message, const void *param)
{
    struct listener copy[MAX_LISTENERS];
    pthread_mutex_lock(&c->lock);
    int n = c->listener_count;
    memcpy(copy, c->listeners, sizeof copy);
    pthread_mutex_unlock(&c->lock);
    for (int i = 0; i < n; i++)
        copy[i].proc(copy[i].user, message, param);
}

/* ---- seconds and beats, through the tempo map -------------------------------- */

static CAClockBeats seconds_to_beats(CAClockRef c, CAClockSeconds s)
{
    CAClockSeconds at = 0;   /* seconds at tempo[i].beats */
    for (UInt32 i = 0; i < c->tempo_count; i++) {
        Float64 per_second = c->tempo[i].tempoBPM / 60.0;
        if (i + 1 == c->tempo_count)
            return c->tempo[i].beats + (s - at) * per_second;
        CAClockSeconds next = at + (c->tempo[i + 1].beats - c->tempo[i].beats) / per_second;
        if (s < next)
            return c->tempo[i].beats + (s - at) * per_second;
        at = next;
    }
    return s * 2.0;
}

static CAClockSeconds beats_to_seconds(CAClockRef c, CAClockBeats b)
{
    CAClockSeconds at = 0;
    for (UInt32 i = 0; i < c->tempo_count; i++) {
        Float64 per_second = c->tempo[i].tempoBPM / 60.0;
        if (i + 1 == c->tempo_count || b < c->tempo[i + 1].beats)
            return at + (b - c->tempo[i].beats) / per_second;
        at += (c->tempo[i + 1].beats - c->tempo[i].beats) / per_second;
    }
    return b / 2.0;
}

/* ---- SMPTE time ---------------------------------------------------------------- */

static const struct smpte_kind {
    Float64 rate;   /* frames a second, really */
    int nominal;    /* frames counted in each second's label */
    int drop;       /* frame numbers skipped each minute, but every tenth */
} smpte_kinds[] = {
    {24, 24, 0},                 /* kSMPTETimeType24 */
    {25, 25, 0},                 /* 25 */
    {30, 30, 2},                 /* 30Drop */
    {30, 30, 0},                 /* 30 */
    {30000.0 / 1001, 30, 0},     /* 2997 */
    {30000.0 / 1001, 30, 2},     /* 2997Drop */
    {60, 60, 0},                 /* 60 */
    {60000.0 / 1001, 60, 0},     /* 5994 */
    {60, 60, 4},                 /* 60Drop */
    {60000.0 / 1001, 60, 4},     /* 5994Drop */
    {50, 50, 0},                 /* 50 */
    {24000.0 / 1001, 24, 0},     /* 2398 */
};
#define SMPTE_KINDS (sizeof smpte_kinds / sizeof smpte_kinds[0])

static void seconds_to_smpte(SMPTETimeType type, CAClockSeconds seconds, UInt16 divisor, SMPTETime *out)
{
    const struct smpte_kind *k = &smpte_kinds[type < SMPTE_KINDS ? type : 0];
    if (!divisor) divisor = 80;
    if (seconds < 0) seconds = 0;
    Float64 frames = seconds * k->rate + 1e-7;
    SInt64 whole = (SInt64)floor(frames);
    SInt64 sub = (SInt64)floor((frames - (Float64)whole) * divisor);
    if (sub >= divisor) sub = divisor - 1;
    if (k->drop) {
        /* give back the numbers a count of real frames skips */
        SInt64 per_minute = k->nominal * 60 - k->drop;
        SInt64 per_ten = k->nominal * 600 - k->drop * 9;
        SInt64 tens = whole / per_ten, rest = whole % per_ten;
        whole += k->drop * 9 * tens;
        if (rest >= k->nominal * 60)
            whole += k->drop * (1 + (rest - k->nominal * 60) / per_minute);
    }
    memset(out, 0, sizeof *out);
    out->mSubframes = (SInt16)sub;
    out->mSubframeDivisor = (SInt16)divisor;
    out->mType = type;
    out->mFlags = kSMPTETimeValid;
    out->mFrames = (SInt16)(whole % k->nominal);
    SInt64 secs = whole / k->nominal;
    out->mSeconds = (SInt16)(secs % 60);
    out->mMinutes = (SInt16)(secs / 60 % 60);
    out->mHours = (SInt16)(secs / 3600);
}

static CAClockSeconds smpte_to_seconds(const SMPTETime *t)
{
    const struct smpte_kind *k = &smpte_kinds[t->mType < SMPTE_KINDS ? t->mType : 0];
    SInt64 minutes = (SInt64)t->mHours * 60 + t->mMinutes;
    SInt64 whole = (minutes * 60 + t->mSeconds) * k->nominal + t->mFrames;
    if (k->drop)
        whole -= k->drop * (minutes - minutes / 10);
    Float64 frames = (Float64)whole;
    if (t->mSubframeDivisor > 0)
        frames += (Float64)t->mSubframes / t->mSubframeDivisor;
    return frames / k->rate;
}

/* ---- a place on the timeline, in each format --------------------------------- */

static CAClockSeconds now_seconds(CAClockRef c)
{
    if (!c->running)
        return c->start;
    return c->start + (Float64)(ca_now() - c->started_at) / 1e9 * c->rate;
}

/* The host time at which the clock is, or would be, at s. */
static UInt64 host_at(CAClockRef c, CAClockSeconds s)
{
    UInt64 base = c->running ? c->started_at : ca_now();
    Float64 ahead = (s - c->start) / c->rate * 1e9;
    if (ahead < 0 && (UInt64)(-ahead) > base)
        return 0;
    return (UInt64)((Float64)base + ahead);
}

static OSStatus from_seconds(CAClockRef c, CAClockSeconds s, CAClockTimeFormat format, CAClockTime *out)
{
    memset(out, 0, sizeof *out);
    out->format = format;
    switch (format) {
    case kCAClockTimeFormat_Seconds: out->time.seconds = s; break;
    case kCAClockTimeFormat_Samples: out->time.samples = s * c->sample_rate; break;
    case kCAClockTimeFormat_Beats: out->time.beats = seconds_to_beats(c, s); break;
    case kCAClockTimeFormat_SMPTESeconds: out->time.seconds = s + c->smpte_offset; break;
    case kCAClockTimeFormat_SMPTETime: seconds_to_smpte(c->smpte_format, s + c->smpte_offset, 80, &out->time.smpte); break;
    case kCAClockTimeFormat_HostTime: out->time.hostTime = host_at(c, s); break;
    case kCAClockTimeFormat_AbsoluteSeconds: out->time.seconds = (Float64)host_at(c, s) / 1e9; break;
    default: return kCAClock_InvalidTimeFormatError;
    }
    return noErr;
}

static OSStatus to_seconds(CAClockRef c, const CAClockTime *in, CAClockSeconds *s)
{
    switch (in->format) {
    case kCAClockTimeFormat_Seconds: *s = in->time.seconds; break;
    case kCAClockTimeFormat_Samples: *s = in->time.samples / c->sample_rate; break;
    case kCAClockTimeFormat_Beats: *s = beats_to_seconds(c, in->time.beats); break;
    case kCAClockTimeFormat_SMPTESeconds: *s = in->time.seconds - c->smpte_offset; break;
    case kCAClockTimeFormat_SMPTETime: *s = smpte_to_seconds(&in->time.smpte) - c->smpte_offset; break;
    case kCAClockTimeFormat_HostTime:
    case kCAClockTimeFormat_AbsoluteSeconds: {
        Float64 host = in->format == kCAClockTimeFormat_HostTime ? (Float64)in->time.hostTime : in->time.seconds * 1e9;
        Float64 base = (Float64)(c->running ? c->started_at : ca_now());
        *s = c->start + (host - base) / 1e9 * c->rate;
        break;
    }
    default: return kCAClock_InvalidTimeFormatError;
    }
    return noErr;
}

/* The rate an output unit or a device plays at, for times in samples. */
static void read_sample_rate(CAClockRef c)
{
    Float64 rate = 0;
    UInt32 size = sizeof rate;
    if (c->timebase == kCAClockTimebase_AudioOutputUnit && c->timebase_source_size == sizeof(AudioUnit)) {
        AudioStreamBasicDescription d;
        UInt32 dsize = sizeof d;
        AudioUnit unit = (AudioUnit)(uintptr_t)c->timebase_source;
        if (unit && AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &d, &dsize) == noErr)
            rate = d.mSampleRate;
    } else if (c->timebase == kCAClockTimebase_AudioDevice && c->timebase_source_size == sizeof(AudioDeviceID)) {
        AudioObjectPropertyAddress a = {kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, 0};
        if (AudioObjectGetPropertyData((AudioDeviceID)c->timebase_source, &a, 0, NULL, &size, &rate) != noErr)
            rate = 0;
    }
    if (rate > 0)
        c->sample_rate = rate;
}

/* ---- the calls ---------------------------------------------------------------- */

OSStatus CAClockNew(UInt32 inReservedFlags, CAClockRef *outCAClock)
{
    if (!outCAClock) return paramErr;
    CAClockRef c = calloc(1, sizeof *c);
    if (!c) return -108; /* memFullErr */
    c->magic = CLOCK_MAGIC;
    pthread_mutex_init(&c->lock, NULL);
    c->timebase = kCAClockTimebase_HostTime;
    c->sync_mode = kCAClockSyncMode_Internal;
    c->smpte_format = kSMPTETimeType30;
    c->sample_rate = 44100;
    c->rate = 1;
    c->freewheel = 1;
    c->tempo = malloc(sizeof *c->tempo);
    c->tempo[0] = (CATempoMapEntry){0, 120};
    c->tempo_count = 1;
    c->meter = malloc(sizeof *c->meter);
    c->meter[0] = (CAMeterTrackEntry){0, 4, 4};
    c->meter_count = 1;
    *outCAClock = c;
    return noErr;
}

OSStatus CAClockDispose(CAClockRef c)
{
    if (!valid(c)) return paramErr;
    c->magic = 0;
    if (c->name) CFRelease(c->name);
    if (c->midi_clock_destinations) CFRelease(c->midi_clock_destinations);
    if (c->mtc_destinations) CFRelease(c->mtc_destinations);
    free(c->tempo);
    free(c->meter);
    pthread_mutex_destroy(&c->lock);
    free(c);
    return noErr;
}

static UInt32 property_size(CAClockRef c, CAClockPropertyID id)
{
    switch (id) {
    case kCAClockProperty_InternalTimebase:
    case kCAClockProperty_SyncMode:
    case kCAClockProperty_SMPTEFormat:
    case kCAClockProperty_SendMIDISPP: return sizeof(UInt32);
    case kCAClockProperty_TimebaseSource: return c->timebase_source_size ? c->timebase_source_size : sizeof(UInt32);
    case kCAClockProperty_SyncSource: return c->sync_source_size ? c->sync_source_size : sizeof(void *);
    case kCAClockProperty_SMPTEOffset:
    case kCAClockProperty_MTCFreewheelTime: return sizeof(CAClockSeconds);
    case kCAClockProperty_MIDIClockDestinations:
    case kCAClockProperty_MTCDestinations:
    case kCAClockProperty_Name: return sizeof(CFTypeRef);
    case kCAClockProperty_TempoMap: return c->tempo_count * sizeof(CATempoMapEntry);
    case kCAClockProperty_MeterTrack: return c->meter_count * sizeof(CAMeterTrackEntry);
    }
    return 0;
}

OSStatus CAClockGetPropertyInfo(CAClockRef c, CAClockPropertyID inPropertyID, UInt32 *outSize, Boolean *outWritable)
{
    if (!valid(c)) return paramErr;
    UInt32 size = property_size(c, inPropertyID);
    if (!size) return kCAClock_UnknownPropertyError;
    if (outSize) *outSize = size;
    if (outWritable) *outWritable = 1;
    return noErr;
}

OSStatus CAClockGetProperty(CAClockRef c, CAClockPropertyID inPropertyID, UInt32 *ioPropertyDataSize, void *outPropertyData)
{
    if (!valid(c) || !ioPropertyDataSize || !outPropertyData) return paramErr;
    pthread_mutex_lock(&c->lock);
    UInt32 size = property_size(c, inPropertyID);
    OSStatus err = noErr;
    if (!size)
        err = kCAClock_UnknownPropertyError;
    else if (*ioPropertyDataSize < size)
        err = kCAClock_InvalidPropertySizeError;
    else {
        const void *from = NULL;
        CFTypeRef object = NULL;
        switch (inPropertyID) {
        case kCAClockProperty_InternalTimebase: from = &c->timebase; break;
        case kCAClockProperty_TimebaseSource: from = &c->timebase_source; break;
        case kCAClockProperty_SyncMode: from = &c->sync_mode; break;
        case kCAClockProperty_SyncSource: from = &c->sync_source; break;
        case kCAClockProperty_SMPTEFormat: from = &c->smpte_format; break;
        case kCAClockProperty_SMPTEOffset: from = &c->smpte_offset; break;
        case kCAClockProperty_MTCFreewheelTime: from = &c->freewheel; break;
        case kCAClockProperty_SendMIDISPP: from = &c->send_spp; break;
        case kCAClockProperty_TempoMap: from = c->tempo; break;
        case kCAClockProperty_MeterTrack: from = c->meter; break;
        /* the caller owns what it is given, as with other Core Audio objects */
        case kCAClockProperty_Name: object = c->name; break;
        case kCAClockProperty_MIDIClockDestinations: object = c->midi_clock_destinations; break;
        case kCAClockProperty_MTCDestinations: object = c->mtc_destinations; break;
        }
        if (from)
            memcpy(outPropertyData, from, size);
        else {
            if (object) CFRetain(object);
            memcpy(outPropertyData, &object, sizeof object);
        }
        *ioPropertyDataSize = size;
    }
    pthread_mutex_unlock(&c->lock);
    return err;
}

static void keep(CFTypeRef *slot, const void *data)
{
    CFTypeRef object;
    memcpy(&object, data, sizeof object);
    if (object) CFRetain(object);
    if (*slot) CFRelease(*slot);
    *slot = object;
}

OSStatus CAClockSetProperty(CAClockRef c, CAClockPropertyID inPropertyID, UInt32 inPropertyDataSize, const void *inPropertyData)
{
    if (!valid(c) || !inPropertyData) return paramErr;
    OSStatus err = noErr;
    UInt32 word = 0;
    if (inPropertyDataSize >= sizeof word) memcpy(&word, inPropertyData, sizeof word);
    pthread_mutex_lock(&c->lock);
    switch (inPropertyID) {
    case kCAClockProperty_InternalTimebase:
        if (inPropertyDataSize != sizeof word) err = kCAClock_InvalidPropertySizeError;
        else if (word != kCAClockTimebase_HostTime && word != kCAClockTimebase_AudioDevice &&
                 word != kCAClockTimebase_AudioOutputUnit) err = kCAClock_InvalidTimebaseError;
        else {
            c->timebase = word;
            c->timebase_source = 0;
            c->timebase_source_size = 0;
        }
        break;
    case kCAClockProperty_TimebaseSource:
        if (c->timebase == kCAClockTimebase_HostTime) err = kCAClock_InvalidTimebaseSourceError;
        else if (inPropertyDataSize != (c->timebase == kCAClockTimebase_AudioDevice ? sizeof(AudioDeviceID) : sizeof(AudioUnit)))
            err = kCAClock_InvalidPropertySizeError;
        else {
            c->timebase_source = 0;
            memcpy(&c->timebase_source, inPropertyData, inPropertyDataSize);
            c->timebase_source_size = inPropertyDataSize;
            read_sample_rate(c);
        }
        break;
    case kCAClockProperty_SyncMode:
        if (inPropertyDataSize != sizeof word) err = kCAClock_InvalidPropertySizeError;
        else if (word != kCAClockSyncMode_Internal && word != kCAClockSyncMode_MIDIClockTransport &&
                 word != kCAClockSyncMode_MTCTransport) err = kCAClock_InvalidSyncModeError;
        else c->sync_mode = word;
        break;
    case kCAClockProperty_SyncSource:
        if (inPropertyDataSize != sizeof(UInt32) && inPropertyDataSize != sizeof(void *)) err = kCAClock_InvalidPropertySizeError;
        else {
            c->sync_source = 0;
            memcpy(&c->sync_source, inPropertyData, inPropertyDataSize);
            c->sync_source_size = inPropertyDataSize;
        }
        break;
    case kCAClockProperty_SMPTEFormat:
        if (inPropertyDataSize != sizeof word) err = kCAClock_InvalidPropertySizeError;
        else if (word >= SMPTE_KINDS) err = kCAClock_InvalidSMPTEFormatError;
        else c->smpte_format = word;
        break;
    case kCAClockProperty_SMPTEOffset:
    case kCAClockProperty_MTCFreewheelTime:
        if (inPropertyDataSize != sizeof(CAClockSeconds)) err = kCAClock_InvalidPropertySizeError;
        else memcpy(inPropertyID == kCAClockProperty_SMPTEOffset ? &c->smpte_offset : &c->freewheel, inPropertyData,
                    sizeof(CAClockSeconds));
        break;
    case kCAClockProperty_SendMIDISPP:
        if (inPropertyDataSize != sizeof word) err = kCAClock_InvalidPropertySizeError;
        else c->send_spp = word;
        break;
    case kCAClockProperty_Name:
    case kCAClockProperty_MIDIClockDestinations:
    case kCAClockProperty_MTCDestinations:
        if (inPropertyDataSize != sizeof(CFTypeRef)) err = kCAClock_InvalidPropertySizeError;
        else keep(inPropertyID == kCAClockProperty_Name ? (CFTypeRef *)&c->name
                  : inPropertyID == kCAClockProperty_MTCDestinations ? (CFTypeRef *)&c->mtc_destinations
                                                                     : (CFTypeRef *)&c->midi_clock_destinations,
                  inPropertyData);
        break;
    case kCAClockProperty_TempoMap: {
        UInt32 n = inPropertyDataSize / sizeof(CATempoMapEntry);
        const CATempoMapEntry *e = inPropertyData;
        if (!n || inPropertyDataSize % sizeof(CATempoMapEntry)) { err = kCAClock_InvalidPropertySizeError; break; }
        for (UInt32 i = 0; i < n && !err; i++)
            if (!(e[i].tempoBPM > 0) || (i ? e[i].beats <= e[i - 1].beats : e[i].beats != 0)) err = paramErr;
        if (err) break;
        CATempoMapEntry *copy = malloc(inPropertyDataSize);
        memcpy(copy, e, inPropertyDataSize);
        free(c->tempo);
        c->tempo = copy;
        c->tempo_count = n;
        break;
    }
    case kCAClockProperty_MeterTrack: {
        UInt32 n = inPropertyDataSize / sizeof(CAMeterTrackEntry);
        const CAMeterTrackEntry *e = inPropertyData;
        if (!n || inPropertyDataSize % sizeof(CAMeterTrackEntry)) { err = kCAClock_InvalidPropertySizeError; break; }
        for (UInt32 i = 0; i < n && !err; i++)
            if (!e[i].meterNumer || !e[i].meterDenom || (i ? e[i].beats <= e[i - 1].beats : e[i].beats != 0)) err = paramErr;
        if (err) break;
        CAMeterTrackEntry *copy = malloc(inPropertyDataSize);
        memcpy(copy, e, inPropertyDataSize);
        free(c->meter);
        c->meter = copy;
        c->meter_count = n;
        break;
    }
    default: err = kCAClock_UnknownPropertyError;
    }
    pthread_mutex_unlock(&c->lock);
    if (!err)
        tell(c, kCAClockMessage_PropertyChanged, &inPropertyID);
    return err;
}

OSStatus CAClockAddListener(CAClockRef c, CAClockListenerProc inListenerProc, void *inUserData)
{
    if (!valid(c) || !inListenerProc) return paramErr;
    OSStatus err = noErr;
    pthread_mutex_lock(&c->lock);
    if (c->listener_count == MAX_LISTENERS)
        err = -108;
    else
        c->listeners[c->listener_count++] = (struct listener){inListenerProc, inUserData};
    pthread_mutex_unlock(&c->lock);
    return err;
}

OSStatus CAClockRemoveListener(CAClockRef c, CAClockListenerProc inListenerProc, void *inUserData)
{
    if (!valid(c)) return paramErr;
    OSStatus err = paramErr;
    pthread_mutex_lock(&c->lock);
    for (int i = 0; i < c->listener_count; i++)
        if (c->listeners[i].proc == inListenerProc && c->listeners[i].user == inUserData) {
            memmove(&c->listeners[i], &c->listeners[i + 1], (c->listener_count - i - 1) * sizeof c->listeners[0]);
            c->listener_count--;
            err = noErr;
            break;
        }
    pthread_mutex_unlock(&c->lock);
    return err;
}

OSStatus CAClockSetCurrentTime(CAClockRef c, const CAClockTime *inTime)
{
    if (!valid(c) || !inTime) return paramErr;
    pthread_mutex_lock(&c->lock);
    OSStatus err = noErr;
    CAClockSeconds s = 0;
    /* a running clock can't be moved, and a stopped one has no host time to be at */
    if (c->running || inTime->format == kCAClockTimeFormat_HostTime || inTime->format == kCAClockTimeFormat_AbsoluteSeconds)
        err = kCAClock_CannotSetTimeError;
    else
        err = to_seconds(c, inTime, &s);
    if (!err)
        c->start = s;
    pthread_mutex_unlock(&c->lock);
    if (!err)
        tell(c, kCAClockMessage_StartTimeSet, NULL);
    return err;
}

OSStatus CAClockGetCurrentTime(CAClockRef c, CAClockTimeFormat inTimeFormat, CAClockTime *outTime)
{
    if (!valid(c) || !outTime) return paramErr;
    pthread_mutex_lock(&c->lock);
    OSStatus err = from_seconds(c, now_seconds(c), inTimeFormat, outTime);
    pthread_mutex_unlock(&c->lock);
    return err;
}

OSStatus CAClockGetStartTime(CAClockRef c, CAClockTimeFormat inTimeFormat, CAClockTime *outTime)
{
    if (!valid(c) || !outTime) return paramErr;
    pthread_mutex_lock(&c->lock);
    OSStatus err = from_seconds(c, c->start, inTimeFormat, outTime);
    pthread_mutex_unlock(&c->lock);
    return err;
}

OSStatus CAClockTranslateTime(CAClockRef c, const CAClockTime *inTime, CAClockTimeFormat inOutputTimeFormat, CAClockTime *outTime)
{
    if (!valid(c) || !inTime || !outTime) return paramErr;
    pthread_mutex_lock(&c->lock);
    CAClockSeconds s = 0;
    OSStatus err = to_seconds(c, inTime, &s);
    if (!err)
        err = from_seconds(c, s, inOutputTimeFormat, outTime);
    pthread_mutex_unlock(&c->lock);
    return err;
}

OSStatus CAClockStart(CAClockRef c)
{
    if (!valid(c)) return paramErr;
    pthread_mutex_lock(&c->lock);
    int started = !c->running;
    if (started) {
        read_sample_rate(c);
        c->started_at = ca_now();
        c->running = 1;
        c->armed = 0;
    }
    pthread_mutex_unlock(&c->lock);
    if (started)
        tell(c, kCAClockMessage_Started, NULL);
    return noErr;
}

OSStatus CAClockStop(CAClockRef c)
{
    if (!valid(c)) return paramErr;
    pthread_mutex_lock(&c->lock);
    int stopped = c->running;
    c->running = 0;
    pthread_mutex_unlock(&c->lock);
    if (stopped)
        tell(c, kCAClockMessage_Stopped, NULL);
    return noErr;
}

/* Arming waits for another device's clock to start this one, which Ferry
 * doesn't follow: the clock is armed and stays so. */
OSStatus CAClockArm(CAClockRef c)
{
    if (!valid(c)) return paramErr;
    if (c->sync_mode == kCAClockSyncMode_Internal) return kCAClock_InvalidSyncModeError;
    pthread_mutex_lock(&c->lock);
    int armed = !c->armed && !c->running;
    if (armed) c->armed = 1;
    pthread_mutex_unlock(&c->lock);
    if (armed)
        tell(c, kCAClockMessage_Armed, NULL);
    return noErr;
}

OSStatus CAClockDisarm(CAClockRef c)
{
    if (!valid(c)) return paramErr;
    pthread_mutex_lock(&c->lock);
    int disarmed = c->armed;
    c->armed = 0;
    pthread_mutex_unlock(&c->lock);
    if (disarmed)
        tell(c, kCAClockMessage_Disarmed, NULL);
    return noErr;
}

OSStatus CAClockSetPlayRate(CAClockRef c, Float64 inPlayRate)
{
    if (!valid(c)) return paramErr;
    if (!(inPlayRate > 0) || !isfinite(inPlayRate)) return kCAClock_InvalidPlayRateError;
    pthread_mutex_lock(&c->lock);
    if (c->running) {
        /* go on from here at the new rate */
        UInt64 now = ca_now();
        c->start += (Float64)(now - c->started_at) / 1e9 * c->rate;
        c->started_at = now;
    }
    c->rate = inPlayRate;
    pthread_mutex_unlock(&c->lock);
    return noErr;
}

OSStatus CAClockGetPlayRate(CAClockRef c, Float64 *outPlayRate)
{
    if (!valid(c) || !outPlayRate) return paramErr;
    *outPlayRate = c->rate;
    return noErr;
}

OSStatus CAClockGetCurrentTempo(CAClockRef c, CAClockTempo *outTempo, CAClockTime *outTimestamp)
{
    if (!valid(c) || !outTempo) return paramErr;
    pthread_mutex_lock(&c->lock);
    CAClockSeconds s = now_seconds(c);
    CAClockBeats b = seconds_to_beats(c, s);
    UInt32 i = c->tempo_count - 1;
    while (i > 0 && c->tempo[i].beats > b)
        i--;
    *outTempo = c->tempo[i].tempoBPM;
    if (outTimestamp)
        from_seconds(c, s, kCAClockTimeFormat_HostTime, outTimestamp);
    pthread_mutex_unlock(&c->lock);
    return noErr;
}

/* A tempo set by hand replaces the map from where the clock is: beats
 * already counted stay, and the ones to come take the new tempo. */
OSStatus CAClockSetCurrentTempo(CAClockRef c, CAClockTempo inTempo, const CAClockTime *inTimestamp)
{
    if (!valid(c)) return paramErr;
    if (!(inTempo > 0) || !isfinite(inTempo)) return paramErr;
    pthread_mutex_lock(&c->lock);
    CAClockSeconds s = now_seconds(c);
    if (inTimestamp && to_seconds(c, inTimestamp, &s) != noErr)
        s = now_seconds(c);
    CAClockBeats b = seconds_to_beats(c, s);
    UInt32 n = 0;
    while (n < c->tempo_count && c->tempo[n].beats < b)
        n++;
    if (n == 0 || b <= 0) {
        c->tempo[0] = (CATempoMapEntry){0, inTempo};
        c->tempo_count = 1;
    } else {
        c->tempo = realloc(c->tempo, (n + 1) * sizeof *c->tempo);
        c->tempo[n] = (CATempoMapEntry){b, inTempo};
        c->tempo_count = n + 1;
    }
    pthread_mutex_unlock(&c->lock);
    CAClockPropertyID changed = kCAClockProperty_TempoMap;
    tell(c, kCAClockMessage_PropertyChanged, &changed);
    return noErr;
}

OSStatus CAClockSecondsToSMPTETime(CAClockRef c, CAClockSeconds inSeconds, UInt16 inSubframeDivisor, SMPTETime *outSMPTETime)
{
    if (!valid(c) || !outSMPTETime) return paramErr;
    seconds_to_smpte(c->smpte_format, inSeconds, inSubframeDivisor, outSMPTETime);
    return noErr;
}

OSStatus CAClockSMPTETimeToSeconds(CAClockRef c, const SMPTETime *inSMPTETime, CAClockSeconds *outSeconds)
{
    if (!valid(c) || !inSMPTETime || !outSeconds) return paramErr;
    if (inSMPTETime->mType >= SMPTE_KINDS) return kCAClock_InvalidSMPTEFormatError;
    *outSeconds = smpte_to_seconds(inSMPTETime);
    return noErr;
}

/* A bar holds meterNumer notes of 1/meterDenom; a beat here is a quarter
 * note, so one of the meter's own beats is 4/meterDenom of them. Bars and
 * beats are counted from 1. */
OSStatus CAClockBeatsToBarBeatTime(CAClockRef c, CAClockBeats inBeats, UInt16 inSubbeatDivisor, CABarBeatTime *outBarBeatTime)
{
    if (!valid(c) || !outBarBeatTime || !inSubbeatDivisor) return paramErr;
    pthread_mutex_lock(&c->lock);
    if (inBeats < 0) inBeats = 0;
    SInt32 bar = 1;
    UInt32 i = 0;
    for (; i + 1 < c->meter_count && c->meter[i + 1].beats <= inBeats; i++) {
        Float64 bar_length = c->meter[i].meterNumer * 4.0 / c->meter[i].meterDenom;
        bar += (SInt32)ceil((c->meter[i + 1].beats - c->meter[i].beats) / bar_length - 1e-9);
    }
    Float64 unit = 4.0 / c->meter[i].meterDenom;
    Float64 units = (inBeats - c->meter[i].beats) / unit + 1e-9;
    SInt64 whole = (SInt64)floor(units);
    memset(outBarBeatTime, 0, sizeof *outBarBeatTime);
    outBarBeatTime->bar = bar + (SInt32)(whole / c->meter[i].meterNumer);
    outBarBeatTime->beat = (UInt16)(whole % c->meter[i].meterNumer + 1);
    outBarBeatTime->subbeat = (UInt16)floor((units - (Float64)whole) * inSubbeatDivisor);
    outBarBeatTime->subbeatDivisor = inSubbeatDivisor;
    pthread_mutex_unlock(&c->lock);
    return noErr;
}

OSStatus CAClockBarBeatTimeToBeats(CAClockRef c, const CABarBeatTime *inBarBeatTime, CAClockBeats *outBeats)
{
    if (!valid(c) || !inBarBeatTime || !outBeats) return paramErr;
    if (inBarBeatTime->bar < 1 || inBarBeatTime->beat < 1) return kCAClock_InvalidUnitError;
    pthread_mutex_lock(&c->lock);
    SInt32 bar = 1;
    UInt32 i = 0;
    for (; i + 1 < c->meter_count; i++) {
        Float64 bar_length = c->meter[i].meterNumer * 4.0 / c->meter[i].meterDenom;
        SInt32 bars = (SInt32)ceil((c->meter[i + 1].beats - c->meter[i].beats) / bar_length - 1e-9);
        if (bar + bars > inBarBeatTime->bar)
            break;
        bar += bars;
    }
    Float64 unit = 4.0 / c->meter[i].meterDenom;
    Float64 units = (Float64)(inBarBeatTime->bar - bar) * c->meter[i].meterNumer + (inBarBeatTime->beat - 1);
    if (inBarBeatTime->subbeatDivisor)
        units += (Float64)inBarBeatTime->subbeat / inBarBeatTime->subbeatDivisor;
    *outBeats = c->meter[i].beats + units * unit;
    pthread_mutex_unlock(&c->lock);
    return noErr;
}

/* MIDI clock and time code from another device would move a clock that
 * follows them; Ferry's clocks keep their own time, so the packets are
 * taken and nothing moves. */
OSStatus CAClockParseMIDI(CAClockRef c, const struct MIDIPacketList *inMIDIPacketList)
{
    if (!valid(c) || !inMIDIPacketList) return paramErr;
    return noErr;
}
