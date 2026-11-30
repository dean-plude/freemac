// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's UniformTypeIdentifiers overlay (freemac 1.277): UTType as Swift
// sees it, a value that names a kind of file or data (public.data,
// public.png), over the Objective-C UTType class of Ferry's
// UniformTypeIdentifiers.framework, which Swift calls UTTypeReference.
// Written for Ferry from Apple's public documentation of UTType; Flutter's
// file_selector plugin (in LocalSend) builds its open panel's types with it.
@_exported import UniformTypeIdentifiers
import Foundation

public struct UTType: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    nonisolated(unsafe) let _ref: UTTypeReference

    init(_ref: UTTypeReference) { self._ref = _ref }

    /// The type with this identifier, if the system knows it or it can be made.
    public init?(_ identifier: String) {
        guard let r = UTTypeReference(identifier: identifier) as UTTypeReference? else { return nil }
        _ref = r
    }

    /// The type of files with this name extension.
    public init?(filenameExtension: String, conformingTo supertype: UTType = .data) {
        guard let r = UTTypeReference(filenameExtension: filenameExtension, conformingTo: supertype)
                as UTTypeReference? else { return nil }
        _ref = r
    }

    /// The type of data with this MIME type.
    public init?(mimeType: String, conformingTo supertype: UTType = .data) {
        guard let r = UTTypeReference(mimeType: mimeType, conformingTo: supertype)
                as UTTypeReference? else { return nil }
        _ref = r
    }

    /// The type an app declares in its Info.plist.
    public init(exportedAs identifier: String, conformingTo parent: UTType? = nil) {
        if let parent {
            _ref = UTTypeReference.exportedType(withIdentifier: identifier, conformingTo: parent)
        } else {
            _ref = UTTypeReference.exportedType(withIdentifier: identifier)
        }
    }

    /// A type another app declares, which this one uses.
    public init(importedAs identifier: String, conformingTo parent: UTType? = nil) {
        if let parent {
            _ref = UTTypeReference.importedType(withIdentifier: identifier, conformingTo: parent)
        } else {
            _ref = UTTypeReference.importedType(withIdentifier: identifier)
        }
    }

    public var identifier: String { _ref.identifier }
    public var preferredFilenameExtension: String? { _ref.preferredFilenameExtension as String? }
    public var preferredMIMEType: String? { _ref.preferredMIMEType as String? }
    public var localizedDescription: String? { _ref.localizedDescription as String? }
    public var isDynamic: Bool { _ref.isDynamic }
    public var isDeclared: Bool { _ref.isDeclared }
    public var isPublic: Bool { _ref.isPublicType }
    public var supertypes: Set<UTType> { _ref.supertypes }

    public func conforms(to type: UTType) -> Bool { _ref.conforms(to: type) }
    public func isSupertype(of type: UTType) -> Bool { _ref.isSupertype(of: type) }
    public func isSubtype(of type: UTType) -> Bool { _ref.isSubtype(of: type) }

    public var description: String { identifier }
    public var debugDescription: String { identifier }

    public static func == (a: UTType, b: UTType) -> Bool { a.identifier == b.identifier }
    public func hash(into h: inout Hasher) { h.combine(identifier) }

    static func system(_ id: String) -> UTType { UTType(_ref: UTTypeReference(identifier: id)) }

    // The system's types, by Apple's documented identifiers.
    public static var item: UTType { system("public.item") }
    public static var content: UTType { system("public.content") }
    public static var compositeContent: UTType { system("public.composite-content") }
    public static var data: UTType { system("public.data") }
    public static var directory: UTType { system("public.directory") }
    public static var folder: UTType { system("public.folder") }
    public static var package: UTType { system("com.apple.package") }
    public static var bundle: UTType { system("com.apple.bundle") }
    public static var application: UTType { system("com.apple.application") }
    public static var applicationBundle: UTType { system("com.apple.application-bundle") }
    public static var symbolicLink: UTType { system("public.symlink") }
    public static var url: UTType { system("public.url") }
    public static var fileURL: UTType { system("public.file-url") }
    public static var text: UTType { system("public.text") }
    public static var plainText: UTType { system("public.plain-text") }
    public static var utf8PlainText: UTType { system("public.utf8-plain-text") }
    public static var rtf: UTType { system("public.rtf") }
    public static var html: UTType { system("public.html") }
    public static var xml: UTType { system("public.xml") }
    public static var json: UTType { system("public.json") }
    public static var propertyList: UTType { system("com.apple.property-list") }
    public static var xmlPropertyList: UTType { system("com.apple.xml-property-list") }
    public static var binaryPropertyList: UTType { system("com.apple.binary-property-list") }
    public static var commaSeparatedText: UTType { system("public.comma-separated-values-text") }
    public static var sourceCode: UTType { system("public.source-code") }
    public static var image: UTType { system("public.image") }
    public static var png: UTType { system("public.png") }
    public static var jpeg: UTType { system("public.jpeg") }
    public static var gif: UTType { system("com.compuserve.gif") }
    public static var tiff: UTType { system("public.tiff") }
    public static var heic: UTType { system("public.heic") }
    public static var svg: UTType { system("public.svg-image") }
    public static var pdf: UTType { system("com.adobe.pdf") }
    public static var audiovisualContent: UTType { system("public.audiovisual-content") }
    public static var movie: UTType { system("public.movie") }
    public static var video: UTType { system("public.video") }
    public static var audio: UTType { system("public.audio") }
    public static var mpeg4Movie: UTType { system("public.mpeg-4") }
    public static var mp3: UTType { system("public.mp3") }
    public static var archive: UTType { system("public.archive") }
    public static var zip: UTType { system("public.zip-archive") }
    public static var gzip: UTType { system("org.gnu.gnu-zip-archive") }
    public static var executable: UTType { system("public.executable") }
}

