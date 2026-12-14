/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's AVFoundation: movies and their player (freemac 1.410, Ferry
 * 0.226.0), served under AVFoundation's name from AppKit's file. Written
 * for freemac from Apple's public API documentation; see
 * sdk/include/AVFoundation/AVPlayer.h.
 *
 * The work is done by this system's GStreamer, through src/player.c
 * (ferry_movie.h). An AVAsset is looked over (its length, its tracks and
 * their languages, its picture size) the first time a program asks, on a
 * queue of its own for loadValuesAsynchronouslyForKeys:, or at once when
 * it reads a value it hasn't loaded. An AVPlayerItem gets a GStreamer
 * player of its own when it is given to an AVPlayer, which starts it
 * paused at its start and plays it while the player's rate isn't 0.
 *
 * The player looks at its item from the main run loop (in the common
 * modes, so it plays on while a menu is open or a slider dragged): about
 * 60 times a second while it plays or waits for something, 20 times while
 * it is paused. That is when the item becomes ready, its seeks land and
 * their completion handlers run, it ends (AVPlayerItemDidPlayToEndTime)
 * and the time observers run, and when the newest picture is handed to
 * each AVPlayerLayer showing the player and to the item's video outputs.
 * A picture is a CGImage in the layer's contents, placed by the layer's
 * video gravity.
 *
 * Key-value observing works for the values programs watch: the item's
 * status, duration, tracks, presentation size and buffering values, the
 * player's rate, current item, status and time control status, and the
 * layer's readyForDisplay.
 *
 * Rates other than 0 and 1 play faster or slower (GStreamer keeps the
 * sound's pitch only where its scaletempo is installed); a rate below 0
 * isn't played backwards: the player pauses. Advancing to a next item
 * (AVQueuePlayer) isn't here: at the end the player pauses unless asked
 * to do nothing. */
#import "AInternal.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#include "../src/ferry_movie.h"
#include <math.h>
#include <pthread.h>
#include <string.h>

AVMediaType const AVMediaTypeClosedCaption = @"clcp";
AVMediaCharacteristic const AVMediaCharacteristicVisual = @"public.visual";
AVMediaCharacteristic const AVMediaCharacteristicAudible = @"public.audible";
AVMediaCharacteristic const AVMediaCharacteristicLegible = @"public.legible";
NSString *const AVURLAssetPreferPreciseDurationAndTimingKey = @"AVURLAssetPreferPreciseDurationAndTimingKey";
NSString *const AVMetadataCommonKeyTitle = @"title";
NSString *const AVMetadataCommonKeyArtist = @"artist";
NSNotificationName const AVPlayerItemDidPlayToEndTimeNotification = @"AVPlayerItemDidPlayToEndTimeNotification";
NSNotificationName const AVPlayerItemFailedToPlayToEndTimeNotification =
    @"AVPlayerItemFailedToPlayToEndTimeNotification";
NSNotificationName const AVPlayerItemTimeJumpedNotification = @"AVPlayerItemTimeJumpedNotification";
NSNotificationName const AVPlayerItemPlaybackStalledNotification = @"AVPlayerItemPlaybackStalledNotification";
NSNotificationName const AVPlayerItemNewAccessLogEntryNotification = @"AVPlayerItemNewAccessLogEntryNotification";
NSNotificationName const AVPlayerItemNewErrorLogEntryNotification = @"AVPlayerItemNewErrorLogEntryNotification";
NSString *const AVPlayerItemFailedToPlayToEndTimeErrorKey = @"AVPlayerItemFailedToPlayToEndTimeErrorKey";
AVPlayerWaitingReason const AVPlayerWaitingToMinimizeStallsReason = @"AVPlayerWaitingToMinimizeStallsReason";
AVPlayerWaitingReason const AVPlayerWaitingWhileEvaluatingBufferingRateReason =
    @"AVPlayerWaitingWhileEvaluatingBufferingRateReason";
AVPlayerWaitingReason const AVPlayerWaitingWithNoItemToPlayReason = @"AVPlayerWaitingWithNoItemToPlayReason";
NSNotificationName const AVPlayerRateDidChangeNotification = @"AVPlayerRateDidChangeNotification";
AVLayerVideoGravity const AVLayerVideoGravityResizeAspect = @"AVLayerVideoGravityResizeAspect";
AVLayerVideoGravity const AVLayerVideoGravityResizeAspectFill = @"AVLayerVideoGravityResizeAspectFill";
AVLayerVideoGravity const AVLayerVideoGravityResize = @"AVLayerVideoGravityResize";

/* ---- the calls into src/player.c ---- */

struct fplayer;
static struct {
    int (*available)(void);
    int (*probe)(const char *, struct ferry_movie_info *, char *, int, char *, int, int);
    struct fplayer *(*open)(const char *);
    void (*close)(struct fplayer *);
    int (*poll)(struct fplayer *, struct ferry_movie_info *, int64_t *);
    const uint8_t *(*frame)(struct fplayer *, int *, int *, int *);
    void (*play)(struct fplayer *, int);
    void (*seek)(struct fplayer *, int64_t, int, double);
    void (*volume)(struct fplayer *, double, int);
    void (*choose)(struct fplayer *, int, int);
    void (*language)(struct fplayer *, int, int, char *, int);
    const char *(*error)(struct fplayer *);
} mv;

static BOOL movies(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#define S(f) *(void **)&mv.f = ferry_movie_symbol(#f)
        S(available); S(probe); S(open); S(close); S(poll); S(frame);
        S(play); S(seek); S(volume); S(choose); S(language); S(error);
#undef S
    });
    return mv.available && mv.open;
}

static int64_t ns_of(CMTime t)
{
    if (!CMTIME_IS_NUMERIC(t))
        return 0;
    double s = CMTimeGetSeconds(t);
    return s > 0 ? (int64_t)llround(s * 1e9) : 0;
}

static CMTime time_of(int64_t ns) { return ns < 0 ? kCMTimeInvalid : CMTimeMake(ns, 1000000000); }

static NSError *movie_error(NSInteger code, NSString *why)
{
    return [NSError errorWithDomain:@"AVFoundationErrorDomain" code:code userInfo:@{
        NSLocalizedDescriptionKey : @"The operation could not be completed",
        NSLocalizedFailureReasonErrorKey : why ?: @"The movie can't be played.",
    }];
}

/* the address GStreamer is given: a file's URL, or a web address */
static NSString *uri_of(NSURL *url)
{
    if (!url)
        return nil;
    if ([url isFileURL])
        return [[NSURL fileURLWithPath:[[url path] stringByStandardizingPath]] absoluteString];
    return [url absoluteString];
}

/* ---- tags ---- */

@implementation AVMetadataItem
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (id<NSCopying>)key { return nil; }
- (NSString *)commonKey { return nil; }
- (NSString *)identifier { return nil; }
- (id)value { return nil; }
- (NSString *)stringValue { return nil; }
- (NSNumber *)numberValue { return nil; }
+ (NSArray *)metadataItemsFromArray:(NSArray *)items withKey:(id)key keySpace:(NSString *)keySpace { return @[]; }
+ (NSArray *)metadataItemsFromArray:(NSArray *)items filteredByIdentifier:(NSString *)identifier { return @[]; }
@end

/* ---- tracks ---- */

@interface AVAssetTrack ()
- (instancetype)_initWithAsset:(AVAsset *)asset kind:(int)kind index:(int)index trackID:(int32_t)trackID
                      language:(NSString *)language
                          info:(const struct ferry_movie_info *)info;
