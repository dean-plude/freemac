// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's SwiftUI (freemac 1.227): the View protocol and the views that
// only hold other views. Written for Ferry from Apple's public SwiftUI
// documentation, with the shape of the API Apple documents; how it works
// underneath is Ferry's own (Render.swift): a view's body is worked out
// again whenever state it reads changes, the result is turned into a tree
// of plain nodes, and those become AppKit views, kept from one pass to the
// next by where they sit in the tree.

// As Apple's does on a Mac, importing SwiftUI imports AppKit and Foundation.
@_exported import AppKit
@_exported import Foundation
@_exported import Combine

/// A piece of user interface, described by its body.
public protocol View {
    associatedtype Body: View
    // (Apple's is @MainActor; Ferry's Swift has no concurrency library yet,
    // and its views are only ever worked out on the main thread.)
    @ViewBuilder var body: Body { get }
    // How a Mac's SwiftUI builds a view into its graph; defaults in ABI.swift
    static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs
    static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs
    static func _viewListCount(inputs: _ViewListCountInputs) -> Int?
}

extension Never: View {
    public typealias Body = Never
    public var body: Never { fatalError("Never has no body") }
}

/// The views that are drawn by Ferry itself rather than by a body.
protocol _PrimitiveView {
    func _resolve(_ cx: ResolveContext) -> RNode
}

extension View where Body == Never {
    /// Views drawn by Ferry itself have no body of their own.
    public var body: Never { fatalError("\(Self.self) is drawn by Ferry; it has no body") }
}

/// A view that shows nothing.
@frozen public struct EmptyView: View, _PrimitiveView {
    public typealias Body = Never
    public init() {}
    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.empty) }
}

/// Views listed one after another, as a view builder makes them. As on a
/// Mac, it holds just the tuple (an app built for a Mac makes one itself,
/// with the tuple in place); its views are read out of the tuple.
@frozen public struct TupleView<T>: View, _PrimitiveView {
    public typealias Body = Never
    public var value: T
    @inlinable public init(_ value: T) { self.value = value }
    var children: [any View] {
        if let v = value as? any View { return [v] }
        return Mirror(reflecting: value).children.compactMap { $0.value as? any View }
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        RNode(.group, children: children.enumerated().map { cx.resolve($1, at: $0) })
    }
}

/// Any view, its type hidden.
@frozen public struct AnyView: View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var storage: AnyViewStorageBase
    var view: any View { storage.view }
    public init<V: View>(_ view: V) { storage = AnyViewStorageBase(view) }
    public init<V: View>(erasing view: V) { storage = AnyViewStorageBase(view) }
    public init?(_fromValue value: Any) {
        guard let v = value as? any View else { return nil }
        storage = AnyViewStorageBase(v)
    }
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
}

/// An AnyView's view, kept in a box as on a Mac.
@usableFromInline class AnyViewStorageBase {
    let view: any View
    init(_ view: any View) { self.view = view }
}

/// Views grouped without laying them out in a stack of their own; as on a
/// Mac a group can hold scenes, commands or toolbar items too.
@frozen public struct Group<Content> {
    public typealias Body = Never
    @usableFromInline var content: Content
}

extension Group: View, _PrimitiveView where Content: View {
    @inlinable public init(@ViewBuilder content: () -> Content) { self.content = content() }
    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.group, children: [cx.resolve(content, at: 0)]) }
}

extension Group: _ViewList where Content: View {
    var _listedViews: [any View] { [content] }
}

/// One of two views, as an if-else in a view builder chooses.
@frozen public struct _ConditionalContent<TrueContent, FalseContent> {
    @frozen public enum Storage {
        case trueContent(TrueContent)
        case falseContent(FalseContent)
    }
    public let storage: Storage
    // (Declared so that no memberwise init is made: a Mac's takes views.)
    init(_storage storage: Storage) { self.storage = storage }
}

extension _ConditionalContent where TrueContent: View, FalseContent: View {
    @usableFromInline init(storage: Storage) { self.storage = storage }
}

extension _ConditionalContent: View where TrueContent: View, FalseContent: View {
    public typealias Body = Never
}

extension _ConditionalContent: _PrimitiveView where TrueContent: View, FalseContent: View {
    func _resolve(_ cx: ResolveContext) -> RNode {
        switch storage {
        case .trueContent(let v): return RNode(.group, children: [cx.resolve(v, at: 0)])
        case .falseContent(let v): return RNode(.group, children: [cx.resolve(v, at: 1)])
        }
    }
}

extension Optional: View where Wrapped: View {
    public typealias Body = Never
}

