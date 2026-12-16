// SPDX-License-Identifier: GPL-3.0-or-later
//
// View modifiers (freemac 1.227), with the names Apple's SwiftUI
// documentation gives them. A modifier wraps its view: it changes what the
// view inherits (font, color, whether it is enabled), or puts a node around
// the view's node (padding, a frame, a background). The styles Ferry draws
// one way only are taken and have no effect.

import AppKit

/// Wraps a view's node, or what it inherits.
struct _Modified<Content: View>: View, _PrimitiveView {
    typealias Body = Never
    let content: Content
    var environment: ((inout EnvironmentValues) -> Void)? = nil
    var wrap: ((RNode, ResolveContext) -> RNode)? = nil

    func _resolve(_ cx: ResolveContext) -> RNode {
        if let environment { environment(&cx.environment) }
        let inner = cx.resolve(content, at: 0)
        return wrap?(inner, cx) ?? inner
    }
}

extension View {
    func _environment(_ f: @escaping (inout EnvironmentValues) -> Void) -> _Modified<Self> {
        _Modified(content: self, environment: f)
    }
    func _wrap(_ f: @escaping (RNode, ResolveContext) -> RNode) -> _Modified<Self> {
        _Modified(content: self, wrap: f)
    }
}

/// A change made to a view, written as a type of its own.
public protocol ViewModifier {
    associatedtype Body: View
    typealias Content = _ViewModifier_Content<Self>
    @ViewBuilder @MainActor func body(content: Content) -> Body
    // defaults in ABI.swift
    static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                          body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs
    static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                              body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs
    static func _viewListCount(inputs: _ViewListCountInputs, body: (_ViewListCountInputs) -> Int?) -> Int?
}

/// The view a ViewModifier is given to change.
public struct _ViewModifier_Content<Modifier: ViewModifier>: View, _PrimitiveView {
    public typealias Body = Never
    let view: any View
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
}

/// A view with a modifier applied; or, a Mac's SwiftUI has it, one
/// modifier after another, which is a modifier itself.
@frozen public struct ModifiedContent<Content, Modifier> {
    public var content: Content
    public var modifier: Modifier
    @inlinable public init(content: Content, modifier: Modifier) {
        self.content = content
        self.modifier = modifier
    }
}

extension ModifiedContent: View where Content: View, Modifier: ViewModifier {
    public typealias Body = Never
}

extension ModifiedContent: _PrimitiveView where Content: View, Modifier: ViewModifier {
    func _resolve(_ cx: ResolveContext) -> RNode { _resolveModified(content, modifier, cx) }
}

extension ModifiedContent: ViewModifier where Content: ViewModifier, Modifier: ViewModifier {
    public typealias Body = Never
}

extension ModifiedContent: _PrimitiveModifier where Content: ViewModifier, Modifier: ViewModifier {
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _resolveModified(ModifiedContent<_AnyContent, Content>(content: _AnyContent(view: content), modifier: self.content),
                         modifier, cx)
    }
}

/// A view of any type, as a modifier is given it.
struct _AnyContent: View, _PrimitiveView {
    typealias Body = Never
    let view: any View
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
}

/// A modifier Ferry applies itself, with no body.
protocol _PrimitiveModifier { func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode }

/// A view with a modifier applied: Ferry's own modifiers wrap the view's
/// node, and an app's own give a body made of the view.
func _resolveModified<M: ViewModifier>(_ content: any View, _ modifier: M, _ cx: ResolveContext) -> RNode {
    if let p = modifier as? _PrimitiveModifier { return p._resolve(content, cx) }
    // A geometry effect only moves what is painted; Ferry draws the view in
    // its own place (freemac 1.305, Loop).
    if modifier is any GeometryEffect { return cx.resolve(content, at: 0) }
    let modifier = cx.attached(modifier)
    // Views are resolved on the main thread, where the main actor runs.
    let body: @MainActor () -> RNode = {
        cx.resolve(modifier.body(content: _ViewModifier_Content(view: content)), at: 0)
    }
    return unsafeBitCast(body, to: (() -> RNode).self)()
}

