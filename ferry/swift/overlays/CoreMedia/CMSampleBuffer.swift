// SPDX-License-Identifier: GPL-3.0-or-later
//
// What a Mac's CoreMedia adds to a sample buffer in Swift (freemac 1.299):
// its image, which AltTab reads from the frames ScreenCaptureKit gives it.
// Written for freemac from Apple's public CoreMedia documentation.

extension CMSampleBuffer {
    /// The buffer's picture, when it holds one.
    public var imageBuffer: CVImageBuffer? { CMSampleBufferGetImageBuffer(self)?.takeUnretainedValue() }
}
