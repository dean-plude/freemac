// SPDX-License-Identifier: GPL-3.0-or-later
//
// Styles an app writes for its own controls (freemac 1.280): a button,
// toggle, label or control group style of the app's own, which makes the
// control's body from a configuration, as on a Mac; and the built-in
// styles a Mac's SwiftUI names, which Ferry takes and draws its own way.
// Written from Apple's public SwiftUI documentation and OpenSwiftUI (MIT).

import AppKit

// ---- buttons

/// A style of the app's own that draws a button from its label.
public protocol ButtonStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = ButtonStyleConfiguration
}

/// What a button style is given: the button's label, and whether it is pressed.
public struct ButtonStyleConfiguration {
    /// The button's label, as a view.
    public struct Label: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public let role: ButtonRole?
    public let label: Label
    public let isPressed: Bool
}

struct _CustomButtonStyleKey: EnvironmentKey {
    static var defaultValue: ((ButtonStyleConfiguration) -> AnyView)? { nil }
}

// ---- toggles

/// A style that draws a toggle from its label and whether it is on.
public protocol ToggleStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = ToggleStyleConfiguration
}

/// What a toggle style is given.
public struct ToggleStyleConfiguration {
    public struct Label: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public let label: Label
    @Binding public var isOn: Bool
    public var isMixed: Bool { false }
    init(label: Label, isOn: Binding<Bool>) {
        self.label = label
        self._isOn = isOn
    }
}

struct _CustomToggleStyleKey: EnvironmentKey {
    static var defaultValue: ((ToggleStyleConfiguration) -> AnyView)? { nil }
}

/// The styles Ferry draws itself; a toggle given one is drawn as Ferry's own.
protocol _BuiltinToggleStyle {}

/// A built-in style's body: the toggle as Ferry draws it.
public struct _BuiltinToggleBody: View, _PrimitiveView {
    public typealias Body = Never
    let configuration: ToggleStyleConfiguration
    let style: String
    func _resolve(_ cx: ResolveContext) -> RNode {
        var env = cx.environment
        env[_CustomToggleStyleKey.self] = nil
        env[_ToggleStyleKey.self] = style
        return cx.child("toggle").resolve(Toggle(isOn: configuration.$isOn) { configuration.label }._environment { $0 = env })
    }
}

extension DefaultToggleStyle {
    public func makeBody(configuration: Configuration) -> some View { _BuiltinToggleBody(configuration: configuration, style: "") }
}
extension SwitchToggleStyle {
    public func makeBody(configuration: Configuration) -> some View { _BuiltinToggleBody(configuration: configuration, style: "switch") }
}
extension CheckboxToggleStyle {
    public func makeBody(configuration: Configuration) -> some View { _BuiltinToggleBody(configuration: configuration, style: "") }
}
extension ButtonToggleStyle {
    public func makeBody(configuration: Configuration) -> some View { _BuiltinToggleBody(configuration: configuration, style: "") }
}

// ---- labels

/// A style that lays out a label's title and icon.
public protocol LabelStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = LabelStyleConfiguration
}

public struct LabelStyleConfiguration {
    public struct Title: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct Icon: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public var title: Title
    public var icon: Icon
}

struct _LabelStyleKey: EnvironmentKey { static let defaultValue = "" }
struct _CustomLabelStyleKey: EnvironmentKey {
    static var defaultValue: ((LabelStyleConfiguration) -> AnyView)? { nil }
}
protocol _BuiltinLabelStyle { var _name: String { get } }

