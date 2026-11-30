// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's Swift overlay for CoreMedia (freemac 1.291): what a Mac's
// CoreMedia adds to CMTime and CMTimeRange in Swift, built on the C calls
// (appkit/CoreMedia.m). Aperture, the screen recorder Kap runs, makes its
// frame durations with CMTime(seconds:preferredTimescale:). Written for
// freemac from Apple's public CoreMedia documentation.

@_exported import CoreMedia

extension CMTime {
    public init(value: CMTimeValue, timescale: CMTimeScale) {
        self = CMTimeMake(value, timescale)
    }
    public init(seconds: Double, preferredTimescale: CMTimeScale) {
        self = CMTimeMakeWithSeconds(seconds, preferredTimescale)
    }
    public init(value: CMTimeValue, timescale: CMTimeScale, flags: CMTimeFlags, epoch: CMTimeEpoch) {
        self.init()
        self.value = value
        self.timescale = timescale
        self.flags = flags
        self.epoch = epoch
    }

    public var seconds: Double { CMTimeGetSeconds(self) }
    public var isValid: Bool { flags & CMTimeFlags(kCMTimeFlags_Valid) != 0 }
    public var isPositiveInfinity: Bool { isValid && flags & CMTimeFlags(kCMTimeFlags_PositiveInfinity) != 0 }
    public var isNegativeInfinity: Bool { isValid && flags & CMTimeFlags(kCMTimeFlags_NegativeInfinity) != 0 }
    public var isIndefinite: Bool { isValid && flags & CMTimeFlags(kCMTimeFlags_Indefinite) != 0 }
    public var isNumeric: Bool {
        flags & CMTimeFlags(kCMTimeFlags_Valid | kCMTimeFlags_PositiveInfinity | kCMTimeFlags_NegativeInfinity
            | kCMTimeFlags_Indefinite) == CMTimeFlags(kCMTimeFlags_Valid)
    }
    public var hasBeenRounded: Bool { isNumeric && flags & CMTimeFlags(kCMTimeFlags_HasBeenRounded) != 0 }

    public static var zero: CMTime { kCMTimeZero }
    public static var invalid: CMTime { kCMTimeInvalid }
    public static var indefinite: CMTime { kCMTimeIndefinite }
    public static var positiveInfinity: CMTime { kCMTimePositiveInfinity }
    public static var negativeInfinity: CMTime { kCMTimeNegativeInfinity }

    public func convertScale(_ newTimescale: Int32, method: CMTimeRoundingMethod) -> CMTime {
        CMTimeConvertScale(self, newTimescale, method)
    }
}

extension CMTime: Equatable, Comparable {
    public static func == (time1: CMTime, time2: CMTime) -> Bool { CMTimeCompare(time1, time2) == 0 }
    public static func < (time1: CMTime, time2: CMTime) -> Bool { CMTimeCompare(time1, time2) < 0 }
}

public func + (addend1: CMTime, addend2: CMTime) -> CMTime { CMTimeAdd(addend1, addend2) }
public func - (minuend: CMTime, subtrahend: CMTime) -> CMTime { CMTimeSubtract(minuend, subtrahend) }
public prefix func - (time: CMTime) -> CMTime { CMTimeSubtract(kCMTimeZero, time) }
public func += (left: inout CMTime, right: CMTime) { left = left + right }
public func -= (minuend: inout CMTime, subtrahend: CMTime) { minuend = minuend - subtrahend }
public func * (time: CMTime, multiplier: Int32) -> CMTime { CMTimeMultiply(time, multiplier) }
public func * (multiplier: Int32, time: CMTime) -> CMTime { CMTimeMultiply(time, multiplier) }
public func * (time: CMTime, multiplier: Float64) -> CMTime { CMTimeMultiplyByFloat64(time, multiplier) }
public func * (multiplier: Float64, time: CMTime) -> CMTime { CMTimeMultiplyByFloat64(time, multiplier) }
public func *= (time: inout CMTime, multiplier: Int32) { time = time * multiplier }
public func *= (time: inout CMTime, multiplier: Float64) { time = time * multiplier }

extension CMTimeRange {
    public init(start: CMTime, duration: CMTime) {
        self = CMTimeRangeMake(start, duration)
    }
    public init(start: CMTime, end: CMTime) {
        self = CMTimeRangeMake(start, CMTimeSubtract(end, start))
    }
    public var end: CMTime { CMTimeAdd(start, duration) }
    public var isValid: Bool {
        start.isValid && duration.isValid && duration.epoch == 0 && duration.value >= 0
    }
    public var isIndefinite: Bool { isValid && (start.isIndefinite || duration.isIndefinite) }
    public var isEmpty: Bool { isValid && duration == .zero }
    public static var zero: CMTimeRange { kCMTimeRangeZero }
    public static var invalid: CMTimeRange { kCMTimeRangeInvalid }
    public func containsTime(_ time: CMTime) -> Bool { start <= time && time < end }
    public func containsTimeRange(_ range: CMTimeRange) -> Bool { start <= range.start && range.end <= end }
    public func intersection(_ other: CMTimeRange) -> CMTimeRange {
        let s = max(start, other.start), e = min(end, other.end)
        return s < e ? CMTimeRange(start: s, end: e) : CMTimeRange(start: s, duration: .zero)
    }
    public func union(_ other: CMTimeRange) -> CMTimeRange {
        CMTimeRange(start: min(start, other.start), end: max(end, other.end))
    }
}

extension CMTimeRange: Equatable {
    public static func == (range1: CMTimeRange, range2: CMTimeRange) -> Bool {
        range1.start == range2.start && range1.duration == range2.duration
    }
}
