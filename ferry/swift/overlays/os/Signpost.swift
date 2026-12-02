// SPDX-License-Identifier: GPL-3.0-or-later
//
// Signposts as an app built on a Mac calls them (freemac 1.301, AeroSpace):
// OSSignposter, OSSignpostID and the state of an interval, with the Mac's
// names and shapes, from Apple's documentation of the os module. Ferry
// records no signposts, so OS_os_log.signpostsEnabled is false, and an app
// that checks it (as the code the Mac's compiler writes into the app does)
// skips the work of building one. Intervals still keep their state, so an
// interval ended twice is caught as on a Mac.

import Foundation

extension os_signpost_type_t {
    public static var event: os_signpost_type_t { os_signpost_type_t(rawValue: 0x00) }
    public static var begin: os_signpost_type_t { os_signpost_type_t(rawValue: 0x01) }
    public static var end: os_signpost_type_t { os_signpost_type_t(rawValue: 0x02) }
}

extension OS_os_log {
    /// A category with a meaning of its own to the tools that show signposts.
    public struct Category: Sendable, Hashable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let pointsOfInterest = Category(rawValue: "PointsOfInterest")
        public static let dynamicTracing = Category(rawValue: "DynamicTracing")
        public static let dynamicStackTracing = Category(rawValue: "DynamicStackTracing")
    }

    public convenience init(subsystem: String, category: Category) {
        self.init(__subsystem: subsystem, category: category.rawValue)
    }

    /// Whether signposts sent to this log are kept: never, here.
    public var signpostsEnabled: Bool { false }
}

/// The name of one signpost, or of one interval, among those of a log.
public struct OSSignpostID: Comparable, Hashable, Sendable {
    public let rawValue: UInt64

    public init(_ value: UInt64) { rawValue = value }
    public init(log: OS_os_log) { rawValue = OSSignpostID._next() }
    public init(log: OS_os_log, object: AnyObject) {
        rawValue = UInt64(UInt(bitPattern: ObjectIdentifier(object).hashValue))
    }

    /// For a log whose intervals never overlap.
    public static let exclusive = OSSignpostID(0xEEEE_B0B5_B2B2_EEEE)
    public static let null = OSSignpostID(0)
    public static let invalid = OSSignpostID(~0)

    public static func < (a: OSSignpostID, b: OSSignpostID) -> Bool { a.rawValue < b.rawValue }

    private static let _counter = _SignpostCounter()
    static func _next() -> UInt64 { _counter.next() }
}

final class _SignpostCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt64 = 0
    func next() -> UInt64 { lock.lock(); defer { lock.unlock() }; value += 1; return value }
}

/// What can go wrong with an interval.
public enum OSSignpostError: Error, Sendable {
    /// The interval was ended before.
    case doubleEnd
    /// Nothing went wrong.
    case none
}

/// An interval begun and not yet, or already, ended.
public final class OSSignpostIntervalState: Codable, @unchecked Sendable {
    public let signpostID: OSSignpostID
    private let lock = NSLock()
    private var isOpen: Bool

    public init(id: OSSignpostID, isOpen: Bool = true) {
        self.signpostID = id
        self.isOpen = isOpen
    }

    /// The state of an interval begun on another thread or in another
    /// process, to end it here.
    public static func beginState(id: OSSignpostID) -> OSSignpostIntervalState {
        OSSignpostIntervalState(id: id, isOpen: true)
    }

    private enum CodingKeys: String, CodingKey { case id, isOpen }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        signpostID = OSSignpostID(try c.decode(UInt64.self, forKey: .id))
        isOpen = try c.decode(Bool.self, forKey: .isOpen)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(signpostID.rawValue, forKey: .id)
        try c.encode(_isOpen, forKey: .isOpen)
    }

    var _isOpen: Bool { lock.lock(); defer { lock.unlock() }; return isOpen }

    /// Ends the interval, saying whether it was ended before.
    func _consume() -> OSSignpostError {
        lock.lock(); defer { lock.unlock() }
        if !isOpen { return .doubleEnd }
        isOpen = false
        return .none
    }
}

/// Ends an interval's state, saying whether it had been ended before: what
/// the code that ends an interval in an app built on a Mac calls.
public func checkForErrorAndConsumeState(state: OSSignpostIntervalState) -> OSSignpostError {
    state._consume()
}

/// Sends a log's signposts.
public struct OSSignposter: @unchecked Sendable {
    public let logHandle: OS_os_log

    public init(logHandle: OS_os_log) { self.logHandle = logHandle }
    public init(subsystem: String, category: String) {
        self.init(logHandle: OS_os_log(subsystem: subsystem, category: category))
    }
    public init(subsystem: String, category: OS_os_log.Category) {
        self.init(logHandle: OS_os_log(subsystem: subsystem, category: category))
    }
    public init() { self.init(logHandle: .default) }

    public static var disabled: OSSignposter { OSSignposter(logHandle: .disabled) }

    public var isEnabled: Bool { logHandle.signpostsEnabled }

    public func makeSignpostID() -> OSSignpostID { OSSignpostID(log: logHandle) }
    public func makeSignpostID(from object: AnyObject) -> OSSignpostID { OSSignpostID(log: logHandle, object: object) }

    public func emitEvent(_ name: StaticString, id: OSSignpostID = .exclusive) {}
    public func emitEvent(_ name: StaticString, id: OSSignpostID = .exclusive, _ message: String) {}

    public func beginInterval(_ name: StaticString, id: OSSignpostID = .exclusive) -> OSSignpostIntervalState {
        OSSignpostIntervalState(id: id, isOpen: true)
    }
    public func beginInterval(_ name: StaticString, id: OSSignpostID = .exclusive, _ message: String) -> OSSignpostIntervalState {
        OSSignpostIntervalState(id: id, isOpen: true)
    }
    public func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) {
        _ = checkForErrorAndConsumeState(state: state)
    }
    public func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState, _ message: String) {
        _ = checkForErrorAndConsumeState(state: state)
    }
    public func beginAnimationInterval(_ name: StaticString, id: OSSignpostID = .exclusive) -> OSSignpostIntervalState {
        OSSignpostIntervalState(id: id, isOpen: true)
    }

    public func withIntervalSignpost<T>(_ name: StaticString, id: OSSignpostID = .exclusive,
                                        around task: () throws -> T) rethrows -> T {
        let state = beginInterval(name, id: id)
        defer { endInterval(name, state) }
        return try task()
    }
}
