// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of AttributedString (freemac 1.287, CotEditor), with the names Apple's
// Foundation documentation gives them: its characters as a collection, its
// runs (stretches whose attributes are the same), inserting and removing
// text, setting and replacing attributes, building an AttributeContainer
// with calls (container.link(url)), a string literal as an attributed string,
// Markdown's inline syntax (emphasis, strong emphasis, code, strikethrough,
// links), localized attributed strings, ranges converted from NSRange and
// String ranges, and Foundation's inline presentation intent and byte count
// attributes. Written for Ferry on the per-character attributes of
// AttributedString.swift.

extension AttributeScopes.FoundationAttributes {
    /// How Markdown said a stretch of text is to look: emphasized, as code…
    public enum InlinePresentationIntentAttribute: AttributedStringKey {
        public typealias Value = InlinePresentationIntent
        public static let name = "NSInlinePresentationIntent"
    }
    public var inlinePresentationIntent: InlinePresentationIntentAttribute { fatalError("an attribute key is a type") }

    /// Which part of a written byte count a stretch of text is.
    public enum ByteCountAttribute: AttributedStringKey {
        public typealias Value = Component
        public static let name = "Foundation.ByteCountAttribute"
        public enum Component: Codable, Hashable, Sendable {
            case actualByteCount
            case spelledOutValue
            case value
            case unit(Unit)
        }
        public enum Unit: Codable, Hashable, Sendable {
            case byte, kb, mb, gb, tb, pb, eb, zb, yb
        }
    }
    public var byteCount: ByteCountAttribute { fatalError("an attribute key is a type") }
}

/// How text inline in a paragraph is to look, as Markdown says it.
public struct InlinePresentationIntent: OptionSet, Hashable, Codable, Sendable {
    public var rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let emphasized = InlinePresentationIntent(rawValue: 1 << 0)
    public static let stronglyEmphasized = InlinePresentationIntent(rawValue: 1 << 1)
    public static let code = InlinePresentationIntent(rawValue: 1 << 2)
    public static let strikethrough = InlinePresentationIntent(rawValue: 1 << 5)
    public static let softBreak = InlinePresentationIntent(rawValue: 1 << 6)
    public static let lineBreak = InlinePresentationIntent(rawValue: 1 << 7)
    public static let inlineHTML = InlinePresentationIntent(rawValue: 1 << 8)
    public static let blockHTML = InlinePresentationIntent(rawValue: 1 << 9)
}

// ---- building containers with calls -------------------------------------------------------

extension AttributeContainer {
    /// A step of building a container: called with a value, it sets it.
    public struct Builder<T: AttributedStringKey> {
        var _container: AttributeContainer
        public func callAsFunction(_ value: T.Value) -> AttributeContainer {
            var c = _container
            c[T.self] = value
            return c
        }
    }

    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> Builder<K> {
        Builder(_container: self)
    }
    public static subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> Builder<K> {
        Builder(_container: AttributeContainer())
    }

    /// The container with another's attributes added over its own.
    public func merging(_ other: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) -> AttributeContainer {
        var c = self
        c.merge(other, mergePolicy: mergePolicy)
        return c
    }
    public mutating func merge(_ other: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) {
        for (k, v) in other._values where mergePolicy == .keepNew || _values[k] == nil { _values[k] = v }
    }
}

// ---- the characters as a collection --------------------------------------------------------

extension AttributedString {
    /// Which attributes win when two sets are merged.
    public enum AttributeMergePolicy: Sendable {
        case keepNew
        case keepCurrent
    }

    /// The text's characters, indexed as the attributed string is.
    public struct CharacterView: BidirectionalCollection, RangeReplaceableCollection, Sendable {
        public typealias Element = Character
        public typealias Index = AttributedString.Index
        var _base: AttributedString
        var _range: Range<Int>

        public init() {
            _base = AttributedString()
            _range = 0..<0
        }
        init(_base: AttributedString, _range: Range<Int>) {
            self._base = _base
            self._range = _range
        }

