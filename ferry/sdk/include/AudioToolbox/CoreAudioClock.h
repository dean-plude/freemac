/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: Core Audio Clock (freemac 1.439, Ferry 0.255.0), the clock a
 * program starts, stops and moves along its own timeline, and reads in
 * seconds, samples, beats, host time or SMPTE time. Written from Apple's
 * public documentation of Core Audio Clock; not Apple's header. */
#ifndef _FERRY_COREAUDIOCLOCK_H_
#define _FERRY_COREAUDIOCLOCK_H_
#include <CoreAudioTypes/CoreAudioTypes.h>
#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OpaqueCAClock *CAClockRef;
typedef Float64 CAClockBeats;
typedef Float64 CAClockTempo;   /* beats a minute */
typedef Float64 CAClockSamples;
typedef Float64 CAClockSeconds;

typedef UInt32 CAClockPropertyID;
enum {
    kCAClockProperty_InternalTimebase = 'intb',      /* CAClockTimebase */
    kCAClockProperty_TimebaseSource = 'itbs',        /* an AudioDeviceID or an AudioUnit */
    kCAClockProperty_SyncMode = 'synm',              /* CAClockSyncMode */
    kCAClockProperty_SyncSource = 'syns',
    kCAClockProperty_SMPTEFormat = 'smpf',           /* SMPTETimeType */
    kCAClockProperty_SMPTEOffset = 'smpo',           /* CAClockSeconds */
    kCAClockProperty_MIDIClockDestinations = 'mbcd',
    kCAClockProperty_MTCDestinations = 'mtcd',
    kCAClockProperty_MTCFreewheelTime = 'mtfw',      /* CAClockSeconds */
    kCAClockProperty_TempoMap = 'tmpo',              /* CATempoMapEntry[] */
    kCAClockProperty_MeterTrack = 'metr',            /* CAMeterTrackEntry[] */
    kCAClockProperty_Name = 'name',                  /* CFStringRef */
    kCAClockProperty_SendMIDISPP = 'mspp',           /* UInt32 */
};

typedef UInt32 CAClockTimebase;
enum {
    kCAClockTimebase_HostTime = 'host',
    kCAClockTimebase_AudioDevice = 'audi',
    kCAClockTimebase_AudioOutputUnit = 'auou',
};

typedef UInt32 CAClockSyncMode;
enum {
    kCAClockSyncMode_Internal = 'intr',
    kCAClockSyncMode_MIDIClockTransport = 'mclk',
    kCAClockSyncMode_MTCTransport = 'mmtc',
};

typedef UInt32 CAClockTimeFormat;
enum {
    kCAClockTimeFormat_HostTime = 'host',
    kCAClockTimeFormat_Samples = 'samp',
    kCAClockTimeFormat_Beats = 'beat',
    kCAClockTimeFormat_Seconds = 'secs',
    kCAClockTimeFormat_SMPTESeconds = 'smps',
    kCAClockTimeFormat_SMPTETime = 'smpt',
    kCAClockTimeFormat_AbsoluteSeconds = 'asec',
};

typedef UInt32 CAClockMessage;
enum {
    kCAClockMessage_StartTimeSet = 'stim',
    kCAClockMessage_Started = 'strt',
    kCAClockMessage_Stopped = 'stop',
    kCAClockMessage_Armed = 'armd',
    kCAClockMessage_Disarmed = 'darm',
    kCAClockMessage_PropertyChanged = 'pchg',
    kCAClockMessage_WrongSMPTEFormat = '?smp',
};

enum {
    kCAClock_UnknownPropertyError = -66816,
    kCAClock_InvalidPropertySizeError = -66815,
    kCAClock_InvalidTimeFormatError = -66814,
    kCAClock_InvalidSyncModeError = -66813,
    kCAClock_InvalidSyncSourceError = -66812,
    kCAClock_InvalidTimebaseError = -66811,
    kCAClock_InvalidTimebaseSourceError = -66810,
    kCAClock_InvalidSMPTEFormatError = -66809,
    kCAClock_InvalidSMPTEOffsetError = -66808,
    kCAClock_InvalidUnitError = -66807,
    kCAClock_InvalidPlayRateError = -66806,
    kCAClock_CannotSetTimeError = -66805,
};

