// SPDX-License-Identifier: GPL-3.0-or-later
//
// String comparators and more sorting (freemac 1.287, CotEditor):
// String.Comparator and String.StandardComparator, the comparators a Table
// sorts strings by; KeyPathComparator with a comparator of its own; sorting
// in place by a list of comparators; and Sequence.compare, a list of
// comparators asked in turn. Also RecoverableError, an error that offers
// ways out, and the protocols for decoding and encoding with a
// configuration. Written for Ferry from Apple's documentation of them.

extension String {
    /// Compares strings with NSString's options, in a locale.
    public struct Comparator: SortComparator, Codable, Sendable {
        public let options: String.CompareOptions
        public let locale: Locale?
        public var order: SortOrder

        public init(options: String.CompareOptions, locale: Locale? = .current, order: SortOrder = .forward) {
            self.options = options
            self.locale = locale
            self.order = order
        }

        public init(_ standardComparator: StandardComparator) {
            self.init(options: standardComparator._options, locale: standardComparator._localized ? .current : nil,
                      order: standardComparator.order)
        }

        public func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
            let r: ComparisonResult
            if let locale {
                r = (lhs as NSString).compare(rhs, options: options, range: NSRange(location: 0, length: (lhs as NSString).length),
                                              locale: locale._ns)
            } else {
                r = (lhs as NSString).compare(rhs, options: options)
            }
            return r._reversed(order)
        }

        enum CodingKeys: String, CodingKey { case options, locale, order }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            options = String.CompareOptions(rawValue: try c.decode(UInt.self, forKey: .options))
            locale = try c.decodeIfPresent(Locale.self, forKey: .locale)
            order = try c.decode(SortOrder.self, forKey: .order)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(options.rawValue, forKey: .options)
            try c.encodeIfPresent(locale, forKey: .locale)
            try c.encode(order, forKey: .order)
        }
        public static func == (a: Self, b: Self) -> Bool {
            a.options == b.options && a.locale == b.locale && a.order == b.order
        }
        public func hash(into h: inout Hasher) {
            h.combine(options.rawValue)
            h.combine(locale)
            h.combine(order)
        }
    }

    /// One of the three usual ways to order strings.
    public struct StandardComparator: SortComparator, Codable, Sendable {
        let _options: String.CompareOptions
        let _localized: Bool
        public var order: SortOrder

        public static let lexical = StandardComparator(_options: [], _localized: false, order: .forward)
        public static let localized = StandardComparator(_options: [], _localized: true, order: .forward)
        public static let localizedStandard = StandardComparator(
            _options: [.caseInsensitive, .numeric, .widthInsensitive, .forcedOrdering], _localized: true, order: .forward)

        public init(_ base: StandardComparator, order: SortOrder = .forward) {
            _options = base._options
            _localized = base._localized
            self.order = order
        }
        init(_options: String.CompareOptions, _localized: Bool, order: SortOrder) {
            self._options = _options
            self._localized = _localized
            self.order = order
        }

        public func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
            String.Comparator(self).compare(lhs, rhs)
        }

        enum CodingKeys: String, CodingKey { case options, localized, order }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            _options = String.CompareOptions(rawValue: try c.decode(UInt.self, forKey: .options))
            _localized = try c.decode(Bool.self, forKey: .localized)
            order = try c.decode(SortOrder.self, forKey: .order)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(_options.rawValue, forKey: .options)
            try c.encode(_localized, forKey: .localized)
            try c.encode(order, forKey: .order)
        }
        public static func == (a: Self, b: Self) -> Bool {
            a._options == b._options && a._localized == b._localized && a.order == b.order
        }
        public func hash(into h: inout Hasher) {
            h.combine(_options.rawValue)
            h.combine(_localized)
            h.combine(order)
        }
    }
}

extension SortComparator where Self == String.Comparator {
    public static var localizedStandard: String.Comparator { String.Comparator(.localizedStandard) }
    public static var localized: String.Comparator { String.Comparator(.localized) }
}