        public var startIndex: Index { Index(_offset: _range.lowerBound) }
        public var endIndex: Index { Index(_offset: _range.upperBound) }
        public func index(after i: Index) -> Index { Index(_offset: i._offset + 1) }
        public func index(before i: Index) -> Index { Index(_offset: i._offset - 1) }
        public func _index(_ i: Index, offsetBy distance: Int) -> Index { Index(_offset: i._offset + distance) }
        public func index(_ i: Index, offsetBy distance: Int) -> Index { Index(_offset: i._offset + distance) }
        public func _distance(from start: Index, to end: Index) -> Int { end._offset - start._offset }
        public func distance(from start: Index, to end: Index) -> Int { end._offset - start._offset }
        public var count: Int { _range.count }
        public subscript(i: Index) -> Character {
            get { _base._characters[i._offset] }
            set { _base._characters[i._offset] = newValue }
        }

        public mutating func replaceSubrange<C: Collection>(_ subrange: Range<Index>, with newElements: C)
        where C.Element == Character {
            let lo = subrange.lowerBound._offset, hi = subrange.upperBound._offset
            let attrs = lo < _base._attributes.count ? _base._attributes[lo] : (lo > 0 ? _base._attributes[lo - 1] : [:])
            let chars = Array(newElements)
            _base._characters.replaceSubrange(lo..<hi, with: chars)
            _base._attributes.replaceSubrange(lo..<hi, with: Array(repeating: attrs, count: chars.count))
            _range = _range.lowerBound..<(_range.upperBound - (hi - lo) + chars.count)
        }
    }

    public var characters: CharacterView {
        get { CharacterView(_base: self, _range: 0..<_characters.count) }
        set { self = newValue._base }
    }

    // ---- runs ----

    /// The stretches of the text whose attributes are the same, in order.
    public struct Runs: BidirectionalCollection, Sendable {
        public struct Index: Comparable, Hashable, Sendable {
            let _run: Int
            public static func < (a: Index, b: Index) -> Bool { a._run < b._run }
        }

        /// One stretch: its range and its attributes.
        @dynamicMemberLookup
        public struct Run: Hashable, Sendable {
            let _range: Range<Int>
            public let attributes: AttributeContainer
            public var range: Range<AttributedString.Index> {
                AttributedString.Index(_offset: _range.lowerBound)..<AttributedString.Index(_offset: _range.upperBound)
            }
            public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
                attributes[K.self]
            }
            public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? { attributes[K.self] }
            public static func == (a: Run, b: Run) -> Bool { a._range == b._range && a.attributes == b.attributes }
            public func hash(into h: inout Hasher) {
                h.combine(_range.lowerBound)
                h.combine(_range.upperBound)
                h.combine(attributes)
            }
        }

        let _runs: [Run]
        public var startIndex: Index { Index(_run: 0) }
        public var endIndex: Index { Index(_run: _runs.count) }
        public func index(after i: Index) -> Index { Index(_run: i._run + 1) }
        public func index(before i: Index) -> Index { Index(_run: i._run - 1) }
        public subscript(position: Index) -> Run { _runs[position._run] }
        public subscript(position: AttributedString.Index) -> Run {
            _runs.first { $0._range.contains(position._offset) } ?? _runs.last!
        }
    }

    static func _runs(_ attrs: ArraySlice<[String: AnyHashable]>) -> [Runs.Run] {
        var out: [Runs.Run] = []
        var start = attrs.startIndex
        while start < attrs.endIndex {
            var end = start + 1
            while end < attrs.endIndex && attrs[end] == attrs[start] { end += 1 }
            var c = AttributeContainer()
            c._values = attrs[start]
            out.append(Runs.Run(_range: start..<end, attributes: c))
            start = end
        }
        return out
    }

    public var runs: Runs { Runs(_runs: AttributedString._runs(_attributes[...])) }

    // ---- changing the text ----

    public mutating func insert<S: AttributedStringProtocol>(_ s: S, at index: AttributedString.Index) {
        let other = AttributedString(s)
        let i = Swift.min(Swift.max(0, index._offset), _characters.count)
        _characters.insert(contentsOf: other._characters, at: i)
        _attributes.insert(contentsOf: other._attributes, at: i)
    }

    public mutating func removeSubrange<R: RangeExpression>(_ range: R) where R.Bound == AttributedString.Index {
        let r = _offsets(range)
        _characters.removeSubrange(r)
        _attributes.removeSubrange(r)
    }

    public mutating func replaceSubrange<R: RangeExpression, S: AttributedStringProtocol>(_ range: R, with s: S)
    where R.Bound == AttributedString.Index {
        let r = _offsets(range)
        let other = AttributedString(s)
        _characters.replaceSubrange(r, with: other._characters)
        _attributes.replaceSubrange(r, with: other._attributes)
    }

    public mutating func setAttributes(_ attributes: AttributeContainer) {
        _attributes = Array(repeating: attributes._values, count: _characters.count)
    }

    public mutating func mergeAttributes(_ attributes: AttributeContainer, mergePolicy: AttributeMergePolicy = .keepNew) {
        for i in _attributes.indices {
            for (k, v) in attributes._values where mergePolicy == .keepNew || _attributes[i][k] == nil { _attributes[i][k] = v }
        }
    }

    public mutating func replaceAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) {
        for i in _attributes.indices where attributes._values.allSatisfy({ _attributes[i][$0.key] == $0.value }) {
            for k in attributes._values.keys { _attributes[i][k] = nil }
            for (k, v) in others._values { _attributes[i][k] = v }
        }
    }
}