extension ViewModifier where Body == Never {
    public func body(content: Content) -> Never { fatalError("\(Self.self) is applied by Ferry; it has no body") }
}

extension ViewModifier {
    @inlinable public func concat<T>(_ modifier: T) -> ModifiedContent<Self, T> {
        ModifiedContent(content: self, modifier: modifier)
    }
}

extension View {
    @inlinable public func modifier<T>(_ modifier: T) -> ModifiedContent<Self, T> {
        ModifiedContent(content: self, modifier: modifier)
    }
}

/// A modifier that changes what a view inherits, by one of its values.
@frozen public struct _EnvironmentKeyWritingModifier<Value>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var keyPath: WritableKeyPath<EnvironmentValues, Value>
    public var value: Value
    @inlinable public init(keyPath: WritableKeyPath<EnvironmentValues, Value>, value: Value) {
        self.keyPath = keyPath
        self.value = value
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        cx.environment[keyPath: keyPath] = value
        return cx.resolve(content, at: 0)
    }
}

/// Padding around a view: its own amount on the edges given, or the
/// usual 16 points.
@frozen public struct _PaddingLayout: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var edges: Edge.Set
    public var insets: EdgeInsets?
    @inlinable public init(edges: Edge.Set = .all, insets: EdgeInsets?) {
        self.edges = edges
        self.insets = insets
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let i = insets ?? EdgeInsets(_all: 16)
        let e = NSEdgeInsets(top: edges.contains(.top) ? i.top : 0, left: edges.contains(.leading) ? i.leading : 0,
                             bottom: edges.contains(.bottom) ? i.bottom : 0, right: edges.contains(.trailing) ? i.trailing : 0)
        return RNode(.padding(e), children: [cx.resolve(content, at: 0)])
    }
}

/// A frame of a fixed width, height or both.
@frozen public struct _FrameLayout: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    let width: CGFloat?
    let height: CGFloat?
    let alignment: Alignment
    @usableFromInline init(width: CGFloat?, height: CGFloat?, alignment: Alignment) {
        self.width = width; self.height = height; self.alignment = alignment
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        RNode(.frame(width: width, height: height, minWidth: nil, maxWidth: nil,
                     minHeight: nil, maxHeight: nil, alignment: alignment), children: [cx.resolve(content, at: 0)])
    }
}

/// A frame between a least and a most width or height.
@frozen public struct _FlexFrameLayout: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    let minWidth: CGFloat?
    let idealWidth: CGFloat?
    let maxWidth: CGFloat?
    let minHeight: CGFloat?
    let idealHeight: CGFloat?
    let maxHeight: CGFloat?
    let alignment: Alignment
    @usableFromInline init(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
                           minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil,
                           alignment: Alignment) {
        self.minWidth = minWidth; self.idealWidth = idealWidth; self.maxWidth = maxWidth
        self.minHeight = minHeight; self.idealHeight = idealHeight; self.maxHeight = maxHeight
        self.alignment = alignment
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = RNode(.frame(width: nil, height: nil, minWidth: minWidth, maxWidth: maxWidth,
                             minHeight: minHeight, maxHeight: maxHeight, alignment: alignment), children: [cx.resolve(content, at: 0)])
        n.idealWidth = idealWidth
        n.idealHeight = idealHeight
        return n
    }
}

/// Where a view's guide of an alignment falls: a stack lining its views up
/// on that guide puts the view so that the guide is in line with the
/// others' (freemac 1.283).
@frozen public struct _AlignmentWritingModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public let key: AlignmentKey
    @usableFromInline let computeValue: @Sendable (ViewDimensions) -> CGFloat
    @usableFromInline init(key: AlignmentKey, computeValue: @escaping @Sendable (ViewDimensions) -> CGFloat) {
        self.key = key
        self.computeValue = computeValue
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        n.guides[key] = computeValue
        _LayoutEngine.guidesSeen = true
        return n
    }
}

