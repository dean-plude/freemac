// SPDX-License-Identifier: GPL-3.0-or-later
//
// Tabs as macOS 15 declares them (freemac 1.288, CotEditor's settings):
// TabView { Tab("General") { ... } Tab("Window") { ... } }. Each Tab is
// TabContent; the TabContentBuilder an app inlines asks every tab for its
// _identifiedView (the tab's view with its tabItem and tag) and keeps them
// in a _TupleTabContent, which TabView shows as its views were always
// shown, one at a time under a row of tabs. Written for Ferry from Apple's
// public documentation of these names.
import AppKit
import Foundation

/// What a TabView's tabs are made of: one Tab, or several.
public protocol TabContent<TabValue> {
    associatedtype TabValue: Hashable
    associatedtype _IdentifiedView: View
    /// The tab as a view: what it shows, named by its tabItem.
    var _identifiedView: _IdentifiedView { get }
}

/// One tab: what it shows, and what its tab says.
public struct Tab<Value, Content, Label> {
    let _value: Value?
    let _content: Content
    let _label: Label
}

extension Tab: TabContent where Value: Hashable, Content: View, Label: View {
    public typealias TabValue = Value
    public var _identifiedView: some View {
        let label = _label
        return _content.tabItem { label }.tag(_value.map(AnyHashable.init))
    }
}

extension Tab where Value == Never, Content: View, Label: View {
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        _value = nil
        _content = content()
        _label = label()
    }
}

extension Tab where Value == Never, Content: View, Label == Text {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        _value = nil
        _content = content()
        _label = Text(titleKey)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        _value = nil
        _content = content()
        _label = Text(title)
    }
}

extension Tab where Value == Never, Content: View, Label == SwiftUI.Label<Text, Image> {
    public init(_ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content) {
        _value = nil
        _content = content()
        _label = SwiftUI.Label(titleKey, systemImage: systemImage)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage: String, @ViewBuilder content: () -> Content) {
        _value = nil
        _content = content()
        _label = SwiftUI.Label(title, systemImage: systemImage)
    }
}

extension Tab where Value: Hashable, Content: View, Label == Text {
    public init(_ titleKey: LocalizedStringKey, value: Value, @ViewBuilder content: () -> Content) {
        _value = value
        _content = content()
        _label = Text(titleKey)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, value: Value, @ViewBuilder content: () -> Content) {
        _value = value
        _content = content()
        _label = Text(title)
    }
}

/// Several tabs: the tuple of their views, as the builder an app inlines
/// makes it.
@frozen public struct _TupleTabContent<TabValue: Hashable, T>: TabContent {
    public var value: T
    @inlinable public init(_ value: T) { self.value = value }
    public var _identifiedView: TupleView<T> { TupleView(value) }
}

@resultBuilder public struct TabContentBuilder<TabValue: Hashable> {
    /// The tabs a TabView was given, shown as a view.
    public struct Content<C: TabContent>: View, _PrimitiveView {
        public typealias Body = Never
        let content: C
        init(_ content: C) { self.content = content }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(content._identifiedView, at: 0) }
    }

    @_alwaysEmitIntoClient public static func buildExpression<C: TabContent>(_ content: C) -> C where C.TabValue == TabValue { content }
    @_alwaysEmitIntoClient public static func buildBlock<C: TabContent>(_ content: C) -> C where C.TabValue == TabValue { content }
    @_alwaysEmitIntoClient public static func buildBlock<C0: TabContent, C1: TabContent>(_ c0: C0, _ c1: C1)
        -> _TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView)> {
        _TupleTabContent((c0._identifiedView, c1._identifiedView))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2)
        -> _TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView, C2._IdentifiedView)> {
        _TupleTabContent((c0._identifiedView, c1._identifiedView, c2._identifiedView))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent>(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3)
        -> _TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView, C2._IdentifiedView, C3._IdentifiedView)> {
        _TupleTabContent((c0._identifiedView, c1._identifiedView, c2._identifiedView, c3._identifiedView))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent>(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4)
        -> _TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView, C2._IdentifiedView, C3._IdentifiedView, C4._IdentifiedView)> {
        _TupleTabContent((c0._identifiedView, c1._identifiedView, c2._identifiedView, c3._identifiedView, c4._identifiedView))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent, C5: TabContent>(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5)
        -> _TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView, C2._IdentifiedView, C3._IdentifiedView, C4._IdentifiedView, C5._IdentifiedView)> {
        _TupleTabContent((c0._identifiedView, c1._identifiedView, c2._identifiedView, c3._identifiedView, c4._identifiedView, c5._identifiedView))
    }
}

/// How a TabView shows its tabs.
public protocol TabViewStyle {}
public struct AutomaticTabViewStyle: TabViewStyle { public init() {} }
extension TabViewStyle where Self == AutomaticTabViewStyle { public static var automatic: AutomaticTabViewStyle { .init() } }
/// Tabs in a bar over the content, as settings windows show them.
public struct TabBarOnlyTabViewStyle: TabViewStyle { public init() {} }
extension TabViewStyle where Self == TabBarOnlyTabViewStyle { public static var tabBarOnly: TabBarOnlyTabViewStyle { .init() } }
public struct GroupedTabViewStyle: TabViewStyle { public init() {} }
extension TabViewStyle where Self == GroupedTabViewStyle { public static var grouped: GroupedTabViewStyle { .init() } }
public struct SidebarAdaptableTabViewStyle: TabViewStyle { public init() {} }
extension TabViewStyle where Self == SidebarAdaptableTabViewStyle { public static var sidebarAdaptable: SidebarAdaptableTabViewStyle { .init() } }

/// A picker shown as a row of tabs.
public struct TabsPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == TabsPickerStyle { public static var tabs: TabsPickerStyle { .init() } }

extension View {
    public func tabViewStyle<S: TabViewStyle>(_ style: S) -> some View { _wrap { n, _ in n } }
}
