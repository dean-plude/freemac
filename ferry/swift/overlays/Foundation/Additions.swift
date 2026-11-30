// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of Foundation's Swift side (freemac 1.280, for CodeEdit): sorting
// with comparators, ranges as values, decimals from numbers and strings,
// file enumeration with URLs, and the localized string properties. Each has
// the name and shape Apple's Foundation documentation gives it. Written for
// Ferry.

// ---- sorting -------------------------------------------------------------------------

/// Which way a comparator sorts. Frozen, as on a Mac: apps pass it by
/// value (freemac 1.288, CotEditor).
@frozen public enum SortOrder: Hashable, Codable, Sendable {
    case forward
    case reverse
}

/// Something that orders two values.
public protocol SortComparator<Compared>: Hashable {
    associatedtype Compared
    func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult
    var order: SortOrder { get set }
}

/// Never as a comparator, which SwiftUI's unsorted table columns name
/// (freemac 1.281)
extension Never: SortComparator {
    public typealias Compared = Never
    public func compare(_ lhs: Never, _ rhs: Never) -> ComparisonResult {}
    public var order: SortOrder { get { fatalError() } set {} }
}

extension ComparisonResult {
    func _reversed(_ order: SortOrder) -> ComparisonResult {
        guard order == .reverse else { return self }
        switch self {
        case .orderedAscending: return .orderedDescending
        case .orderedDescending: return .orderedAscending
        default: return self
        }
    }
}

/// Orders values by one of their properties.
public struct KeyPathComparator<Compared>: SortComparator {
    public let keyPath: PartialKeyPath<Compared>
    public var order: SortOrder
    let _compare: (Compared, Compared) -> ComparisonResult

    public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value>, order: SortOrder = .forward) {
        self.keyPath = keyPath
        self.order = order
        _compare = { a, b in
            let x = a[keyPath: keyPath], y = b[keyPath: keyPath]
            return x < y ? .orderedAscending : y < x ? .orderedDescending : .orderedSame
        }
    }
    public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value?>, order: SortOrder = .forward) {
        self.keyPath = keyPath
        self.order = order
        _compare = { a, b in
            switch (a[keyPath: keyPath], b[keyPath: keyPath]) {
            case (nil, nil): return .orderedSame
            case (nil, _): return .orderedAscending
            case (_, nil): return .orderedDescending
            case let (x?, y?): return x < y ? .orderedAscending : y < x ? .orderedDescending : .orderedSame
            }
        }
    }

    init(_keyPath: PartialKeyPath<Compared>, order: SortOrder, _ compare: @escaping (Compared, Compared) -> ComparisonResult) {
        keyPath = _keyPath
        self.order = order
        _compare = compare
    }

    public func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult { _compare(lhs, rhs)._reversed(order) }

    public static func == (a: Self, b: Self) -> Bool { a.keyPath == b.keyPath && a.order == b.order }
    public func hash(into h: inout Hasher) {
        h.combine(keyPath)
        h.combine(order)
    }
}

/// Orders values by one of their properties, as a value that can be kept
/// and compared (freemac 1.282, SwiftData's fetches take a list of them).
public struct SortDescriptor<Compared>: SortComparator, @unchecked Sendable {
    public var order: SortOrder
    public let keyPath: PartialKeyPath<Compared>?
    let _compare: (Compared, Compared) -> ComparisonResult

    public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value>, order: SortOrder = .forward) {
        let c = KeyPathComparator(keyPath)
        self.keyPath = keyPath
        self.order = order
        _compare = { c.compare($0, $1) }
    }
    public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value?>, order: SortOrder = .forward) {
        let c = KeyPathComparator(keyPath)
        self.keyPath = keyPath
        self.order = order
        _compare = { c.compare($0, $1) }
    }

    public func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult { _compare(lhs, rhs)._reversed(order) }

    public static func == (a: Self, b: Self) -> Bool { a.keyPath == b.keyPath && a.order == b.order }
    public func hash(into h: inout Hasher) {
        h.combine(keyPath)
        h.combine(order)
    }
}

extension Sequence {
    public func sorted<Comparator: SortComparator>(using comparator: Comparator) -> [Element]
    where Comparator.Compared == Element {
        sorted { comparator.compare($0, $1) == .orderedAscending }
    }
    public func sorted<S: Sequence, Comparator: SortComparator>(using comparators: S) -> [Element]
    where S.Element == Comparator, Element == Comparator.Compared {
        let all = Array(comparators)
        return sorted { a, b in
            for c in all {
                switch c.compare(a, b) {
                case .orderedAscending: return true
                case .orderedDescending: return false
                default: continue
                }
            }
            return false
        }
    }
}

extension MutableCollection where Self: RandomAccessCollection {
    public mutating func sort<Comparator: SortComparator>(using comparator: Comparator) where Comparator.Compared == Element {
        sort { comparator.compare($0, $1) == .orderedAscending }
    }
}

// ---- NSRange as a value --------------------------------------------------------------

extension NSRange: @retroactive Hashable, @retroactive CustomStringConvertible {
    public static func == (a: NSRange, b: NSRange) -> Bool { a.location == b.location && a.length == b.length }
    public func hash(into h: inout Hasher) {
        h.combine(location)
        h.combine(length)
    }
    public var description: String { "{\(location), \(length)}" }

