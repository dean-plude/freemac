// SPDX-License-Identifier: GPL-3.0-or-later
//
// Navigation (freemac 1.280, Ferry 0.103.0): split views with a sidebar,
// stacks that views are pushed onto, links that push them, and groups
// that show and hide their content, with the generic shapes Apple's
// SwiftUI documentation gives them on macOS 13. Ferry lays a split view
// out as its columns side by side; a link with a destination shows it in
// the split view's detail column, or on the stack it is in, with a Back
// button. Written for Ferry.

import AppKit

// ---- where a link's destination goes ---------------------------------------------------

/// What a link inside a stack or a split view shows its destination with.
struct _NavigationPushKey: EnvironmentKey {
    static let defaultValue: ((AnyView) -> Void)? = nil
}

/// The views pushed onto a stack, or shown in a split view's detail
/// column, kept from one pass to the next.
final class _NavigationBox {
    var pushed: [AnyView] = []
}

extension Slot {
    func navigation(_ key: Int) -> _NavigationBox {
        if let b = values[key] as? _NavigationBox { return b }
        let b = _NavigationBox()
        values[key] = b
        return b
    }
}

// ---- split views -----------------------------------------------------------------------

/// Which of a split view's columns show.
public struct NavigationSplitViewVisibility: Equatable, Hashable, Codable, Sendable {
    let _raw: Int
    public static var automatic: Self { .init(_raw: 0) }
    public static var all: Self { .init(_raw: 1) }
    public static var doubleColumn: Self { .init(_raw: 2) }
    public static var detailOnly: Self { .init(_raw: 3) }
}

/// A sidebar, an optional middle column and a detail column, side by side.
public struct NavigationSplitView<Sidebar: View, Content: View, Detail: View>: View, _PrimitiveView {
    public typealias Body = Never
    let sidebar: Sidebar
    let content: Content
    let detail: Detail
    let visibility: Binding<NavigationSplitViewVisibility>?

    public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content,
                @ViewBuilder detail: () -> Detail) {
        self.sidebar = sidebar()
        self.content = content()
        self.detail = detail()
        self.visibility = nil
    }
    public init(columnVisibility: Binding<NavigationSplitViewVisibility>, @ViewBuilder sidebar: () -> Sidebar,
                @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
        self.sidebar = sidebar()
        self.content = content()
        self.detail = detail()
        self.visibility = columnVisibility
    }

    public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) where Content == EmptyView {
        self.init(sidebar: sidebar, content: { EmptyView() }, detail: detail)
    }
    public init(columnVisibility: Binding<NavigationSplitViewVisibility>, @ViewBuilder sidebar: () -> Sidebar,
                @ViewBuilder detail: () -> Detail) where Content == EmptyView {
        self.init(columnVisibility: columnVisibility, sidebar: sidebar, content: { EmptyView() }, detail: detail)
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let box = cx.host.slot(cx.path).navigation(-8)
        cx.host.visited.insert(cx.path)
        let host = cx.host
        let inner = cx.child("columns")
        inner.environment[_NavigationPushKey.self] = { view in
            box.pushed = [view]
            host.invalidate()
        }
        let shown = visibility?.wrappedValue ?? .automatic
        var columns: [RNode] = []
        // the side columns start at their top left; the detail column puts
        // what doesn't fill it in its middle, as a Mac's does (freemac 1.286)
        func column(_ n: RNode, width: CGFloat?) -> RNode {
            RNode(.frame(width: width, height: nil, minWidth: nil, maxWidth: width == nil ? .infinity : nil,
                         minHeight: nil, maxHeight: .infinity, alignment: width == nil ? .center : .topLeading), children: [n])
        }
        if shown != .detailOnly {
            columns.append(column(inner.resolve(sidebar, at: 0), width: 220))
            columns.append(RNode(.divider))
            if !(content is EmptyView) && shown != .doubleColumn {
                columns.append(column(inner.resolve(content, at: 1), width: 260))
                columns.append(RNode(.divider))
            }
        }
        let detailNode = box.pushed.last.map { inner.resolve($0, at: 3) } ?? inner.resolve(detail, at: 2)
        columns.append(column(detailNode, width: nil))
        return RNode(.stack(.horizontal, 0, alignment: -1), children: columns)
    }
}

