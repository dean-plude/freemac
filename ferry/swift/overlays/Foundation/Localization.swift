// SPDX-License-Identifier: GPL-3.0-or-later
//
// Localized strings as Swift code asks for them since macOS 12 and 13
// (freemac 1.282): String(localized:) with a String.LocalizationValue, the
// LocalizedStringResource that App Intents and SwiftUI take, and
// CustomLocalizedStringResourceConvertible. The text is looked up in the
// bundle's tables, as NSBundle's localizedString(forKey:value:table:) does;
// a key with no translation is its own text.

extension String {
    /// The key of a localized string, written as a literal or with
    /// interpolations (each becomes a %@ or %lld in the key, as on a Mac).
    public struct LocalizationValue: Equatable, Hashable, Sendable, ExpressibleByStringInterpolation, CustomStringConvertible {
        var _key: String
        var _arguments: [String]

        public init(_ value: String) {
            _key = value
            _arguments = []
        }
        public init(stringLiteral value: String) { self.init(value) }
        public init(stringInterpolation: StringInterpolation) {
            _key = stringInterpolation._key
            _arguments = stringInterpolation._arguments
        }

        public struct StringInterpolation: StringInterpolationProtocol, Sendable {
            var _key = ""
            var _arguments: [String] = []
            public init(literalCapacity: Int, interpolationCount: Int) {}
            public mutating func appendLiteral(_ literal: String) {
                _key += literal.replacingOccurrences(of: "%", with: "%%")
            }
            public mutating func appendInterpolation(_ string: String) {
                _key += "%@"
                _arguments.append(string)
            }
            public mutating func appendInterpolation<T: BinaryInteger>(_ value: T) {
                _key += "%lld"
                _arguments.append(String(value))
            }
            public mutating func appendInterpolation<T: BinaryFloatingPoint>(_ value: T) {
                _key += "%lf"
                _arguments.append("\(Double(value))")
            }
            public mutating func appendInterpolation<T>(_ value: T) {
                _key += "%@"
                _arguments.append(String(describing: value))
            }
        }

        public var description: String { _resolved(_key) }

        /// The text with the arguments put in place of their placeholders:
        /// each specifier ("%lld", "%.1f", "%@") takes the next argument, or
        /// the one it numbers ("%2$@").
        func _resolved(_ format: String) -> String {
            guard !_arguments.isEmpty else { return format.replacingOccurrences(of: "%%", with: "%") }
            var out = ""
            var next = 0
            var chars = format.makeIterator()
            while let c = chars.next() {
                guard c == "%" else { out.append(c); continue }
                var spec = ""
                while let n = chars.next() {
                    spec.append(n)
                    if "diouxXeEfFgGaAcCsSp@%".contains(n) { break }
                }
                if spec == "%" { out.append("%"); continue }
                var index = next
                if let dollar = spec.firstIndex(of: "$"), let n = Int(spec[..<dollar]), n > 0 {
                    index = n - 1
                } else {
                    next += 1
                }
                if index < _arguments.count { out += _arguments[index] }
            }
            return out
        }

        /// The text a bundle has for a key, with these arguments: from the
        /// table's .stringsdict when the key has plural forms there
        /// (freemac 1.305), else from its .strings, else the key's own text.
        func _localized(key: String, fallback: String, table: String?, bundle: Bundle) -> String {
            if !_arguments.isEmpty,
               let plural = bundle._ferryPluralFormat(forKey: key, table: table, values: _arguments.map { $0 as NSString }) {
                return _resolved(plural)
            }
            let format = bundle.localizedString(forKey: key, value: fallback, table: table) ?? fallback
            return _resolved(format)
        }
    }

    public init(localized keyAndValue: LocalizationValue, table: String? = nil, bundle: Bundle? = nil,
                locale: Locale = .current, comment: StaticString? = nil) {
        self = keyAndValue._localized(key: keyAndValue._key, fallback: keyAndValue._key, table: table,
                                      bundle: bundle ?? Bundle.main)
    }

    public init(localized key: StaticString, defaultValue: LocalizationValue, table: String? = nil,
                bundle: Bundle? = nil, locale: Locale = .current, comment: StaticString? = nil) {
        self = defaultValue._localized(key: "\(key)", fallback: defaultValue._key, table: table,
                                       bundle: bundle ?? Bundle.main)
    }

    public init(localized resource: LocalizedStringResource) {
        let b: Bundle
        switch resource.bundle._kind {
        case .main: b = .main
        case .forClass(let c): b = Bundle(for: c)
        case .atURL(let u): b = Bundle(url: u) ?? .main
        }
        self = resource.defaultValue._localized(key: resource.key, fallback: resource.defaultValue._key,
                                                table: resource.table, bundle: b)
    }
}