public struct DefaultLabelStyle: LabelStyle, _BuiltinLabelStyle {
    public init() {}
    var _name: String { "" }
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}
public struct IconOnlyLabelStyle: LabelStyle, _BuiltinLabelStyle {
    public init() {}
    var _name: String { "iconOnly" }
    public func makeBody(configuration: Configuration) -> some View { configuration.icon }
}
public struct TitleOnlyLabelStyle: LabelStyle, _BuiltinLabelStyle {
    public init() {}
    var _name: String { "titleOnly" }
    public func makeBody(configuration: Configuration) -> some View { configuration.title }
}
public struct TitleAndIconLabelStyle: LabelStyle, _BuiltinLabelStyle {
    public init() {}
    var _name: String { "" }
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}
extension LabelStyle where Self == DefaultLabelStyle {
    @_alwaysEmitIntoClient public static var automatic: DefaultLabelStyle { DefaultLabelStyle() }
}
extension LabelStyle where Self == IconOnlyLabelStyle {
    @_alwaysEmitIntoClient public static var iconOnly: IconOnlyLabelStyle { IconOnlyLabelStyle() }
}
extension LabelStyle where Self == TitleOnlyLabelStyle {
    @_alwaysEmitIntoClient public static var titleOnly: TitleOnlyLabelStyle { TitleOnlyLabelStyle() }
}
extension LabelStyle where Self == TitleAndIconLabelStyle {
    @_alwaysEmitIntoClient public static var titleAndIcon: TitleAndIconLabelStyle { TitleAndIconLabelStyle() }
}

// ---- control groups

/// Controls shown together, as one bordered group.
public struct ControlGroup<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let custom = cx.environment[_CustomControlGroupStyleKey.self] {
            let config = ControlGroupStyleConfiguration(content: .init(AnyView(content)))
            return cx.child("style").resolve(custom(config))
        }
        // its buttons share the width the group is given, as a Mac's
        // segments do (Maccy's add and remove buttons, freemac 1.283)
        let inside = cx.resolve(content, at: 0)
        // a group of buttons alone is drawn as a Mac draws it: one joined
        // control, each button a segment that acts when clicked (freemac
        // 1.287)
        var buttons: [RNode] = []
        func collect(_ n: RNode) -> Bool {
            switch n.kind {
            case .empty: return true
            case .group, .stack: return n.children.allSatisfy(collect)
            case .button: buttons.append(n); return true
            default: return false
            }
        }
        if collect(inside), buttons.count >= 2 {
            let actions = buttons.map { b -> () -> Void in
                if case .button(_, let act) = b.kind { return act }
                return {}
            }
            let n = RNode(.picker("", buttons.map { b in
                if case .button(let t, _) = b.kind { return t }
                return ""
            }, -1, { i in if i >= 0 && i < actions.count { actions[i]() } }, segmented: true))
            n.momentary = true
            n.segmentsEnabled = buttons.map { $0.enabled }
            n.help = buttons.compactMap { $0.help }.first
            return n
        }
        _eachNode(inside) { if case .button = $0.kind { $0.wide = true; $0.segment = true } }
        return RNode(.stack(.horizontal, 0, alignment: 0), children: [inside])
    }
}

public protocol ControlGroupStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = ControlGroupStyleConfiguration
}

public struct ControlGroupStyleConfiguration {
    public struct Content: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public let content: Content
}

struct _CustomControlGroupStyleKey: EnvironmentKey {
    static var defaultValue: ((ControlGroupStyleConfiguration) -> AnyView)? { nil }
}
protocol _BuiltinControlGroupStyle {}

public struct AutomaticControlGroupStyle: ControlGroupStyle, _BuiltinControlGroupStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { HStack(spacing: 0) { configuration.content } }
}
public struct NavigationControlGroupStyle: ControlGroupStyle, _BuiltinControlGroupStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { HStack(spacing: 0) { configuration.content } }
}
extension ControlGroupStyle where Self == AutomaticControlGroupStyle {
    @_alwaysEmitIntoClient public static var automatic: AutomaticControlGroupStyle { AutomaticControlGroupStyle() }
}
extension ControlGroupStyle where Self == NavigationControlGroupStyle {
    @_alwaysEmitIntoClient public static var navigation: NavigationControlGroupStyle { NavigationControlGroupStyle() }
}

