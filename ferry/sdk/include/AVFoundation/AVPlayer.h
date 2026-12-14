/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: AVFoundation's movies and their player (freemac 1.410, Ferry
 * 0.226.0; appkit/AVPlayer.m, served from Ferry's AppKit file). Written
 * for freemac from Apple's public API documentation; not Apple's header.
 *
 * A movie (AVAsset, AVURLAsset) is a local file or a web address. Its
 * player (AVPlayer, its item AVPlayerItem) plays it through this system's
 * GStreamer: the pictures are shown by an AVPlayerLayer, the sound goes
 * to the system's sound server. A movie is looked over on a queue of its
 * own when a program asks for its values (loadValuesAsynchronouslyForKeys:),
 * and at once when it reads one it hasn't asked to load.
 *
 * Not here: editing (compositions), exporting, reading samples (asset
 * readers), AVQueuePlayer, picture in picture and AirPlay. */
#ifndef _FERRY_AVPLAYER_H_
#define _FERRY_AVPLAYER_H_
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <CoreMedia/CoreMedia.h>
#include <CoreVideo/CoreVideo.h>
#import <AVFoundation/AVCaptureDevice.h>
#ifndef _FERRY_AV_STRING_ENUM
#define _FERRY_AV_STRING_ENUM
#endif

typedef NS_ENUM(NSInteger, AVKeyValueStatus) {
    AVKeyValueStatusUnknown = 0,
    AVKeyValueStatusLoading = 1,
    AVKeyValueStatusLoaded = 2,
    AVKeyValueStatusFailed = 3,
    AVKeyValueStatusCancelled = 4,
};

@protocol AVAsynchronousKeyValueLoading
- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError **)outError;
- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys completionHandler:(void (^)(void))handler;
@end

typedef NSString *AVMediaCharacteristic _FERRY_AV_STRING_ENUM;
FOUNDATION_EXPORT AVMediaCharacteristic const AVMediaCharacteristicVisual;
FOUNDATION_EXPORT AVMediaCharacteristic const AVMediaCharacteristicAudible;
FOUNDATION_EXPORT AVMediaCharacteristic const AVMediaCharacteristicLegible;
FOUNDATION_EXPORT AVMediaType const AVMediaTypeClosedCaption;

/* the options of an AVURLAsset */
FOUNDATION_EXPORT NSString *const AVURLAssetPreferPreciseDurationAndTimingKey;

@class AVAsset, AVAssetTrack, AVPlayerItem, AVPlayer;

/* A movie's tags: this Ferry gives none, so the lists are empty. */
FOUNDATION_EXPORT NSString *const AVMetadataCommonKeyTitle;
FOUNDATION_EXPORT NSString *const AVMetadataCommonKeyArtist;
@interface AVMetadataItem : NSObject <NSCopying>
@property (readonly) id<NSCopying> key;
@property (readonly) NSString *commonKey;
@property (readonly) NSString *identifier;
@property (readonly) id value;
@property (readonly) NSString *stringValue;
@property (readonly) NSNumber *numberValue;
+ (NSArray<AVMetadataItem *> *)metadataItemsFromArray:(NSArray<AVMetadataItem *> *)items withKey:(id)key keySpace:(NSString *)keySpace;
+ (NSArray<AVMetadataItem *> *)metadataItemsFromArray:(NSArray<AVMetadataItem *> *)items filteredByIdentifier:(NSString *)identifier;
@end

@interface AVAssetTrack : NSObject <AVAsynchronousKeyValueLoading, NSCopying>
@property (readonly, weak) AVAsset *asset;
@property (readonly) int32_t trackID;
@property (readonly) AVMediaType mediaType;
@property (readonly) NSArray *formatDescriptions;
@property (readonly, getter=isPlayable) BOOL playable;
@property (readonly, getter=isEnabled) BOOL enabled;
@property (readonly, getter=isSelfContained) BOOL selfContained;
@property (readonly) CMTimeRange timeRange;
@property (readonly) CGSize naturalSize;
@property (readonly) CGAffineTransform preferredTransform;
@property (readonly) float nominalFrameRate;
@property (readonly) float estimatedDataRate;
@property (readonly) CMTime minFrameDuration;
@property (readonly) NSString *languageCode;
@property (readonly) NSString *extendedLanguageTag;
@property (readonly) float preferredVolume;
@property (readonly) NSArray<AVMetadataItem *> *commonMetadata;
@property (readonly) NSArray<AVMetadataItem *> *metadata;
- (BOOL)hasMediaCharacteristic:(AVMediaCharacteristic)mediaCharacteristic;
@end