// ---- stacks ----------------------------------------------------------------------------

/// A list of values a stack has pushed, of any types.
public struct NavigationPath: Equatable {
    var _elements: [AnyHashable] = []
    public init() {}
    public init<S: Sequence>(_ elements: S) where S.Element: Hashable { _elements = elements.map { AnyHashable($0) } }
    public var count: Int { _elements.count }
    public var isEmpty: Bool { _elements.isEmpty }
    public mutating func append<V: Hashable>(_ value: V) { _elements.append(AnyHashable(value)) }
    public mutating func removeLast(_ k: Int = 1) { _elements.removeLast(Swift.min(k, _elements.count)) }
}

/// A root view, and the views pushed over it, the top one shown.
public struct NavigationStack<Data, Root: View>: View, _PrimitiveView {
    public typealias Body = Never
    let root: Root
    let path: Binding<Data>?

    public init(@ViewBuilder root: () -> Root) where Data == NavigationPath {
        self.root = root()
        self.path = nil
    }
    public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) where Data == NavigationPath {
        self.root = root()
        self.path = path
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let box = cx.host.slot(cx.path).navigation(-9)
        cx.host.visited.insert(cx.path)
        let host = cx.host
        let inner = cx.child("stack")
        inner.environment[_NavigationPushKey.self] = { view in
            box.pushed.append(view)
            host.invalidate()
        }
        guard let top = box.pushed.last else { return inner.resolve(root, at: 0) }
        let back = RNode(.button("Back", {
            if !box.pushed.isEmpty { box.pushed.removeLast() }
            host.invalidate()
        }))
        back.path = cx.path + "/back"
        return RNode(.stack(.vertical, 8, alignment: -1), children: [
            back, inner.resolve(top, at: box.pushed.count),
        ])
    }
}

extension NavigationStack where Data: MutableCollection, Data: RandomAccessCollection, Data: RangeReplaceableCollection,
                                Data.Element: Hashable {
    public init(path: Binding<Data>, @ViewBuilder root: () -> Root) {
        self.root = root()
        self.path = path
    }
}

// ---- links -----------------------------------------------------------------------------

/// A label that, clicked, shows its destination in the stack or split
/// view it is in.
public struct NavigationLink<Label: View, Destination: View>: View, _PrimitiveView {
    public typealias Body = Never
    let label: Label
    let destination: Destination?
    var value: AnyHashable? = nil

    public init(destination: Destination, @ViewBuilder label: () -> Label) {
        self.label = label()
        self.destination = destination
    }
    public init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
        self.label = label()
        self.destination = destination()
    }
    init(_label label: Label, destination: Destination?) {
        self.label = label
        self.destination = destination
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = cx.resolve(label, at: 0)
        // a link to a value is a row of the list it is in, tagged with
        // the value, so a click on it makes it the list's selection, as
        // CodeEdit's settings sidebar picks its pages (freemac 1.412)
        if let value, n.tag == nil { n.tag = value }
        guard let destination, let push = cx.environment[_NavigationPushKey.self] else { return n }
        let shown = AnyView(destination)
        let area = RNode(.clickArea(n.allText, { push(shown) }))
        area.path = cx.path + "/link"
        area.enabled = cx.environment.isEnabled
        return RNode(.layered(primary: 0, alignment: .center), children: [n, area])
    }
}

extension NavigationLink where Label == Text {
    public init(_ titleKey: LocalizedStringKey, destination: Destination) {
        self.init(_label: Text(titleKey), destination: destination)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, destination: Destination) {
        self.init(_label: Text(title), destination: destination)
    }
}