@property (readonly) int _ferryKind, _ferryIndex;
@end

@implementation AVAssetTrack {
    AVAsset *_asset; /* not retained: the asset holds its tracks */
    int _kind, _index;
    int32_t _trackID;
    NSString *_language;
    struct ferry_movie_info _info;
}

- (instancetype)_initWithAsset:(AVAsset *)asset kind:(int)kind index:(int)index trackID:(int32_t)trackID
                      language:(NSString *)language
                          info:(const struct ferry_movie_info *)info
{
    if (!(self = [super init]))
        return nil;
    _asset = asset;
    _kind = kind;
    _index = index;
    _trackID = trackID;
    _language = [language copy];
    _info = *info;
    return self;
}

- (void)dealloc
{
    [_language release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (int)_ferryKind { return _kind; }
- (int)_ferryIndex { return _index; }
- (AVAsset *)asset { return _asset; }
- (int32_t)trackID { return _trackID; }

- (AVMediaType)mediaType
{
    return _kind == 0 ? AVMediaTypeVideo : _kind == 1 ? AVMediaTypeAudio : AVMediaTypeSubtitle;
}

- (NSArray *)formatDescriptions { return @[]; }
- (BOOL)isPlayable { return YES; }
- (BOOL)isEnabled { return _kind == 2 ? NO : _index == 0; }
- (BOOL)isSelfContained { return YES; }

- (CMTimeRange)timeRange
{
    return CMTimeRangeMake(kCMTimeZero, _info.duration >= 0 ? time_of(_info.duration) : kCMTimeZero);
}

- (CGSize)naturalSize { return _kind == 0 ? CGSizeMake(_info.width, _info.height) : CGSizeZero; }
- (CGAffineTransform)preferredTransform { return CGAffineTransformIdentity; }
- (float)nominalFrameRate { return _kind == 0 ? (float)_info.fps : 0; }
- (float)estimatedDataRate { return 0; }
- (CMTime)minFrameDuration { return _kind == 0 && _info.fps > 0 ? CMTimeMakeWithSeconds(1 / _info.fps, 600) : kCMTimeInvalid; }
/* a track whose language isn't known is "und", undetermined, as a
 * QuickTime movie's tracks are: HandBrake's player reads it as a code */
- (NSString *)languageCode { return _language ?: @"und"; }
- (NSString *)extendedLanguageTag { return _language; }
- (float)preferredVolume { return 1; }
- (NSArray *)commonMetadata { return @[]; }
- (NSArray *)metadata { return @[]; }

- (BOOL)hasMediaCharacteristic:(AVMediaCharacteristic)c
{
    if ([c isEqualToString:AVMediaCharacteristicVisual])
        return _kind == 0;
    if ([c isEqualToString:AVMediaCharacteristicAudible])
        return _kind == 1;
    if ([c isEqualToString:AVMediaCharacteristicLegible])
        return _kind == 2;
    return NO;
}

- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError **)outError { return AVKeyValueStatusLoaded; }

- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys completionHandler:(void (^)(void))handler
{
    if (handler)
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), handler);
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<AVAssetTrack: %p, trackID = %d, mediaType = %@>", self, _trackID,
                                      [self mediaType]];
}
@end

/* ---- assets ---- */

@interface AVAsset ()
- (BOOL)_ferryLoad;
- (const struct ferry_movie_info *)_ferryInfo;
@end

enum { NOT_LOADED, LOADED, FAILED };

@implementation AVAsset {
@protected
    NSURL *_url;
    pthread_mutex_t _lock;
    int _state;
    struct ferry_movie_info _info;
    NSArray<AVAssetTrack *> *_tracks;
    NSError *_error;
}

+ (instancetype)assetWithURL:(NSURL *)URL { return [AVURLAsset URLAssetWithURL:URL options:nil]; }

- (instancetype)init
{
    if (!(self = [super init]))
        return nil;
    pthread_mutex_init(&_lock, NULL);
    _info.duration = -1;
    return self;
}

- (void)dealloc
{
    [_url release];
    [_tracks release];
    [_error release];
    pthread_mutex_destroy(&_lock);
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone { return [self retain]; }

/* Looks the movie over, once; YES when it could be. */
- (BOOL)_ferryLoad
{
    pthread_mutex_lock(&_lock);
    if (_state == NOT_LOADED) {
        char langs[2048] = "", why[256] = "";
        struct ferry_movie_info info;
        memset(&info, 0, sizeof info);
        NSString *uri = uri_of(_url);
        int r = -1;
        if (!uri)
            snprintf(why, sizeof why, "The movie has no address.");
        else if (!movies() || !mv.available())
            snprintf(why, sizeof why, "This system can't play movies.");
        else
            r = mv.probe([uri UTF8String], &info, langs, sizeof langs, why, sizeof why, 15000);
        if (r == 0) {
            _info = info;
            NSMutableDictionary *codes = [NSMutableDictionary dictionary];
            for (NSString *line in [[NSString stringWithUTF8String:langs] componentsSeparatedByString:@"\n"]) {
                NSArray *parts = [line componentsSeparatedByString:@":"];
                if ([parts count] == 3 && [parts[2] length])
                    codes[[NSString stringWithFormat:@"%@:%@", parts[0], parts[1]]] = parts[2];
            }
            NSMutableArray *tracks = [NSMutableArray array];
            int counts[3] = {info.n_video, info.n_audio, info.n_text};
            int32_t next = 1;
            for (int k = 0; k < 3; k++)
                for (int i = 0; i < counts[k]; i++) {
                    NSString *code = codes[[NSString stringWithFormat:@"%d:%d", k, i]];
                    AVAssetTrack *t = [[AVAssetTrack alloc] _initWithAsset:self kind:k index:i trackID:next++
                                                                  language:code
                                                                      info:&info];
                    [tracks addObject:t];
                    [t release];
                }
            _tracks = [tracks copy];
            _state = LOADED;
        } else {
            _error = [movie_error(-11828, [NSString stringWithUTF8String:why]) retain];
            _tracks = [@[] retain];
            _state = FAILED;
        }
    }
    BOOL ok = _state == LOADED;
    pthread_mutex_unlock(&_lock);
    return ok;
}

- (const struct ferry_movie_info *)_ferryInfo
{
    [self _ferryLoad];
    return &_info;
}

- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError **)outError
{
    pthread_mutex_lock(&_lock);
    int state = _state;
    NSError *err = [[_error retain] autorelease];
    pthread_mutex_unlock(&_lock);
    if (state == NOT_LOADED)
        return AVKeyValueStatusUnknown;
    if (state == FAILED && ![key isEqualToString:@"playable"] && ![key isEqualToString:@"tracks"]) {
        if (outError)
            *outError = err;
        return AVKeyValueStatusFailed;
    }
    return AVKeyValueStatusLoaded;
}

- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys completionHandler:(void (^)(void))handler
{
    [self retain];
    void (^done)(void) = [handler copy];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self _ferryLoad];
        if (done)
            done();
        [done release];
        [self release];
    });
}

- (void)loadTracksWithMediaType:(AVMediaType)mediaType
              completionHandler:(void (^)(NSArray<AVAssetTrack *> *, NSError *))completionHandler
{
    [self loadValuesAsynchronouslyForKeys:@[ @"tracks" ] completionHandler:^{
        if (completionHandler)
            completionHandler([self tracksWithMediaType:mediaType], nil);
    }];
}

- (void)cancelLoading {}

