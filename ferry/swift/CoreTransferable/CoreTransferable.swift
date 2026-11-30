// SPDX-License-Identifier: GPL-3.0-or-later
//
// CoreTransferable (freemac 1.288, CotEditor): how a value says what it is
// when it is dragged, copied, shared or saved to a file. A Transferable type
// lists its representations (a file it can write, a Codable form, another
// Transferable it stands in as), and the system picks one by content type.
// Written for Ferry from Apple's public documentation of these Swift names;
// SwiftUI's drag, drop, copy and file-export modifiers read them through
// _FerryTransfer below.

import Foundation
import Combine
import UniformTypeIdentifiers

/// A value that can be dragged, copied, shared or exported.
public protocol Transferable {
    associatedtype Representation: TransferRepresentation
    @TransferRepresentationBuilder<Self> static var transferRepresentation: Representation { get }
}

/// One way of handing a Transferable over: as a file, as data, or as
/// another value.
public protocol TransferRepresentation<Item>: Sendable {
    associatedtype Item: Transferable
    associatedtype Body: TransferRepresentation
    @TransferRepresentationBuilder<Item> var body: Body { get }
}

// ---- the representations ------------------------------------------------------------------

/// A file that a value is exported as.
public struct SentTransferredFile: Sendable {
    public let file: URL
    public let isOriginalFile: Bool

    public init(_ file: URL, allowAccessingOriginalFile: Bool = false) {
        self.file = file
        self.isOriginalFile = allowAccessingOriginalFile
    }
}

/// A file that a value is imported from.
public struct ReceivedTransferredFile: Sendable {
    public let file: URL
    public let isOriginalFile: Bool
}

/// A value handed over as a file of a content type.
public struct FileRepresentation<Item: Transferable>: TransferRepresentation {
    let _contentType: UTType
    let _openInPlace: Bool
    let _exporting: (@Sendable (Item) async throws -> SentTransferredFile)?
    let _importing: (@Sendable (ReceivedTransferredFile) async throws -> Item)?

    public init(exportedContentType: UTType, shouldAllowToOpenInPlace: Bool = false,
                exporting: @escaping @Sendable (Item) async throws -> SentTransferredFile) {
        _contentType = exportedContentType
        _openInPlace = shouldAllowToOpenInPlace
        _exporting = exporting
        _importing = nil
    }

    public init(importedContentType: UTType, shouldAttemptToOpenInPlace: Bool = false,
                importing: @escaping @Sendable (ReceivedTransferredFile) async throws -> Item) {
        _contentType = importedContentType
        _openInPlace = shouldAttemptToOpenInPlace
        _exporting = nil
        _importing = importing
    }

    public init(contentType: UTType, shouldAttemptToOpenInPlace: Bool = false,
                exporting: @escaping @Sendable (Item) async throws -> SentTransferredFile,
                importing: @escaping @Sendable (ReceivedTransferredFile) async throws -> Item) {
        _contentType = contentType
        _openInPlace = shouldAttemptToOpenInPlace
        _exporting = exporting
        _importing = importing
    }

    public var body: FileRepresentation<Item> { self }
}

/// A value handed over as data of a content type.
public struct DataRepresentation<Item: Transferable>: TransferRepresentation {
    let _contentType: UTType
    let _exporting: (@Sendable (Item) async throws -> Data)?
    let _importing: (@Sendable (Data) async throws -> Item)?

    public init(exportedContentType: UTType, exporting: @escaping @Sendable (Item) async throws -> Data) {
        _contentType = exportedContentType
        _exporting = exporting
        _importing = nil
    }

    public init(importedContentType: UTType, importing: @escaping @Sendable (Data) async throws -> Item) {
        _contentType = importedContentType
        _exporting = nil
        _importing = importing
    }

    public init(contentType: UTType, exporting: @escaping @Sendable (Item) async throws -> Data,
                importing: @escaping @Sendable (Data) async throws -> Item) {
        _contentType = contentType
        _exporting = exporting
        _importing = importing
    }

    public var body: DataRepresentation<Item> { self }
}

/// A Codable value handed over as its encoded data.
public struct CodableRepresentation<Item: Transferable & Codable, Encoder: TopLevelEncoder, Decoder: TopLevelDecoder>:
    TransferRepresentation where Encoder.Output == Data, Decoder.Input == Data {
    let _contentType: UTType
    let _encoder: @Sendable () -> Encoder
    let _decoder: @Sendable () -> Decoder

    public init(for itemType: Item.Type = Item.self, contentType: UTType)
    where Encoder == JSONEncoder, Decoder == JSONDecoder {
        _contentType = contentType
        _encoder = { JSONEncoder() }
        _decoder = { JSONDecoder() }
    }

    public init(for itemType: Item.Type = Item.self, contentType: UTType,
                encoder: Encoder, decoder: Decoder) {
        _contentType = contentType
        let e = _FerrySendableBox(encoder), d = _FerrySendableBox(decoder)
        _encoder = { e.value }
        _decoder = { d.value }
    }

    public var body: CodableRepresentation<Item, Encoder, Decoder> { self }
}

