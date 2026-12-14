/* SPDX-License-Identifier: GPL-3.0-or-later
 * Movies through AVFoundation's player (freemac 1.410, Ferry 0.226.0),
 * played by this system's GStreamer. movie.webm is two seconds long: red
 * for the first second, blue for the second, with a sound track in French.
 * Read the way HandBrake's live preview reads its clip: an asset loaded
 * with loadValuesAsynchronouslyForKeys:@[@"playable"], a player item
 * watched for its status, an AVPlayerLayer showing the player, seeks with
 * no tolerance, a periodic time observer, sound tracks chosen by language
 * and the end of the movie. */
@import AVFoundation;
@import AppKit;
@import CoreMedia;
@import Foundation;
@import QuartzCore;
#include <math.h>
#include <stdio.h>

static const char *colour_of(CGImageRef image)
{
    if (!image)
        return "none";
    uint8_t px[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(c, CGRectMake(0, 0, 1, 1), image);
    CGContextRelease(c);
    if (px[0] > 150 && px[2] < 100)
        return "red";
    if (px[2] > 150 && px[0] < 100)
        return "blue";
    return "other";
}

static BOOL spin_until(BOOL (^done)(void), double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done() && [end timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    return done();
}

@interface Watcher : NSObject
@property NSMutableArray<NSString *> *seen;
@end
@implementation Watcher
- (instancetype)init
{
    if ((self = [super init]))
        _seen = [NSMutableArray array];
    return self;
}
- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
    id v = change[NSKeyValueChangeNewKey];
    [_seen addObject:[NSString stringWithFormat:@"%@=%@", keyPath, v]];
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSURL *url = [NSURL fileURLWithPath:[@(getenv("FERRY_TEST_DATA")) stringByAppendingPathComponent:@"movie.webm"]];

        /* the asset, looked over off the main thread */
        AVAsset *asset = [AVAsset assetWithURL:url];
        NSError *err = nil;
        printf("before loading: %ld\n", (long)[asset statusOfValueForKey:@"playable" error:&err]);
        __block BOOL loaded = NO;
        [asset loadValuesAsynchronouslyForKeys:@[ @"playable" ] completionHandler:^{
            dispatch_async(dispatch_get_main_queue(), ^{ loaded = YES; });
        }];
        spin_until(^{ return loaded; }, 15);
        printf("loaded: %d status %ld playable %d\n", loaded, (long)[asset statusOfValueForKey:@"playable" error:&err],
               [asset isPlayable]);
        printf("duration: %.1f\n", CMTimeGetSeconds([asset duration]));
        for (AVAssetTrack *t in [asset tracks])
            printf("track %d %s lang %s size %gx%g\n", [t trackID], [[t mediaType] UTF8String],
                   [t languageCode] ? [[t languageCode] UTF8String] : "-", [t naturalSize].width,
                   [t naturalSize].height);
        printf("video tracks: %lu audio tracks: %lu\n", (unsigned long)[[asset tracksWithMediaType:AVMediaTypeVideo] count],
               (unsigned long)[[asset tracksWithMediaType:AVMediaTypeAudio] count]);

        /* a file that isn't a movie */
        AVAsset *bad = [AVAsset assetWithURL:[NSURL fileURLWithPath:@"/etc/hostname"]];
        printf("not a movie: playable %d\n", [bad isPlayable]);

        /* the player, its item and a layer showing it */
        AVPlayer *player = [[AVPlayer alloc] init];
        Watcher *w = [Watcher new];
        [player addObserver:w forKeyPath:@"rate" options:NSKeyValueObservingOptionNew context:NULL];
        [player addObserver:w forKeyPath:@"currentItem.status" options:NSKeyValueObservingOptionNew context:NULL];
        AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
        [layer addObserver:w forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionNew context:NULL];
        layer.frame = CGRectMake(0, 0, 320, 120);
        AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
        printf("item before: status %ld\n", (long)item.status);
        [player replaceCurrentItemWithPlayerItem:item];
        spin_until(^{ return (BOOL)(item.status == AVPlayerItemStatusReadyToPlay && layer.readyForDisplay); }, 15);
        printf("item: status %ld duration %.1f size %gx%g tracks %lu\n", (long)item.status,
               CMTimeGetSeconds(item.duration), item.presentationSize.width, item.presentationSize.height,
               (unsigned long)item.tracks.count);
        printf("layer: ready %d colour %s gravity %s\n", layer.readyForDisplay,
               colour_of((__bridge CGImageRef)layer.contents), [layer.contentsGravity UTF8String]);
        CGRect vr = layer.videoRect;
        printf("video rect: %g %g %g %g\n", vr.origin.x, vr.origin.y, vr.size.width, vr.size.height);
        printf("at %.1f, time control %ld\n", CMTimeGetSeconds(player.currentTime), (long)player.timeControlStatus);

        /* a seek with no tolerance into the blue second */
        __block int finished = -1;
        [player seekToTime:CMTimeMakeWithSeconds(1.5, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
            completionHandler:^(BOOL f) { finished = f; }];
        spin_until(^{ return (BOOL)(finished >= 0); }, 10);
        spin_until(^{ return (BOOL)(strcmp(colour_of((__bridge CGImageRef)layer.contents), "blue") == 0); }, 5);
        printf("seeked: finished %d at %.1f colour %s\n", finished, CMTimeGetSeconds(player.currentTime),
               colour_of((__bridge CGImageRef)layer.contents));

        /* a seek cut short by the next one */
        __block int first = -1, second = -1;
        [player seekToTime:CMTimeMakeWithSeconds(0.5, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
            completionHandler:^(BOOL f) { first = f; }];
        [player seekToTime:CMTimeMakeWithSeconds(0.2, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
            completionHandler:^(BOOL f) { second = f; }];
        spin_until(^{ return (BOOL)(second >= 0); }, 10);
        spin_until(^{ return (BOOL)(strcmp(colour_of((__bridge CGImageRef)layer.contents), "red") == 0); }, 5);
        printf("two seeks: first %d second %d at %.1f colour %s\n", first, second, CMTimeGetSeconds(player.currentTime),
               colour_of((__bridge CGImageRef)layer.contents));

        /* the sound track, chosen by its language as HandBrake does */
        for (AVPlayerItemTrack *t in item.tracks)
            if ([t.assetTrack.mediaType isEqualToString:AVMediaTypeAudio]) {
                printf("sound track %s enabled %d\n", [t.assetTrack.languageCode UTF8String], t.enabled);
                t.enabled = NO;
                t.enabled = YES;
            }
        player.volume = 0.5;
        printf("volume %.1f\n", player.volume);

        /* played to its end, watched every quarter second */
        __block int ticks = 0;
        __block double lastTick = -1;
        id obs = [player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.25, 600)
                                                      queue:dispatch_get_main_queue()
                                                 usingBlock:^(CMTime t) {
                                                     ticks++;
                                                     lastTick = CMTimeGetSeconds(t);
                                                 }];
        __block BOOL ended = NO;
        id endObs = [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                                                      object:item
                                                                       queue:nil
                                                                  usingBlock:^(NSNotification *n) { ended = YES; }];
        [player seekToTime:CMTimeMakeWithSeconds(1.2, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
        [player play];
        spin_until(^{ return (BOOL)(player.timeControlStatus == AVPlayerTimeControlStatusPlaying); }, 5);
        printf("playing: rate %.1f time control %ld\n", player.rate, (long)player.timeControlStatus);
        spin_until(^{ return ended; }, 10);
        printf("ended %d: rate %.1f at end %d colour %s\n", ended, player.rate,
               fabs(CMTimeGetSeconds(player.currentTime) - CMTimeGetSeconds(item.duration)) < 0.15,
               colour_of((__bridge CGImageRef)layer.contents));
        printf("time observer ran: %s, last near the end %s\n", ticks >= 3 ? "several times" : "too few",
               lastTick > 1.6 ? "yes" : "no");
        /* played at the end: it ends again and pauses */
        ended = NO;
        [player play];
        spin_until(^{ return (BOOL)(ended && player.rate == 0); }, 5);
        printf("played at the end: ended again %d, rate %.1f\n", ended, player.rate);
        [player removeTimeObserver:obs];
        [[NSNotificationCenter defaultCenter] removeObserver:endObs];

        /* what was watched, without repeats in a row */
        NSString *prev = nil;
        for (NSString *s in w.seen) {
            if (![s isEqualToString:prev])
                printf("seen %s\n", [s UTF8String]);
            prev = s;
        }
        [player removeObserver:w forKeyPath:@"rate"];
        [player removeObserver:w forKeyPath:@"currentItem.status"];
        [layer removeObserver:w forKeyPath:@"readyForDisplay"];

        /* an item of a file that isn't a movie fails */
        AVPlayerItem *badItem = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:@"/etc/hostname"]];
        [player replaceCurrentItemWithPlayerItem:badItem];
        spin_until(^{ return (BOOL)(badItem.status != AVPlayerItemStatusUnknown); }, 10);
        printf("bad item: status %ld error %s\n", (long)badItem.status, badItem.error ? "set" : "none");
        [player replaceCurrentItemWithPlayerItem:nil];
        printf("no item: ready %d\n", layer.readyForDisplay);

        CGRect r = AVMakeRectWithAspectRatioInsideRect(CGSizeMake(64, 48), CGRectMake(0, 0, 200, 100));
        printf("aspect rect: %g %g %g %g\n", r.origin.x, r.origin.y, r.size.width, r.size.height);
    }
    return 0;
}
