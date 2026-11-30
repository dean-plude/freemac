// SPDX-License-Identifier: GPL-3.0-or-later
//
// AttributedString (freemac 1.280, Ferry 0.103.0): text with attributes
// over runs of it, as a value type, as Apple's Foundation documentation
// describes macOS 12's. Ferry keeps the characters and, for each
// character, the attributes on it, by name; an attribute is set on a run
// through its key (str[range].link = url). Written for Ferry.

/// A key an attribute is kept under, and the type of its value.
public protocol AttributedStringKey {
    associatedtype Value: Hashable
    static var name: String { get }
}

/// A set of attribute keys, as a scope groups them.
public protocol AttributeScope {}

/// The attribute scopes, as Foundation and the UI frameworks extend it.
public enum AttributeScopes {
    /// Foundation's own attributes.
    public struct FoundationAttributes: AttributeScope {
        /// A link the text goes to.
        public enum LinkAttribute: AttributedStringKey {
            public typealias Value = URL
            public static let name = "NSLink"
        }
        public let link: LinkAttribute
        /// The language the text is in.
        public enum LanguageIdentifierAttribute: AttributedStringKey {
            public typealias Value = String
            public static let name = "NSLanguage"
        }
        public let languageIdentifier: LanguageIdentifierAttribute
    }
    public var foundation: FoundationAttributes.Type { FoundationAttributes.self }
}

/// What an attribute key path is looked up in: the scopes' keys, by name.
@dynamicMemberLookup
public enum AttributeDynamicLookup {
    public subscript<T: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeScopes.FoundationAttributes, T>) -> T {
        fatalError("an attribute key is a type, not a value")
    }
}

/// Attributes, by name, to put on text.
@dynamicMemberLookup
public struct AttributeContainer: Hashable, Sendable {
    nonisolated(unsafe) var _values: [String: AnyHashable] = [:]
    public init() {}
    public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
        get { _values[K.name]?.base as? K.Value }
        set { _values[K.name] = newValue.map { AnyHashable($0) } }
    }
    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
        get { self[K.self] }
        set { self[K.self] = newValue }
    }
    public static func == (a: Self, b: Self) -> Bool { a._values == b._values }
    public func hash(into h: inout Hasher) { h.combine(_values) }
}

/// What AttributedString and AttributedSubstring both are.
public protocol AttributedStringProtocol: CustomStringConvertible {
    var startIndex: AttributedString.Index { get }
    var endIndex: AttributedString.Index { get }
    var _characters: [Character] { get }
    var _offset: Int { get }
}

extension AttributedStringProtocol {
    public var description: String { String(_characters) }

    /// Where the string first appears in the text.
    public func range<T: StringProtocol>(of stringToFind: T, options: String.CompareOptions = [],
                                         locale: Locale? = nil) -> Range<AttributedString.Index>? {
        let text = String(_characters)
        guard let r = text.range(of: String(stringToFind), options: options, range: nil, locale: locale) else { return nil }
        let lo = text.distance(from: text.startIndex, to: r.lowerBound) + _offset
        let hi = text.distance(from: text.startIndex, to: r.upperBound) + _offset
        return AttributedString.Index(_offset: lo) ..< AttributedString.Index(_offset: hi)
    }
}

/// Text with attributes over runs of it.
@dynamicMemberLookup
public struct AttributedString: AttributedStringProtocol, Hashable, Sendable {
    /// A place in the text: a character's offset.
    public struct Index: Comparable, Hashable, Sendable {
        let _offset: Int
        public static func < (a: Index, b: Index) -> Bool { a._offset < b._offset }
    }

    public var _characters: [Character]
    nonisolated(unsafe) var _attributes: [[String: AnyHashable]]
    public var _offset: Int { 0 }

    public init() {
        _characters = []
        _attributes = []
    }
    public init(_ string: String, attributes: AttributeContainer = .init()) {
        _characters = Array(string)
        _attributes = Array(repeating: attributes._values, count: _characters.count)
    }
    public init<S: AttributedStringProtocol>(_ other: S) {
        _characters = other._characters
        _attributes = Array(repeating: [:], count: _characters.count)
        if let s = other as? AttributedSubstring { _attributes = Array(s._base._attributes[s._range]) }
        if let s = other as? AttributedString { _attributes = s._attributes }
    }

