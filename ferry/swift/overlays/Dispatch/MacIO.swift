// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of Dispatch as an app built on a Mac calls it (freemac 1.280, for
// CodeEdit): queues as Combine schedulers, a queue's quality of service,
// asyncAndWait, process sources, data objects and I/O channels. As in
// Mac.swift, these have the Mac's names and shapes (OS_dispatch_queue,
// OS_dispatch_io, DispatchData) and hand the work to Ferry's own dispatch.
// Written for Ferry from Apple's documentation of Dispatch.

import Combine

// ---- a queue as a Combine scheduler --------------------------------------------------------

extension OS_dispatch_queue: Scheduler {
    public struct SchedulerTimeType: Strideable, Codable, Hashable, Sendable {
        public var dispatchTime: DispatchTime
        public init(_ time: DispatchTime) { dispatchTime = time }
        public init(from decoder: Decoder) throws {
            dispatchTime = DispatchTime(uptimeNanoseconds: try decoder.singleValueContainer().decode(UInt64.self))
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(dispatchTime.uptimeNanoseconds)
        }

        public func distance(to other: SchedulerTimeType) -> Stride {
            Stride(.nanoseconds(Int(Int64(bitPattern: other.dispatchTime.uptimeNanoseconds &- dispatchTime.uptimeNanoseconds))))
        }
        public func advanced(by n: Stride) -> SchedulerTimeType { SchedulerTimeType(dispatchTime + .nanoseconds(n.magnitude)) }

        public static func == (a: SchedulerTimeType, b: SchedulerTimeType) -> Bool { a.dispatchTime == b.dispatchTime }
        public func hash(into h: inout Hasher) { h.combine(dispatchTime.rawValue) }

        public struct Stride: SchedulerTimeIntervalConvertible, Comparable, SignedNumeric, ExpressibleByFloatLiteral,
                              Codable, Hashable, Sendable {
            /// In nanoseconds.
            public var magnitude: Int
            public init(_ interval: DispatchTimeInterval) {
                switch interval {
                case .seconds(let s): magnitude = s * 1_000_000_000
                case .milliseconds(let ms): magnitude = ms * 1_000_000
                case .microseconds(let us): magnitude = us * 1000
                case .nanoseconds(let ns): magnitude = ns
                case .never: magnitude = .max
                @unknown default: magnitude = .max
                }
            }
            public init(floatLiteral value: Double) { magnitude = Int(value * 1e9) }
            public init(integerLiteral value: Int) { magnitude = value * 1_000_000_000 }
            public init?<T: BinaryInteger>(exactly source: T) {
                guard let v = Int(exactly: source) else { return nil }
                magnitude = v * 1_000_000_000
            }
            public var timeInterval: DispatchTimeInterval { .nanoseconds(magnitude) }

            public static func seconds(_ s: Int) -> Stride { Stride(.seconds(s)) }
            public static func seconds(_ s: Double) -> Stride { Stride(floatLiteral: s) }
            public static func milliseconds(_ ms: Int) -> Stride { Stride(.milliseconds(ms)) }
            public static func microseconds(_ us: Int) -> Stride { Stride(.microseconds(us)) }
            public static func nanoseconds(_ ns: Int) -> Stride { Stride(.nanoseconds(ns)) }

            public static func < (a: Stride, b: Stride) -> Bool { a.magnitude < b.magnitude }
            public static func + (a: Stride, b: Stride) -> Stride { .nanoseconds(a.magnitude + b.magnitude) }
            public static func - (a: Stride, b: Stride) -> Stride { .nanoseconds(a.magnitude - b.magnitude) }
            public static func * (a: Stride, b: Stride) -> Stride { .nanoseconds(a.magnitude * b.magnitude / 1_000_000_000) }
            public static func += (a: inout Stride, b: Stride) { a = a + b }
            public static func -= (a: inout Stride, b: Stride) { a = a - b }
            public static func *= (a: inout Stride, b: Stride) { a = a * b }
        }
    }

    public struct SchedulerOptions {
        public var qos: DispatchQoS
        public var flags: DispatchWorkItemFlags
        public var group: OS_dispatch_group?
        public init(qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [], group: OS_dispatch_group? = nil) {
            self.qos = qos
            self.flags = flags
            self.group = group
        }
    }

