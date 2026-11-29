// SPDX-License-Identifier: GPL-3.0-or-later
//
// PropertyListEncoder and PropertyListDecoder, and the Foundation calls a
// Mac app built with Xcode 16 makes of Swift (freemac 1.278, NetNewsWire):
// URL(filePath:directoryHint:relativeTo:), a locale's quotation marks,
// String(contentsOfFile:usedEncoding:), NSCoder's typed decoding and the
// rest. Written for Ferry from Apple's documentation of them.
//
// A value goes to and from a property list by way of JSON's coders, whose
// default ways with dates (seconds since 2001) and data (base 64) are kept
// apart from the list's own dates and data as they cross.

open class PropertyListEncoder {
    open var outputFormat: NSPropertyListFormat = .binary
    open var userInfo: [CodingUserInfoKey: Any] = [:]

    public init() {}

    open func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let json = JSONEncoder()
        json.userInfo = userInfo
        json.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "+inf", negativeInfinity: "-inf",
                                                                  nan: "nan")
        let tree = try JSONSerialization.jsonObject(with: try json.encode(value), options: [.fragmentsAllowed])
        let plist = _ferryPlistFromJSON(tree)
        do {
            return try PropertyListSerialization.data(withPropertyList: plist, format: outputFormat, options: 0)
        } catch {
            throw EncodingError.invalidValue(value, .init(codingPath: [], debugDescription:
                "The value could not be made into a property list.", underlyingError: error))
        }
    }
}

open class PropertyListDecoder {
    open var userInfo: [CodingUserInfoKey: Any] = [:]

    public init() {}

    open func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        var format = NSPropertyListFormat.binary
        return try decode(type, from: data, format: &format)
    }

    open func decode<T: Decodable>(_ type: T.Type, from data: Data,
                                   format: inout NSPropertyListFormat) throws -> T {
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(with: data, options: 0, format: &format)
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription:
                "The given data was not a valid property list.", underlyingError: error))
        }
        let json = try JSONSerialization.data(withJSONObject: _ferryJSONFromPlist(plist), options: [.fragmentsAllowed])
        let decoder = JSONDecoder()
        decoder.userInfo = userInfo
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "+inf",
                                                                       negativeInfinity: "-inf", nan: "nan")
        return try decoder.decode(type, from: json)
    }
}

/// A property list's dates and data, as JSON's coders keep them by default.
internal func _ferryJSONFromPlist(_ o: Any) -> Any {
    switch o {
    case let d as NSDate: return NSNumber(value: d.timeIntervalSinceReferenceDate)
    case let d as NSData: return (d as Data).base64EncodedString()
    case let a as NSArray: return a.map { _ferryJSONFromPlist($0) }
    case let d as NSDictionary:
        let out = NSMutableDictionary()
        for k in d.allKeys { out.setObject(_ferryJSONFromPlist(d[k]!), forKey: k as! NSCopying) }
        return out
    default: return o
    }
}

/// JSON's tree as a property list: a list has no null, so a null is left out.
internal func _ferryPlistFromJSON(_ o: Any) -> Any {
    switch o {
    case let a as NSArray: return a.compactMap { $0 is NSNull ? nil : _ferryPlistFromJSON($0) }
    case let d as NSDictionary:
        let out = NSMutableDictionary()
        for k in d.allKeys { let v = d[k]!; if !(v is NSNull) { out.setObject(_ferryPlistFromJSON(v), forKey: k as! NSCopying) } }
        return out
    default: return o
    }
}

extension URL {
    public init(filePath path: String, directoryHint: DirectoryHint = .inferFromPath, relativeTo base: URL?) {
        guard let base, !path.hasPrefix("/") else {
            self.init(filePath: path, directoryHint: directoryHint)
            return
        }
        self.init(filePath: base.path + "/" + path, directoryHint: directoryHint)
    }
}

extension Locale {
    private func _string(_ key: String) -> String? { _ns.object(forKey: key) as? String }
    public var quotationBeginDelimiter: String? { _string("locale:quotation begin") }
    public var quotationEndDelimiter: String? { _string("locale:quotation end") }
    public var alternateQuotationBeginDelimiter: String? { _string("locale:alternate quotation begin") }
    public var alternateQuotationEndDelimiter: String? { _string("locale:alternate quotation end") }
}

extension String {
    /// A file's text, and the encoding it was read in: UTF-8 when it is
    /// that, else Latin-1, which any bytes are.
    public init(contentsOfFile path: __shared String, usedEncoding: inout Encoding) throws {
        let d = try Data(contentsOf: URL(fileURLWithPath: path))
        if let s = String(data: d, encoding: .utf8) {
            usedEncoding = .utf8
            self = s
        } else {
            try self.init(contentsOfFile: path, encoding: .isoLatin1)
            usedEncoding = .isoLatin1
        }
    }
}

extension StringProtocol {
    public func lowercased(with locale: Locale?) -> String {
        guard let locale else { return String(self).lowercased() }
        return (String(self) as NSString).lowercaseString(with: locale) as String
    }

    public func compare<T: StringProtocol>(_ aString: T, options mask: String.CompareOptions = [],
                                           range: Range<Index>? = nil, locale: Locale? = nil) -> ComparisonResult {
        let me = range.map { String(self[$0]) } ?? String(self)
        return (me as NSString).compare(String(aString), options: mask)
    }
}

extension NSString {
    public static func localizedStringWithFormat(_ format: NSString, _ args: CVarArg...) -> Self {
        let s: String = withVaList(args) { (NSString(format: format as String, arguments: $0) as NSString?).map { $0 as String } ?? "" }
        return self.init(string: s)
    }
}

extension NSCoder {
    public func decodeObject<DecodedObjectType: NSObject & NSCoding>(of cls: DecodedObjectType.Type,
                                                                     forKey key: String) -> DecodedObjectType? {
        decodeObject(of: cls as AnyClass, forKey: key) as? DecodedObjectType
    }

    @nonobjc public func decodeObject(of classes: [AnyClass]?, forKey key: String) -> Any? {
        // decoded, then kept when it is of one of the classes
        guard let o = decodeObject(forKey: key) else { return nil }
        guard let classes else { return o }
        return classes.contains { (o as AnyObject).isKind(of: $0) } ? o : nil
    }
}

extension NSKeyedUnarchiver {
    public static func unarchivedObject<DecodedObjectType: NSObject & NSCoding>(ofClass cls: DecodedObjectType.Type,
                                                                               from data: Data) throws -> DecodedObjectType? {
        try NSKeyedUnarchiver.unarchivedObject(of: cls as AnyClass, from: data) as? DecodedObjectType
    }
}