- (CMTime)duration
{
    const struct ferry_movie_info *i = [self _ferryInfo];
    return i->duration >= 0 ? time_of(i->duration) : (_state == LOADED ? kCMTimeIndefinite : kCMTimeZero);
}

- (float)preferredRate { return 1; }
- (float)preferredVolume { return 1; }
- (CGAffineTransform)preferredTransform { return CGAffineTransformIdentity; }

- (CGSize)naturalSize
{
    const struct ferry_movie_info *i = [self _ferryInfo];
    return CGSizeMake(i->width, i->height);
}

- (NSArray<AVAssetTrack *> *)tracks
{
    [self _ferryLoad];
    return _tracks;
}

- (BOOL)isPlayable
{
    const struct ferry_movie_info *i = [self _ferryInfo];
    return _state == LOADED && i->n_video + i->n_audio > 0;
}

- (BOOL)isReadable { return [self isPlayable]; }
- (BOOL)isExportable { return NO; }
- (BOOL)isComposable { return NO; }
- (BOOL)hasProtectedContent { return NO; }
- (BOOL)providesPreciseDurationAndTiming { return YES; }
- (NSArray *)commonMetadata { return @[]; }
- (NSArray *)metadata { return @[]; }
- (NSArray *)availableMetadataFormats { return @[]; }

- (AVAssetTrack *)trackWithTrackID:(int32_t)trackID
{
    for (AVAssetTrack *t in [self tracks])
        if ([t trackID] == trackID)
            return t;
    return nil;
}

- (NSArray<AVAssetTrack *> *)tracksWithMediaType:(AVMediaType)mediaType
{
    NSMutableArray *out = [NSMutableArray array];
    for (AVAssetTrack *t in [self tracks])
        if ([[t mediaType] isEqualToString:mediaType] ||
            ([mediaType isEqualToString:AVMediaTypeText] && [t _ferryKind] == 2))
            [out addObject:t];
    return out;
}

- (NSArray<AVAssetTrack *> *)tracksWithMediaCharacteristic:(AVMediaCharacteristic)c
{
    NSMutableArray *out = [NSMutableArray array];
    for (AVAssetTrack *t in [self tracks])
        if ([t hasMediaCharacteristic:c])
            [out addObject:t];
    return out;
}

- (NSURL *)_ferryURL { return _url; }
@end

@implementation AVURLAsset

+ (instancetype)URLAssetWithURL:(NSURL *)URL options:(NSDictionary *)options
{
    return [[[self alloc] initWithURL:URL options:options] autorelease];
}

- (instancetype)initWithURL:(NSURL *)URL options:(NSDictionary *)options
{
    if (!(self = [super init]))
        return nil;
    _url = [URL copy];
    return self;
}

- (NSURL *)URL { return _url; }

+ (NSArray<NSString *> *)audiovisualTypes
{
    return @[ @"public.mpeg-4", @"com.apple.quicktime-movie", @"public.avi", @"org.webmproject.webm",
              @"org.matroska.mkv", @"public.mp3", @"public.mpeg-4-audio", @"com.microsoft.waveform-audio",
              @"public.aiff-audio", @"org.xiph.flac", @"org.xiph.ogg-audio" ];
}

+ (NSArray<NSString *> *)audiovisualMIMETypes
{
    return @[ @"video/mp4", @"video/quicktime", @"video/x-msvideo", @"video/webm", @"video/x-matroska",
              @"audio/mpeg", @"audio/mp4", @"audio/wav", @"audio/aiff", @"audio/flac", @"audio/ogg" ];
}

+ (BOOL)isPlayableExtendedMIMEType:(NSString *)type
{
    NSString *base = [[[type componentsSeparatedByString:@";"] firstObject]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [[self audiovisualMIMETypes] containsObject:[base lowercaseString]];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<AVURLAsset: %p, URL = %@>", self, _url];
}
@end

/* ---- the player's items ---- */

@class AVPlayerItemTrack;
@interface AVPlayerItemTrack ()
- (instancetype)_initWithItem:(AVPlayerItem *)item track:(AVAssetTrack *)track;
@end

@interface AVPlayerItemVideoOutput ()
- (void)_ferryTake:(const uint8_t *)pixels width:(int)w height:(int)h stride:(int)stride time:(CMTime)t;
@end

@interface AVPlayer (FerryItemCalls)
- (void)_ferryWake;
@end

@interface AVPlayerItem ()
- (void)_ferryAttach:(AVPlayer *)player;
- (void)_ferryDetach;
- (struct fplayer *)_ferryHost;
- (int)_ferryTick:(int64_t *)position;
- (BOOL)_ferryReady;
- (void)_ferryTrack:(AVPlayerItemTrack *)track enabled:(BOOL)enabled;
- (void)_ferryFrame:(const uint8_t *)pixels width:(int)w height:(int)h stride:(int)stride;
@end

@implementation AVPlayerItemTrack {
    AVPlayerItem *_item; /* not retained */
    AVAssetTrack *_track;
    BOOL _enabled;
}

- (instancetype)_initWithItem:(AVPlayerItem *)item track:(AVAssetTrack *)track
{
    if (!(self = [super init]))
        return nil;
    _item = item;
    _track = [track retain];
    _enabled = [track isEnabled];
    return self;
}

- (void)dealloc
{
    [_track release];
    [super dealloc];
}

- (AVAssetTrack *)assetTrack { return _track; }
- (BOOL)isEnabled { return _enabled; }
- (float)currentVideoFrameRate { return [_track nominalFrameRate]; }

- (void)_ferrySetEnabledQuietly:(BOOL)enabled { _enabled = enabled; }

- (void)setEnabled:(BOOL)enabled
{
    if (enabled == _enabled)
        return;
    _enabled = enabled;
    [_item _ferryTrack:self enabled:enabled];
}
@end

@implementation AVPlayerItem {
    AVAsset *_asset;
    AVPlayer *_player; /* not retained: the player holds its item */
    struct fplayer *_host;
    AVPlayerItemStatus _status;
    NSError *_error;
    NSArray<AVPlayerItemTrack *> *_tracks;
    NSMutableArray *_outputs;
    struct ferry_movie_info _info;
    int64_t _position, _wantedAt;
    BOOL _ready, _ended, _seekWanted, _seekExact;
    NSMutableArray *_seekHandlers; /* of the seek under way */
    CMTime _forwardEnd, _reverseEnd;
    NSTimeInterval _forwardBuffer;
    double _peakBitRate;
    NSString *_pitch;
}

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key
{
    static NSSet *mine;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        mine = [[NSSet alloc] initWithArray:@[ @"status", @"error", @"tracks", @"duration", @"presentationSize",
                                               @"playbackLikelyToKeepUp", @"playbackBufferFull",
                                               @"playbackBufferEmpty", @"loadedTimeRanges", @"seekableTimeRanges" ]];
    });
    return [mine containsObject:key] ? NO : [super automaticallyNotifiesObserversForKey:key];
}

+ (instancetype)playerItemWithURL:(NSURL *)URL { return [[[self alloc] initWithURL:URL] autorelease]; }
+ (instancetype)playerItemWithAsset:(AVAsset *)asset { return [[[self alloc] initWithAsset:asset] autorelease]; }

+ (instancetype)playerItemWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray *)keys
{
    return [[[self alloc] initWithAsset:asset automaticallyLoadedAssetKeys:keys] autorelease];
}

