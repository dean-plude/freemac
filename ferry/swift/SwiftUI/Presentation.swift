// SPDX-License-Identifier: GPL-3.0-or-later
//
// What views present and the commands they take (freemac 1.280): alerts,
// confirmation dialogs, popovers, context menus, toolbars, search fields,
// submit and copy commands, and text selection, with the names and
// signatures Apple's SwiftUI documentation gives them. Alerts and dialogs
// are shown as AppKit alerts; the rest are taken and, where Ferry has no
// place for them yet, left out of the window.

import AppKit

// ---- text selection

/// Whether a view's text can be selected.
public protocol TextSelectability {
    static var allowsSelection: Bool { get }
}

public struct EnabledTextSelectability: TextSelectability {
    public init() {}
    public static var allowsSelection: Bool { true }
}

public struct DisabledTextSelectability: TextSelectability {
    public init() {}
    public static var allowsSelection: Bool { false }
}

extension TextSelectability where Self == EnabledTextSelectability {
    public static var enabled: EnabledTextSelectability { .init() }
}

extension TextSelectability where Self == DisabledTextSelectability {
    public static var disabled: DisabledTextSelectability { .init() }
}

// ---- submitting

/// Which fields' Return calls onSubmit's action.
public struct SubmitTriggers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static var text: SubmitTriggers { .init(rawValue: 1) }
    public static var search: SubmitTriggers { .init(rawValue: 2) }
}

// ---- context menus

/// A menu shown when a view is clicked with the right button.
public struct ContextMenu<MenuItems: View> {
    let menuItems: MenuItems
    public init(@ViewBuilder menuItems: () -> MenuItems) { self.menuItems = menuItems() }
}

// ---- alerts

/// An alert, the older way: a title, a message and up to two buttons.
public struct Alert {
    /// One of an alert's buttons.
    public struct Button {
        enum Style { case `default`, cancel, destructive }
        let label: Text
        let style: Style
        let action: (() -> Void)?
        public static func `default`(_ label: Text, action: (() -> Void)? = {}) -> Alert.Button {
            Button(label: label, style: .default, action: action)
        }
        public static func cancel(_ label: Text, action: (() -> Void)? = {}) -> Alert.Button {
            Button(label: label, style: .cancel, action: action)
        }
        public static func cancel(_ action: (() -> Void)? = {}) -> Alert.Button {
            Button(label: Text(verbatim: "Cancel"), style: .cancel, action: action)
        }
        public static func destructive(_ label: Text, action: (() -> Void)? = {}) -> Alert.Button {
            Button(label: label, style: .destructive, action: action)
        }
    }
    let title: Text
    let message: Text?
    let buttons: [Button]
    public init(title: Text, message: Text? = nil, dismissButton: Alert.Button? = nil) {
        self.title = title
        self.message = message
        buttons = dismissButton.map { [$0] } ?? []
    }
    public init(title: Text, message: Text? = nil, primaryButton: Alert.Button, secondaryButton: Alert.Button) {
        self.title = title
        self.message = message
        buttons = [primaryButton, secondaryButton]
    }
}

/// Where an alert that is showing is kept, for its place.
final class _AlertShown {
    var alert: NSAlert?
    weak var parent: NSWindow?
}

extension View {
    /// Shows an AppKit alert while isPresented is true; its buttons are
    /// worked out when it is shown.
    func _alertNode(isPresented: Binding<Bool>, key: Int,
                    content: @escaping (ResolveContext) -> (String, String, [(String, () -> Void)])) -> some View {
        _wrap { n, cx in
            let slot = cx.host.slot(cx.path)
            let shown: _AlertShown
            if let s = slot.values[key] as? _AlertShown { shown = s } else { shown = _AlertShown(); slot.values[key] = shown }
            cx.host.visited.insert(cx.path)
            let wanted = isPresented.wrappedValue
            if wanted && shown.alert == nil {
                let (title, text, found) = content(cx)
                let host = cx.host
                cx.host.appearHandlers.append {
                    let alert = NSAlert()
                    alert.messageText = title
                    alert.informativeText = text
                    let all = found.isEmpty ? [("OK", {})] : found
                    for (t, _) in all { alert.addButton(withTitle: t) }
                    shown.alert = alert
                    let done: (NSApplication.ModalResponse) -> Void = { response in
                        let i = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
                        shown.alert = nil
                        isPresented.wrappedValue = false
                        if i >= 0 && i < all.count { all[i].1() }
                    }
                    if let w = host.container?.window {
                        shown.parent = w
                        alert.beginSheetModal(for: w, completionHandler: done)
                    } else {
                        done(alert.runModal())
                    }
                }
            } else if !wanted, let alert = shown.alert {
                shown.alert = nil
                if let w = shown.parent, let sheet = alert.window as NSWindow? { w.endSheet(sheet) }
            }
            return n
        }
    }