    public var startIndex: Index { Index(_offset: 0) }
    public var endIndex: Index { Index(_offset: _characters.count) }

    /// The text without its attributes.
    public var _string: String { String(_characters) }

    public subscript<R: RangeExpression>(bounds: R) -> AttributedSubstring where R.Bound == Index {
        get { AttributedSubstring(_base: self, _range: _offsets(bounds)) }
        _modify {
            let range = _offsets(bounds)
            var sub = AttributedSubstring(_base: self, _range: range)
            yield &sub
            for i in range where i < _attributes.count { _attributes[i] = sub._base._attributes[i] }
        }
        set {
            let range = _offsets(bounds)
            for i in range where i < _attributes.count { _attributes[i] = newValue._base._attributes[i] }
        }
    }

    func _offsets<R: RangeExpression>(_ bounds: R) -> Range<Int> where R.Bound == Index {
        let r = bounds.relative(to: _IndexCollection(count: _characters.count))
        return max(0, r.lowerBound._offset) ..< min(_characters.count, r.upperBound._offset)
    }

    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
        get { _attributes.first?[K.name]?.base as? K.Value }
        set { for i in _attributes.indices { _attributes[i][K.name] = newValue.map { AnyHashable($0) } } }
    }

    public static func + (a: AttributedString, b: AttributedString) -> AttributedString {
        var s = a
        s._characters += b._characters
        s._attributes += b._attributes
        return s
    }
    public static func += (a: inout AttributedString, b: AttributedString) { a = a + b }
    public mutating func append<S: AttributedStringProtocol>(_ s: S) { self += AttributedString(s) }

    public static func == (a: Self, b: Self) -> Bool { a._characters == b._characters && a._attributes == b._attributes }
    public func hash(into h: inout Hasher) { h.combine(String(_characters)) }
}

/// The indices of a text of so many characters, for a range expression to be made relative to.
struct _IndexCollection: Collection {
    let count: Int
    var startIndex: AttributedString.Index { .init(_offset: 0) }
    var endIndex: AttributedString.Index { .init(_offset: count) }
    func index(after i: AttributedString.Index) -> AttributedString.Index { .init(_offset: i._offset + 1) }
    subscript(i: AttributedString.Index) -> Int { i._offset }
}

/// A run of an AttributedString.
@dynamicMemberLookup
public struct AttributedSubstring: AttributedStringProtocol, Hashable, Sendable {
    var _base: AttributedString
    let _range: Range<Int>

    public var _characters: [Character] { Array(_base._characters[_range]) }
    public var _offset: Int { _range.lowerBound }
    public var startIndex: AttributedString.Index { .init(_offset: _range.lowerBound) }
    public var endIndex: AttributedString.Index { .init(_offset: _range.upperBound) }

    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
        get { _range.isEmpty ? nil : _base._attributes[_range.lowerBound][K.name]?.base as? K.Value }
        set { for i in _range { _base._attributes[i][K.name] = newValue.map { AnyHashable($0) } } }
    }
    public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
        get { _range.isEmpty ? nil : _base._attributes[_range.lowerBound][K.name]?.base as? K.Value }
        set { for i in _range { _base._attributes[i][K.name] = newValue.map { AnyHashable($0) } } }
    }
    public static func == (a: Self, b: Self) -> Bool { a._characters == b._characters }
    public func hash(into h: inout Hasher) { h.combine(String(_characters)) }
}

extension AttributedString {
    public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
        get { _attributes.first?[K.name]?.base as? K.Value }
        set { for i in _attributes.indices { _attributes[i][K.name] = newValue.map { AnyHashable($0) } } }
    }
}

extension AttributedString.Index {
    /// The place in an attributed string of an index into its characters as
    /// a String.
    public init?<S: AttributedStringProtocol>(_ i: String.Index, within attributedString: S) {
        let text = String(attributedString._characters)
        guard i >= text.startIndex, i <= text.endIndex else { return nil }
        self.init(_offset: text.distance(from: text.startIndex, to: i) + attributedString._offset)
    }
}

extension String {
    public init(_ attributed: AttributedString) { self = attributed._string }
    public init(_ attributed: AttributedSubstring) { self = String(attributed._characters) }
}