- (instancetype)initWithURL:(NSURL *)URL { return [self initWithAsset:[AVAsset assetWithURL:URL]]; }
- (instancetype)initWithAsset:(AVAsset *)asset { return [self initWithAsset:asset automaticallyLoadedAssetKeys:nil]; }

- (instancetype)initWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray *)keys
{
    if (!(self = [super init]))
        return nil;
    _asset = [asset retain];
    _tracks = [@[] retain];
    _outputs = [NSMutableArray new];
    _seekHandlers = [NSMutableArray new];
    _info.duration = -1;
    _forwardEnd = kCMTimeInvalid;
    _reverseEnd = kCMTimeInvalid;
    _pitch = [@"AVAudioTimePitchAlgorithmTimeDomain" copy];
    return self;
}

- (void)dealloc
{
    [self _ferryDetach];
    [self _ferryFinishSeeks:NO];
    [_asset release];
    [_error release];
    [_tracks release];
    [_outputs release];
    [_seekHandlers release];
    [_pitch release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone { return [[AVPlayerItem alloc] initWithAsset:_asset]; }

- (AVAsset *)asset { return _asset; }
- (AVPlayerItemStatus)status { return _status; }
- (NSError *)error { return _error; }
- (NSArray<AVPlayerItemTrack *> *)tracks { return _tracks; }
- (CMTime)duration { return _ready ? (_info.duration >= 0 ? time_of(_info.duration) : kCMTimeIndefinite) : kCMTimeIndefinite; }
- (CGSize)presentationSize { return _ready ? CGSizeMake(_info.width, _info.height) : CGSizeZero; }

- (NSArray<NSValue *> *)loadedTimeRanges
{
    if (!_ready || _info.duration < 0)
        return @[];
    return @[ [NSValue valueWithCMTimeRange:CMTimeRangeMake(kCMTimeZero, time_of(_info.duration))] ];
}

- (NSArray<NSValue *> *)seekableTimeRanges { return [self loadedTimeRanges]; }
- (BOOL)isPlaybackLikelyToKeepUp { return _ready; }
- (BOOL)isPlaybackBufferFull { return _ready; }
- (BOOL)isPlaybackBufferEmpty { return !_ready; }
- (BOOL)canPlayFastForward { return _ready; }
- (BOOL)canPlaySlowForward { return _ready; }
- (BOOL)canPlayReverse { return NO; }
- (BOOL)canPlaySlowReverse { return NO; }
- (BOOL)canPlayFastReverse { return NO; }
- (BOOL)canStepForward { return _ready && _info.n_video > 0; }
- (BOOL)canStepBackward { return _ready && _info.n_video > 0; }
- (CMTime)forwardPlaybackEndTime { return _forwardEnd; }
- (void)setForwardPlaybackEndTime:(CMTime)t { _forwardEnd = t; }
- (CMTime)reversePlaybackEndTime { return _reverseEnd; }
- (void)setReversePlaybackEndTime:(CMTime)t { _reverseEnd = t; }
- (NSTimeInterval)preferredForwardBufferDuration { return _forwardBuffer; }
- (void)setPreferredForwardBufferDuration:(NSTimeInterval)d { _forwardBuffer = d; }
- (double)preferredPeakBitRate { return _peakBitRate; }
- (void)setPreferredPeakBitRate:(double)r { _peakBitRate = r; }
- (NSString *)audioTimePitchAlgorithm { return _pitch; }

- (void)setAudioTimePitchAlgorithm:(NSString *)a
{
    [_pitch release];
    _pitch = [a copy];
}

- (NSArray *)outputs { return [[_outputs copy] autorelease]; }

- (void)addOutput:(AVPlayerItemOutput *)output
{
    if (output && ![_outputs containsObject:output])
        [_outputs addObject:output];
}

- (void)removeOutput:(AVPlayerItemOutput *)output { [_outputs removeObject:output]; }

- (CMTime)currentTime
{
    if (_seekWanted || [_seekHandlers count])
        return time_of(_wantedAt);
    return time_of(_position > 0 ? _position : 0);
}

- (NSDate *)currentDate { return nil; }

/* ---- seeking ---- */

- (void)_ferryFinishSeeks:(BOOL)finished
{
    if (![_seekHandlers count])
        return;
    NSArray *handlers = [_seekHandlers copy];
    [_seekHandlers removeAllObjects];
    for (id h in handlers)
        if (h != [NSNull null])
            ((void (^)(BOOL))h)(finished);
    [handlers release];
}

- (void)seekToTime:(CMTime)time
      toleranceBefore:(CMTime)before
       toleranceAfter:(CMTime)after
    completionHandler:(void (^)(BOOL))handler
{
    /* a seek still under way is cut short by this one */
    [self _ferryFinishSeeks:NO];
    BOOL exact = CMTIME_IS_VALID(before) && CMTIME_IS_VALID(after) && CMTimeGetSeconds(before) <= 0.0005 &&
                 CMTimeGetSeconds(after) <= 0.0005;
    int64_t at = ns_of(time);
    if (_ready && _info.duration > 0 && at > _info.duration)
        at = _info.duration;
    _wantedAt = at;
    _seekExact = exact;
    _ended = NO;
    id h = handler ? [[handler copy] autorelease] : (id)[NSNull null];
    [_seekHandlers addObject:h];
    if (_host && _ready) {
        mv.seek(_host, at, exact, [_player rate] > 0 ? [_player rate] : 1);
        _seekWanted = NO;
    } else
        _seekWanted = YES;
    [_player _ferryWake];
}

- (void)seekToTime:(CMTime)time
{
    [self seekToTime:time toleranceBefore:kCMTimePositiveInfinity toleranceAfter:kCMTimePositiveInfinity completionHandler:nil];
}

- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))handler
{
    [self seekToTime:time toleranceBefore:kCMTimePositiveInfinity toleranceAfter:kCMTimePositiveInfinity completionHandler:handler];
}

- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after
{
    [self seekToTime:time toleranceBefore:before toleranceAfter:after completionHandler:nil];
}

- (void)cancelPendingSeeks
{
    _seekWanted = NO;
    [self _ferryFinishSeeks:NO];
}

- (void)stepByCount:(NSInteger)count
{
    double fps = _info.fps > 0 ? _info.fps : 30;
    int64_t at = (int64_t)([self currentTime].value) * 1000000000LL / MAX([self currentTime].timescale, 1);
    at += (int64_t)llround(count * 1e9 / fps);
    if (at < 0)
        at = 0;
    [self seekToTime:time_of(at) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:nil];
}

/* ---- playing ---- */

- (struct fplayer *)_ferryHost { return _host; }
- (BOOL)_ferryReady { return _ready; }

- (void)_ferryAttach:(AVPlayer *)player
{
    _player = player;
    if (_host || _status == AVPlayerItemStatusFailed)
        return;
    NSString *uri = [_asset respondsToSelector:@selector(_ferryURL)] ? uri_of([(id)_asset _ferryURL]) : nil;
    if (uri && movies())
        _host = mv.open([uri UTF8String]);
    if (!_host)
        [self _ferryFail:movies() && uri ? @"The movie can't be opened." : @"This system can't play movies."];
}

- (void)_ferryDetach
{
    _player = nil;
    if (_host) {
        mv.close(_host);
        _host = NULL;
    }
    /* given to a player again, it starts afresh where it was */
    if (_ready) {
        _wantedAt = _position;
        _seekWanted = _position > 0;
    }
    _ready = NO;
}

