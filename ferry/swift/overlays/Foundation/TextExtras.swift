// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of Foundation's string, collection and file API as Swift code calls
// it (freemac 1.287, CotEditor): the list of text encodings and their names,
// line ranges, padding, folding, Unicode normalization and transforms on
// StringProtocol; IndexSet's count in a range; URL's directory lookup and two
// more resource values; NSCoder's array decoding; NSDictionary as a Swift
// sequence of key-value pairs. Written for Ferry from Apple's documentation
// of these names; each is worked out by the NSString, NSIndexSet,
// NSFileManager, NSCoder or NSDictionary method of the same meaning.

extension String {
    /// Every encoding NSString can read and write, in its order.
    public static var availableStringEncodings: [Encoding] {
        var out: [Encoding] = []
        guard var p = NSString.availableStringEncodings else { return [] }
        while p.pointee != 0 {
            out.append(Encoding(rawValue: p.pointee))
            p += 1
        }
        return out
    }

    /// An encoding's name, for showing to someone.
    public static func localizedName(of encoding: Encoding) -> String {
        NSString.localizedName(ofStringEncoding: encoding.rawValue) ?? ""
    }

    public func data(using encoding: Encoding, allowLossyConversion: Bool = false) -> Data? {
        if encoding == .utf8 { return Data(utf8) }
        return (self as NSString).data(usingEncoding: encoding.rawValue, allowLossyConversion: allowLossyConversion)
    }
}

extension StringProtocol {
    private var _ns: NSString { String(self) as NSString }
    private var _s: String { String(self) }

    private func _nsRange<R: RangeExpression>(_ r: R) -> NSRange where R.Bound == String.Index {
        let s = _s
        let rr = r.relative(to: s)
        let lo = s.utf16.distance(from: s.startIndex, to: rr.lowerBound)
        let hi = s.utf16.distance(from: s.startIndex, to: rr.upperBound)
        return NSRange(location: lo, length: hi - lo)
    }

    private func _index(_ utf16Offset: Int) -> String.Index {
        let s = _s
        return s.utf16.index(s.startIndex, offsetBy: utf16Offset, limitedBy: s.endIndex) ?? s.endIndex
    }

    /// Whether the string can be written in an encoding without loss.
    public func canBeConverted(to encoding: String.Encoding) -> Bool {
        if encoding == .utf8 || encoding == .utf16 || encoding == .utf32 { return true }
        return _ns.canBeConverted(toEncoding: encoding.rawValue)
    }

    /// The range of whole lines a range touches, line endings included.
    public func lineRange<R: RangeExpression>(for aRange: R) -> Range<String.Index> where R.Bound == String.Index {
        let r = _ns.lineRange(for: _nsRange(aRange))
        return _index(r.location)..<_index(r.location + r.length)
    }

    /// Where the line a range is in starts, where it ends, and where its
    /// text ends before the line ending.
    public func getLineStart<R: RangeExpression>(_ start: UnsafeMutablePointer<String.Index>,
                                                 end: UnsafeMutablePointer<String.Index>,
                                                 contentsEnd: UnsafeMutablePointer<String.Index>,
                                                 for range: R) where R.Bound == String.Index {
        var a = 0, b = 0, c = 0
        _ns.getLineStart(&a, end: &b, contentsEnd: &c, for: _nsRange(range))
        start.pointee = _index(a)
        end.pointee = _index(b)
        contentsEnd.pointee = _index(c)
    }

    /// The string cut or lengthened to a length, lengthened with a pad
    /// string started at an offset in it.
    public func padding<T: StringProtocol>(toLength newLength: Int, withPad padString: T,
                                           startingAt padIndex: Int) -> String {
        _ns.padding(toLength: newLength, with: String(padString), startingAt: padIndex) ?? _s
    }

    /// The string with the differences the options name taken away:
    /// letter case, diacritics, or the width of East Asian characters.
    public func folding(options: String.CompareOptions = [], locale: Locale?) -> String {
        var s = _s
        if options.contains(.diacriticInsensitive) {
            let d = s.decomposedStringWithCanonicalMapping
            s = String(String.UnicodeScalarView(d.unicodeScalars.filter {
                !(0x0300...0x036F).contains($0.value) && !(0x1AB0...0x1AFF).contains($0.value)
                    && !(0x1DC0...0x1DFF).contains($0.value) && !(0x20D0...0x20FF).contains($0.value)
                    && !(0xFE20...0xFE2F).contains($0.value)
            })).precomposedStringWithCanonicalMapping
        }
        if options.contains(.widthInsensitive) {
            s = (s as NSString).applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? s
        }
        if options.contains(.caseInsensitive) {
            s = locale.map { s.lowercased(with: $0) } ?? s.lowercased()
        }
        return s
    }