extension Optional: _PrimitiveView where Wrapped: View {
    func _resolve(_ cx: ResolveContext) -> RNode {
        switch self {
        case .some(let v): return RNode(.group, children: [cx.resolve(v, at: 0)])
        case .none: return RNode(.empty)
        }
    }
}

/// Builds a view from the views listed in a closure.
@resultBuilder
public enum ViewBuilder {
    public static func buildBlock() -> EmptyView { EmptyView() }
    public static func buildBlock<C: View>(_ c: C) -> C { c }
    public static func buildBlock<C0: View, C1: View>(_ c0: C0, _ c1: C1) -> TupleView<(C0, C1)> {
        TupleView((c0, c1))
    }
    public static func buildBlock<C0: View, C1: View, C2: View>(_ c0: C0, _ c1: C1, _ c2: C2) -> TupleView<(C0, C1, C2)> {
        TupleView((c0, c1, c2))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3) -> TupleView<(C0, C1, C2, C3)> {
        TupleView((c0, c1, c2, c3))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4) -> TupleView<(C0, C1, C2, C3, C4)> {
        TupleView((c0, c1, c2, c3, c4))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View, C5: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5) -> TupleView<(C0, C1, C2, C3, C4, C5)> {
        TupleView((c0, c1, c2, c3, c4, c5))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6) -> TupleView<(C0, C1, C2, C3, C4, C5, C6)> {
        TupleView((c0, c1, c2, c3, c4, c5, c6))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View, C7: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7) -> TupleView<(C0, C1, C2, C3, C4, C5, C6, C7)> {
        TupleView((c0, c1, c2, c3, c4, c5, c6, c7))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View, C7: View, C8: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8) -> TupleView<(C0, C1, C2, C3, C4, C5, C6, C7, C8)> {
        TupleView((c0, c1, c2, c3, c4, c5, c6, c7, c8))
    }
    public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View, C7: View, C8: View, C9: View>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9) -> TupleView<(C0, C1, C2, C3, C4, C5, C6, C7, C8, C9)> {
        TupleView((c0, c1, c2, c3, c4, c5, c6, c7, c8, c9))
    }
    public static func buildExpression<C: View>(_ c: C) -> C { c }
    public static func buildIf<C: View>(_ c: C?) -> C? { c }
    public static func buildOptional<C: View>(_ c: C?) -> C? { c }
    public static func buildEither<T: View, F: View>(first: T) -> _ConditionalContent<T, F> {
        _ConditionalContent(storage: .trueContent(first))
    }
    public static func buildEither<T: View, F: View>(second: F) -> _ConditionalContent<T, F> {
        _ConditionalContent(storage: .falseContent(second))
    }
    public static func buildLimitedAvailability<C: View>(_ c: C) -> AnyView { AnyView(c) }
}

/// A view for each element of a collection, told apart by an identifier.
/// As on a Mac, its content need not be a view (a table's rows and a
/// toolbar's items are made with it too); it is a view when its content is.
public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content> {
    public var data: Data
    public var content: (Data.Element) -> Content
    let id: (Data.Element) -> ID
    init(_data data: Data, id: @escaping (Data.Element) -> ID, content: @escaping (Data.Element) -> Content) {
        self.data = data
        self.id = id
        self.content = content
    }
}

extension ForEach: View where Content: View {
    public typealias Body = Never
}

extension ForEach: _PrimitiveView where Content: View {
    func _resolve(_ cx: ResolveContext) -> RNode {
        // each element's identifier is its tag where it has none of its own,
        // as a Mac's Picker reads it (freemac 1.282, Maccy's search modes)
        RNode(.group, children: data.map { e in
            let key = AnyHashable(id(e))
            let n = cx.resolve(content(e), key: key)
            if n.implicitTag == nil { n.implicitTag = key }
            return n
        })
    }
}

extension ForEach: _ViewList where Content: View {
    var _listedViews: [any View] { data.map { content($0) } }
    var _listedKeys: [AnyHashable] { data.map { AnyHashable(id($0)) } }
}

extension ForEach where Content: View {
    public init(_ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.init(_data: data, id: { $0[keyPath: id] }, content: content)
    }
}

extension ForEach where ID == Data.Element.ID, Content: View, Data.Element: Identifiable {
    public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.init(data, id: \.id, content: content)
    }
}

extension ForEach where Data == Range<Int>, ID == Int, Content: View {
    public init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
        self.init(data, id: \.self, content: content)
    }
}

extension ForEach {
    /// The elements' views as plain values, for a container of another kind.
    var _elements: [(AnyHashable, Content)] { data.map { (AnyHashable(id($0)), content($0)) } }
}
