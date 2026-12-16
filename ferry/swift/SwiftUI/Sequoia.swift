// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI names that apps built with the macOS 15 SDK reach for (freemac
// 1.389, Pika the colour picker):
//   Transition.combined(with:), MoveTransition, SlideTransition
//   ContentTransition.symbolEffect(_:options:)
//   EnvironmentValues.displayScale
//   Text.tracking, View.tracking, Text(Image)
//   View.onContinuousHover, HoverPhase
//   View.alert with any string as its title
//   Color made from a resolved colour, Image(decorative:scale:orientation:)
//   PointerStyle and View.pointerStyle
//   ScrollGeometry and View.onScrollGeometryChange
import AppKit
import Foundation
import Symbols

// ---- transitions ---------------------------------------------------------------

/// A view sliding in from an edge and out to it.
public struct MoveTransition: Transition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}

extension Transition where Self == MoveTransition {
    public static func move(edge: Edge) -> MoveTransition { MoveTransition(edge: edge) }
}

/// A view sliding in from the leading edge and out at the trailing one.
public struct SlideTransition: Transition {
    public init() {}
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}

extension Transition where Self == SlideTransition {
    public static var slide: SlideTransition { SlideTransition() }
}

/// Two transitions at once.
public struct _CombinedTransition<First: Transition, Second: Transition>: Transition {
    public var first: First
    public var second: Second
    public func body(content: Content, phase: TransitionPhase) -> some View { content }
}

extension MoveTransition: _TransitionParts { var _any: AnyTransition { .move(edge: edge) } }
extension SlideTransition: _TransitionParts { var _any: AnyTransition { .slide } }
extension _CombinedTransition: _TransitionParts {
    var _any: AnyTransition { AnyTransition(first).combined(with: AnyTransition(second)) }
}

extension Transition {
    /// This transition together with another.
    public func combined<T: Transition>(with other: T) -> some Transition {
        _CombinedTransition(first: self, second: other)
    }
}

extension ContentTransition {
    /// A symbol image changing with one of its effects, such as replace.
    public static func symbolEffect<T>(_ effect: T, options: SymbolEffectOptions = .default) -> ContentTransition
        where T: ContentTransitionSymbolEffect, T: SymbolEffect {
        .symbolEffect
    }
}

// ---- environment ---------------------------------------------------------------

private struct DisplayScaleKey: EnvironmentKey {
    static var defaultValue: CGFloat { NSScreen.main?.backingScaleFactor ?? 1 }
}

extension EnvironmentValues {
    /// How many pixels a point covers on the screen the view is on.
    public var displayScale: CGFloat {
        get { self[DisplayScaleKey.self] }
        set { self[DisplayScaleKey.self] = newValue }
    }
}

// ---- text ----------------------------------------------------------------------

extension Text {
    /// Spaces the text's letters apart by the points given.
    public func tracking(_ tracking: CGFloat) -> Text { adding(.tracking(tracking)) }
    /// A picture set in a line of text. Ferry shows its label.
    public init(_ image: Image) { self.init(storage: .verbatim(image._title), modifiers: []) }
}

extension View {
    /// Spaces the letters of the text inside apart by the points given.
    public func tracking(_ tracking: CGFloat) -> some View { _textLook(.tracking(tracking)) }
}

// ---- hover and the pointer -----------------------------------------------------

/// Where the pointer is while it is over a view, or that it has left.
@frozen public enum HoverPhase: Equatable {
    case active(CGPoint)
    case ended
}

extension View {
    /// Calls back as the pointer moves over the view and when it leaves.
    public func onContinuousHover(coordinateSpace: some CoordinateSpaceProtocol = .local,
                                  perform action: @escaping (HoverPhase) -> Void) -> some View {
        // the point is the view's own, which is also where a name given
        // to this view's own space measures from (Pika's swatches)
        _wrap { n, cx in
            _hoverNode(n, cx) { at, _ in action(at.map { HoverPhase.active($0) } ?? .ended) }
        }
    }
}

/// The look of the pointer over a view.
public struct PointerStyle: Sendable, Equatable {
    let _kind: Int
    /// The arrow.
    public static var `default`: PointerStyle { PointerStyle(_kind: 0) }
    /// The pointing hand of a link.
    public static var link: PointerStyle { PointerStyle(_kind: 1) }
    /// The I-beam over text.
    public static var horizontalText: PointerStyle { PointerStyle(_kind: 2) }
    /// The crosshair of a precise pick.
    public static var rectSelection: PointerStyle { PointerStyle(_kind: 3) }
}

extension View {
    /// The pointer to show over the view. Ferry keeps the arrow.
    public func pointerStyle(_ style: PointerStyle?) -> some View { _wrap { n, _ in n } }
}

// ---- alerts --------------------------------------------------------------------

extension View {
    /// An alert whose title is any kind of string.
    public func alert<S: StringProtocol, A: View, M: View>(_ title: S, isPresented: Binding<Bool>,
                                                           @ViewBuilder actions: () -> A,
                                                           @ViewBuilder message: () -> M) -> some View {
        alert(String(title), isPresented: isPresented, actions: actions, message: message)
    }
}

// ---- colours and images --------------------------------------------------------

/// Color(_:) made from a style whose resolved colour is a Color.Resolved:
/// in practice a Color.Resolved itself. Declared by its symbol, since
/// Ferry's ShapeStyle has no Resolved type to name in a signature.
@_silgen_name("$s7SwiftUI5ColorVyACxcSHRzAA10ShapeStyleRzAC8ResolvedVAeaDPRtzlufC")
public func _colorFromResolvedStyle<T: Hashable & ShapeStyle>(_ style: __owned T) -> Color {
    if let c = style as? Color { return c }
    if let r = style as? Color.Resolved {
        return Color(.sRGBLinear, red: Double(r.linearRed), green: Double(r.linearGreen),
                     blue: Double(r.linearBlue), opacity: Double(r.opacity))
    }
    return Color.primary
}

extension Image {
    /// A picture made from a bitmap, left out of what VoiceOver reads.
    public init(decorative cgImage: CGImage, scale: CGFloat, orientation: Orientation = .up) {
        self.init(cgImage, scale: scale, orientation: orientation, label: Text(verbatim: ""))
    }
}

// ---- scroll geometry -----------------------------------------------------------

/// Where a scroll view's content is and how big it is, as it scrolls.
public struct ScrollGeometry: Equatable, Sendable {
    public var contentOffset: CGPoint
    public var contentSize: CGSize
    public var contentInsets: EdgeInsets
    public var containerSize: CGSize
    public var visibleRect: CGRect { CGRect(origin: contentOffset, size: containerSize) }
    public var bounds: CGRect { CGRect(origin: .zero, size: containerSize) }
    public init(contentOffset: CGPoint, contentSize: CGSize, contentInsets: EdgeInsets, containerSize: CGSize) {
        self.contentOffset = contentOffset
        self.contentSize = contentSize
        self.contentInsets = contentInsets
        self.containerSize = containerSize
    }
}

extension View {
    /// Calls back when a value worked out from the scroll view's geometry
    /// changes. Ferry's scroll views don't report it yet, so it isn't called.
    public func onScrollGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (ScrollGeometry) -> T,
                                                     action: @escaping (T, T) -> Void) -> some View {
        _wrap { n, _ in n }
    }
}