    /// The part two ranges share, or nil if they don't meet.
    public func intersection(_ other: NSRange) -> NSRange? {
        let lo = Swift.max(location, other.location)
        let hi = Swift.min(location + length, other.location + other.length)
        return hi < lo ? nil : NSRange(location: lo, length: hi - lo)
    }
    public func union(_ other: NSRange) -> NSRange {
        let lo = Swift.min(location, other.location)
        return NSRange(location: lo, length: Swift.max(location + length, other.location + other.length) - lo)
    }
    public var lowerBound: Int { location }
    public var upperBound: Int { location + length }
    public func contains(_ index: Int) -> Bool { index >= location && index < location + length }
}

extension NSRange: @retroactive Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let location = try c.decode(Int.self)
        let length = try c.decode(Int.self)
        self.init(location: location, length: length)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(location)
        try c.encode(length)
    }
}

extension NSRange: @retroactive _ObjectiveCBridgeable {
    public func _bridgeToObjectiveC() -> NSValue { NSValue(range: self) }
    public static func _forceBridgeFromObjectiveC(_ x: NSValue, result: inout NSRange?) { result = x.rangeValue }
    public static func _conditionallyBridgeFromObjectiveC(_ x: NSValue, result: inout NSRange?) -> Bool {
        result = x.rangeValue
        return true
    }
    public static func _unconditionallyBridgeFromObjectiveC(_ source: NSValue?) -> NSRange {
        source?.rangeValue ?? NSRange(location: 0, length: 0)
    }
}

// ---- decimals ------------------------------------------------------------------------

extension NSDecimal {
    public init(_ value: Double) {
        self = NSDecimalNumber(string: String(format: "%.17g", value)).decimalValue
    }
    public init(_ value: Int64) {
        self = NSDecimalNumber(string: String(value)).decimalValue
    }
    public init(_ value: Int) { self.init(Int64(value)) }
    public init?(string: __shared String, locale: __shared Locale? = nil) {
        let n = NSDecimalNumber(string: string, locale: locale.map { $0._ns }) ?? NSDecimalNumber(string: "NaN")!
        var d = n.decimalValue
        if NSDecimalIsNotANumber(&d) { return nil }
        self = d
    }
}

// ---- IndexSet ------------------------------------------------------------------------

extension IndexSet {
    /// Whether any of the integers in a range is in the set.
    public func intersects(integersIn range: Range<Int>) -> Bool {
        rangeView.contains { $0.overlaps(range) }
    }
    public func intersects(integersIn range: ClosedRange<Int>) -> Bool { intersects(integersIn: Range(range)) }
}

// ---- strings -------------------------------------------------------------------------

extension StringProtocol {
    public var localizedLowercase: String { NSString(string: String(self)).localizedLowercase }
    public var localizedUppercase: String { String(self).uppercased() }
    public var localizedCapitalized: String { NSString(string: String(self)).localizedCapitalized }
    /// The hash NSString gives the same characters.
    public var hash: Int { NSString(string: String(self)).hash }
}

extension String {
    /// The string some bytes in an encoding hold, which it frees when asked.
    public init?(bytesNoCopy bytes: UnsafeMutableRawPointer, length: Int, encoding: Encoding, freeWhenDone flag: Bool) {
        let made = NSString(bytes: bytes, length: length, encoding: encoding.rawValue)
        if flag { free(bytes) }
        guard let made else { return nil }
        self = made as String
    }
}

// ---- FileManager with URLs -----------------------------------------------------------

extension NSFileManager {
    public func enumerator(at url: URL, includingPropertiesForKeys keys: [URLResourceKey]?,
                           options mask: NSDirectoryEnumerationOptions = [],
                           errorHandler handler: ((URL, Error) -> Bool)? = nil) -> NSDirectoryEnumerator? {
        // The Objective-C method of the same name, by its selector.
        typealias Handler = @convention(block) (NSURL?, NSError?) -> Bool
        typealias Method = @convention(c) (NSFileManager, Selector, NSURL, NSArray?, NSDirectoryEnumerationOptions,
                                           Handler?) -> NSDirectoryEnumerator?
        let sel = NSSelectorFromString("enumeratorAtURL:includingPropertiesForKeys:options:errorHandler:")!
        let imp = unsafeBitCast(method(for: sel), to: Method.self)
        let h: Handler? = handler.map { f in
            { u, e in f(u.map { $0 as URL } ?? url, e ?? NSError(domain: NSCocoaErrorDomain, code: 256, userInfo: nil)) }
        }
        let k: NSArray? = keys.map { ks in NSArray(array: ks.map { $0.rawValue as AnyObject }) }
        return imp(self, sel, url._url, k, mask, h)
    }

    public func replaceItemAt(_ originalItemURL: URL, withItemAt newItemURL: URL, backupItemName: String? = nil,
                              options: NSFileManagerItemReplacementOptions = []) throws -> URL? {
        var result: NSURL?
        try replaceItem(at: originalItemURL, withItemAt: newItemURL, backupItemName: backupItemName,
                        options: options, resultingItemURL: &result)
        return result.map { $0 as URL }
    }
}

// ---- CocoaError ----------------------------------------------------------------------

extension CocoaError {
    /// An error of Foundation's domain, with the URL it is about.
    public static func error(_ code: CocoaError.Code, userInfo: [AnyHashable: Any]? = nil, url: URL? = nil) -> Error {
        var info: [String: Any] = [:]
        for (k, v) in userInfo ?? [:] { if let k = k.base as? String { info[k] = v } }
        if let url { info[NSURLErrorKey] = url._url }
        return CocoaError(_nsError: NSError(domain: NSCocoaErrorDomain, code: code.rawValue, userInfo: info))
    }
}