    /// The string run through an ICU transform, such as Latin-ASCII.
    public func applyingTransform(_ transform: StringTransform, reverse: Bool) -> String? {
        _ns.applyingTransform(transform, reverse: reverse)
    }

    public var precomposedStringWithCanonicalMapping: String {
        _ns.precomposedStringWithCanonicalMapping ?? _s
    }
    public var precomposedStringWithCompatibilityMapping: String {
        _ns.precomposedStringWithCompatibilityMapping ?? _s
    }
    public var decomposedStringWithCanonicalMapping: String {
        _ns.decomposedStringWithCanonicalMapping ?? _s
    }
    public var decomposedStringWithCompatibilityMapping: String {
        _ns.decomposedStringWithCompatibilityMapping ?? _s
    }
}

extension IndexSet {
    /// How many of the integers lie in a range.
    public func count(in range: Range<Int>) -> Int {
        _ranges.reduce(0) { n, r in n + Swift.max(0, Swift.min(r.upperBound, range.upperBound) - Swift.max(r.lowerBound, range.lowerBound)) }
    }

    public func count<R: RangeExpression>(in range: R) -> Int where R.Bound == Int {
        count(in: range.relative(to: Int.min..<Int.max))
    }
}

extension URL {
    /// A standard directory's URL, made when asked and missing.
    public init(for directory: FileManager.SearchPathDirectory, in domain: FileManager.SearchPathDomainMask,
                appropriateFor url: URL? = nil, create shouldCreate: Bool = false) throws {
        self = try FileManager.default.url(for: directory, in: domain, appropriateFor: url, create: shouldCreate)
    }
}

extension URLResourceValues {
    public var isAliasFile: Bool? {
        (_values[.isAliasFileKey] as? NSNumber)?.boolValue ?? (_values[.isAliasFileKey] as? Bool)
    }
    public var isUserImmutable: Bool? {
        (_values[.isUserImmutableKey] as? NSNumber)?.boolValue ?? (_values[.isUserImmutableKey] as? Bool)
    }
    // An id that stays the same for one file (UTM compares disk images by it, freemac 1.310).
    // The value comes back bridged to a Swift String, which is no NSObject, so
    // it is handed out as the NSString it was.
    private func _id(_ k: URLResourceKey) -> (any NSCopying & NSSecureCoding & NSObjectProtocol)? {
        if let s = _values[k] as? String { return s as NSString }
        return _values[k] as? (any NSCopying & NSSecureCoding & NSObjectProtocol)
    }
    public var fileResourceIdentifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)? { _id(.fileResourceIdentifierKey) }
    public var volumeIdentifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)? { _id(.volumeIdentifierKey) }
    public var fileResourceType: URLFileResourceType? {
        (_values[.fileResourceTypeKey] as? String).map { URLFileResourceType(rawValue: $0) }
    }
    public var isVolume: Bool? {
        (_values[.isVolumeKey] as? NSNumber)?.boolValue ?? (_values[.isVolumeKey] as? Bool)
    }
    public var parentDirectory: URL? {
        (_values[.parentDirectoryURLKey] as? URL) ?? (_values[.parentDirectoryURLKey] as? NSURL).map { $0 as URL }
    }
    public var localizedTypeDescription: String? { _values[.localizedTypeDescriptionKey] as? String }
}

extension NSCoder {
    /// An array whose items are all of one class, decoded securely.
    public func decodeArrayOfObjects<DecodedObjectType: NSObject & NSSecureCoding>(
        ofClass cls: DecodedObjectType.Type, forKey key: String) -> [DecodedObjectType]? {
        guard let a = decodeObject(forKey: key) as? NSArray else { return nil }
        var out: [DecodedObjectType] = []
        for o in a {
            guard let x = o as? DecodedObjectType else { return nil }
            out.append(x)
        }
        return out
    }
}

extension NSDictionary: Sequence {
    /// The dictionary's key-value pairs, one at a time.
    public final class Iterator: IteratorProtocol {
        let _dictionary: NSDictionary
        var _keys: NSFastEnumerationIterator

        init(_dictionary: NSDictionary, _keys: NSFastEnumerationIterator) {
            self._dictionary = _dictionary
            self._keys = _keys
        }

        public func next() -> (key: Any, value: Any)? {
            guard let k = _keys.next(), let v = _dictionary.object(forKey: k) else { return nil }
            return (key: k, value: v)
        }
    }

    public func makeIterator() -> Iterator {
        Iterator(_dictionary: self, _keys: NSFastEnumerationIterator(self))
    }
}