- (void)_ferryFail:(NSString *)why
{
    if (_status == AVPlayerItemStatusFailed)
        return;
    NSError *e = movie_error(-11800, why);
    [self willChangeValueForKey:@"error"];
    [_error release];
    _error = [e retain];
    [self didChangeValueForKey:@"error"];
    [self willChangeValueForKey:@"status"];
    _status = AVPlayerItemStatusFailed;
    [self didChangeValueForKey:@"status"];
    [self _ferryFinishSeeks:NO];
}

- (void)_ferryBecameReady:(const struct ferry_movie_info *)info
{
    static NSArray *keys;
    if (!keys)
        keys = [@[ @"duration", @"presentationSize", @"tracks", @"loadedTimeRanges", @"seekableTimeRanges",
                   @"playbackLikelyToKeepUp", @"playbackBufferFull", @"playbackBufferEmpty" ] retain];
    for (NSString *k in keys)
        [self willChangeValueForKey:k];
    _info = *info;
    _ready = YES;
    NSMutableArray *tracks = [NSMutableArray array];
    for (AVAssetTrack *t in [_asset tracks]) {
        AVPlayerItemTrack *pt = [[AVPlayerItemTrack alloc] _initWithItem:self track:t];
        [tracks addObject:pt];
        [pt release];
    }
    [_tracks release];
    _tracks = [tracks copy];
    for (NSString *k in [keys reverseObjectEnumerator])
        [self didChangeValueForKey:k];
    if (_seekWanted) {
        _seekWanted = NO;
        mv.seek(_host, _wantedAt, _seekExact, [_player rate] > 0 ? [_player rate] : 1);
    }
    if (_status != AVPlayerItemStatusReadyToPlay) {
        [self willChangeValueForKey:@"status"];
        _status = AVPlayerItemStatusReadyToPlay;
        [self didChangeValueForKey:@"status"];
    }
}

- (void)_ferryTrack:(AVPlayerItemTrack *)track enabled:(BOOL)enabled
{
    int kind = [[track assetTrack] _ferryKind];
    if (kind == 0 || !_host)
        return;
    if (enabled) {
        /* one sound and one subtitle track play at a time */
        for (AVPlayerItemTrack *t in _tracks)
            if (t != track && [[t assetTrack] _ferryKind] == kind)
                [t _ferrySetEnabledQuietly:NO];
        mv.choose(_host, kind, [[track assetTrack] _ferryIndex]);
    } else {
        BOOL any = NO;
        for (AVPlayerItemTrack *t in _tracks)
            if ([[t assetTrack] _ferryKind] == kind && [t isEnabled])
                any = YES;
        if (!any)
            mv.choose(_host, kind, -1);
    }
}

/* One look at the movie: what happened (FERRY_MOVIE_* bits) */
- (int)_ferryTick:(int64_t *)position
{
    if (!_host)
        return 0;
    struct ferry_movie_info info;
    memset(&info, 0, sizeof info);
    int64_t at = -1;
    int ev = mv.poll(_host, &info, &at);
    if (at >= 0)
        _position = at;
    if (ev & FERRY_MOVIE_FAILED) {
        const char *why = mv.error(_host);
        [self _ferryFail:why ? [NSString stringWithUTF8String:why] : nil];
    }
    if (ev & FERRY_MOVIE_READY)
        [self _ferryBecameReady:&info];
    if (ev & FERRY_MOVIE_SEEKED) {
        if (at >= 0)
            _position = at;
        else
            _position = _wantedAt;
        [self _ferryFinishSeeks:YES];
        [[NSNotificationCenter defaultCenter] postNotificationName:AVPlayerItemTimeJumpedNotification object:self];
    }
    if (ev & FERRY_MOVIE_ENDED) {
        _ended = YES;
        if (_info.duration > 0)
            _position = _info.duration;
    }
    if (position)
        *position = _position;
    return ev;
}

- (void)_ferryFrame:(const uint8_t *)pixels width:(int)w height:(int)h stride:(int)stride
{
    for (AVPlayerItemOutput *o in _outputs)
        if ([o isKindOfClass:[AVPlayerItemVideoOutput class]])
            [(AVPlayerItemVideoOutput *)o _ferryTake:pixels width:w height:h stride:stride time:[self currentTime]];
}

- (BOOL)_ferryWantsFrames { return [_outputs count] > 0; }
- (BOOL)_ferryEnded { return _ended; }

- (NSString *)description
{
    return [NSString stringWithFormat:@"<AVPlayerItem: %p, asset = %@>", self, _asset];
}
@end

/* ---- outputs ---- */

@implementation AVPlayerItemOutput {
    BOOL _suppresses;
}
- (CMTime)itemTimeForHostTime:(CFTimeInterval)hostTimeInSeconds { return kCMTimeInvalid; }
- (BOOL)suppressesPlayerRendering { return _suppresses; }
- (void)setSuppressesPlayerRendering:(BOOL)s { _suppresses = s; }
@end

@implementation AVPlayerItemVideoOutput {
    CVPixelBufferRef _buffer;
    CMTime _time;
    BOOL _new;
    pthread_mutex_t _lock;
}

- (instancetype)initWithPixelBufferAttributes:(NSDictionary *)attributes
{
    if (!(self = [super init]))
        return nil;
    pthread_mutex_init(&_lock, NULL);
    _time = kCMTimeInvalid;
    return self;
}

- (instancetype)initWithOutputSettings:(NSDictionary *)settings { return [self initWithPixelBufferAttributes:settings]; }
- (instancetype)init { return [self initWithPixelBufferAttributes:nil]; }

- (void)dealloc
{
    if (_buffer)
        CVPixelBufferRelease(_buffer);
    pthread_mutex_destroy(&_lock);
    [super dealloc];
}

- (void)_ferryTake:(const uint8_t *)pixels width:(int)w height:(int)h stride:(int)stride time:(CMTime)t
{
    CVPixelBufferRef b = NULL;
    if (CVPixelBufferCreate(NULL, (size_t)w, (size_t)h, kCVPixelFormatType_32BGRA, NULL, &b) != kCVReturnSuccess || !b)
        return;
    CVPixelBufferLockBaseAddress(b, 0);
    uint8_t *to = CVPixelBufferGetBaseAddress(b);
    size_t row = CVPixelBufferGetBytesPerRow(b);
    for (int y = 0; y < h; y++)
        memcpy(to + (size_t)y * row, pixels + (size_t)y * (size_t)stride, (size_t)w * 4);
    CVPixelBufferUnlockBaseAddress(b, 0);
    pthread_mutex_lock(&_lock);
    if (_buffer)
        CVPixelBufferRelease(_buffer);
    _buffer = b;
    _time = t;
    _new = YES;
    pthread_mutex_unlock(&_lock);
}

- (CMTime)itemTimeForHostTime:(CFTimeInterval)hostTimeInSeconds
{
    pthread_mutex_lock(&_lock);
    CMTime t = _time;
    pthread_mutex_unlock(&_lock);
    return t;
}

- (BOOL)hasNewPixelBufferForItemTime:(CMTime)itemTime
{
    pthread_mutex_lock(&_lock);
    BOOL n = _new && _buffer;
    pthread_mutex_unlock(&_lock);
    return n;
}

- (CVPixelBufferRef)copyPixelBufferForItemTime:(CMTime)itemTime itemTimeForDisplay:(CMTime *)outTime
{
    pthread_mutex_lock(&_lock);
    CVPixelBufferRef b = _buffer ? CVPixelBufferRetain(_buffer) : NULL;
    if (outTime)
        *outTime = _time;
    _new = NO;
    pthread_mutex_unlock(&_lock);
    return b;
}