    public func alert(isPresented: Binding<Bool>, content: () -> Alert) -> some View {
        let a = content()
        return _alertNode(isPresented: isPresented, key: -11) { _ in
            (a.title.string, a.message?.string ?? "",
             a.buttons.map { b in (b.label.string, { b.action?() }) })
        }
    }

    public func alert<A: View, M: View, T>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                           presenting data: T?,
                                           @ViewBuilder actions: (T) -> A,
                                           @ViewBuilder message: (T) -> M) -> some View {
        let title = titleKey.resolved(table: nil, bundle: Bundle.main)
        let actionsView = data.map { AnyView(actions($0)) }
        let messageView = data.map { AnyView(message($0)) }
        return _alertNode(isPresented: isPresented, key: -12) { cx in
            let found = actionsView.map { _alertButtons(in: cx.child("actions").resolve($0)) } ?? []
            let text = messageView.flatMap { cx.child("message").resolve($0).firstText } ?? ""
            return (title, text, found)
        }
    }

    /// A dialog of choices, shown as an alert with a button for each.
    public func confirmationDialog<A: View, M: View>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                                     titleVisibility: Visibility = .automatic,
                                                     @ViewBuilder actions: () -> A,
                                                     @ViewBuilder message: () -> M) -> some View {
        let title = titleKey.resolved(table: nil, bundle: Bundle.main)
        let actionsView = actions(), messageView = message()
        return _alertNode(isPresented: isPresented, key: -13) { cx in
            (title, cx.child("message").resolve(messageView).firstText ?? "",
             _alertButtons(in: cx.child("actions").resolve(actionsView)))
        }
    }
    public func confirmationDialog<A: View>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                            titleVisibility: Visibility = .automatic,
                                            @ViewBuilder actions: () -> A) -> some View {
        confirmationDialog(titleKey, isPresented: isPresented, titleVisibility: titleVisibility,
                           actions: actions, message: { EmptyView() })
    }

    /// The same, titled with a string (freemac 1.398, SwiftBar).
    public func confirmationDialog<S, A, M>(_ title: S, isPresented: Binding<Bool>,
                                            titleVisibility: Visibility = .automatic,
                                            @ViewBuilder actions: () -> A,
                                            @ViewBuilder message: () -> M) -> some View
        where S: StringProtocol, A: View, M: View {
        confirmationDialog(LocalizedStringKey(String(title)), isPresented: isPresented, titleVisibility: titleVisibility,
                           actions: actions, message: message)
    }
    public func confirmationDialog<S, A>(_ title: S, isPresented: Binding<Bool>,
                                         titleVisibility: Visibility = .automatic,
                                         @ViewBuilder actions: () -> A) -> some View
        where S: StringProtocol, A: View {
        confirmationDialog(LocalizedStringKey(String(title)), isPresented: isPresented, titleVisibility: titleVisibility,
                           actions: actions, message: { EmptyView() })
    }

    // ---- menus, popovers, toolbars, search

    public func contextMenu<MenuItems: View>(@ViewBuilder menuItems: () -> MenuItems) -> some View {
        _wrap { n, _ in n }
    }
    public func contextMenu<MenuItems: View>(_ contextMenu: ContextMenu<MenuItems>?) -> some View {
        _wrap { n, _ in n }
    }
    public func contextMenu<I: Hashable, M: View>(forSelectionType itemType: I.Type = I.self,
                                                  @ViewBuilder menu: @escaping (Set<I>) -> M,
                                                  primaryAction: ((Set<I>) -> Void)? = nil) -> some View {
        _wrap { n, _ in n }
    }

    public func popover<Content: View>(isPresented: Binding<Bool>,
                                       attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                       arrowEdge: Edge = .top,
                                       @ViewBuilder content: @escaping () -> Content) -> some View {
        _wrap { n, _ in n }
    }

    // A toolbar's items, shown in rows of their own (Toolbars.swift).
    public func toolbar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        _ToolbarFrame(content: self, entries: [_ToolbarEntry(placement: 0, view: AnyView(content()))])
    }
    public func toolbar<Content: ToolbarContent>(@ToolbarContentBuilder content: () -> Content) -> some View {
        var entries: [_ToolbarEntry] = []
        _toolbarEntries(content(), &entries)
        return _ToolbarFrame(content: self, entries: entries)
    }
    public func toolbar<Content: CustomizableToolbarContent>(id: String,
                                                              @ToolbarContentBuilder content: () -> Content) -> some View {
        var entries: [_ToolbarEntry] = []
        _toolbarEntries(content(), &entries)
        return _ToolbarFrame(content: self, entries: entries)
    }
    /// Whether a bar shows its background; Ferry's windows draw their own.
    public func toolbarBackground(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { _wrap { n, _ in n } }

    /// A search field over the view, typing into text.
    public func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic,
                           prompt: LocalizedStringKey) -> some View {
        let p = prompt.resolved(table: nil, bundle: Bundle.main)
        return VStack(alignment: .leading, spacing: 6) {
            TextField(p, text: text).padding(.horizontal, 8)
            self
        }
    }
    @_disfavoredOverload
    public func searchable<S: StringProtocol>(text: Binding<String>, placement: SearchFieldPlacement = .automatic,
                                              prompt: S) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(String(prompt), text: text).padding(.horizontal, 8)
            self
        }
    }

    public func onSubmit(of triggers: SubmitTriggers = .text, _ action: @escaping () -> Void) -> some View {
        _wrap { n, _ in n }
    }
    public func onCopyCommand(perform payloadAction: (() -> [NSItemProvider])?) -> some View {
        _wrap { n, _ in n }
    }
    public func onDeleteCommand(perform action: (() -> Void)?) -> some View {
        _wrap { n, _ in n }
    }
    public func textSelection<S: TextSelectability>(_ selectability: S) -> some View {
        _wrap { n, _ in n }
    }
    public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                   pressing: ((Bool) -> Void)? = nil,
                                   perform action: @escaping () -> Void) -> some View {
        onLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance,
                           perform: action, onPressingChanged: pressing)
    }
}

