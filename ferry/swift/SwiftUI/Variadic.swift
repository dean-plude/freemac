// SPDX-License-Identifier: GPL-3.0-or-later
//
// Stacks, and the views an app makes out of a list of views of its own
// (freemac 1.279). A Mac's SwiftUI makes a stack as a root (how its views
// are laid out: a _VStackLayout, say) and the views it holds, together a
// _VariadicView.Tree; an app built for a Mac makes them itself, as its stack
// is made inline, so Ferry's stacks hold the same two parts in the same
// order. An app can write a root of its own, whose body is given the
// tree's views one by one. The names and shapes are from OpenSwiftUI, an
// MIT-licensed open source SwiftUI written from the public interface.

import AppKit

public enum _VariadicView {
    public typealias Root = _VariadicView_Root
    public typealias ViewRoot = _VariadicView_ViewRoot
    public typealias Children = _VariadicView_Children
    public typealias UnaryViewRoot = _VariadicView_UnaryViewRoot
    public typealias MultiViewRoot = _VariadicView_MultiViewRoot

    /// A root and the views it lays out.
    @frozen public struct Tree<Root: _VariadicView_Root, Content> {
        public var root: Root
        public var content: Content
        @inlinable init(root: Root, content: Content) {
            self.root = root
            self.content = content
        }
        @inlinable public init(_ root: Root, @ViewBuilder content: () -> Content) {
            self.root = root
            self.content = content()
        }
    }
}

public protocol _VariadicView_Root {
    static var _viewListOptions: Int { get }
}

extension _VariadicView_Root {
    public static var _viewListOptions: Int { 0 }
    public static func _viewListCount(inputs: _ViewListCountInputs, body: (_ViewListCountInputs) -> Int?) -> Int? { nil }
}