extension UTType: _ObjectiveCBridgeable {
    public func _bridgeToObjectiveC() -> UTTypeReference { _ref }
    public static func _forceBridgeFromObjectiveC(_ r: UTTypeReference, result: inout UTType?) {
        result = UTType(_ref: r)
    }
    public static func _conditionallyBridgeFromObjectiveC(_ r: UTTypeReference, result: inout UTType?) -> Bool {
        result = UTType(_ref: r)
        return true
    }
    public static func _unconditionallyBridgeFromObjectiveC(_ r: UTTypeReference?) -> UTType {
        UTType(_ref: r!)
    }
}

// ---- freemac 1.280 (CodeEdit): the type calls Foundation's URL and
// NSItemProvider gain with UniformTypeIdentifiers, as Apple documents them

extension UTType {
    public static var aliasFile: UTType { system("com.apple.alias-file") }
    public static var resolvable: UTType { system("com.apple.resolvable") }
    public static var swiftSource: UTType { system("public.swift-source") }
    public static var script: UTType { system("public.script") }
    public static var shellScript: UTType { system("public.shell-script") }
    public static var pythonScript: UTType { system("public.python-script") }
    public static var yaml: UTType { system("public.yaml") }
    public static var log: UTType { system("public.log") }
}

extension URL {
    /// The URL with a name added, and the type's name extension if the name has none.
    public func appendingPathComponent(_ partialName: String, conformingTo contentType: UTType) -> URL {
        var u = appendingPathComponent(partialName)
        if u.pathExtension.isEmpty, let ext = contentType.preferredFilenameExtension {
            u.appendPathExtension(ext)
        }
        return u
    }
    public mutating func appendPathComponent(_ partialName: String, conformingTo contentType: UTType) {
        self = appendingPathComponent(partialName, conformingTo: contentType)
    }
    public func appendingPathExtension(for contentType: UTType) -> URL {
        guard let ext = contentType.preferredFilenameExtension else { return self }
        return appendingPathExtension(ext)
    }
}

extension URLResourceValues {
    /// The file's type.
    public var contentType: UTType? {
        if let r = allValues[.contentTypeKey] as? UTTypeReference { return UTType(_ref: r) }
        return typeIdentifier.flatMap { UTType($0) }
    }
}

extension NSItemProvider {
    public func loadDataRepresentation(for contentType: UTType,
                                       completionHandler: @escaping @Sendable (Data?, Error?) -> Void) -> NSProgress {
        loadDataRepresentation(forTypeIdentifier: contentType.identifier, completionHandler: completionHandler)
    }
    public func registeredContentTypes() -> [UTType] { registeredTypeIdentifiers.compactMap { UTType($0) } }
    public func hasItemConformingTo(_ contentType: UTType) -> Bool {
        hasItemConforming(toTypeIdentifier: contentType.identifier)
    }
}

// ---- freemac 1.287 (CotEditor): tag classes, a type's tags, and more of
// the system's script and text types, as Apple documents them

/// A kind of tag a type is known by: a file name extension or a MIME type.
public struct UTTagClass: Hashable, Sendable, RawRepresentable, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }

    public static var filenameExtension: UTTagClass { UTTagClass(rawValue: "public.filename-extension") }
    public static var mimeType: UTTagClass { UTTagClass(rawValue: "public.mime-type") }
}

extension UTType {
    /// The type's tags, by their class.
    public var tags: [UTTagClass: [String]] {
        var out: [UTTagClass: [String]] = [:]
        for (k, v) in _ref.tags as [String: [String]] {
            out[UTTagClass(rawValue: k)] = v
        }
        return out
    }

    /// The type with this tag, if one is declared or can be made.
    public init?(tag: String, tagClass: UTTagClass, conformingTo supertype: UTType?) {
        switch tagClass {
        case .filenameExtension: self.init(filenameExtension: tag, conformingTo: supertype ?? .data)
        case .mimeType: self.init(mimeType: tag, conformingTo: supertype ?? .data)
        default: return nil
        }
    }

    public static var javaScript: UTType { system("com.netscape.javascript-source") }
    public static var perlScript: UTType { system("public.perl-script") }
    public static var rubyScript: UTType { system("public.ruby-script") }
    public static var phpScript: UTType { system("public.php-script") }
    public static var appleScript: UTType { system("com.apple.applescript.text") }
    public static var osaScript: UTType { system("com.apple.applescript.script") }
    public static var osaScriptBundle: UTType { system("com.apple.applescript.script-bundle") }
    public static var unixExecutable: UTType { system("public.unix-executable") }
    public static var tabSeparatedText: UTType { system("public.tab-separated-values-text") }
    public static var mpeg2TransportStream: UTType { system("public.mpeg-2-transport-stream") }
}