extension AttributedString: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self.init(value) }
}

extension AttributedSubstring {
    public var characters: AttributedString.CharacterView {
        AttributedString.CharacterView(_base: _base, _range: _range)
    }
    public var runs: AttributedString.Runs {
        AttributedString.Runs(_runs: AttributedString._runs(_base._attributes[_range]))
    }
}

extension AttributedStringProtocol {
    public func settingAttributes(_ attributes: AttributeContainer) -> AttributedString {
        var s = AttributedString(self)
        s.setAttributes(attributes)
        return s
    }
    public func mergingAttributes(_ attributes: AttributeContainer,
                                  mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) -> AttributedString {
        var s = AttributedString(self)
        s.mergeAttributes(attributes, mergePolicy: mergePolicy)
        return s
    }
    public func replacingAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) -> AttributedString {
        var s = AttributedString(self)
        s.replaceAttributes(attributes, with: others)
        return s
    }
}

extension String {
    public init(_characters: AttributedString.CharacterView) { self = String(Array(_characters)) }
    public init(_ characters: Slice<AttributedString.CharacterView>) { self = String(Array(characters)) }
}

extension Range where Bound == AttributedString.Index {
    /// The attributed string's range for a range of its text as NSString counts it.
    public init?<S: AttributedStringProtocol>(_ range: NSRange, in string: S) {
        let text = String(string._characters)
        guard let r = Range<String.Index>(range, in: text) else { return nil }
        self.init(r, in: string)
    }

    /// The attributed string's range for a range of its text as a String.
    public init?<R: RangeExpression, S: AttributedStringProtocol>(_ region: R, in string: S) where R.Bound == String.Index {
        let text = String(string._characters)
        let r = region.relative(to: text)
        guard r.lowerBound >= text.startIndex, r.upperBound <= text.endIndex else { return nil }
        let lo = text.distance(from: text.startIndex, to: r.lowerBound) + string._offset
        let hi = text.distance(from: text.startIndex, to: r.upperBound) + string._offset
        self = AttributedString.Index(_offset: lo)..<AttributedString.Index(_offset: hi)
    }
}

extension NSRange {
    public init<R: RangeExpression, S: AttributedStringProtocol>(_ region: R, in string: S)
    where R.Bound == AttributedString.Index {
        let r = region.relative(to: _IndexCollection(count: string._characters.count + string._offset))
        let chars = string._characters
        let lo = Swift.max(0, r.lowerBound._offset - string._offset), hi = Swift.min(chars.count, r.upperBound._offset - string._offset)
        let before = String(chars[0..<lo]).utf16.count
        let inside = String(chars[lo..<Swift.max(lo, hi)]).utf16.count
        self.init(location: before, length: inside)
    }
}