/// The buttons among an alert's actions.
func _alertButtons(in n: RNode) -> [(String, () -> Void)] {
    if case .button(let title, let action) = n.kind { return [(title, action)] }
    if case .clickArea(let title, let action) = n.kind { return [(title, action)] }
    return n.children.flatMap { _alertButtons(in: $0) }
}

// ---- anchors and popovers

/// A value worked out in a view's own coordinates.
/// As on a Mac, an anchor and its source are each one reference: apps keep
/// them in their own values, laid out so (freemac 1.305, Loop). An anchor
/// knows where its view was placed, so a reader turns it into a rectangle
/// or a point in its own coordinates (1.434).
@frozen public struct Anchor<Value> {
    @usableFromInline let box: _AnchorBox
    init(_box: _AnchorBox) { box = _box }
    /// Where an anchor's value comes from.
    @frozen public struct Source {
        @usableFromInline let box: _AnchorBox
        init(_name: String) { box = _AnchorBox(_name) }
        init(_box: _AnchorBox) { box = _box }
        var _name: String { box.name }
    }
}

extension Anchor: Equatable where Value: Equatable {
    public static func == (a: Anchor, b: Anchor) -> Bool {
        a.box === b.box || (a.box._value(from: .zero) as? Value) == (b.box._value(from: .zero) as? Value)
    }
}

/// Where a view an anchor is made from was placed, in its window; and
/// whether anything has read it, so a move runs the bodies again (1.434).
final class _AnchorFrame {
    var rect = CGRect.zero
    var read = false
}