- (void)requestNotificationOfMediaDataChangeWithAdvanceInterval:(NSTimeInterval)interval {}
@end

/* ---- the player ---- */

@interface AVPlayerLayer ()
- (void)_ferryShow:(CGImageRef)image size:(CGSize)size;
@end

/* the run loop's timer holds this, not the player */
@interface AVPlayerTicker : NSObject {
@public
    AVPlayer *player;
}
@end

@interface AVPlayer ()
- (void)_ferryTick;
- (void)_ferryWake;
- (void)_ferryAddLayer:(AVPlayerLayer *)layer;
- (void)_ferryRemoveLayer:(AVPlayerLayer *)layer;
@end

@implementation AVPlayerTicker
- (void)tick:(NSTimer *)t { [player _ferryTick]; }
@end

/* a time observer the program asked for */
@interface AVPlayerTimeObserver : NSObject {
@public
    double interval; /* seconds; 0 for a boundary observer */
    NSArray<NSValue *> *times;
    dispatch_queue_t queue;
    void (^periodic)(CMTime);
    void (^boundary)(void);
    double last; /* item seconds when it last ran */
    BOOL ran;
}
@end

@implementation AVPlayerTimeObserver
- (void)dealloc
{
    [times release];
    if (queue)
        dispatch_release(queue);
    [periodic release];
    [boundary release];
    [super dealloc];
}
@end

@implementation AVPlayer {
    AVPlayerItem *_item;
    float _rate, _defaultRate, _volume;
    BOOL _muted, _waits, _external, _preventsSleep, _selection, _captions;
    AVPlayerStatus _status;
    AVPlayerTimeControlStatus _control;
    AVPlayerActionAtItemEnd _atEnd;
    NSString *_outputDevice;
    NSMutableArray<AVPlayerTimeObserver *> *_observers;
    NSPointerArray *_layers; /* not retained: each layer leaves as it goes */
    NSTimer *_timer;
    AVPlayerTicker *_ticker;
    NSTimeInterval _interval;
    CGImageRef _image; /* the newest picture, for a layer added later */
    CGSize _imageSize;
    double _lastSeconds;
}

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key
{
    if ([key isEqualToString:@"rate"] || [key isEqualToString:@"currentItem"] || [key isEqualToString:@"status"] ||
        [key isEqualToString:@"timeControlStatus"] || [key isEqualToString:@"reasonForWaitingToPlay"])
        return NO;
    return [super automaticallyNotifiesObserversForKey:key];
}

+ (instancetype)playerWithURL:(NSURL *)URL { return [[[self alloc] initWithURL:URL] autorelease]; }
+ (instancetype)playerWithPlayerItem:(AVPlayerItem *)item { return [[[self alloc] initWithPlayerItem:item] autorelease]; }
- (instancetype)initWithURL:(NSURL *)URL { return [self initWithPlayerItem:[AVPlayerItem playerItemWithURL:URL]]; }
- (instancetype)init { return [self initWithPlayerItem:nil]; }

- (instancetype)initWithPlayerItem:(AVPlayerItem *)item
{
    if (!(self = [super init]))
        return nil;
    _volume = 1;
    _defaultRate = 1;
    _waits = YES;
    _selection = YES;
    _preventsSleep = YES;
    _atEnd = AVPlayerActionAtItemEndPause;
    _observers = [NSMutableArray new];
    _layers = [[NSPointerArray alloc] initWithOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality];
    _ticker = [AVPlayerTicker new];
    _ticker->player = self;
    if (item)
        [self replaceCurrentItemWithPlayerItem:item];
    return self;
}

- (void)dealloc
{
    [_timer invalidate];
    [_timer release];
    _ticker->player = nil;
    [_ticker release];
    [_item _ferryDetach];
    [_item release];
    [_observers release];
    for (NSUInteger i = 0; i < [_layers count]; i++) {
        AVPlayerLayer *l = [_layers pointerAtIndex:i];
        if (l)
            [l _ferryShow:NULL size:CGSizeZero];
    }
    [_layers release];
    [_outputDevice release];
    if (_image)
        CGImageRelease(_image);
    [super dealloc];
}

- (AVPlayerStatus)status { return _status; }
- (NSError *)error { return nil; }
- (AVPlayerItem *)currentItem { return _item; }
- (float)rate { return _rate; }
- (float)defaultRate { return _defaultRate; }
- (void)setDefaultRate:(float)r { _defaultRate = r > 0 ? r : 1; }
- (AVPlayerTimeControlStatus)timeControlStatus { return _control; }

- (AVPlayerWaitingReason)reasonForWaitingToPlay
{
    if (_control != AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate)
        return nil;
    return _item ? AVPlayerWaitingToMinimizeStallsReason : AVPlayerWaitingWithNoItemToPlayReason;
}

- (AVPlayerActionAtItemEnd)actionAtItemEnd { return _atEnd; }
- (void)setActionAtItemEnd:(AVPlayerActionAtItemEnd)a { _atEnd = a == AVPlayerActionAtItemEndAdvance ? AVPlayerActionAtItemEndPause : a; }
- (float)volume { return _volume; }
- (BOOL)isMuted { return _muted; }
- (BOOL)automaticallyWaitsToMinimizeStalling { return _waits; }
- (void)setAutomaticallyWaitsToMinimizeStalling:(BOOL)w { _waits = w; }
- (BOOL)allowsExternalPlayback { return _external; }
- (void)setAllowsExternalPlayback:(BOOL)a { _external = a; }
- (BOOL)isExternalPlaybackActive { return NO; }
- (BOOL)preventsDisplaySleepDuringVideoPlayback { return _preventsSleep; }
- (void)setPreventsDisplaySleepDuringVideoPlayback:(BOOL)p { _preventsSleep = p; }
- (BOOL)appliesMediaSelectionCriteriaAutomatically { return _selection; }
- (void)setAppliesMediaSelectionCriteriaAutomatically:(BOOL)a { _selection = a; }
- (BOOL)isClosedCaptionDisplayEnabled { return _captions; }
- (void)setClosedCaptionDisplayEnabled:(BOOL)c { _captions = c; }
- (NSString *)audioOutputDeviceUniqueID { return _outputDevice; }

- (void)setAudioOutputDeviceUniqueID:(NSString *)d
{
    [_outputDevice release];
    _outputDevice = [d copy];
}

- (void)_ferrySendVolume
{
    struct fplayer *h = [_item _ferryHost];
    if (h)
        mv.volume(h, _volume, _muted);
}

- (void)setVolume:(float)v
{
    _volume = v < 0 ? 0 : v > 1 ? 1 : v;
    [self _ferrySendVolume];
}

- (void)setMuted:(BOOL)m
{
    _muted = m;
    [self _ferrySendVolume];
}

/* ---- the time control status, and the timer that keeps it ---- */