// ---- Markdown -----------------------------------------------------------------------------

extension AttributedString {
    public struct MarkdownParsingOptions: Hashable, Sendable {
        public enum InterpretedSyntax: Hashable, Sendable {
            case full
            case inlineOnly
            case inlineOnlyPreservingWhitespace
        }
        public enum FailurePolicy: Hashable, Sendable {
            case throwError
            case returnPartiallyParsedIfPossible
        }
        public var allowsExtendedAttributes: Bool
        public var interpretedSyntax: InterpretedSyntax
        public var failurePolicy: FailurePolicy
        public var languageCode: String?
        public var appliesSourcePositionAttributes: Bool = false

        public init(allowsExtendedAttributes: Bool = false, interpretedSyntax: InterpretedSyntax = .full,
                    failurePolicy: FailurePolicy = .throwError, languageCode: String? = nil) {
            self.allowsExtendedAttributes = allowsExtendedAttributes
            self.interpretedSyntax = interpretedSyntax
            self.failurePolicy = failurePolicy
            self.languageCode = languageCode
        }
        public init(allowsExtendedAttributes: Bool = false, interpretedSyntax: InterpretedSyntax = .full,
                    failurePolicy: FailurePolicy = .throwError, languageCode: String? = nil,
                    appliesSourcePositionAttributes: Bool) {
            self.init(allowsExtendedAttributes: allowsExtendedAttributes, interpretedSyntax: interpretedSyntax,
                      failurePolicy: failurePolicy, languageCode: languageCode)
            self.appliesSourcePositionAttributes = appliesSourcePositionAttributes
        }
    }

    /// Text written in Markdown, its inline syntax turned into attributes.
    public init(markdown: String, options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
        var text = markdown
        if options.interpretedSyntax != .inlineOnlyPreservingWhitespace {
            // paragraphs: single line breaks are spaces, blank lines one break
            let paras = text.components(separatedBy: "\n\n").map {
                $0.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            }
            text = paras.joined(separator: "\n")
        }
        self = AttributedString._inlineMarkdown(Array(text), baseURL: baseURL, intent: [])
    }

    public init(markdown: Data, options: MarkdownParsingOptions = .init(), baseURL: URL? = nil) throws {
        try self.init(markdown: String(decoding: markdown, as: UTF8.self), options: options, baseURL: baseURL)
    }