extension NavigationLink where Destination == Never {
    /// A link to a value: a list's selection or a navigationDestination
    /// shows it. Ferry shows the label, a row the list it is in can choose.
    public init<P: Hashable>(value: P?, @ViewBuilder label: () -> Label) {
        self.init(_label: label(), destination: nil)
        self.value = value.map { AnyHashable($0) }
    }
    public init<P: Hashable>(_ titleKey: LocalizedStringKey, value: P?) where Label == Text {
        self.init(_label: Text(titleKey), destination: nil)
        self.value = value.map { AnyHashable($0) }
    }
}

// ---- disclosure groups -----------------------------------------------------------------

/// A label with a triangle beside it that shows and hides the content.
public struct DisclosureGroup<Label: View, Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let label: Label
    let content: () -> Content
    let isExpanded: Binding<Bool>?

    public init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {
        self.label = label()
        self.content = content
        self.isExpanded = nil
    }
    public init(isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {
        self.label = label()
        self.content = content
        self.isExpanded = isExpanded
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let own = cx.host.slot(cx.path).expanded()
        cx.host.visited.insert(cx.path)
        let host = cx.host
        let open = isExpanded?.wrappedValue ?? own.value
        let binding = isExpanded
        let toggle = {
            if let binding { binding.wrappedValue.toggle() } else { own.value.toggle(); host.invalidate() }
        }
        if let style = cx.environment[_DisclosureGroupStyleKey.self] {
            // an app's own style shows the group (freemac 1.288)
            let open = binding ?? Binding(get: { own.value }, set: { own.value = $0; host.invalidate() })
            return cx.resolve(_makeDisclosureGroup(style, AnyView(label), AnyView(content()), open), at: 2)
        }
        let labelNode = cx.resolve(label, at: 0)
        let row = RNode(.stack(.horizontal, 4, alignment: 0), children: [
            RNode(.text(open ? "\u{25BE}" : "\u{25B8}")), labelNode,
        ])
        let area = RNode(.clickArea(labelNode.allText, toggle))
        area.path = cx.path + "/disclose"
        let header = RNode(.layered(primary: 0, alignment: .leading), children: [row, area])
        guard open else { return header }
        let body = RNode(.padding(NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)),
                         children: [cx.resolve(content(), at: 1)])
        return RNode(.stack(.vertical, 4, alignment: -1), children: [header, body])
    }
}

extension DisclosureGroup where Label == Text {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.init(content: content, label: { Text(titleKey) })
    }
    public init(_ titleKey: LocalizedStringKey, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self.init(isExpanded: isExpanded, content: content, label: { Text(titleKey) })
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ label: S, @ViewBuilder content: @escaping () -> Content) {
        self.init(content: content, label: { Text(label) })
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ label: S, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self.init(isExpanded: isExpanded, content: content, label: { Text(label) })
    }
}

/// Whether a disclosure group with no binding of its own is open.
final class _ExpandedBox { var value = false }

extension Slot {
    func expanded() -> _ExpandedBox {
        if let b = values[-10] as? _ExpandedBox { return b }
        let b = _ExpandedBox()
        values[-10] = b
        return b
    }
}

// ---- titles ----------------------------------------------------------------------------

extension View {
    public func navigationTitle(_ title: Text) -> some View {
        let s = title.string
        return _wrap { n, cx in cx.host.title = s; return n }
    }
    public func navigationTitle(_ titleKey: LocalizedStringKey) -> some View {
        navigationTitle(Text(titleKey))
    }
    @_disfavoredOverload
    public func navigationTitle<S: StringProtocol>(_ title: S) -> some View {
        navigationTitle(Text(title))
    }
    /// A subtitle under the window's title; Ferry's windows show only the title.
    public func navigationSubtitle(_ subtitle: Text) -> some View { _wrap { n, _ in n } }
    public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { navigationSubtitle(Text(subtitleKey)) }
    @_disfavoredOverload
    public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { navigationSubtitle(Text(subtitle)) }
}