    public var now: SchedulerTimeType { SchedulerTimeType(.now()) }
    public var minimumTolerance: SchedulerTimeType.Stride { .nanoseconds(0) }

    public func schedule(options: SchedulerOptions?, _ action: @escaping () -> Void) {
        async(group: options?.group, qos: options?.qos ?? .unspecified, flags: options?.flags ?? []) { action() }
    }

    public func schedule(after date: SchedulerTimeType, tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                         _ action: @escaping () -> Void) {
        asyncAfter(deadline: date.dispatchTime, qos: options?.qos ?? .unspecified, flags: options?.flags ?? []) { action() }
    }

    public func schedule(after date: SchedulerTimeType, interval: SchedulerTimeType.Stride,
                         tolerance: SchedulerTimeType.Stride, options: SchedulerOptions?,
                         _ action: @escaping () -> Void) -> Cancellable {
        let timer = DispatchSource.makeTimerSource(queue: _queue)
        timer.schedule(deadline: date.dispatchTime, repeating: interval.timeInterval)
        timer.setEventHandler(handler: action)
        timer.resume()
        return AnyCancellable { timer.cancel() }
    }
}

// ---- a queue's quality of service, and asyncAndWait ----------------------------------------

extension OS_dispatch_queue {
    public var qos: DispatchQoS { _queue.qos }

    /// The work run on the queue, waiting for it (macOS 14). Ferry runs it as sync does.
    public func asyncAndWait<T>(execute work: () throws -> T) rethrows -> T {
        try _queue.sync(flags: [], execute: work)
    }
}

// ---- process sources -----------------------------------------------------------------------

extension OS_dispatch_source {
    /// What a process source watches for, DISPATCH_PROC_*.
    public struct ProcessEvent: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static var exit: ProcessEvent { ProcessEvent(rawValue: 0x8000_0000) }
        public static var fork: ProcessEvent { ProcessEvent(rawValue: 0x4000_0000) }
        public static var exec: ProcessEvent { ProcessEvent(rawValue: 0x2000_0000) }
        public static var signal: ProcessEvent { ProcessEvent(rawValue: 0x0800_0000) }
        public static var all: ProcessEvent { [.exit, .fork, .exec, .signal] }
    }

    public class func makeProcessSource(identifier: Int32, eventMask: ProcessEvent,
                                        queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_proc {
        let q: NSObject = queue ?? unsafeBitCast(DispatchQueue.global().__object, to: OS_dispatch_queue.self)
        let s = dispatch_source_create(_ferry_dispatch_source_type(7), UInt(identifier), eventMask.rawValue, q)!
        return unsafeBitCast(s, to: OS_dispatch_source_proc.self)
    }
}

extension OS_dispatch_source_proc {
    public var handle: Int32 { Int32(truncatingIfNeeded: dispatch_source_get_handle(unsafeBitCast(self, to: NSObject.self))) }
    public var data: OS_dispatch_source.ProcessEvent {
        OS_dispatch_source.ProcessEvent(rawValue: dispatch_source_get_data(unsafeBitCast(self, to: NSObject.self)))
    }
    public var mask: OS_dispatch_source.ProcessEvent {
        OS_dispatch_source.ProcessEvent(rawValue: dispatch_source_get_mask(unsafeBitCast(self, to: NSObject.self)))
    }
}

// ---- signal, file descriptor and program data sources (freemac 1.299, AltTab) ---------------