/// Runs an action when a value is seen to differ from the last pass.
@frozen public struct _ValueActionModifier<Value: Equatable>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var value: Value
    public var action: (Value) -> Void
    @inlinable public init(value: Value, action: @escaping (Value) -> Void) {
        (self.value, self.action) = (value, action)
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        if let old = slot.values[-1] as? Value, old != value {
            let (action, value) = (action, value)
            cx.host.appearHandlers.append { action(value) }
        }
        slot.values[-1] = value as AnyObject
        return n
    }
}

/// A key a view's trait is kept under, and its value when the view has none.
public protocol _ViewTraitKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

/// The value a picker's choice is told apart by.
public struct TagValueTraitKey<V: Hashable>: _ViewTraitKey {
    @frozen public enum Value {
        case untagged
        case tagged(V)
    }
    @inlinable public static var defaultValue: Value { .untagged }
}

/// A modifier that gives a view one of its traits: its tag, say.
@frozen public struct _TraitWritingModifier<Trait: _ViewTraitKey>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public let value: Trait.Value
    @inlinable public init(value: Trait.Value) { self.value = value }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        // the innermost tag is the choice's own; one round it adds its optional
        if n.tag == nil, let tag = (value as? _TagValue)?._tag { n.tag = tag }
        if Trait.self == LayoutPriorityTraitKey.self, let p = value as? Double { n.layoutPriority = p }
        // how the views inside come and go (1.427)
        if Trait.self == TransitionTraitKey.self, let t = value as? AnyTransition { cx.host.transitions[cx.path] = t }
        // a row's own background, which only a List draws (SwiftBar's chosen plugin, freemac 1.398)
        // a ForEach's rows deleted by their place, which a List does on the
        // Delete key with a row chosen (1.435)
        if Trait.self == OnDeleteTraitKey.self, let delete = value as? ((IndexSet) -> Void) {
            let rows: [RNode]
            if case .group = n.kind { rows = n.children } else { rows = [n] }
            for (i, row) in rows.enumerated() { row.deleteRow = { delete(IndexSet(integer: i)) } }
        }
        if Trait.self == ListRowBackgroundTraitKey.self, let v = value as? AnyView {
            n.rowBackground = cx.child("rowBackground").resolve(v)
        }
        return n
    }
}

protocol _TagValue { var _tag: AnyHashable? { get } }
extension TagValueTraitKey.Value: _TagValue {
    var _tag: AnyHashable? { if case .tagged(let v) = self { return AnyHashable(v) }; return nil }
}

extension View {
    @inlinable public func _trait<K: _ViewTraitKey>(_ key: K.Type, _ value: K.Value) -> some View {
        modifier(_TraitWritingModifier<K>(value: value))
    }
}

/// A view with an identity given by .id(...).
protocol _ExplicitID { var _explicitID: AnyHashable { get } }
extension IDView: _ExplicitID {}

/// A view told apart from the one it was by an identity of the app's own.
@frozen public struct IDView<Content: View, ID: Hashable>: View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var content: Content
    @usableFromInline var id: ID
    @inlinable public init(_ content: Content, id: ID) {
        self.content = content
        self.id = id
    }
    /// A new identity is a new view: its state and the AppKit views it
    /// made are not carried over from the view it was (freemac 1.399,
    /// CodeEdit's editor, made anew for each file by its id).
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(content, key: AnyHashable(id)) }
    var _explicitID: AnyHashable { AnyHashable(id) }
}

// ---- layout

extension View {
    public func padding(_ length: CGFloat) -> some View { padding(.all, length) }

    public func padding(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View {
        modifier(_PaddingLayout(edges: edges, insets: length.map { EdgeInsets(_all: $0) }))
    }

    public func padding(_ insets: EdgeInsets) -> some View { modifier(_PaddingLayout(insets: insets)) }

    public func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View {
        modifier(_FrameLayout(width: width, height: height, alignment: alignment))
    }

    public func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
                      minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil,
                      alignment: Alignment = .center) -> some View {
        modifier(_FlexFrameLayout(minWidth: minWidth, idealWidth: idealWidth, maxWidth: maxWidth,
                                  minHeight: minHeight, idealHeight: idealHeight, maxHeight: maxHeight,
                                  alignment: alignment))
    }

}