- (void)_ferryRetime
{
    NSTimeInterval want = 0;
    if (_item && [_item status] != AVPlayerItemStatusFailed)
        want = (_rate != 0 || ![_item _ferryReady]) ? 1.0 / 60 : 1.0 / 20;
    if (want == _interval && (_timer != nil) == (want > 0))
        return;
    [_timer invalidate];
    [_timer release];
    _timer = nil;
    _interval = want;
    if (want > 0) {
        _timer = [[NSTimer timerWithTimeInterval:want target:_ticker selector:@selector(tick:) userInfo:nil
                                         repeats:YES] retain];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)_ferryWake
{
    /* a seek asked for while paused is looked for at the faster pace */
    if (_interval != 1.0 / 60 && _item && [_item status] != AVPlayerItemStatusFailed) {
        [_timer invalidate];
        [_timer release];
        _interval = 1.0 / 60;
        _timer = [[NSTimer timerWithTimeInterval:_interval target:_ticker selector:@selector(tick:) userInfo:nil
                                         repeats:YES] retain];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)_ferryUpdateControl
{
    AVPlayerTimeControlStatus c = AVPlayerTimeControlStatusPaused;
    if (_rate != 0)
        c = [_item _ferryReady] && ![_item _ferryEnded] ? AVPlayerTimeControlStatusPlaying
            : [_item _ferryEnded] ? AVPlayerTimeControlStatusPaused
                                  : AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate;
    if (c == _control)
        return;
    [self willChangeValueForKey:@"reasonForWaitingToPlay"];
    [self willChangeValueForKey:@"timeControlStatus"];
    _control = c;
    [self didChangeValueForKey:@"timeControlStatus"];
    [self didChangeValueForKey:@"reasonForWaitingToPlay"];
}

/* tells the movie to play at the rate, or to stop */
- (void)_ferrySendRate:(float)old
{
    struct fplayer *h = [_item _ferryHost];
    if (!h || ![_item _ferryReady])
        return;
    if (_rate > 0) {
        if (_rate != 1 || (old != 1 && old != 0))
            mv.seek(h, ns_of([_item currentTime]), 1, _rate);
        mv.play(h, 1);
    } else
        mv.play(h, 0);
}

- (void)_ferryRunObserversJumped:(BOOL)jumped
{
    if (![_observers count])
        return;
    CMTime now = [self currentTime];
    double s = CMTIME_IS_NUMERIC(now) ? CMTimeGetSeconds(now) : 0;
    NSArray *all = [[_observers copy] autorelease];
    for (AVPlayerTimeObserver *o in all) {
        if (o->interval > 0) {
            BOOL due = jumped || !o->ran || fabs(s - o->last) >= o->interval - 0.004;
            if (!due)
                continue;
            o->ran = YES;
            o->last = s;
            void (^b)(CMTime) = [[o->periodic retain] autorelease];
            dispatch_queue_t q = o->queue ?: dispatch_get_main_queue();
            if (q == dispatch_get_main_queue() && [NSThread isMainThread])
                b(now);
            else
                dispatch_async(q, ^{ b(now); });
        } else if (!jumped && _rate > 0) {
            for (NSValue *v in o->times) {
                double t = CMTimeGetSeconds([v CMTimeValue]);
                if (t > _lastSeconds && t <= s) {
                    void (^b)(void) = [[o->boundary retain] autorelease];
                    dispatch_async(o->queue ?: dispatch_get_main_queue(), ^{ b(); });
                    break;
                }
            }
        }
    }
}

- (void)setRate:(float)rate
{
    if (rate < 0)
        rate = 0; /* not played backwards */
    if (rate == _rate)
        return;
    float old = _rate;
    [self willChangeValueForKey:@"rate"];
    _rate = rate;
    [self didChangeValueForKey:@"rate"];
    [self _ferrySendRate:old];
    [self _ferryUpdateControl];
    [self _ferryRetime];
    [[NSNotificationCenter defaultCenter] postNotificationName:AVPlayerRateDidChangeNotification object:self];
    [self _ferryRunObserversJumped:YES];
    /* played at the end of its movie: the movie ends again at once, and the
     * player pauses, as it did when it got there */
    if (rate > 0 && old == 0 && [_item _ferryEnded] && _atEnd == AVPlayerActionAtItemEndPause)
        [self performSelector:@selector(_ferryEndAgain:) withObject:_item afterDelay:0];
}

- (void)_ferryEndAgain:(AVPlayerItem *)item
{
    if (item != _item || _rate == 0 || ![item _ferryEnded])
        return;
    [[NSNotificationCenter defaultCenter] postNotificationName:AVPlayerItemDidPlayToEndTimeNotification object:item];
    if (_item == item && _rate != 0)
        [self setRate:0];
}

- (void)play { [self setRate:_defaultRate > 0 ? _defaultRate : 1]; }
- (void)pause { [self setRate:0]; }
- (void)playImmediatelyAtRate:(float)rate { [self setRate:rate]; }

- (void)setRate:(float)rate time:(CMTime)itemTime atHostTime:(CMTime)hostClockTime
{
    if (CMTIME_IS_NUMERIC(itemTime))
        [_item seekToTime:itemTime toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:nil];
    [self setRate:rate];
}

- (void)prerollAtRate:(float)rate completionHandler:(void (^)(BOOL))handler
{
    if (handler)
        dispatch_async(dispatch_get_main_queue(), ^{ handler([_item _ferryReady]); });
}

- (void)cancelPendingPrerolls {}

- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item
{
    if (item == _item)
        return;
    [self willChangeValueForKey:@"currentItem"];
    [_item _ferryDetach];
    [_item release];
    _item = [item retain];
    [self didChangeValueForKey:@"currentItem"];
    if (_image) {
        CGImageRelease(_image);
        _image = NULL;
    }
    for (NSUInteger i = 0; i < [_layers count]; i++)
        [(AVPlayerLayer *)[_layers pointerAtIndex:i] _ferryShow:NULL size:CGSizeZero];
    [_item _ferryAttach:self];
    [self _ferrySendVolume];
    [self _ferryUpdateControl];
    [self _ferryRetime];
}

- (CMTime)currentTime { return _item ? [_item currentTime] : kCMTimeZero; }

- (void)seekToTime:(CMTime)time { [_item seekToTime:time]; }
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))handler
{
    if (_item)
        [_item seekToTime:time completionHandler:handler];
    else if (handler)
        handler(NO);
}

- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after
{
    [_item seekToTime:time toleranceBefore:before toleranceAfter:after];
}

- (void)seekToTime:(CMTime)time
      toleranceBefore:(CMTime)before
       toleranceAfter:(CMTime)after
    completionHandler:(void (^)(BOOL))handler
{
    if (_item)
        [_item seekToTime:time toleranceBefore:before toleranceAfter:after completionHandler:handler];
    else if (handler)
        handler(NO);
}

- (void)seekToDate:(NSDate *)date {}

- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(dispatch_queue_t)queue usingBlock:(void (^)(CMTime))block
{
    AVPlayerTimeObserver *o = [[AVPlayerTimeObserver new] autorelease];
    double s = CMTIME_IS_NUMERIC(interval) ? CMTimeGetSeconds(interval) : 0;
    o->interval = s > 0.001 ? s : 0.001;
    if (queue) {
        dispatch_retain(queue);
        o->queue = queue;
    }
    o->periodic = [block copy];
    [_observers addObject:o];
    return o;
}

- (id)addBoundaryTimeObserverForTimes:(NSArray<NSValue *> *)times queue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block
{
    AVPlayerTimeObserver *o = [[AVPlayerTimeObserver new] autorelease];
    o->times = [times copy];
    if (queue) {
        dispatch_retain(queue);
        o->queue = queue;
    }
    o->boundary = [block copy];
    [_observers addObject:o];
    return o;
}

- (void)removeTimeObserver:(id)observer
{
    if (observer)
        [_observers removeObjectIdenticalTo:observer];
}

/* ---- layers ---- */

