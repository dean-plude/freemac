// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of Foundation as Swift sees it on a Mac (freemac 1.278, NetNewsWire):
// Scanner's Swift calls (macOS 10.15), which hand back what they scanned or
// nil; StringProtocol's enumerateSubstrings(in:options:_:); URL's data
// representation; and arrays and sets as C variable arguments (an NSArray
// or NSSet, as %@ takes them). Written for Ferry from Apple's documentation.

public typealias Scanner = NSScanner

extension NSScanner {
    /// Where the next scan starts, as an index of the string.
    public var currentIndex: String.Index {
        get {
            let s = string ?? ""
            let u = s.utf16
            return u.index(u.startIndex, offsetBy: min(scanLocation, u.count))
        }
        set {
            let s = string ?? ""
            scanLocation = s.utf16.distance(from: s.utf16.startIndex, to: newValue)
        }
    }

    public func scanString(_ searchString: String) -> String? {
        var out: NSString?
        return scanString(searchString, into: &out) ? (out.map { String($0) } ?? searchString) : nil
    }

    public func scanUpToString(_ substring: String) -> String? {
        var out: NSString?
        return scanUp(to: substring, into: &out) ? out.map { String($0) } : nil
    }

    public func scanCharacters(from set: CharacterSet) -> String? {
        var out: NSString?
        return scanCharacters(from: set, into: &out) ? out.map { String($0) } : nil
    }

    public func scanUpToCharacters(from set: CharacterSet) -> String? {
        var out: NSString?
        return scanUpToCharacters(from: set, into: &out) ? out.map { String($0) } : nil
    }

    /// The next character, skipping what charactersToBeSkipped holds.
    public func scanCharacter() -> Character? {
        let s = string ?? ""
        var i = currentIndex
        if let skip = charactersToBeSkipped {
            while i < s.endIndex, let u = s[i].unicodeScalars.first, skip.contains(u) {
                i = s.index(after: i)
            }
        }
        guard i < s.endIndex else { return nil }
        let c = s[i]
        currentIndex = s.index(after: i)
        return c
    }

    public enum NumberRepresentation: Sendable {
        case decimal
        case hexadecimal
    }

    public func scanInt(representation: NumberRepresentation = .decimal) -> Int? {
        if representation == .hexadecimal {
            var v: UInt64 = 0
            return scanHexLongLong(&v) ? Int(truncatingIfNeeded: v) : nil
        }
        var v = 0
        return scanInteger(&v) ? v : nil
    }

    public func scanInt32(representation: NumberRepresentation = .decimal) -> Int32? {
        if representation == .hexadecimal {
            var v: UInt32 = 0
            return scanHexInt(&v) ? Int32(truncatingIfNeeded: v) : nil
        }
        var v: Int32 = 0
        return scanInt(&v) ? v : nil
    }

    public func scanInt64(representation: NumberRepresentation = .decimal) -> Int64? {
        if representation == .hexadecimal {
            var v: UInt64 = 0
            return scanHexLongLong(&v) ? Int64(truncatingIfNeeded: v) : nil
        }
        var v: Int64 = 0
        return scanLongLong(&v) ? v : nil
    }

    public func scanUInt64(representation: NumberRepresentation = .decimal) -> UInt64? {
        var v: UInt64 = 0
        if representation == .hexadecimal { return scanHexLongLong(&v) ? v : nil }
        return scanUnsignedLongLong(&v) ? v : nil
    }

    public func scanDouble(representation: NumberRepresentation = .decimal) -> Double? {
        var v = 0.0
        if representation == .hexadecimal { return scanHexDouble(&v) ? v : nil }
        return scanDouble(&v) ? v : nil
    }

    public func scanFloat(representation: NumberRepresentation = .decimal) -> Float? {
        var v: Float = 0
        if representation == .hexadecimal { return scanHexFloat(&v) ? v : nil }
        return scanFloat(&v) ? v : nil
    }
}

extension String {
    public typealias EnumerationOptions = NSStringEnumerationOptions
}

extension StringProtocol {
    /// Calls body with each line, paragraph, word, sentence or character
    /// of a range of the string, as options picks; setting its last
    /// argument stops.
    public func enumerateSubstrings<R: RangeExpression>(
        in range: R, options opts: String.EnumerationOptions = [],
        _ body: @escaping (_ substring: String?, _ substringRange: Range<String.Index>,
                           _ enclosingRange: Range<String.Index>, inout Bool) -> Void
    ) where R.Bound == String.Index {
        let ns = String(self) as NSString
        let r = range.relative(to: self)
        // Ranges handed back are in this string's own indices (a
        // Substring's are its base string's).
        ns.enumerateSubstrings(in: NSRange(r, in: self), options: opts) { sub, subRange, enclosing, stop in
            guard let a = Range(subRange, in: self), let b = Range(enclosing, in: self) else { return }
            var halt = false
            body(sub.map { String($0) }, a, b, &halt)
            if halt { stop?.pointee = true }
        }
    }
}

extension URL {
    /// A URL from the bytes of its string, relative to a base, or
    /// absolute if asked (an absolute URL's string).
    public init?(dataRepresentation: __shared Data, relativeTo base: __shared URL?, isAbsolute: Bool = false) {
        guard !dataRepresentation.isEmpty else { return nil }
        let text = String(data: dataRepresentation, encoding: .utf8)
            ?? String(data: dataRepresentation, encoding: .isoLatin1)
        guard let text, let url = URL(string: text, relativeTo: base) else { return nil }
        self = isAbsolute ? url.absoluteURL : url
    }

    /// The bytes of the URL's string, as init(dataRepresentation:relativeTo:) takes them.
    public var dataRepresentation: Data { Data(relativeString.utf8) }
}

extension Array: CVarArg {
    public var _cVarArgEncoding: [Int] {
        let ns = _bridgeToObjectiveC()
        return _encodeBitsAsWords(Unmanaged.passUnretained(ns).autorelease().toOpaque())
    }
}

extension Set: CVarArg {
    public var _cVarArgEncoding: [Int] {
        let ns = _bridgeToObjectiveC()
        return _encodeBitsAsWords(Unmanaged.passUnretained(ns).autorelease().toOpaque())
    }
}