// ---- what views inherit

extension View {
    @inlinable public func font(_ font: Font?) -> some View { environment(\.font, font) }
    @inlinable public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some View {
        modifier(_EnvironmentKeyWritingModifier(keyPath: keyPath, value: value))
    }
    @inlinable public func environmentObject<T: ObservableObject>(_ object: T) -> some View {
        environment(T.environmentStore, object)
    }
    /// The accent colour of the controls inside (freemac 1.419; before,
    /// it changed nothing).
    public func tint(_ color: Color?) -> some View {
        environment(\.tint, color.map { AnyShapeStyle($0) })
    }
}

// ---- drawing

extension View {
}

// ---- behaviour

extension View {
    /// Runs when a value is seen to differ from the last pass.
    @inlinable public func onChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        modifier(_ValueActionModifier(value: value, action: action))
    }

    public func help<S: StringProtocol>(_ text: S) -> some View {
        let text = String(text)
        return _wrap { n, _ in n.help = text; return n }
    }
    public func help(_ textKey: LocalizedStringKey) -> some View {
        let text = textKey.resolved(table: nil, bundle: Bundle.main)
        return _wrap { n, _ in n.help = text; return n }
    }
    public func help(_ text: Text) -> some View { _wrap { n, _ in n.help = text.string; return n } }
    @inlinable public func tag<V: Hashable>(_ tag: V) -> some View {
        _trait(TagValueTraitKey<V>.self, .tagged(tag))
    }
    @inlinable public func id<ID: Hashable>(_ id: ID) -> some View { IDView(self, id: id) }


    /// A button's keyboard shortcut is its key equivalent (freemac 1.231),
    /// so .defaultAction (Return) makes it the window's default button,
    /// drawn in the accent colour, as on a Mac.
    public func keyboardShortcut(_ key: KeyEquivalent, modifiers: EventModifiers = .command) -> some View {
        keyboardShortcut(KeyboardShortcut(key, modifiers: modifiers))
    }
    public func keyboardShortcut(_ key: KeyEquivalent, modifiers: EventModifiers = .command,
                                 localization: KeyboardShortcut.Localization) -> some View {
        keyboardShortcut(KeyboardShortcut(key, modifiers: modifiers, localization: localization))
    }
    public func keyboardShortcut(_ shortcut: KeyboardShortcut) -> some View {
        _wrap { n, _ in _markShortcut(n, shortcut); return n }
    }
    public func keyboardShortcut(_ shortcut: KeyboardShortcut?) -> some View {
        _wrap { n, _ in
            if let shortcut { _markShortcut(n, shortcut) }
            return n
        }
    }
    /// Controls inside show no label of their own (freemac 1.286), as
    /// Ice's settings rows put a switch or a menu beside a label of the
    /// row's own; the label is still the control's name for VoiceOver.
    public func labelsHidden() -> some View { _environment { $0[_LabelsHiddenKey.self] = true } }
    /// The switch style shows a switch after the label (freemac 1.231);
    /// the others a checkbox.
    public func toggleStyle<S: ToggleStyle>(_ style: S) -> some View {
        _environment {
            if style is _BuiltinToggleStyle {
                $0[_ToggleStyleKey.self] = style is SwitchToggleStyle ? "switch" : ""
                $0[_CustomToggleStyleKey.self] = nil
            } else {
                $0[_CustomToggleStyleKey.self] = { AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomToggleStyleKey.self] = nil }) }
            }
        }
    }
    /// Plain, borderless and link buttons show their label's views with no
    /// bezel (freemac 1.231); the others are push buttons.
    public func buttonStyle<S: PrimitiveButtonStyle>(_ style: S) -> some View {
        _environment {
            if let builtin = style as? _BuiltinButtonStyle {
                $0[_ButtonStyleKey.self] = builtin._styleName
                $0[_CustomPrimitiveButtonStyleKey.self] = nil
            } else {
                // a style of the app's own makes the button's body (freemac 1.286)
                $0[_CustomPrimitiveButtonStyleKey.self] = {
                    AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomPrimitiveButtonStyleKey.self] = nil })
                }
            }
            $0[_CustomButtonStyleKey.self] = nil
        }
    }
    /// A style of the app's own draws its buttons from their labels (freemac 1.280).
    public func buttonStyle<S: ButtonStyle>(_ style: S) -> some View {
        _environment {
            $0[_CustomButtonStyleKey.self] = {
                AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomButtonStyleKey.self] = nil })
            }
        }
    }
    /// The segmented style shows a picker as a segmented control; the
    /// others as a pop-up button.
    public func pickerStyle<S: PickerStyle>(_ style: S) -> some View {
        _environment { $0[_PickerStyleKey.self] = (style is SegmentedPickerStyle || style is TabsPickerStyle) ? "segmented" : "" }
    }
    public func textFieldStyle<S: TextFieldStyle>(_ style: S) -> some View {
        _environment {
            if style is _BuiltinTextFieldStyle { $0[_CustomTextFieldStyleKey.self] = nil }
            else {
                $0[_CustomTextFieldStyleKey.self] = {
                    AnyView(style._body(configuration: $0)._environment { $0[_CustomTextFieldStyleKey.self] = nil })
                }
            }
        }
    }
    public func listStyle<S: ListStyle>(_ style: S) -> some View { self }
    /// As on a Mac the size goes into the environment, and apps built for
    /// one count on the type that makes (freemac 1.305, Loop).
    @inlinable public func controlSize(_ size: ControlSize) -> some View {
        environment(\.controlSize, size)
    }
}