typedef struct CAClockTime {
    CAClockTimeFormat format;
    UInt32 reserved;
    union {
        UInt64 hostTime;
        CAClockSamples samples;
        CAClockBeats beats;
        CAClockSeconds seconds;
        SMPTETime smpte;
    } time;
} CAClockTime;

typedef struct CATempoMapEntry {
    CAClockBeats beats;
    CAClockTempo tempoBPM;
} CATempoMapEntry;

typedef struct CAMeterTrackEntry {
    CAClockBeats beats;
    UInt16 meterNumer;
    UInt16 meterDenom;
} CAMeterTrackEntry;

#ifndef _FERRY_CABARBEATTIME_
#define _FERRY_CABARBEATTIME_
typedef struct CABarBeatTime {
    SInt32 bar;
    UInt16 beat;
    UInt16 subbeat;
    UInt16 subbeatDivisor;
    UInt16 reserved;
} CABarBeatTime;
#endif

struct MIDIPacketList;

typedef void (*CAClockListenerProc)(void *userData, CAClockMessage message, const void *param);

OSStatus CAClockNew(UInt32 inReservedFlags, CAClockRef *outCAClock);
OSStatus CAClockDispose(CAClockRef inCAClock);
OSStatus CAClockGetPropertyInfo(CAClockRef inCAClock, CAClockPropertyID inPropertyID, UInt32 *outSize,
                                Boolean *outWritable);
OSStatus CAClockGetProperty(CAClockRef inCAClock, CAClockPropertyID inPropertyID, UInt32 *ioPropertyDataSize,
                            void *outPropertyData);
OSStatus CAClockSetProperty(CAClockRef inCAClock, CAClockPropertyID inPropertyID, UInt32 inPropertyDataSize,
                            const void *inPropertyData);
OSStatus CAClockAddListener(CAClockRef inCAClock, CAClockListenerProc inListenerProc, void *inUserData);
OSStatus CAClockRemoveListener(CAClockRef inCAClock, CAClockListenerProc inListenerProc, void *inUserData);
OSStatus CAClockSetCurrentTime(CAClockRef inCAClock, const CAClockTime *inTime);
OSStatus CAClockGetCurrentTime(CAClockRef inCAClock, CAClockTimeFormat inTimeFormat, CAClockTime *outTime);
OSStatus CAClockGetStartTime(CAClockRef inCAClock, CAClockTimeFormat inTimeFormat, CAClockTime *outTime);
OSStatus CAClockTranslateTime(CAClockRef inCAClock, const CAClockTime *inTime, CAClockTimeFormat inOutputTimeFormat,
                              CAClockTime *outTime);
OSStatus CAClockStart(CAClockRef inCAClock);
OSStatus CAClockStop(CAClockRef inCAClock);
OSStatus CAClockArm(CAClockRef inCAClock);
OSStatus CAClockDisarm(CAClockRef inCAClock);
OSStatus CAClockSetPlayRate(CAClockRef inCAClock, Float64 inPlayRate);
OSStatus CAClockGetPlayRate(CAClockRef inCAClock, Float64 *outPlayRate);
OSStatus CAClockGetCurrentTempo(CAClockRef inCAClock, CAClockTempo *outTempo, CAClockTime *outTimestamp);
OSStatus CAClockSetCurrentTempo(CAClockRef inCAClock, CAClockTempo inTempo, const CAClockTime *inTimestamp);
OSStatus CAClockSecondsToSMPTETime(CAClockRef inCAClock, CAClockSeconds inSeconds, UInt16 inSubframeDivisor,
                                   SMPTETime *outSMPTETime);
OSStatus CAClockSMPTETimeToSeconds(CAClockRef inCAClock, const SMPTETime *inSMPTETime, CAClockSeconds *outSeconds);
OSStatus CAClockBeatsToBarBeatTime(CAClockRef inCAClock, CAClockBeats inBeats, UInt16 inSubbeatDivisor,
                                   CABarBeatTime *outBarBeatTime);
OSStatus CAClockBarBeatTimeToBeats(CAClockRef inCAClock, const CABarBeatTime *inBarBeatTime, CAClockBeats *outBeats);
OSStatus CAClockParseMIDI(CAClockRef inCAClock, const struct MIDIPacketList *inMIDIPacketList);

#ifdef __cplusplus
}
#endif
#endif