/// A string to be localized later, with where to find its translations.
public struct LocalizedStringResource: Equatable, Hashable, Sendable, ExpressibleByStringInterpolation, CustomStringConvertible {
    public var key: String
    public var defaultValue: String.LocalizationValue
    public var table: String?
    public var locale: Locale
    public var bundle: BundleDescription
    public var comment: String?

    /// Which bundle holds a string's translations.
    public enum BundleDescription: Hashable, @unchecked Sendable {
        case main
        case forClass(AnyClass)
        case atURL(URL)
        public static func == (a: BundleDescription, b: BundleDescription) -> Bool {
            switch (a, b) {
            case (.main, .main): return true
            case (.forClass(let x), .forClass(let y)): return x == y
            case (.atURL(let x), .atURL(let y)): return x == y
            default: return false
            }
        }
        public func hash(into h: inout Hasher) {
            switch self {
            case .main: h.combine(0)
            case .forClass(let c): h.combine(ObjectIdentifier(c))
            case .atURL(let u): h.combine(u)
            }
        }
        var _kind: BundleDescription { self }
    }

    public init(_ keyAndValue: String.LocalizationValue, table: String? = nil, locale: Locale = .current,
                bundle: BundleDescription = .main, comment: StaticString? = nil) {
        key = keyAndValue._key
        defaultValue = keyAndValue
        self.table = table
        self.locale = locale
        self.bundle = bundle
        self.comment = comment.map { "\($0)" }
    }
    public init(_ key: StaticString, defaultValue: String.LocalizationValue, table: String? = nil,
                locale: Locale = .current, bundle: BundleDescription = .main, comment: StaticString? = nil) {
        self.key = "\(key)"
        self.defaultValue = defaultValue
        self.table = table
        self.locale = locale
        self.bundle = bundle
        self.comment = comment.map { "\($0)" }
    }
    public init(stringLiteral value: String) { self.init(String.LocalizationValue(value)) }
    public init(stringInterpolation: String.LocalizationValue.StringInterpolation) {
        self.init(String.LocalizationValue(stringInterpolation: stringInterpolation))
    }

    public var description: String { String(localized: self) }
}

/// A type that can say what it is as a localized string.
public protocol CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { get }
}

extension LocalizedStringResource: CustomLocalizedStringResourceConvertible {
    public var localizedStringResource: LocalizedStringResource { self }
}

/// A value a localized string can show with a printf-style specifier.
public protocol _FormatSpecifiable: Equatable {
    associatedtype _Arg: CVarArg
    var _arg: _Arg { get }
    var _specifier: String { get }
}
extension Int: _FormatSpecifiable { public var _arg: Int { self }; public var _specifier: String { "%ld" } }
extension Int8: _FormatSpecifiable { public var _arg: Int32 { Int32(self) }; public var _specifier: String { "%d" } }
extension Int16: _FormatSpecifiable { public var _arg: Int32 { Int32(self) }; public var _specifier: String { "%d" } }
extension Int32: _FormatSpecifiable { public var _arg: Int32 { self }; public var _specifier: String { "%d" } }
extension Int64: _FormatSpecifiable { public var _arg: Int64 { self }; public var _specifier: String { "%lld" } }
extension UInt: _FormatSpecifiable { public var _arg: UInt { self }; public var _specifier: String { "%lu" } }
extension UInt8: _FormatSpecifiable { public var _arg: UInt32 { UInt32(self) }; public var _specifier: String { "%u" } }
extension UInt16: _FormatSpecifiable { public var _arg: UInt32 { UInt32(self) }; public var _specifier: String { "%u" } }
extension UInt32: _FormatSpecifiable { public var _arg: UInt32 { self }; public var _specifier: String { "%u" } }
extension UInt64: _FormatSpecifiable { public var _arg: UInt64 { self }; public var _specifier: String { "%llu" } }
extension Float: _FormatSpecifiable { public var _arg: Double { Double(self) }; public var _specifier: String { "%f" } }
extension Double: _FormatSpecifiable { public var _arg: Double { self }; public var _specifier: String { "%lf" } }

extension String.LocalizationValue.StringInterpolation {
    public mutating func appendInterpolation<T: _FormatSpecifiable>(_ value: T, specifier: String) {
        _key += specifier
        _arguments.append(String(format: specifier, value._arg))
    }
    public mutating func appendInterpolation<T: CustomLocalizedStringResourceConvertible>(_ value: T) {
        _key += "%@"
        _arguments.append(String(localized: value.localizedStringResource))
    }
    public mutating func appendInterpolation<Value, Style: FormatStyle>(_ value: Value, format: Style)
    where Style.FormatInput == Value, Style.FormatOutput: StringProtocol {
        _key += "%@"
        _arguments.append(String(format.format(value)))
    }
}
