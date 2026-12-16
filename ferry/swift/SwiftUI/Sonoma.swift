// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI as macOS 14 declares it, for apps built with its SDK (freemac
// 1.281): what CodeEdit's toolbar, sidebar and inspectors reach for.
//   StrokeShapeView      what Shape.stroke(_:lineWidth:) makes, inline in
//                        the app, so laid out as on a Mac (@frozen)
//   Transition           the protocol transitions conform to, with
//                        OpacityTransition and AnyTransition made from one
//   popoverCore          the popover that popover(isPresented:...) calls
//   scrollClipDisabled, focusEffectDisabled, toolbar(removing:)
//   AccessoryBarActionButtonStyle   a borderless toolbar button
import AppKit
import Foundation

// ---- StrokeShapeView -----------------------------------------------------------

/// A shape's outline filled with a style, over a background. Apps built for
/// macOS 14 make this value inline and store it as one piece: the stroked
/// shape filled with the style, with the background behind it. So that is
/// the only stored property, and the parts are read from it.
@frozen public struct StrokeShapeView<Content, Style, Background>: View
    where Content: Shape, Style: ShapeStyle, Background: View {
    @usableFromInline var _storage: ModifiedContent<_ShapeView<_StrokedShape<Content>, Style>, _BackgroundModifier<Background>>
    @inlinable public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        _storage = ModifiedContent(
            content: _ShapeView(shape: _StrokedShape(shape: shape, style: strokeStyle), style: style,
                                fillStyle: FillStyle(antialiased: isAntialiased)),
            modifier: _BackgroundModifier(background: background, alignment: .center))
    }
    public var shape: Content {
        get { _storage.content.shape.shape } set { _storage.content.shape.shape = newValue }
    }
    public var style: Style {
        get { _storage.content.style } set { _storage.content.style = newValue }
    }
    public var strokeStyle: StrokeStyle {
        get { _storage.content.shape.style } set { _storage.content.shape.style = newValue }
    }
    public var isAntialiased: Bool {
        get { _storage.content.fillStyle.isAntialiased } set { _storage.content.fillStyle.isAntialiased = newValue }
    }
    public var background: Background {
        get { _storage.modifier.background } set { _storage.modifier.background = newValue }
    }
    public var body: some View { _storage }
}

// ---- transitions ---------------------------------------------------------------

/// How a view comes and goes, as a type of its own (macOS 14): its body
/// says how the view looks at each phase (freemac 1.431).
public protocol Transition {
    associatedtype Body: View
    typealias Content = PlaceholderContentView<Self>
    @ViewBuilder func body(content: Content, phase: TransitionPhase) -> Body
    static var properties: TransitionProperties { get }
}

extension Transition {
    public static var properties: TransitionProperties { TransitionProperties() }
}

/// A view fading in and out.
public struct OpacityTransition: Transition {
    public init() {}
    public func body(content: Content, phase: TransitionPhase) -> some View { content.opacity(phase.isIdentity ? 1 : 0) }
}

extension Transition where Self == OpacityTransition {
    public static var opacity: OpacityTransition { OpacityTransition() }
}

/// No change as a view comes and goes.
public struct IdentityTransition: Transition {
    public init() {}
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}

extension Transition where Self == IdentityTransition {
    public static var identity: IdentityTransition { IdentityTransition() }
}

/// A transition type as Ferry draws it (freemac 1.427).
protocol _TransitionParts { var _any: AnyTransition { get } }
extension OpacityTransition: _TransitionParts { var _any: AnyTransition { .opacity } }
extension IdentityTransition: _TransitionParts { var _any: AnyTransition { .identity } }

extension AnyTransition {
    public init<T: Transition>(_ transition: T) {
        if let t = transition as? _TransitionParts { self = t._any; return }
        // One of the app's own: what its body does as the view comes in
        // and goes out; a fade where it does nothing Ferry can draw.
        let insertion = _transitionParts(transition, .willAppear)
        let removal = _transitionParts(transition, .didDisappear)
        self = insertion.isEmpty && removal.isEmpty ? .opacity : AnyTransition(insertion, removal)
    }
}

// ---- view modifiers ------------------------------------------------------------

/// The toolbar items a window has by itself.
public struct ToolbarDefaultItemKind {
    let name: String
    /// The button that shows and hides a split view's sidebar.
    public static var sidebarToggle: ToolbarDefaultItemKind { ToolbarDefaultItemKind(name: "sidebarToggle") }
}

extension View {
    /// The popover that popover(isPresented:attachmentAnchor:arrowEdge:content:)
    /// is made from on macOS 14.
    public func popoverCore<Content: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor,
                                           arrowEdges: Edge.Set?, isDetachable: Bool,
                                           content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: .top, content: content)
    }
    /// Whether a scroll view clips its content; Ferry's always does.
    public func scrollClipDisabled(_ disabled: Bool = true) -> some View { self }
    /// Whether the focused control draws its focus ring.
    public func focusEffectDisabled(_ disabled: Bool = true) -> some View { self }
    /// A window toolbar without one of its own items.
    public func toolbar(removing defaultItemKind: ToolbarDefaultItemKind?) -> some View { self }
}

// ---- button styles -------------------------------------------------------------

/// A toolbar accessory bar's button: borderless until the pointer is over it.
public struct AccessoryBarActionButtonStyle: PrimitiveButtonStyle, _BuiltinButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> _BuiltinButtonBody { _body(configuration) }
}

extension PrimitiveButtonStyle where Self == AccessoryBarActionButtonStyle {
    public static var accessoryBarAction: AccessoryBarActionButtonStyle { .init() }
}