/// A value handed over as another Transferable value standing in for it.
public struct ProxyRepresentation<Item: Transferable, ProxyRepresentation: Transferable>: TransferRepresentation {
    let _exporting: (@Sendable (Item) throws -> ProxyRepresentation)?
    let _importing: (@Sendable (ProxyRepresentation) throws -> Item)?

    public init(exporting: @escaping @Sendable (Item) throws -> ProxyRepresentation) {
        _exporting = exporting
        _importing = nil
    }

    public init(exporting: @escaping @Sendable (Item) throws -> ProxyRepresentation,
                importing: @escaping @Sendable (ProxyRepresentation) throws -> Item) {
        _exporting = exporting
        _importing = importing
    }

    public init(importing: @escaping @Sendable (ProxyRepresentation) throws -> Item) {
        _exporting = nil
        _importing = importing
    }

    public var body: Self { self }
}

/// Several representations, best first, as a builder lists them.
public struct TupleTransferRepresentation<Item: Transferable, Value>: TransferRepresentation {
    let _value: _FerrySendableBox<Value>

    public init(_ value: Value) {
        _value = _FerrySendableBox(value)
    }

    public var body: Self { self }
}

/// A representation, or none, as an `if` in a builder gives.
public struct _ConditionalTransferRepresentation<Item: Transferable, First: TransferRepresentation, Second: TransferRepresentation>:
    TransferRepresentation where First.Item == Item, Second.Item == Item {
    enum _Storage { case first(First), second(Second) }
    let _storage: _FerrySendableBox<_Storage>
    init(_ s: _Storage) { _storage = _FerrySendableBox(s) }
    public var body: Self { self }
}

public struct _OptionalTransferRepresentation<Item: Transferable, Wrapped: TransferRepresentation>: TransferRepresentation
where Wrapped.Item == Item {
    let _wrapped: Wrapped?
    public var body: Self { self }
}

/// A representation with a file name suggested for what it writes.
public struct _SuggestedFileNameRepresentation<Base: TransferRepresentation>: TransferRepresentation {
    public typealias Item = Base.Item
    let _base: Base
    let _name: @Sendable (Base.Item) -> String?
    public var body: Self { self }
}

/// A representation that is offered only when its condition holds.
public struct _ExportingConditionRepresentation<Base: TransferRepresentation>: TransferRepresentation {
    public typealias Item = Base.Item
    let _base: Base
    let _condition: @Sendable (Base.Item) -> Bool
    public var body: Self { self }
}

extension TransferRepresentation {
    /// The file name to give what this representation writes.
    public func suggestedFileName(_ fileName: @escaping @Sendable (Item) -> String?) -> some TransferRepresentation<Item> {
        _SuggestedFileNameRepresentation(_base: self, _name: fileName)
    }

    public func suggestedFileName(_ fileName: String) -> some TransferRepresentation<Item> {
        _SuggestedFileNameRepresentation(_base: self, _name: { _ in fileName })
    }

    public func exportingCondition(_ condition: @escaping @Sendable (Item) -> Bool) -> some TransferRepresentation<Item> {
        _ExportingConditionRepresentation(_base: self, _condition: condition)
    }
}

// ---- the builder --------------------------------------------------------------------------

@resultBuilder
public struct TransferRepresentationBuilder<Item: Transferable> {
    public static func buildExpression<R: TransferRepresentation>(_ content: R) -> R where R.Item == Item {
        content
    }

    public static func buildExpression<Encoder, Decoder>(_ content: CodableRepresentation<Item, Encoder, Decoder>)
        -> CodableRepresentation<Item, Encoder, Decoder>
    where Item: Codable, Encoder: TopLevelEncoder, Decoder: TopLevelDecoder, Encoder.Output == Data, Decoder.Input == Data {
        content
    }

    public static func buildBlock<R: TransferRepresentation>(_ content: R) -> R where R.Item == Item {
        content
    }

    public static func buildBlock<each R: TransferRepresentation>(_ content: repeat each R)
        -> TupleTransferRepresentation<Item, (repeat each R)> {
        TupleTransferRepresentation((repeat each content))
    }