extension KeyPathComparator {
    public init<Value, Comparator: SortComparator>(_ keyPath: KeyPath<Compared, Value>, comparator: Comparator)
    where Comparator.Compared == Value {
        self.init(_keyPath: keyPath, order: comparator.order) { a, b in
            var c = comparator
            c.order = .forward
            return c.compare(a[keyPath: keyPath], b[keyPath: keyPath])
        }
    }
    public init<Value, Comparator: SortComparator>(_ keyPath: KeyPath<Compared, Value?>, comparator: Comparator)
    where Comparator.Compared == Value {
        self.init(_keyPath: keyPath, order: comparator.order) { a, b in
            var c = comparator
            c.order = .forward
            switch (a[keyPath: keyPath], b[keyPath: keyPath]) {
            case (nil, nil): return .orderedSame
            case (nil, _): return .orderedAscending
            case (_, nil): return .orderedDescending
            case let (x?, y?): return c.compare(x, y)
            }
        }
    }
    public init<Value, Comparator: SortComparator>(_ keyPath: KeyPath<Compared, Value>, comparator: Comparator,
                                                   order: SortOrder) where Comparator.Compared == Value {
        self.init(keyPath, comparator: comparator)
        self.order = order
    }
}

extension Sequence {
    /// The first answer other than "same" from comparators asked in turn.
    public func compare<Comparator: SortComparator>(_ lhs: Comparator.Compared, _ rhs: Comparator.Compared) -> ComparisonResult
    where Comparator == Element {
        for c in self {
            let r = c.compare(lhs, rhs)
            if r != .orderedSame { return r }
        }
        return .orderedSame
    }
}

extension MutableCollection where Self: RandomAccessCollection {
    public mutating func sort<S: Sequence, Comparator: SortComparator>(using comparators: S)
    where S.Element == Comparator, Element == Comparator.Compared {
        let all = Array(comparators)
        sort { all.compare($0, $1) == .orderedAscending }
    }
}

// ---- errors with ways out -------------------------------------------------------------------

/// An error that offers ways to recover from it, as buttons in its alert.
public protocol RecoverableError: Error {
    var recoveryOptions: [String] { get }
    func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (_ recovered: Bool) -> Void)
    func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool
}

extension RecoverableError {
    public func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (_ recovered: Bool) -> Void) {
        handler(attemptRecovery(optionIndex: recoveryOptionIndex))
    }
}

// ---- coding with a configuration ------------------------------------------------------------

public protocol DecodableWithConfiguration {
    associatedtype DecodingConfiguration
    init(from decoder: Decoder, configuration: DecodingConfiguration) throws
}

public protocol EncodableWithConfiguration {
    associatedtype EncodingConfiguration
    func encode(to encoder: Encoder, configuration: EncodingConfiguration) throws
}

public typealias CodableWithConfiguration = DecodableWithConfiguration & EncodableWithConfiguration

public protocol DecodingConfigurationProviding {
    associatedtype DecodingConfiguration
    static var decodingConfiguration: DecodingConfiguration { get }
}

public protocol EncodingConfigurationProviding {
    associatedtype EncodingConfiguration
    static var encodingConfiguration: EncodingConfiguration { get }
}

extension KeyedDecodingContainer {
    public func decode<T: DecodableWithConfiguration>(_ type: T.Type, forKey key: Key,
                                                      configuration: T.DecodingConfiguration) throws -> T {
        try T(from: superDecoder(forKey: key), configuration: configuration)
    }
    public func decodeIfPresent<T: DecodableWithConfiguration>(_ type: T.Type, forKey key: Key,
                                                               configuration: T.DecodingConfiguration) throws -> T? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        return try decode(type, forKey: key, configuration: configuration)
    }
}

extension KeyedEncodingContainer {
    public mutating func encode<T: EncodableWithConfiguration>(_ t: T, forKey key: Key,
                                                               configuration: T.EncodingConfiguration) throws {
        try t.encode(to: superEncoder(forKey: key), configuration: configuration)
    }
}