@interface AVAsset : NSObject <AVAsynchronousKeyValueLoading, NSCopying>
+ (instancetype)assetWithURL:(NSURL *)URL;
@property (readonly) CMTime duration;
@property (readonly) float preferredRate;
@property (readonly) float preferredVolume;
@property (readonly) CGAffineTransform preferredTransform;
@property (readonly) CGSize naturalSize;
@property (readonly) NSArray<AVAssetTrack *> *tracks;
@property (readonly, getter=isPlayable) BOOL playable;
@property (readonly, getter=isReadable) BOOL readable;
@property (readonly, getter=isExportable) BOOL exportable;
@property (readonly, getter=isComposable) BOOL composable;
@property (readonly) BOOL hasProtectedContent;
@property (readonly) BOOL providesPreciseDurationAndTiming;
@property (readonly) NSArray<AVMetadataItem *> *commonMetadata;
@property (readonly) NSArray<AVMetadataItem *> *metadata;
@property (readonly) NSArray<NSString *> *availableMetadataFormats;
- (AVAssetTrack *)trackWithTrackID:(int32_t)trackID;
- (NSArray<AVAssetTrack *> *)tracksWithMediaType:(AVMediaType)mediaType;
- (NSArray<AVAssetTrack *> *)tracksWithMediaCharacteristic:(AVMediaCharacteristic)mediaCharacteristic;
- (void)cancelLoading;
/* the Swift-era forms: answered once the asset is looked over */
- (void)loadTracksWithMediaType:(AVMediaType)mediaType
              completionHandler:(void (^)(NSArray<AVAssetTrack *> *tracks, NSError *error))completionHandler;
@end

@interface AVURLAsset : AVAsset
+ (instancetype)URLAssetWithURL:(NSURL *)URL options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithURL:(NSURL *)URL options:(NSDictionary<NSString *, id> *)options;
@property (readonly, copy) NSURL *URL;
+ (NSArray<NSString *> *)audiovisualTypes;
+ (NSArray<NSString *> *)audiovisualMIMETypes;
+ (BOOL)isPlayableExtendedMIMEType:(NSString *)extendedMIMEType;
@end

typedef NS_ENUM(NSInteger, AVPlayerItemStatus) {
    AVPlayerItemStatusUnknown = 0,
    AVPlayerItemStatusReadyToPlay = 1,
    AVPlayerItemStatusFailed = 2,
};

FOUNDATION_EXPORT NSNotificationName const AVPlayerItemDidPlayToEndTimeNotification;
FOUNDATION_EXPORT NSNotificationName const AVPlayerItemFailedToPlayToEndTimeNotification;
FOUNDATION_EXPORT NSNotificationName const AVPlayerItemTimeJumpedNotification;
FOUNDATION_EXPORT NSNotificationName const AVPlayerItemPlaybackStalledNotification;
FOUNDATION_EXPORT NSNotificationName const AVPlayerItemNewAccessLogEntryNotification;
FOUNDATION_EXPORT NSNotificationName const AVPlayerItemNewErrorLogEntryNotification;
FOUNDATION_EXPORT NSString *const AVPlayerItemFailedToPlayToEndTimeErrorKey;

@interface AVPlayerItemTrack : NSObject
@property (readonly) AVAssetTrack *assetTrack;
@property (getter=isEnabled) BOOL enabled;
@property (readonly) float currentVideoFrameRate;
@end

@class AVPlayerItemOutput;