/// What an anchor holds: what it was made from, and, once made from a
/// view, where that view is.
@usableFromInline final class _AnchorBox: @unchecked Sendable {
    let name: String
    var rect = CGRect.zero
    var point = CGPoint.zero
    var unit = UnitPoint.center
    var frame: _AnchorFrame?
    init(_ name: String) { self.name = name }
    /// The same source, made from a view placed where frame says.
    func made(at frame: _AnchorFrame) -> _AnchorBox {
        let b = _AnchorBox(name)
        b.rect = rect; b.point = point; b.unit = unit; b.frame = frame
        return b
    }
    /// The anchor's rectangle or point, measured from a point of the window.
    func _value(from base: CGPoint) -> Any {
        frame?.read = true
        let f = frame?.rect ?? .zero
        let x = f.minX - base.x, y = f.minY - base.y
        switch name {
        case "rect": return rect.offsetBy(dx: x, dy: y)
        case "point": return CGPoint(x: x + point.x, y: y + point.y)
        case "unitPoint": return CGPoint(x: x + unit.x * f.width, y: y + unit.y * f.height)
        default: return CGRect(x: x, y: y, width: f.width, height: f.height)
        }
    }
}

extension Anchor.Source where Value == CGRect {
    public static var bounds: Anchor<CGRect>.Source { .init(_name: "bounds") }
    public static func rect(_ r: CGRect) -> Anchor<CGRect>.Source {
        let b = _AnchorBox("rect"); b.rect = r
        return .init(_box: b)
    }
}

extension Anchor.Source where Value == CGPoint {
    public static func point(_ p: CGPoint) -> Anchor<CGPoint>.Source {
        let b = _AnchorBox("point"); b.point = p
        return .init(_box: b)
    }
    public static func unitPoint(_ p: UnitPoint) -> Anchor<CGPoint>.Source {
        let b = _AnchorBox("unitPoint"); b.unit = p
        return .init(_box: b)
    }
    public static var center: Anchor<CGPoint>.Source { unitPoint(.center) }
    public static var top: Anchor<CGPoint>.Source { unitPoint(.top) }
    public static var bottom: Anchor<CGPoint>.Source { unitPoint(.bottom) }
    public static var leading: Anchor<CGPoint>.Source { unitPoint(.leading) }
    public static var trailing: Anchor<CGPoint>.Source { unitPoint(.trailing) }
    public static var topLeading: Anchor<CGPoint>.Source { unitPoint(.topLeading) }
    public static var topTrailing: Anchor<CGPoint>.Source { unitPoint(.topTrailing) }
    public static var bottomLeading: Anchor<CGPoint>.Source { unitPoint(.bottomLeading) }
    public static var bottomTrailing: Anchor<CGPoint>.Source { unitPoint(.bottomTrailing) }
}

/// What a popover points at.
public enum PopoverAttachmentAnchor {
    case rect(Anchor<CGRect>.Source)
    case point(UnitPoint)
}

// ---- search

/// Where a search field goes.
public struct SearchFieldPlacement: Sendable {
    let _raw: Int
    public static var automatic: SearchFieldPlacement { .init(_raw: 0) }
    public static var toolbar: SearchFieldPlacement { .init(_raw: 1) }
    public static var sidebar: SearchFieldPlacement { .init(_raw: 2) }
}

// ---- toolbars

/// What goes in a window's toolbar.
public protocol ToolbarContent {
    associatedtype Body: ToolbarContent
    @ToolbarContentBuilder var body: Body { get }
    // How a Mac's SwiftUI builds toolbar items into its graph (freemac
    // 1.304, Pearcleaner); Ferry never calls them, defaults below
    static func _makeToolbar(content: _GraphValue<Self>, inputs: _ToolbarInputs) -> _ToolbarOutputs
    static func _makeContent(content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList)
}

public struct _ToolbarInputs { init() {} }
public struct _ToolbarOutputs { init() {} }
public struct _ToolbarItemList { init() {} }

extension ToolbarContent {
    public static func _makeToolbar(content: _GraphValue<Self>, inputs: _ToolbarInputs) -> _ToolbarOutputs { _ToolbarOutputs() }
    public static func _makeContent(content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList) {}
}

/// Toolbar items the person can add, take away and move (freemac 1.304);
/// Ferry shows them all where the app puts them.
public protocol CustomizableToolbarContent: ToolbarContent where Body: CustomizableToolbarContent {}

extension Never: CustomizableToolbarContent {}

extension ToolbarContent where Body == Never {
    public var body: Never { fatalError("\(Self.self) is a toolbar item Ferry places itself") }
}

extension Never: ToolbarContent {}

extension Optional: ToolbarContent where Wrapped: ToolbarContent {
    public typealias Body = Never
}