public protocol _VariadicView_ViewRoot: _VariadicView_Root {
    static func _makeView(root: _GraphValue<Self>, inputs: _ViewInputs,
                          body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs
    static func _makeViewList(root: _GraphValue<Self>, inputs: _ViewListInputs,
                              body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs
    static func _viewListCount(inputs: _ViewListCountInputs, body: (_ViewListCountInputs) -> Int?) -> Int?
    associatedtype Body: View
    @ViewBuilder func body(children: _VariadicView.Children) -> Body
}

extension _VariadicView_ViewRoot {
    public static func _makeView(root: _GraphValue<Self>, inputs: _ViewInputs,
                                 body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(root: _GraphValue<Self>, inputs: _ViewListInputs,
                                     body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs { _ViewListOutputs() }
    public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? { nil }
}

extension _VariadicView_ViewRoot where Body == Never {
    public func body(children: _VariadicView.Children) -> Never {
        fatalError("\(Self.self) is laid out by Ferry; it has no body")
    }
}

public protocol _VariadicView_UnaryViewRoot: _VariadicView_ViewRoot {}
extension _VariadicView_UnaryViewRoot {
    public static func _makeViewList(root: _GraphValue<Self>, inputs: _ViewListInputs,
                                     body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs { _ViewListOutputs() }
    public static func _viewListCount(inputs: _ViewListCountInputs, body: (_ViewListCountInputs) -> Int?) -> Int? { 1 }
}

public protocol _VariadicView_MultiViewRoot: _VariadicView_ViewRoot {}
extension _VariadicView_MultiViewRoot {
    public static func _makeView(root: _GraphValue<Self>, inputs: _ViewInputs,
                                 body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _viewListCount(inputs: _ViewListCountInputs, body: (_ViewListCountInputs) -> Int?) -> Int? { body(inputs) }
}

/// The views of a tree, one by one, as a root of an app's own is given them.
public struct _VariadicView_Children: View, _PrimitiveView {
    public typealias Body = Never
    let views: [any View]
    /// Each view's place in the tree as the app wrote it (its branch of an if,
    /// its ForEach item), so it keeps its identity when views come and go
    /// before it (freemac 1.399: CodeEdit's terminal sidebar).
    var keys: [AnyHashable]? = nil
    /// Where each view is kept up to date, when the tree is one an app's root
    /// takes apart.
    var sources: [_ElementSource]? = nil
    /// What the views inherit where the tree is, which each keeps when an
    /// app hosts it somewhere else, as CodeEdit's split views do (freemac 1.399).
    var environment: EnvironmentValues? = nil
    func _resolve(_ cx: ResolveContext) -> RNode {
        RNode(.group, children: views.enumerated().map { cx.resolve($1, at: $0) })
    }
}

extension _VariadicView_Children: RandomAccessCollection {
    /// One of the views, with an identity of its own.
    public struct Element: View, Identifiable, _PrimitiveView {
        public typealias Body = Never
        let view: any View
        let index: Int
        var environment: EnvironmentValues? = nil
        var key: AnyHashable? = nil
        var source: _ElementSource? = nil
        /// Its .id(...) when it has one, as Ice's pickers find the chosen
        /// view by (freemac 1.286); otherwise its place.
        public var id: AnyHashable { _explicitID(of: view) ?? key ?? AnyHashable(index) }
        public func id<ID: Hashable>(as _: ID.Type = ID.self) -> ID? { id.base as? ID }
        func _resolve(_ cx: ResolveContext) -> RNode {
            // shown by a host of the app's own: the latest view of its place
            // in the tree, and redrawn when that changes
            var view = self.view, environment = self.environment
            if let source {
                view = source.view
                environment = source.environment ?? environment
                source.shownBy(cx.host)
            }
            guard let inherited = environment else { return cx.resolve(view, at: 0) }
            // What the place it is drawn in sets wins over what it brought.
            let c = cx.child("0")
            var e = inherited
            e.values.merge(cx.environment.values) { _, here in here }
            e.objects.merge(cx.environment.objects) { _, here in here }
            c.environment = e
            return c.resolve(view)
        }
    }
    public var startIndex: Int { 0 }
    public var endIndex: Int { views.count }
    public subscript(index: Int) -> Element {
        Element(view: views[index], index: index, environment: environment,
                key: keys.flatMap { index < $0.count ? $0[index] : nil },
                source: sources.flatMap { index < $0.count ? $0[index] : nil })
    }
}

/// One view of a tree that an app's root takes apart, as the tree's host last
/// worked it out. The root may show it in a host of its own (CodeEdit puts
/// each in a hosting controller of a split view); that host shows the latest
/// view and is redrawn when the tree's host runs its bodies again.
final class _ElementSource {
    var view: any View
    var environment: EnvironmentValues?
    weak var owner: HostCore?
    var hosts: [HostCore.Weak] = []
    init(view: any View, environment: EnvironmentValues?, owner: HostCore) {
        self.view = view
        self.environment = environment
        self.owner = owner
    }
    static func at(_ place: String, in host: HostCore, view: any View, environment: EnvironmentValues) -> _ElementSource {
        if let s = host.elementSources[place] {
            s.view = view
            s.environment = environment
            s.hosts.removeAll { $0.core == nil }
            for h in s.hosts { h.core?.invalidate() }
            return s
        }
        let s = _ElementSource(view: view, environment: environment, owner: host)
        host.elementSources[place] = s
        return s
    }
    func shownBy(_ host: HostCore) {
        if host === owner || hosts.contains(where: { $0.core === host }) { return }
        hosts.append(HostCore.Weak(host))
    }
}

/// A root Ferry lays out itself.
protocol _PrimitiveRoot { func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode }

extension _VariadicView.Tree: View where Root: _VariadicView_ViewRoot, Content: View {
    public typealias Body = Never
}

extension _VariadicView.Tree: _PrimitiveView where Root: _VariadicView_ViewRoot, Content: View {
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let r = root as? _PrimitiveRoot { return r._resolve(cx.resolve(content, at: 0), cx) }
        let keyed = _keyedViews(of: content)
        let keys = keyed.map { AnyHashable($0.key) }
        let sources = zip(keyed, keys).map { item, key in
            _ElementSource.at(cx.path + "#\(key)", in: cx.host, view: item.view, environment: cx.environment)
        }
        let children = _VariadicView_Children(views: keyed.map(\.view), keys: keys, sources: sources,
                                              environment: cx.environment)
        return cx.resolve(_bodyOfRoot(root, children: children), at: 0)
    }
}

/// A root's body, on the main thread, where views are worked out.
func _bodyOfRoot<R: _VariadicView_ViewRoot>(_ root: R, children: _VariadicView_Children) -> any View {
    let body: @MainActor () -> any View = { root.body(children: children) }
    return unsafeBitCast(body, to: (() -> any View).self)()
}

/// The views a list of views is made of, one by one: a tuple's views, a
/// group's and a ForEach's are taken apart, and an if's chosen view.
func _views(of view: any View) -> [any View] {
    if let l = view as? _ViewList, l._isList { return l._listedViews.flatMap { _views(of: $0) } }
    if view is EmptyView { return [] }
    return [view]
}

/// The views a list of views is made of, each with its place in the list:
/// the path of tuple places, if branches and ForEach items that leads to it.
func _keyedViews(of view: any View) -> [(view: any View, key: [AnyHashable])] {
    if let l = view as? _ViewList, l._isList {
        let keys = l._listedKeys
        return l._listedViews.enumerated().flatMap { i, v in
            _keyedViews(of: v).map { ($0.view, [i < keys.count ? keys[i] : AnyHashable(i)] + $0.key) }
        }
    }
    if view is EmptyView { return [] }
    return [(view, [])]
}

/// Views that are a list of views, as a view builder makes them.
protocol _ViewList {
    var _listedViews: [any View] { get }
    var _isList: Bool { get }
    /// Each listed view's place, which stays the same while the list changes.
    var _listedKeys: [AnyHashable] { get }
}
extension _ViewList {
    var _isList: Bool { true }
    var _listedKeys: [AnyHashable] { _listedViews.indices.map { AnyHashable($0) } }
}

/// A style or environment set on a list of views is set on each of them, as
/// a root of an app's own is given them (freemac 1.286): Ice gives its
/// pickers' choices a label style, then picks the chosen one by its .id.
extension _Modified: _ViewList {
    var _isList: Bool { wrap == nil && content is _ViewList }
    var _listedViews: [any View] {
        _views(of: content).map { _Modified<AnyView>(content: AnyView(_fromValue: $0) ?? AnyView(EmptyView()), environment: environment) }
    }
    var _listedKeys: [AnyHashable] { _keyedViews(of: content).map { AnyHashable($0.key) } }
}

/// The identity a view was given with .id(...), under the styles and
/// environment set on it, if it was given one.
func _explicitID(of view: any View) -> AnyHashable? {
    if let e = view as? _ExplicitID { return e._explicitID }
    if let w = view as? _WrapsView { return _explicitID(of: w._wrapped) }
    return nil
}
protocol _WrapsView { var _wrapped: any View { get } }
extension _Modified: _WrapsView { var _wrapped: any View { content } }
extension AnyView: _WrapsView { var _wrapped: any View { view } }
extension TupleView: _ViewList { var _listedViews: [any View] { children } }
extension Optional: _ViewList where Wrapped: View {
    var _listedViews: [any View] { self.map { [$0] } ?? [] }
    var _listedKeys: [AnyHashable] { ["some"] }
}
extension _ConditionalContent: _ViewList where TrueContent: View, FalseContent: View {
    var _listedViews: [any View] {
        switch storage {
        case .trueContent(let v): return [v]
        case .falseContent(let v): return [v]
        }
    }
    var _listedKeys: [AnyHashable] {
        if case .trueContent = storage { return ["true"] }
        return ["false"]
    }
}

// ---- the stacks

/// How a vertical stack lays out its views.
@frozen public struct _VStackLayout: _VariadicView_UnaryViewRoot, _PrimitiveRoot {
    public typealias Body = Never
    public var alignment: HorizontalAlignment
    public var spacing: CGFloat?
    @inlinable public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode {
        let n = RNode(.stack(.vertical, spacing ?? _LayoutEngine.defaultSpacing, alignment: alignment.value), children: [content])
        n.alignKey = alignment.key
        return n
    }
}

/// How a horizontal stack lays out its views.
@frozen public struct _HStackLayout: _VariadicView_UnaryViewRoot, _PrimitiveRoot {
    public typealias Body = Never
    public var alignment: VerticalAlignment
    public var spacing: CGFloat?
    @inlinable public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode {
        let n = RNode(.stack(.horizontal, spacing ?? _LayoutEngine.defaultSpacing, alignment: alignment.value), children: [content])
        n.alignKey = alignment.key
        return n
    }
}

/// How a stack of views on top of one another lays them out.
@frozen public struct _ZStackLayout: _VariadicView_UnaryViewRoot, _PrimitiveRoot {
    public typealias Body = Never
    public var alignment: Alignment
    @inlinable public init(alignment: Alignment = .center) { self.alignment = alignment }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode { RNode(.zstack(alignment), children: [content]) }
}

/// Views one above the other.
@frozen public struct VStack<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    public var _tree: _VariadicView.Tree<_VStackLayout, Content>
    @inlinable public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
                           @ViewBuilder content: () -> Content) {
        _tree = .init(_VStackLayout(alignment: alignment, spacing: spacing)) { content() }
    }
    func _resolve(_ cx: ResolveContext) -> RNode { _tree._resolve(cx) }
}

/// Views side by side.
@frozen public struct HStack<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    public var _tree: _VariadicView.Tree<_HStackLayout, Content>
    @inlinable public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil,
                           @ViewBuilder content: () -> Content) {
        _tree = .init(_HStackLayout(alignment: alignment, spacing: spacing)) { content() }
    }
    func _resolve(_ cx: ResolveContext) -> RNode { _tree._resolve(cx) }
}

/// Views on top of one another.
@frozen public struct ZStack<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    public var _tree: _VariadicView.Tree<_ZStackLayout, Content>
    @inlinable public init(alignment: Alignment = .center, @ViewBuilder content: () -> Content) {
        _tree = .init(_ZStackLayout(alignment: alignment)) { content() }
    }
    func _resolve(_ cx: ResolveContext) -> RNode { _tree._resolve(cx) }
}