@interface AVPlayerItem : NSObject <NSCopying>
+ (instancetype)playerItemWithURL:(NSURL *)URL;
+ (instancetype)playerItemWithAsset:(AVAsset *)asset;
+ (instancetype)playerItemWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray<NSString *> *)keys;
- (instancetype)initWithURL:(NSURL *)URL;
- (instancetype)initWithAsset:(AVAsset *)asset;
- (instancetype)initWithAsset:(AVAsset *)asset automaticallyLoadedAssetKeys:(NSArray<NSString *> *)keys;
@property (readonly) AVAsset *asset;
@property (readonly) AVPlayerItemStatus status;
@property (readonly) NSError *error;
@property (readonly) NSArray<AVPlayerItemTrack *> *tracks;
@property (readonly) CMTime duration;
@property (readonly) CGSize presentationSize;
@property (readonly) NSArray<NSValue *> *loadedTimeRanges;
@property (readonly) NSArray<NSValue *> *seekableTimeRanges;
@property (readonly, getter=isPlaybackLikelyToKeepUp) BOOL playbackLikelyToKeepUp;
@property (readonly, getter=isPlaybackBufferFull) BOOL playbackBufferFull;
@property (readonly, getter=isPlaybackBufferEmpty) BOOL playbackBufferEmpty;
@property (readonly) BOOL canPlayFastForward;
@property (readonly) BOOL canPlaySlowForward;
@property (readonly) BOOL canPlayReverse;
@property (readonly) BOOL canPlaySlowReverse;
@property (readonly) BOOL canPlayFastReverse;
@property (readonly) BOOL canStepForward;
@property (readonly) BOOL canStepBackward;
@property CMTime forwardPlaybackEndTime;
@property CMTime reversePlaybackEndTime;
@property NSTimeInterval preferredForwardBufferDuration;
@property double preferredPeakBitRate;
@property (copy) NSString *audioTimePitchAlgorithm;
@property (readonly) NSArray<AVPlayerItemOutput *> *outputs;
- (CMTime)currentTime;
- (NSDate *)currentDate;
- (void)seekToTime:(CMTime)time;
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL finished))completionHandler;
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after;
- (void)seekToTime:(CMTime)time
      toleranceBefore:(CMTime)before
       toleranceAfter:(CMTime)after
    completionHandler:(void (^)(BOOL finished))completionHandler;
- (void)cancelPendingSeeks;
- (void)stepByCount:(NSInteger)stepCount;
- (void)addOutput:(AVPlayerItemOutput *)output;
- (void)removeOutput:(AVPlayerItemOutput *)output;
@end

/* Pictures of the playing item as pixel buffers (BGRA), for programs that
 * draw them themselves (Qt's media player). */
@interface AVPlayerItemOutput : NSObject
- (CMTime)itemTimeForHostTime:(CFTimeInterval)hostTimeInSeconds;
@property BOOL suppressesPlayerRendering;
@end

@interface AVPlayerItemVideoOutput : AVPlayerItemOutput
- (instancetype)initWithPixelBufferAttributes:(NSDictionary<NSString *, id> *)pixelBufferAttributes;
- (instancetype)initWithOutputSettings:(NSDictionary<NSString *, id> *)outputSettings;
- (BOOL)hasNewPixelBufferForItemTime:(CMTime)itemTime;
- (CVPixelBufferRef)copyPixelBufferForItemTime:(CMTime)itemTime itemTimeForDisplay:(CMTime *)outItemTimeForDisplay;
- (void)requestNotificationOfMediaDataChangeWithAdvanceInterval:(NSTimeInterval)interval;
@end

typedef NS_ENUM(NSInteger, AVPlayerStatus) {
    AVPlayerStatusUnknown = 0,
    AVPlayerStatusReadyToPlay = 1,
    AVPlayerStatusFailed = 2,
};

typedef NS_ENUM(NSInteger, AVPlayerActionAtItemEnd) {
    AVPlayerActionAtItemEndAdvance = 0,
    AVPlayerActionAtItemEndPause = 1,
    AVPlayerActionAtItemEndNone = 2,
};

typedef NS_ENUM(NSInteger, AVPlayerTimeControlStatus) {
    AVPlayerTimeControlStatusPaused = 0,
    AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate = 1,
    AVPlayerTimeControlStatusPlaying = 2,
};