// ---- progress views, menus and forms: taken, and drawn Ferry's way

/// A style that draws a progress view from how far it has got (a style
/// of the app's own from freemac 1.304, as Pearcleaner's).
public protocol ProgressViewStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = ProgressViewStyleConfiguration
}

/// What a progress view style is given.
public struct ProgressViewStyleConfiguration {
    public struct Label: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct CurrentValueLabel: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    /// How far it has got, from 0 to 1; nil while it can't tell.
    public let fractionCompleted: Double?
    public var label: Label?
    public var currentValueLabel: CurrentValueLabel?
}

struct _ProgressViewStyleKey: EnvironmentKey { static let defaultValue = "" }
struct _CustomProgressViewStyleKey: EnvironmentKey {
    static var defaultValue: ((ProgressViewStyleConfiguration) -> AnyView)? { nil }
}
protocol _BuiltinProgressViewStyle {}

/// A built-in style's body: the progress view as Ferry draws it.
public struct _BuiltinProgressBody: View, _PrimitiveView {
    public typealias Body = Never
    let configuration: ProgressViewStyleConfiguration
    let style: String
    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = RNode(.progress(configuration.fractionCompleted))
        if style == "circular" { n.controlSize = .small }
        return n
    }
}

public struct DefaultProgressViewStyle: ProgressViewStyle, _BuiltinProgressViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { _BuiltinProgressBody(configuration: configuration, style: "") }
}
public struct LinearProgressViewStyle: ProgressViewStyle, _BuiltinProgressViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { _BuiltinProgressBody(configuration: configuration, style: "") }
}
public struct CircularProgressViewStyle: ProgressViewStyle, _BuiltinProgressViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { _BuiltinProgressBody(configuration: configuration, style: "circular") }
}
extension ProgressViewStyle where Self == DefaultProgressViewStyle {
    @_alwaysEmitIntoClient public static var automatic: DefaultProgressViewStyle { DefaultProgressViewStyle() }
}
extension ProgressViewStyle where Self == LinearProgressViewStyle {
    @_alwaysEmitIntoClient public static var linear: LinearProgressViewStyle { LinearProgressViewStyle() }
}
extension ProgressViewStyle where Self == CircularProgressViewStyle {
    @_alwaysEmitIntoClient public static var circular: CircularProgressViewStyle { CircularProgressViewStyle() }
}

public protocol MenuStyle {}
public struct DefaultMenuStyle: MenuStyle { public init() {} }
public struct ButtonMenuStyle: MenuStyle { public init() {} }
public struct BorderlessButtonMenuStyle: MenuStyle { public init() {} }
/// A menu drawn as a bordered button (freemac 1.304).
public struct BorderedButtonMenuStyle: MenuStyle { public init() {} }
extension MenuStyle where Self == DefaultMenuStyle {
    @_alwaysEmitIntoClient public static var automatic: DefaultMenuStyle { DefaultMenuStyle() }
}
extension MenuStyle where Self == ButtonMenuStyle {
    @_alwaysEmitIntoClient public static var button: ButtonMenuStyle { ButtonMenuStyle() }
}
extension MenuStyle where Self == BorderlessButtonMenuStyle {
    @_alwaysEmitIntoClient public static var borderlessButton: BorderlessButtonMenuStyle { BorderlessButtonMenuStyle() }
}

/// A style that lays out a form's content: Ferry's own, or one of the
/// app's, which makes the form's body from its content (freemac 1.305, Loop).
public protocol FormStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = FormStyleConfiguration
}

/// What a form style is given: the form's content.
public struct FormStyleConfiguration {
    /// The form's content, as a view.
    public struct Content: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public let content: Content
}

struct _CustomFormStyleKey: EnvironmentKey {
    static var defaultValue: ((FormStyleConfiguration) -> AnyView)? { nil }
}
/// Whether forms are grouped, which scroll in the room they have, as a
/// grouped form does on a Mac (freemac 1.412: CodeEdit's settings pages,
/// whose list of themes made the window taller than the screen).
struct _GroupedFormKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