/// The first button in a node takes a keyboard shortcut.
@discardableResult
func _markShortcut(_ n: RNode, _ shortcut: KeyboardShortcut) -> Bool {
    switch n.kind {
    case .button, .clickArea:
        n.keyEquivalent = String(shortcut.key.character)
        n.keyModifiers = shortcut.modifiers.nsFlags
        return true
    default:
        return n.children.contains { _markShortcut($0, shortcut) }
    }
}

public struct KeyEquivalent: Hashable, Sendable, ExpressibleByExtendedGraphemeClusterLiteral {
    public let character: Character
    public init(_ c: Character) { character = c }
    public init(extendedGraphemeClusterLiteral c: Character) { character = c }
    public static let `return` = KeyEquivalent("\r")
    public static let escape = KeyEquivalent("\u{1b}")
    public static let delete = KeyEquivalent("\u{8}")
    public static let deleteForward = KeyEquivalent("\u{F728}")
    public static let space = KeyEquivalent(" ")
    public static let tab = KeyEquivalent("\t")
    public static let clear = KeyEquivalent("\u{F739}")
    public static let upArrow = KeyEquivalent("\u{F700}")
    public static let downArrow = KeyEquivalent("\u{F701}")
    public static let leftArrow = KeyEquivalent("\u{F702}")
    public static let rightArrow = KeyEquivalent("\u{F703}")
    public static let home = KeyEquivalent("\u{F729}")
    public static let end = KeyEquivalent("\u{F72B}")
    public static let pageUp = KeyEquivalent("\u{F72C}")
    public static let pageDown = KeyEquivalent("\u{F72D}")
}

/// The modifier keys, with the bits Apple's SwiftUI gives them (freemac 1.230).
@frozen public struct EventModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let capsLock = EventModifiers(rawValue: 1 << 0)
    public static let shift = EventModifiers(rawValue: 1 << 1)
    public static let control = EventModifiers(rawValue: 1 << 2)
    public static let option = EventModifiers(rawValue: 1 << 3)
    public static let command = EventModifiers(rawValue: 1 << 4)
    public static let numericPad = EventModifiers(rawValue: 1 << 5)
    public static let all = EventModifiers(rawValue: 0x7F)
}

