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

/// A shape's outline filled with a style, over a background.
@frozen public struct StrokeShapeView<Content, Style, Background>: View
    where Content: Shape, Style: ShapeStyle, Background: View {
    public var shape: Content
    public var style: Style
    public var strokeStyle: StrokeStyle
    public var isAntialiased: Bool
    public var background: Background
    @inlinable public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape
        self.style = style
        self.strokeStyle = strokeStyle
        self.isAntialiased = isAntialiased
        self.background = background
    }
    public var body: some View {
        ZStack {
            background
            _StrokedShape(shape: shape, style: strokeStyle).fill(style, style: FillStyle(antialiased: isAntialiased))
        }
    }
}

// ---- transitions ---------------------------------------------------------------

/// How a view comes and goes, as a type of its own (macOS 14). Ferry shows
/// and removes views at once, as with AnyTransition.
public protocol Transition {}

/// A view fading in and out.
public struct OpacityTransition: Transition {
    public init() {}
}

extension Transition where Self == OpacityTransition {
    public static var opacity: OpacityTransition { OpacityTransition() }
}

/// No change as a view comes and goes.
public struct IdentityTransition: Transition {
    public init() {}
}

extension Transition where Self == IdentityTransition {
    public static var identity: IdentityTransition { IdentityTransition() }
}

extension AnyTransition {
    public init<T: Transition>(_ transition: T) {
        self = transition is OpacityTransition ? .opacity : .identity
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