    public static func buildEither<First: TransferRepresentation, Second: TransferRepresentation>(first: First)
        -> _ConditionalTransferRepresentation<Item, First, Second> where First.Item == Item, Second.Item == Item {
        _ConditionalTransferRepresentation(.first(first))
    }

    public static func buildEither<First: TransferRepresentation, Second: TransferRepresentation>(second: Second)
        -> _ConditionalTransferRepresentation<Item, First, Second> where First.Item == Item, Second.Item == Item {
        _ConditionalTransferRepresentation(.second(second))
    }

    public static func buildOptional<R: TransferRepresentation>(_ content: R?) -> _OptionalTransferRepresentation<Item, R>
    where R.Item == Item {
        _OptionalTransferRepresentation(_wrapped: content)
    }

    public static func buildLimitedAvailability<R: TransferRepresentation>(_ content: R) -> R where R.Item == Item {
        content
    }
}

// ---- Foundation's own types ---------------------------------------------------------------

extension String: Transferable {
    public typealias Representation = DataRepresentation<String>
    public static var transferRepresentation: DataRepresentation<String> {
        DataRepresentation(contentType: .utf8PlainText,
                           exporting: { Data($0.utf8) },
                           importing: { String(decoding: $0, as: UTF8.self) })
    }
}

extension URL: Transferable {
    public typealias Representation = DataRepresentation<URL>
    public static var transferRepresentation: DataRepresentation<URL> {
        DataRepresentation(contentType: .url,
                           exporting: { Data($0.absoluteString.utf8) },
                           importing: { data in
                               guard let u = URL(string: String(decoding: data, as: UTF8.self)) else {
                                   throw CocoaError(.fileReadCorruptFile)
                               }
                               return u
                           })
    }
}

extension Data: Transferable {
    public typealias Representation = DataRepresentation<Data>
    public static var transferRepresentation: DataRepresentation<Data> {
        DataRepresentation(contentType: .data, exporting: { $0 }, importing: { $0 })
    }
}

extension AttributedString: Transferable {
    public typealias Representation = ProxyRepresentation<AttributedString, String>
    public static var transferRepresentation: ProxyRepresentation<AttributedString, String> {
        ProxyRepresentation(exporting: { String($0.characters) }, importing: { AttributedString($0) })
    }
}

// ---- reading a value's representations, for SwiftUI --------------------------------------

struct _FerrySendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// What Ferry's SwiftUI asks of a Transferable value: the content types it
/// can be written as, and its data or file in one of them.
public enum _FerryTransfer {
    /// One way a value can be written: its content type, a file name for
    /// it, and how to get its bytes or the file that holds them.
    public struct Export: @unchecked Sendable {
        public let contentType: UTType
        public let suggestedName: String?
        public let data: (() async throws -> Data)?
        public let file: (() async throws -> SentTransferredFile)?
    }

    /// The ways a value can be written, best first.
    public static func exports<T: Transferable>(of value: T) -> [Export] {
        var out: [Export] = []
        _collect(T.transferRepresentation, value, nil, &out)
        return out
    }

    /// The value's bytes in the first form that has a content type
    /// conforming to the one given (any, with nil).
    public static func data<T: Transferable>(of value: T, as type: UTType? = nil) async throws -> (Data, UTType)? {
        for e in exports(of: value) where type == nil || e.contentType.conforms(to: type!) {
            if let d = e.data { return (try await d(), e.contentType) }
            if let f = e.file {
                let sent = try await f()
                return (try Data(contentsOf: sent.file), e.contentType)
            }
        }
        return nil
    }

    /// A value of the type made from data of a content type, by the first
    /// representation that imports it.
    public static func value<T: Transferable>(_ type: T.Type, from data: Data, contentType: UTType) async throws -> T? {
        try await _import(T.transferRepresentation, T.self, data, contentType)
    }

    static func _collect<R: TransferRepresentation>(_ r: R, _ item: Any, _ name: String?, _ out: inout [Export]) {
        guard let value = item as? R.Item else { return }
        switch r {
        case let f as FileRepresentation<R.Item>:
            if let exp = f._exporting {
                let box = _FerrySendableBox(value)
                out.append(Export(contentType: f._contentType, suggestedName: name, data: nil,
                                  file: { try await exp(box.value) }))
            }
        case let d as DataRepresentation<R.Item>:
            if let exp = d._exporting {
                let box = _FerrySendableBox(value)
                out.append(Export(contentType: d._contentType, suggestedName: name,
                                  data: { try await exp(box.value) }, file: nil))
            }
        default:
            if let c = r as? _FerryCodableExport {
                if let e = c._export(value, name) { out.append(e) }
            } else if let p = r as? _FerryProxyExport {
                p._collectProxy(value, name, &out)
            } else if let s = r as? _FerrySuggestedName {
                s._collectNamed(value, name, &out)
            } else if let t = r as? _FerryTupleExport {
                for part in t._parts { _collectAny(part, value, name, &out) }
            } else if ObjectIdentifier(R.Body.self) != ObjectIdentifier(R.self) {
                _collect(r.body, value, name, &out)
            }
        }
    }