public struct KeyboardShortcut: Hashable, Sendable {
    public let key: KeyEquivalent
    public let modifiers: EventModifiers
    public let localization: Localization
    public init(_ key: KeyEquivalent, modifiers: EventModifiers = .command) {
        self.key = key
        self.modifiers = modifiers
        self.localization = .automatic
    }
    public init(_ key: KeyEquivalent, modifiers: EventModifiers = .command, localization: Localization) {
        self.key = key
        self.modifiers = modifiers
        self.localization = localization
    }
    /// Whether a shortcut moves to other keys on other keyboard layouts;
    /// kept only, as Ferry's shortcuts stay where they are.
    public struct Localization: Hashable, Sendable {
        let kind: Int
        public static let automatic = Localization(kind: 0)
        public static let withoutMirroring = Localization(kind: 1)
        public static let custom = Localization(kind: 2)
    }
    public static let defaultAction = KeyboardShortcut(.return, modifiers: [])
    public static let cancelAction = KeyboardShortcut(.escape, modifiers: [])
}

public enum ControlSize: Hashable, Sendable { case mini, small, regular, large, extraLarge }
struct _ControlSizeKey: EnvironmentKey { static let defaultValue = ControlSize.regular }
extension EnvironmentValues {
    public var controlSize: ControlSize {
        get { self[_ControlSizeKey.self] }
        set { self[_ControlSizeKey.self] = newValue }
    }
}
struct _ButtonStyleKey: EnvironmentKey { static let defaultValue = "" }
struct _ToggleStyleKey: EnvironmentKey { static let defaultValue = "" }
struct _LabelsHiddenKey: EnvironmentKey { static let defaultValue = false }
struct _MenuStyleKey: EnvironmentKey { static let defaultValue = "" }
extension EnvironmentValues {
    var _labelsHidden: Bool { self[_LabelsHiddenKey.self] }
}

extension EventModifiers {
    /// AppKit's flags for these keys.
    var nsFlags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if contains(.shift) { f.insert(.shift) }
        if contains(.control) { f.insert(.control) }
        if contains(.option) { f.insert(.option) }
        if contains(.command) { f.insert(.command) }
        if contains(.capsLock) { f.insert(.capsLock) }
        if contains(.numericPad) { f.insert(.numericPad) }
        return f
    }
}

// The styles Ferry accepts by name, and draws one way.

public struct DefaultToggleStyle: ToggleStyle, _BuiltinToggleStyle { public init() {} }
extension ToggleStyle where Self == DefaultToggleStyle { public static var automatic: DefaultToggleStyle { .init() } }
public struct SwitchToggleStyle: ToggleStyle, _BuiltinToggleStyle { public init() {} }
extension ToggleStyle where Self == SwitchToggleStyle { public static var `switch`: SwitchToggleStyle { .init() } }
public struct CheckboxToggleStyle: ToggleStyle, _BuiltinToggleStyle { public init() {} }
extension ToggleStyle where Self == CheckboxToggleStyle { public static var checkbox: CheckboxToggleStyle { .init() } }
public struct ButtonToggleStyle: ToggleStyle, _BuiltinToggleStyle { public init() {} }
extension ToggleStyle where Self == ButtonToggleStyle { public static var button: ButtonToggleStyle { .init() } }

/// A style that makes a button whole, from its label and a trigger that
/// presses it: one of the app's own (freemac 1.286, Ice), or one of the
/// built-in styles a Mac's SwiftUI names (freemac 1.279), which Ferry draws.
public protocol PrimitiveButtonStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = PrimitiveButtonStyleConfiguration
}
public struct DefaultButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    /// Its body is opaque, as on a Mac (UTM names that).
    public func makeBody(configuration: Configuration) -> some View { _body(configuration) }
}
extension PrimitiveButtonStyle where Self == DefaultButtonStyle { public static var automatic: DefaultButtonStyle { .init() } }
public struct BorderedButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinButtonBody { _body(configuration) }
}
extension PrimitiveButtonStyle where Self == BorderedButtonStyle { public static var bordered: BorderedButtonStyle { .init() } }
public struct BorderedProminentButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinButtonBody { _body(configuration) }
}
extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle { public static var borderedProminent: BorderedProminentButtonStyle { .init() } }
public struct BorderlessButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinButtonBody { _body(configuration) }
}
extension PrimitiveButtonStyle where Self == BorderlessButtonStyle { public static var borderless: BorderlessButtonStyle { .init() } }
public struct PlainButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinButtonBody { _body(configuration) }
}
extension PrimitiveButtonStyle where Self == PlainButtonStyle { public static var plain: PlainButtonStyle { .init() } }
public struct LinkButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinButtonBody { _body(configuration) }
}
extension PrimitiveButtonStyle where Self == LinkButtonStyle { public static var link: LinkButtonStyle { .init() } }