    static func _inlineMarkdown(_ c: [Character], baseURL: URL?, intent: InlinePresentationIntent,
                                link: URL? = nil) -> AttributedString {
        var out = AttributedString()
        var plain: [Character] = []
        func flush() {
            guard !plain.isEmpty else { return }
            var piece = AttributedString(String(plain))
            if !intent.isEmpty { piece[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = intent }
            if let link { piece[AttributeScopes.FoundationAttributes.LinkAttribute.self] = link }
            out += piece
            plain = []
        }
        func find(_ marker: [Character], from: Int) -> Int? {
            var j = from
            while j + marker.count <= c.count {
                if Array(c[j..<j + marker.count]) == marker { return j }
                if c[j] == "\\" { j += 1 }
                j += 1
            }
            return nil
        }
        // where an emphasis ends: not after a space, and at the end of a
        // longer run of its marker ("***both***" is bold round italic)
        func closer(_ marker: [Character], from: Int, inWord: Bool) -> Int? {
            var start = from
            while let found = find(marker, from: start) {
                var j = found
                while j + marker.count < c.count && c[j + marker.count] == marker[0] { j += 1 }
                let after = j + marker.count
                if j > from && !c[j - 1].isWhitespace &&
                   !(inWord && after < c.count && (c[after].isLetter || c[after].isNumber)) {
                    return j
                }
                start = j + 1
            }
            return nil
        }
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch == "\\", i + 1 < c.count, "\\`*_{}[]()#+-.!~".contains(c[i + 1]) {
                plain.append(c[i + 1])
                i += 2
                continue
            }
            if ch == "`", let end = find(["`"], from: i + 1) {
                flush()
                var piece = AttributedString(String(c[(i + 1)..<end]))
                piece[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = intent.union(.code)
                if let link { piece[AttributeScopes.FoundationAttributes.LinkAttribute.self] = link }
                out += piece
                i = end + 1
                continue
            }
            var matched = false
            for (marker, add) in [(Array("**"), InlinePresentationIntent.stronglyEmphasized),
                                  (Array("__"), .stronglyEmphasized), (Array("~~"), .strikethrough),
                                  (Array("*"), .emphasized), (Array("_"), .emphasized)] {
                // an underscore inside a word is only a letter, as in
                // "file_name_here" (CommonMark's rule, freemac 1.418)
                let inWord = marker[0] == "_"
                guard i + marker.count < c.count, Array(c[i..<i + marker.count]) == marker,
                      !c[i + marker.count].isWhitespace,
                      !(inWord && i > 0 && (c[i - 1].isLetter || c[i - 1].isNumber)),
                      let end = closer(marker, from: i + marker.count, inWord: inWord) else { continue }
                flush()
                out += _inlineMarkdown(Array(c[(i + marker.count)..<end]), baseURL: baseURL, intent: intent.union(add), link: link)
                i = end + marker.count
                matched = true
                break
            }
            if matched { continue }
            if ch == "[", let close = find(["]", "("], from: i + 1), let end = find([")"], from: close + 2) {
                flush()
                let target = String(c[(close + 2)..<end]).trimmingCharacters(in: .whitespaces)
                let url = URL(string: target, relativeTo: baseURL)
                out += _inlineMarkdown(Array(c[(i + 1)..<close]), baseURL: baseURL, intent: intent, link: url ?? link)
                i = end + 1
                continue
            }
            plain.append(ch)
            i += 1
        }
        flush()
        return out
    }

    // ---- localized ----

    public struct FormattingOptions: OptionSet, Hashable, Sendable {
        public var rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let applyReplacementIndexAttribute = FormattingOptions(rawValue: 1 << 0)
    }

    public init(localized key: String.LocalizationValue, options: FormattingOptions = [], table: String? = nil,
                bundle: Bundle? = nil, locale: Locale? = nil, comment: StaticString? = nil) {
        let s = String(localized: key, table: table, bundle: bundle, locale: locale ?? .current, comment: comment)
        self = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }

    public init(localized key: StaticString, defaultValue: String.LocalizationValue, options: FormattingOptions = [],
                table: String? = nil, bundle: Bundle? = nil, locale: Locale? = nil, comment: StaticString? = nil) {
        let s = String(localized: key, defaultValue: defaultValue, table: table, bundle: bundle,
                       locale: locale ?? .current, comment: comment)
        self = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

// ---- byte counts as attributed text -------------------------------------------------------------

extension ByteCountFormatStyle {
    /// A byte count style whose text says which part is the number and which the unit.
    public struct Attributed: FormatStyle {
        public var style: ByteCountFormatStyle
        public func format(_ value: Int64) -> AttributedString {
            let text = style.format(value)
            var out = AttributedString()
            let parts = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2 {
                var number = AttributedString(String(parts[0]))
                number[AttributeScopes.FoundationAttributes.ByteCountAttribute.self] = .value
                var unit = AttributedString(String(parts[1]))
                let u: AttributeScopes.FoundationAttributes.ByteCountAttribute.Unit
                switch parts[1].lowercased().prefix(2) {
                case "kb": u = .kb
                case "mb": u = .mb
                case "gb": u = .gb
                case "tb": u = .tb
                case "pb": u = .pb
                case "eb": u = .eb
                case "zb": u = .zb
                case "yb": u = .yb
                default: u = .byte
                }
                unit[AttributeScopes.FoundationAttributes.ByteCountAttribute.self] = .unit(u)
                out = number + AttributedString(" ") + unit
            } else {
                out = AttributedString(text)
                out[AttributeScopes.FoundationAttributes.ByteCountAttribute.self] = .spelledOutValue
            }
            return out
        }
        public func locale(_ locale: Locale) -> Attributed {
            var s = self
            s.style = s.style.locale(locale)
            return s
        }
    }

    public var attributed: Attributed { Attributed(style: self) }
}