extension OS_dispatch_source {
    private static func _make(_ type: Int32, _ handle: UInt, _ mask: UInt, _ queue: OS_dispatch_queue?) -> NSObject {
        let q: NSObject = queue ?? unsafeBitCast(DispatchQueue.global().__object, to: OS_dispatch_queue.self)
        return dispatch_source_create(_ferry_dispatch_source_type(type), handle, mask, q)!
    }
    public class func makeSignalSource(signal: Int32, queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_signal {
        unsafeBitCast(_make(6, UInt(signal), 0, queue), to: OS_dispatch_source_signal.self)
    }
    public class func makeReadSource(fileDescriptor: Int32, queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_read {
        unsafeBitCast(_make(4, UInt(fileDescriptor), 0, queue), to: OS_dispatch_source_read.self)
    }
    public class func makeWriteSource(fileDescriptor: Int32, queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_write {
        unsafeBitCast(_make(5, UInt(fileDescriptor), 0, queue), to: OS_dispatch_source_write.self)
    }
    public class func makeUserDataAddSource(queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_data_add {
        unsafeBitCast(_make(1, 0, 0, queue), to: OS_dispatch_source_data_add.self)
    }
    public class func makeUserDataOrSource(queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_data_or {
        unsafeBitCast(_make(2, 0, 0, queue), to: OS_dispatch_source_data_or.self)
    }
    public class func makeUserDataReplaceSource(queue: OS_dispatch_queue? = nil) -> OS_dispatch_source_data_replace {
        unsafeBitCast(_make(3, 0, 0, queue), to: OS_dispatch_source_data_replace.self)
    }
}

extension OS_dispatch_source_signal {
    public var handle: Int32 { Int32(truncatingIfNeeded: dispatch_source_get_handle(unsafeBitCast(self, to: NSObject.self))) }
}
extension OS_dispatch_source_read {
    public var handle: Int32 { Int32(truncatingIfNeeded: dispatch_source_get_handle(unsafeBitCast(self, to: NSObject.self))) }
}
extension OS_dispatch_source_write {
    public var handle: Int32 { Int32(truncatingIfNeeded: dispatch_source_get_handle(unsafeBitCast(self, to: NSObject.self))) }
}
extension OS_dispatch_source_data_add {
    public func add(data: UInt) { dispatch_source_merge_data(unsafeBitCast(self, to: NSObject.self), data) }
}
extension OS_dispatch_source_data_or {
    public func or(data: UInt) { dispatch_source_merge_data(unsafeBitCast(self, to: NSObject.self), data) }
}
extension OS_dispatch_source_data_replace {
    public func replace(data: UInt) { dispatch_source_merge_data(unsafeBitCast(self, to: NSObject.self), data) }
}

// ---- data objects --------------------------------------------------------------------------

/// Bytes held by dispatch, as a value: a Mac's DispatchData.
public struct DispatchData: RandomAccessCollection, Sendable {
    nonisolated(unsafe) var __wrapped: NSObject

    public static let empty = DispatchData(__data: dispatch_data_create(nil, 0, nil, nil))

    init(__data: NSObject) { __wrapped = __data }

    /// A copy of the bytes.
    public init(bytes buffer: UnsafeRawBufferPointer) {
        __wrapped = dispatch_data_create(buffer.baseAddress, buffer.count, nil, nil)
    }
    public init(bytes buffer: UnsafeBufferPointer<UInt8>) {
        self.init(bytes: UnsafeRawBufferPointer(buffer))
    }

    public var count: Int { dispatch_data_get_size(__wrapped) }
    public var startIndex: Int { 0 }
    public var endIndex: Int { count }
    public func index(after i: Int) -> Int { i + 1 }
    public func index(before i: Int) -> Int { i - 1 }

    public subscript(index: Int) -> UInt8 {
        var b: UInt8 = 0
        _ = withUnsafeMutablePointer(to: &b) {
            copyBytes(to: UnsafeMutableBufferPointer(start: $0, count: 1), from: index ..< index + 1)
        }
        return b
    }

    /// The bytes in a range, copied out as far as the buffer holds them.
    public func copyBytes<DestinationType>(to pointer: UnsafeMutableBufferPointer<DestinationType>,
                                           from range: Range<Int>? = nil) -> Int {
        let r = range ?? 0 ..< count
        let room = pointer.count * MemoryLayout<DestinationType>.stride
        let want = Swift.min(r.count, room)
        guard want > 0, let dst = UnsafeMutableRawPointer(pointer.baseAddress) else { return 0 }
        var copied = 0
        _ = dispatch_data_apply(__wrapped) { _, offset, buffer, size in
            let lo = Swift.max(offset, r.lowerBound), hi = Swift.min(offset + size, r.lowerBound + want)
            if lo < hi, let buffer {
                (dst + (lo - r.lowerBound)).copyMemory(from: buffer + (lo - offset), byteCount: hi - lo)
                copied += hi - lo
            }
            return offset + size < r.lowerBound + want
        }
        return copied
    }

    public func copyBytes(to pointer: UnsafeMutablePointer<UInt8>, count: Int) {
        _ = copyBytes(to: UnsafeMutableBufferPointer(start: pointer, count: count), from: 0 ..< Swift.min(count, self.count))
    }

    public func withUnsafeBytes<Result, ContentType>(body: (UnsafePointer<ContentType>) throws -> Result) rethrows -> Result {
        var p: UnsafeRawPointer?
        var n = 0
        let map = dispatch_data_create_map(__wrapped, &p, &n)
        defer { withExtendedLifetime(map) {} }
        return try body((p ?? UnsafeRawPointer(bitPattern: 1)!).assumingMemoryBound(to: ContentType.self))
    }

    public mutating func append(_ other: DispatchData) {
        __wrapped = dispatch_data_create_concat(__wrapped, other.__wrapped)
    }
    public mutating func append(_ bytes: UnsafeRawBufferPointer) { append(DispatchData(bytes: bytes)) }

    public func subdata(in range: Range<Int>) -> DispatchData {
        DispatchData(__data: dispatch_data_create_subrange(__wrapped, range.lowerBound, range.count))
    }
}

// ---- I/O channels --------------------------------------------------------------------------

extension OS_dispatch_io {
    public enum StreamType: UInt {
        case stream = 0
        case random = 1
    }

    public struct CloseFlags: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static var stop: CloseFlags { CloseFlags(rawValue: 1) }
    }

    /// A channel on a file descriptor.
    public convenience init(type: StreamType, fileDescriptor: Int32, queue: OS_dispatch_queue,
                            cleanupHandler: @escaping (Int32) -> Void) {
        let io = dispatch_io_create(type.rawValue, fileDescriptor, queue) { cleanupHandler($0) }
        self.init(__ferryIO: io)
    }

    /// A channel on a file, opened as open(2) would.
    public convenience init(type: StreamType, path: UnsafePointer<Int8>, oflag: Int32, mode: mode_t,
                            queue: OS_dispatch_queue, cleanupHandler: @escaping (Int32) -> Void) {
        let io = dispatch_io_create_with_path(type.rawValue, path, oflag, mode, queue) { cleanupHandler($0) }
        self.init(__ferryIO: io)
    }

    public func read(offset: off_t, length: Int, queue: OS_dispatch_queue,
                     ioHandler: @escaping (Bool, DispatchData?, Int32) -> Void) {
        dispatch_io_read(self, offset, length, queue) { done, data, error in
            ioHandler(done, data.map { DispatchData(__data: $0) }, error)
        }
    }

    public func write(offset: off_t, data: DispatchData, queue: OS_dispatch_queue,
                      ioHandler: @escaping (Bool, DispatchData?, Int32) -> Void) {
        dispatch_io_write(self, offset, data.__wrapped, queue) { done, data, error in
            ioHandler(done, data.map { DispatchData(__data: $0) }, error)
        }
    }

    public class func read(fromFileDescriptor: Int32, maxLength: Int, runningHandlerOn queue: OS_dispatch_queue,
                           handler: @escaping (DispatchData, Int32) -> Void) {
        dispatch_read(fromFileDescriptor, maxLength, queue) { data, error in
            handler(data.map { DispatchData(__data: $0) } ?? .empty, error)
        }
    }

    public class func write(toFileDescriptor: Int32, data: DispatchData, runningHandlerOn queue: OS_dispatch_queue,
                            handler: @escaping (DispatchData?, Int32) -> Void) {
        dispatch_write(toFileDescriptor, data.__wrapped, queue) { data, error in
            handler(data.map { DispatchData(__data: $0) }, error)
        }
    }

    public func close(flags: CloseFlags = []) { dispatch_io_close(self, flags.rawValue) }
    public var fileDescriptor: Int32 { dispatch_io_get_descriptor(self) }
    public func setLimit(highWater: Int) { dispatch_io_set_high_water(self, highWater) }
    public func setLimit(lowWater: Int) { dispatch_io_set_low_water(self, lowWater) }
    public func barrier(execute: @escaping () -> Void) { dispatch_io_barrier(self) { execute() } }
}