public protocol PickerStyle {}
struct _PickerStyleKey: EnvironmentKey { static let defaultValue = "" }
public struct DefaultPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == DefaultPickerStyle { public static var automatic: DefaultPickerStyle { .init() } }
public struct MenuPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == MenuPickerStyle { public static var menu: MenuPickerStyle { .init() } }
public struct SegmentedPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == SegmentedPickerStyle { public static var segmented: SegmentedPickerStyle { .init() } }
public struct RadioGroupPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == RadioGroupPickerStyle { public static var radioGroup: RadioGroupPickerStyle { .init() } }
public struct InlinePickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == InlinePickerStyle { public static var inline: InlinePickerStyle { .init() } }

/// How a text field is drawn; a style of the app's own makes the field's
/// body from the field (freemac 1.304, as Pearcleaner's search field).
public protocol TextFieldStyle {
    associatedtype _Body: View
    @ViewBuilder func _body(configuration: TextField<_Label>) -> _Body
    typealias _Label = _TextFieldStyleLabel
}

/// The label of the field a text field style is given.
public struct _TextFieldStyleLabel: View, _PrimitiveView {
    public typealias Body = Never
    let title: String
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(Text(verbatim: title), at: 0) }
}

struct _CustomTextFieldStyleKey: EnvironmentKey {
    static var defaultValue: ((TextField<_TextFieldStyleLabel>) -> AnyView)? { nil }
}
protocol _BuiltinTextFieldStyle {}

public struct DefaultTextFieldStyle: TextFieldStyle, _BuiltinTextFieldStyle {
    public init() {}
    public func _body(configuration: TextField<_Label>) -> some View { configuration }
}
extension TextFieldStyle where Self == DefaultTextFieldStyle { public static var automatic: DefaultTextFieldStyle { .init() } }
public struct RoundedBorderTextFieldStyle: TextFieldStyle, _BuiltinTextFieldStyle {
    public init() {}
    public func _body(configuration: TextField<_Label>) -> some View { configuration }
}
extension TextFieldStyle where Self == RoundedBorderTextFieldStyle { public static var roundedBorder: RoundedBorderTextFieldStyle { .init() } }
public struct PlainTextFieldStyle: TextFieldStyle, _BuiltinTextFieldStyle {
    public init() {}
    public func _body(configuration: TextField<_Label>) -> some View { configuration }
}
extension TextFieldStyle where Self == PlainTextFieldStyle { public static var plain: PlainTextFieldStyle { .init() } }
public struct SquareBorderTextFieldStyle: TextFieldStyle, _BuiltinTextFieldStyle {
    public init() {}
    public func _body(configuration: TextField<_Label>) -> some View { configuration }
}
extension TextFieldStyle where Self == SquareBorderTextFieldStyle { public static var squareBorder: SquareBorderTextFieldStyle { .init() } }

public protocol ListStyle {}
public struct DefaultListStyle: ListStyle { public init() {} }
extension ListStyle where Self == DefaultListStyle { public static var automatic: DefaultListStyle { .init() } }
public struct SidebarListStyle: ListStyle { public init() {} }
extension ListStyle where Self == SidebarListStyle { public static var sidebar: SidebarListStyle { .init() } }
public struct PlainListStyle: ListStyle { public init() {} }
extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { .init() } }
public struct InsetListStyle: ListStyle { public init() {} }
extension ListStyle where Self == InsetListStyle { public static var inset: InsetListStyle { .init() } }
public struct BorderedListStyle: ListStyle { public init() {} }
extension ListStyle where Self == BorderedListStyle { public static var bordered: BorderedListStyle { .init() } }
