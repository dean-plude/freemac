/* SPDX-License-Identifier: GPL-3.0-or-later
 * Command buffers of two queues of one device, as Java draws a window on
 * one and copies it to the screen on another (freemac 1.NEXT, Logisim): a
 * buffer committed after another on a different queue sees what that one
 * wrote, however long it takes; and a buffer that waits for an event does
 * not hold back the one, committed after it, that signals it. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int main(void)
{
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        id<MTLCommandQueue> draw = [device newCommandQueue], show = [device newCommandQueue];
        id<MTLBuffer> picture = [device newBufferWithLength:16 options:MTLResourceStorageModeShared];
        id<MTLBuffer> screen = [device newBufferWithLength:16 options:MTLResourceStorageModeShared];

        int right = 0;
        for (int round = 1; round <= 3; round++) {
            id<MTLCommandBuffer> a = [draw commandBuffer];
            [a addScheduledHandler:^(id<MTLCommandBuffer> b) {
              [NSThread sleepForTimeInterval:0.2]; /* a slow drawing */
            }];
            id<MTLBlitCommandEncoder> fill = [a blitCommandEncoder];
            [fill fillBuffer:picture range:NSMakeRange(0, 16) value:(uint8_t)(round * 10)];
            [fill endEncoding];
            [a commit];

            id<MTLCommandBuffer> b = [show commandBuffer];
            id<MTLBlitCommandEncoder> copy = [b blitCommandEncoder];
            [copy copyFromBuffer:picture sourceOffset:0 toBuffer:screen destinationOffset:0 size:16];
            [copy endEncoding];
            [b commit];
            [b waitUntilCompleted];
            right += ((uint8_t *)screen.contents)[15] == round * 10 && a.status == MTLCommandBufferStatusCompleted;
        }
        printf("copied after the drawing it was committed after: %d of 3\n", right);

        id<MTLSharedEvent> event = [device newSharedEvent];
        id<MTLCommandBuffer> waits = [draw commandBuffer];
        [waits encodeWaitForEvent:event value:1];
        id<MTLBlitCommandEncoder> fill = [waits blitCommandEncoder];
        [fill fillBuffer:picture range:NSMakeRange(0, 16) value:99];
        [fill endEncoding];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [waits addCompletedHandler:^(id<MTLCommandBuffer> cb) {
          dispatch_semaphore_signal(done);
        }];
        [waits commit];
        id<MTLCommandBuffer> signals = [show commandBuffer];
        [signals encodeSignalEvent:event value:1];
        [signals commit];
        long late = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
        printf("a buffer waiting for an event signalled after it: ran %d, wrote %d\n", late == 0,
               ((uint8_t *)picture.contents)[0] == 99);

        id<MTLCommandBuffer> last = nil;
        for (int i = 0; i < 50; i++) {
            last = [(i % 2 ? draw : show) commandBuffer];
            [last commit];
        }
        [last waitUntilCompleted];
        printf("fifty buffers taking turns on the two queues: finished %d\n", last.status == MTLCommandBufferStatusCompleted);
    }
    return 0;
}