typedef NSString *AVPlayerWaitingReason _FERRY_AV_STRING_ENUM;
FOUNDATION_EXPORT AVPlayerWaitingReason const AVPlayerWaitingToMinimizeStallsReason;
FOUNDATION_EXPORT AVPlayerWaitingReason const AVPlayerWaitingWhileEvaluatingBufferingRateReason;
FOUNDATION_EXPORT AVPlayerWaitingReason const AVPlayerWaitingWithNoItemToPlayReason;
FOUNDATION_EXPORT NSNotificationName const AVPlayerRateDidChangeNotification;

@interface AVPlayer : NSObject
+ (instancetype)playerWithURL:(NSURL *)URL;
+ (instancetype)playerWithPlayerItem:(AVPlayerItem *)item;
- (instancetype)initWithURL:(NSURL *)URL;
- (instancetype)initWithPlayerItem:(AVPlayerItem *)item;
@property (readonly) AVPlayerStatus status;
@property (readonly) NSError *error;
@property (readonly) AVPlayerItem *currentItem;
- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item;
@property float rate;
@property float defaultRate;
@property (readonly) AVPlayerTimeControlStatus timeControlStatus;
@property (readonly) AVPlayerWaitingReason reasonForWaitingToPlay;
@property AVPlayerActionAtItemEnd actionAtItemEnd;
@property float volume;
@property (getter=isMuted) BOOL muted;
@property BOOL automaticallyWaitsToMinimizeStalling;
@property BOOL allowsExternalPlayback;
@property (readonly, getter=isExternalPlaybackActive) BOOL externalPlaybackActive;
@property BOOL preventsDisplaySleepDuringVideoPlayback;
@property (copy) NSString *audioOutputDeviceUniqueID;
@property BOOL appliesMediaSelectionCriteriaAutomatically;
@property (getter=isClosedCaptionDisplayEnabled) BOOL closedCaptionDisplayEnabled;
- (void)play;
- (void)pause;
- (void)playImmediatelyAtRate:(float)rate;
- (CMTime)currentTime;
- (void)seekToTime:(CMTime)time;
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL finished))completionHandler;
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)before toleranceAfter:(CMTime)after;
- (void)seekToTime:(CMTime)time
      toleranceBefore:(CMTime)before
       toleranceAfter:(CMTime)after
    completionHandler:(void (^)(BOOL finished))completionHandler;
- (void)seekToDate:(NSDate *)date;
- (void)setRate:(float)rate time:(CMTime)itemTime atHostTime:(CMTime)hostClockTime;
- (void)prerollAtRate:(float)rate completionHandler:(void (^)(BOOL finished))completionHandler;
- (void)cancelPendingPrerolls;
- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(dispatch_queue_t)queue usingBlock:(void (^)(CMTime time))block;
- (id)addBoundaryTimeObserverForTimes:(NSArray<NSValue *> *)times queue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block;
- (void)removeTimeObserver:(id)observer;
@end

typedef NSString *AVLayerVideoGravity _FERRY_AV_STRING_ENUM;
FOUNDATION_EXPORT AVLayerVideoGravity const AVLayerVideoGravityResizeAspect;
FOUNDATION_EXPORT AVLayerVideoGravity const AVLayerVideoGravityResizeAspectFill;
FOUNDATION_EXPORT AVLayerVideoGravity const AVLayerVideoGravityResize;

/* Shows its player's pictures, placed by its video gravity. */
@interface AVPlayerLayer : CALayer
+ (AVPlayerLayer *)playerLayerWithPlayer:(AVPlayer *)player;
@property (retain) AVPlayer *player;
@property (copy) AVLayerVideoGravity videoGravity;
@property (readonly, getter=isReadyForDisplay) BOOL readyForDisplay;
@property (readonly) CGRect videoRect;
@property (copy) NSDictionary<NSString *, id> *pixelBufferAttributes;
@end

/* Where a movie's pictures go in a rectangle, keeping their shape */
CGRect AVMakeRectWithAspectRatioInsideRect(CGSize aspectRatio, CGRect boundingRect);

#endif
