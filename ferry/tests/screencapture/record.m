/* SPDX-License-Identifier: GPL-3.0-or-later
 * Recording the screen to a movie file (freemac 1.291, Ferry 0.114.0), as
 * Kap's recorder, aperture, does: an AVCaptureScreenInput to an
 * AVCaptureMovieFileOutput, started and stopped, the delegate told of
 * both, and an MP4 file whose video track is the screen's size; then the
 * same for a part of the screen (cropRect). Run by record_test.sh on an X
 * display of its own, 320x240. Argument: a folder to write in. */
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

@interface Rec : NSObject <AVCaptureFileOutputRecordingDelegate>
@property BOOL started, finished;
@property (strong) NSError *error;
@end
@implementation Rec
- (void)captureOutput:(AVCaptureFileOutput *)output
    didStartRecordingToOutputFileAtURL:(NSURL *)url
                       fromConnections:(NSArray *)connections
{
    self.started = YES;
}
- (void)captureOutput:(AVCaptureFileOutput *)output
    didFinishRecordingToOutputFileAtURL:(NSURL *)url
                        fromConnections:(NSArray *)connections
                                  error:(NSError *)error
{
    self.error = error;
    self.finished = YES;
}
@end

static void wait_for(BOOL (^done)(void), double seconds)
{
    for (int i = 0; i < seconds * 20 && !done(); i++)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
}

/* the boxes at one level of an MP4 file, and inside one of them */
static NSData *child(NSData *d, const char *type)
{
    const uint8_t *b = d.bytes;
    for (NSUInteger at = 0; at + 8 <= d.length;) {
        uint64_t size = (uint32_t)b[at] << 24 | b[at + 1] << 16 | b[at + 2] << 8 | b[at + 3], head = 8;
        if (size == 1 && at + 16 <= d.length) {    /* a 64-bit size follows the type */
            size = 0;
            for (int i = 0; i < 8; i++)
                size = size << 8 | b[at + 8 + i];
            head = 16;
        }
        if (size < head || at + size > d.length)
            break;
        if (!memcmp(b + at + 4, type, 4))
            return [d subdataWithRange:NSMakeRange(at + head, (NSUInteger)(size - head))];
        at += size;
    }
    return nil;
}

static void check(NSString *path)
{
    NSData *f = [NSData dataWithContentsOfFile:path];
    NSData *tkhd = child(child(child(f, "moov"), "trak"), "tkhd");
    printf("  file: %s, starts with ftyp: %s, has a movie: %s, video frames: %s\n", f.length ? "written" : "none",
           f.length > 8 && !memcmp((const char *)f.bytes + 4, "ftyp", 4) ? "yes" : "no", tkhd ? "yes" : "no",
           child(f, "mdat").length > 0 ? "yes" : "no");
    if (tkhd.length >= 84) {
        const uint8_t *t = (const uint8_t *)tkhd.bytes + tkhd.length - 8;
        printf("  track size: %ux%u\n", (unsigned)(t[0] << 8 | t[1]), (unsigned)(t[4] << 8 | t[5]));
    }
}

static void record(NSString *path, CGRect crop)
{
    AVCaptureSession *session = [AVCaptureSession new];
    AVCaptureScreenInput *screen = [[AVCaptureScreenInput alloc] initWithDisplayID:CGMainDisplayID()];
    if (!CGRectIsEmpty(crop))
        screen.cropRect = crop;
    screen.minFrameDuration = CMTimeMake(1, 15);
    AVCaptureMovieFileOutput *movie = [AVCaptureMovieFileOutput new];
    printf("  input added: %s, output added: %s\n", [session canAddInput:screen] ? "yes" : "no",
           [session canAddOutput:movie] ? "yes" : "no");
    [session addInput:screen];
    [session addOutput:movie];
    [session startRunning];
    Rec *rec = [Rec new];
    [movie startRecordingToOutputFileURL:[NSURL fileURLWithPath:path] recordingDelegate:rec];
    wait_for(^{ return rec.started; }, 10);
    printf("  started: %s, recording: %s\n", rec.started ? "yes" : "no", movie.isRecording ? "yes" : "no");
    wait_for(^{ return NO; }, 1.5);
    [movie stopRecording];
    wait_for(^{ return rec.finished; }, 20);
    BOOL ok = !rec.error || [rec.error.userInfo[AVErrorRecordingSuccessfullyFinishedKey] boolValue];
    printf("  finished: %s, successfully: %s, a second or more: %s\n", rec.finished ? "yes" : "no", ok ? "yes" : "no",
           CMTimeGetSeconds(movie.recordedDuration) >= 1 ? "yes" : "no");
    [session stopRunning];
    check(path);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 2)
            return 2;
        NSString *dir = @(argv[1]);
        printf("the whole screen:\n");
        record([dir stringByAppendingPathComponent:@"screen.mp4"], CGRectNull);
        printf("a part of it:\n");
        record([dir stringByAppendingPathComponent:@"part.mp4"], CGRectMake(40, 20, 160, 120));
    }
    return 0;
}