- (void)_ferryAddLayer:(AVPlayerLayer *)layer
{
    for (NSUInteger i = 0; i < [_layers count]; i++)
        if ([_layers pointerAtIndex:i] == layer)
            return;
    [_layers addPointer:layer];
    if (_image)
        [layer _ferryShow:_image size:_imageSize];
}

- (void)_ferryRemoveLayer:(AVPlayerLayer *)layer
{
    for (NSUInteger i = [_layers count]; i-- > 0;)
        if ([_layers pointerAtIndex:i] == layer)
            [_layers removePointerAtIndex:i];
}

/* ---- each look ---- */

- (void)_ferryTick
{
    AVPlayerItem *item = [[_item retain] autorelease];
    if (!item) {
        [self _ferryRetime];
        return;
    }
    BOOL wasReady = [item _ferryReady];
    int64_t at = 0;
    int ev = [item _ferryTick:&at];
    if ((ev & FERRY_MOVIE_READY) && !wasReady) {
        if (_status != AVPlayerStatusReadyToPlay) {
            [self willChangeValueForKey:@"status"];
            _status = AVPlayerStatusReadyToPlay;
            [self didChangeValueForKey:@"status"];
        }
        [self _ferrySendVolume];
        [self _ferrySendRate:0];
    }
    if (_item != item)
        return; /* the program changed the item while it was told */
    struct fplayer *h = [item _ferryHost];
    if (h && ([_layers count] || [item _ferryWantsFrames])) {
        int w = 0, ht = 0, stride = 0;
        const uint8_t *px = mv.frame(h, &w, &ht, &stride);
        if (px && w > 0 && ht > 0) {
            [item _ferryFrame:px width:w height:ht stride:stride];
            if ([_layers count]) {
                CFDataRef data = CFDataCreate(NULL, px, (CFIndex)stride * ht);
                CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
                CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
                CGImageRef image = CGImageCreate((size_t)w, (size_t)ht, 8, 32, (size_t)stride, space,
                                                 kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
                                                 provider, NULL, false, kCGRenderingIntentDefault);
                CGColorSpaceRelease(space);
                CGDataProviderRelease(provider);
                CFRelease(data);
                if (image) {
                    if (_image)
                        CGImageRelease(_image);
                    _image = image;
                    CGSize size = [item presentationSize];
                    _imageSize = size.width > 0 ? size : CGSizeMake(w, ht);
                    for (NSUInteger i = 0; i < [_layers count]; i++)
                        [(AVPlayerLayer *)[_layers pointerAtIndex:i] _ferryShow:image size:_imageSize];
                }
            }
        }
    }
    if (ev & FERRY_MOVIE_ENDED) {
        [[NSNotificationCenter defaultCenter] postNotificationName:AVPlayerItemDidPlayToEndTimeNotification object:item];
        if (_item == item && _atEnd == AVPlayerActionAtItemEndPause && _rate != 0)
            [self setRate:0];
    }
    if (_item != item)
        return;
    [self _ferryUpdateControl];
    if (ev & FERRY_MOVIE_SEEKED)
        [self _ferryRunObserversJumped:YES];
    else if (_control == AVPlayerTimeControlStatusPlaying)
        [self _ferryRunObserversJumped:NO];
    CMTime now = [item currentTime];
    _lastSeconds = CMTIME_IS_NUMERIC(now) ? CMTimeGetSeconds(now) : 0;
    [self _ferryRetime];
}
@end

/* ---- the layer that shows a player ---- */

static NSString *gravity_for(AVLayerVideoGravity g)
{
    if ([g isEqualToString:AVLayerVideoGravityResize])
        return kCAGravityResize;
    if ([g isEqualToString:AVLayerVideoGravityResizeAspectFill])
        return kCAGravityResizeAspectFill;
    return kCAGravityResizeAspect;
}

@implementation AVPlayerLayer {
    AVPlayer *_player;
    NSString *_gravity;
    NSDictionary *_attributes;
    BOOL _readyForDisplay;
    CGSize _videoSize;
}

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key
{
    if ([key isEqualToString:@"readyForDisplay"])
        return NO;
    return [super automaticallyNotifiesObserversForKey:key];
}

+ (AVPlayerLayer *)playerLayerWithPlayer:(AVPlayer *)player
{
    AVPlayerLayer *l = [self layer];
    [l setPlayer:player];
    return l;
}

- (instancetype)init
{
    if (!(self = [super init]))
        return nil;
    _gravity = [AVLayerVideoGravityResizeAspect copy];
    [super setContentsGravity:gravity_for(_gravity)];
    return self;
}

- (void)dealloc
{
    [_player _ferryRemoveLayer:self];
    [_player release];
    [_gravity release];
    [_attributes release];
    [super dealloc];
}

- (AVPlayer *)player { return _player; }

- (void)setPlayer:(AVPlayer *)player
{
    if (player == _player)
        return;
    [_player _ferryRemoveLayer:self];
    [_player release];
    _player = [player retain];
    [self _ferryShow:NULL size:CGSizeZero];
    [_player _ferryAddLayer:self];
}

- (AVLayerVideoGravity)videoGravity { return _gravity; }

- (void)setVideoGravity:(AVLayerVideoGravity)g
{
    [_gravity release];
    _gravity = [(g ?: AVLayerVideoGravityResizeAspect) copy];
    [super setContentsGravity:gravity_for(_gravity)];
}

- (NSDictionary *)pixelBufferAttributes { return _attributes; }

- (void)setPixelBufferAttributes:(NSDictionary *)a
{
    [_attributes release];
    _attributes = [a copy];
}

- (BOOL)isReadyForDisplay { return _readyForDisplay; }

- (CGRect)videoRect
{
    if (!_readyForDisplay || _videoSize.width <= 0 || _videoSize.height <= 0)
        return CGRectZero;
    CGRect b = [self bounds];
    if ([_gravity isEqualToString:AVLayerVideoGravityResize])
        return b;
    if ([_gravity isEqualToString:AVLayerVideoGravityResizeAspectFill]) {
        double s = fmax(b.size.width / _videoSize.width, b.size.height / _videoSize.height);
        CGSize sz = CGSizeMake(_videoSize.width * s, _videoSize.height * s);
        return CGRectMake(CGRectGetMidX(b) - sz.width / 2, CGRectGetMidY(b) - sz.height / 2, sz.width, sz.height);
    }
    return AVMakeRectWithAspectRatioInsideRect(_videoSize, b);
}

- (void)_ferryShow:(CGImageRef)image size:(CGSize)size
{
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self setContents:(id)image];
    [CATransaction commit];
    _videoSize = size;
    BOOL ready = image != NULL;
    if (ready != _readyForDisplay) {
        [self willChangeValueForKey:@"readyForDisplay"];
        _readyForDisplay = ready;
        [self didChangeValueForKey:@"readyForDisplay"];
    }
}
@end

CGRect AVMakeRectWithAspectRatioInsideRect(CGSize aspect, CGRect r)
{
    if (aspect.width <= 0 || aspect.height <= 0 || r.size.width <= 0 || r.size.height <= 0)
        return CGRectMake(CGRectGetMidX(r), CGRectGetMidY(r), 0, 0);
    double s = fmin(r.size.width / aspect.width, r.size.height / aspect.height);
    CGSize sz = CGSizeMake(aspect.width * s, aspect.height * s);
    return CGRectMake(CGRectGetMidX(r) - sz.width / 2, CGRectGetMidY(r) - sz.height / 2, sz.width, sz.height);
}