    static func _collectAny(_ r: Any, _ item: Any, _ name: String?, _ out: inout [Export]) {
        guard let r = r as? any TransferRepresentation else { return }
        func open<R: TransferRepresentation>(_ r: R) { _collect(r, item, name, &out) }
        open(r)
    }

    static func _import<R: TransferRepresentation, T>(_ r: R, _ t: T.Type, _ data: Data, _ type: UTType) async throws -> T? {
        switch r {
        case let d as DataRepresentation<R.Item>:
            if let imp = d._importing, type.conforms(to: d._contentType) { return try await imp(data) as? T }
        case let f as FileRepresentation<R.Item>:
            if let imp = f._importing, type.conforms(to: f._contentType) {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try data.write(to: url)
                return try await imp(ReceivedTransferredFile(file: url, isOriginalFile: false)) as? T
            }
        default:
            if let t = r as? _FerryTupleExport {
                for part in t._parts {
                    if let part = part as? any TransferRepresentation {
                        func open<P: TransferRepresentation>(_ p: P) async throws -> T? { try await _import(p, T.self, data, type) }
                        if let v = try await open(part) { return v }
                    }
                }
            } else if let c = r as? _FerryCodableExport {
                return try c._import(data, type) as? T
            } else if ObjectIdentifier(R.Body.self) != ObjectIdentifier(R.self) {
                return try await _import(r.body, T.self, data, type)
            }
        }
        return nil
    }
}

protocol _FerryCodableExport {
    func _export(_ item: Any, _ name: String?) -> _FerryTransfer.Export?
    func _import(_ data: Data, _ type: UTType) throws -> Any?
}

extension CodableRepresentation: _FerryCodableExport {
    func _export(_ item: Any, _ name: String?) -> _FerryTransfer.Export? {
        guard let value = item as? Item else { return nil }
        let box = _FerrySendableBox(value), enc = _encoder
        return _FerryTransfer.Export(contentType: _contentType, suggestedName: name,
                                     data: { try enc().encode(box.value) }, file: nil)
    }
    func _import(_ data: Data, _ type: UTType) throws -> Any? {
        guard type.conforms(to: _contentType) else { return nil }
        return try _decoder().decode(Item.self, from: data)
    }
}

protocol _FerryProxyExport {
    func _collectProxy(_ item: Any, _ name: String?, _ out: inout [_FerryTransfer.Export])
}

extension ProxyRepresentation: _FerryProxyExport {
    func _collectProxy(_ item: Any, _ name: String?, _ out: inout [_FerryTransfer.Export]) {
        guard let value = item as? Item, let exp = _exporting, let proxy = try? exp(value) else { return }
        _FerryTransfer._collect(ProxyRepresentation.transferRepresentation, proxy, name, &out)
    }
}

protocol _FerrySuggestedName {
    func _collectNamed(_ item: Any, _ name: String?, _ out: inout [_FerryTransfer.Export])
}

extension _SuggestedFileNameRepresentation: _FerrySuggestedName {
    func _collectNamed(_ item: Any, _ name: String?, _ out: inout [_FerryTransfer.Export]) {
        guard let value = item as? Base.Item else { return }
        _FerryTransfer._collect(_base, value, _name(value) ?? name, &out)
    }
}

extension _ExportingConditionRepresentation: _FerrySuggestedName {
    func _collectNamed(_ item: Any, _ name: String?, _ out: inout [_FerryTransfer.Export]) {
        guard let value = item as? Base.Item, _condition(value) else { return }
        _FerryTransfer._collect(_base, value, name, &out)
    }
}

protocol _FerryTupleExport {
    var _parts: [Any] { get }
}

extension TupleTransferRepresentation: _FerryTupleExport {
    var _parts: [Any] {
        let m = Mirror(reflecting: _value.value)
        return m.displayStyle == .tuple ? m.children.map(\.value) : [_value.value]
    }
}

extension _ConditionalTransferRepresentation: _FerryTupleExport {
    var _parts: [Any] {
        switch _storage.value {
        case .first(let f): return [f]
        case .second(let s): return [s]
        }
    }
}

extension _OptionalTransferRepresentation: _FerryTupleExport {
    var _parts: [Any] { _wrapped.map { [$0] } ?? [] }
}