/// A built-in style's body: the form as Ferry lays it out.
public struct _BuiltinFormBody: View, _PrimitiveView {
    public typealias Body = Never
    let configuration: FormStyleConfiguration
    func _resolve(_ cx: ResolveContext) -> RNode { _formNode(configuration.content, cx) }
}

public struct AutomaticFormStyle: FormStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinFormBody { _BuiltinFormBody(configuration: configuration) }
}
public struct ColumnsFormStyle: FormStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinFormBody { _BuiltinFormBody(configuration: configuration) }
}
public struct GroupedFormStyle: FormStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinFormBody { _BuiltinFormBody(configuration: configuration) }
}
extension FormStyle where Self == AutomaticFormStyle {
    public static var automatic: AutomaticFormStyle { AutomaticFormStyle() }
}
extension FormStyle where Self == ColumnsFormStyle {
    public static var columns: ColumnsFormStyle { ColumnsFormStyle() }
}
extension FormStyle where Self == GroupedFormStyle {
    public static var grouped: GroupedFormStyle { GroupedFormStyle() }
}

// ---- the modifiers that set them

extension View {
    public func labelStyle<S: LabelStyle>(_ style: S) -> some View {
        _environment {
            if let b = style as? _BuiltinLabelStyle {
                $0[_LabelStyleKey.self] = b._name
                $0[_CustomLabelStyleKey.self] = nil
            } else {
                $0[_CustomLabelStyleKey.self] = {
                    AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomLabelStyleKey.self] = nil })
                }
            }
        }
    }
    public func controlGroupStyle<S: ControlGroupStyle>(_ style: S) -> some View {
        _environment {
            if style is _BuiltinControlGroupStyle { $0[_CustomControlGroupStyleKey.self] = nil }
            else {
                $0[_CustomControlGroupStyleKey.self] = {
                    AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomControlGroupStyleKey.self] = nil })
                }
            }
        }
    }
    public func progressViewStyle<S: ProgressViewStyle>(_ style: S) -> some View {
        _environment {
            $0[_ProgressViewStyleKey.self] = style is CircularProgressViewStyle ? "circular" : ""
            if style is _BuiltinProgressViewStyle { $0[_CustomProgressViewStyleKey.self] = nil }
            else {
                $0[_CustomProgressViewStyleKey.self] = {
                    AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomProgressViewStyleKey.self] = nil })
                }
            }
        }
    }
    /// A style of the app's own draws its group boxes (freemac 1.304).
    public func groupBoxStyle<S: GroupBoxStyle>(_ style: S) -> some View {
        _environment {
            if style is DefaultGroupBoxStyle { $0[_CustomGroupBoxStyleKey.self] = nil }
            else {
                $0[_CustomGroupBoxStyleKey.self] = {
                    AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomGroupBoxStyleKey.self] = nil })
                }
            }
        }
    }
    /// The borderless button style draws a menu as its title alone (freemac 1.286).
    public func menuStyle<S: MenuStyle>(_ style: S) -> some View {
        _environment { $0[_MenuStyleKey.self] = style is BorderlessButtonMenuStyle ? "borderless" : "" }
    }
    /// An app's own form style makes the form's body; Ferry's own lay it
    /// out as Ferry does (freemac 1.305).
    public func formStyle<S: FormStyle>(_ style: S) -> some View {
        _environment {
            if style is AutomaticFormStyle || style is ColumnsFormStyle || style is GroupedFormStyle {
                $0[_CustomFormStyleKey.self] = nil
                $0[_GroupedFormKey.self] = style is GroupedFormStyle
            } else {
                $0[_CustomFormStyleKey.self] = {
                    AnyView(style.makeBody(configuration: $0)._environment { $0[_CustomFormStyleKey.self] = nil })
                }
            }
        }
    }
}