/// Where in a toolbar an item goes.
public struct ToolbarItemPlacement {
    let _raw: Int
    public static var automatic: ToolbarItemPlacement { .init(_raw: 0) }
    public static var principal: ToolbarItemPlacement { .init(_raw: 1) }
    public static var navigation: ToolbarItemPlacement { .init(_raw: 2) }
    public static var primaryAction: ToolbarItemPlacement { .init(_raw: 3) }
    public static var confirmationAction: ToolbarItemPlacement { .init(_raw: 4) }
    public static var cancellationAction: ToolbarItemPlacement { .init(_raw: 5) }
    public static var destructiveAction: ToolbarItemPlacement { .init(_raw: 6) }
    public static var status: ToolbarItemPlacement { .init(_raw: 7) }
}

/// One item of a toolbar.
public struct ToolbarItem<ID, Content: View>: ToolbarContent {
    public typealias Body = Never
    let placement: ToolbarItemPlacement
    let content: Content
}

extension ToolbarItem where ID == () {
    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }
}

extension ToolbarItem where ID == String {
    /// An item with an id, which a Mac keeps the person's toolbar
    /// choices by (freemac 1.304).
    public init(id: String, placement: ToolbarItemPlacement = .automatic, showsByDefault: Bool = true,
                @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }
}

extension ToolbarItem: CustomizableToolbarContent where ID == String {}

/// Several views put in a toolbar together.
public struct ToolbarItemGroup<Content: View>: ToolbarContent {
    public typealias Body = Never
    let placement: ToolbarItemPlacement
    let content: Content
    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }
}

/// A bar a toolbar modifier can apply to.
public struct ToolbarPlacement {
    let _raw: Int
    public static var automatic: ToolbarPlacement { .init(_raw: 0) }
    public static var windowToolbar: ToolbarPlacement { .init(_raw: 1) }
}

extension _ConditionalContent: ToolbarContent where TrueContent: ToolbarContent, FalseContent: ToolbarContent {
    public typealias Body = Never
}

extension _ConditionalContent: CustomizableToolbarContent
    where TrueContent: CustomizableToolbarContent, FalseContent: CustomizableToolbarContent {}

/// Toolbar items behind an availability check.
public struct LimitedAvailabilityToolbarContent: ToolbarContent {
    public typealias Body = Never
    let _content: Any
    public init<Content: ToolbarContent>(erasing content: Content) { _content = content }
}

/// Several toolbar items.
public struct TupleToolbarContent<T>: ToolbarContent {
    public typealias Body = Never
    let value: T
    public init(_ value: T) { self.value = value }
    init(value: T) { self.value = value }
}

extension TupleToolbarContent: CustomizableToolbarContent {}

/// Builds a toolbar's items from the lines of a closure.
@resultBuilder public struct ToolbarContentBuilder {
    public static func buildBlock<Content: ToolbarContent>(_ content: Content) -> some ToolbarContent { content }
    public static func buildBlock<C0: ToolbarContent, C1: ToolbarContent>(_ c0: C0, _ c1: C1) -> some ToolbarContent {
        TupleToolbarContent(value: (c0, c1))
    }
    public static func buildBlock<C0: ToolbarContent, C1: ToolbarContent, C2: ToolbarContent>(_ c0: C0, _ c1: C1, _ c2: C2) -> some ToolbarContent {
        TupleToolbarContent(value: (c0, c1, c2))
    }
    public static func buildIf<Content: ToolbarContent>(_ content: Content?) -> Content? { content }
    public static func buildBlock<Content: CustomizableToolbarContent>(_ content: Content) -> some CustomizableToolbarContent { content }
    public static func buildBlock<C0: CustomizableToolbarContent, C1: CustomizableToolbarContent>(_ c0: C0, _ c1: C1)
        -> some CustomizableToolbarContent { TupleToolbarContent(value: (c0, c1)) }
    public static func buildEither<T: ToolbarContent, F: ToolbarContent>(first: T) -> _ConditionalContent<T, F> {
        _ConditionalContent(_storage: .trueContent(first))
    }
    public static func buildEither<T: ToolbarContent, F: ToolbarContent>(second: F) -> _ConditionalContent<T, F> {
        _ConditionalContent(_storage: .falseContent(second))
    }
    public static func buildLimitedAvailability<Content: ToolbarContent>(_ content: Content) -> LimitedAvailabilityToolbarContent {
        LimitedAvailabilityToolbarContent(erasing: content)
    }
}
