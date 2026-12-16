// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of SwiftUI as macOS 14 declares it (freemac 1.431), written in
// Ferry's own words, for apps that could not start without the names:
//   inspector, inspectorColumnWidth   a panel at the window's trailing
//                                     side, shown while a binding is true
//   Transition.body(content:phase:), TransitionPhase, TransitionProperties
//                                     transitions of an app's own, drawn
//                                     from the opacity, scale and offset
//                                     their phases ask for; blurReplace
//   VisualEffect, EmptyVisualEffect, visualEffect, scrollTransition,
//   ScrollTransitionPhase, ScrollTransitionConfiguration
//                                     effects worked out from a view's
//                                     place, drawn as the view settles
//   scrollTargetBehavior, scrollTargetLayout, paging and viewAligned,
//   sensoryFeedback, geometryGroup, typesettingLanguage,
//   contentTransition                 taken: a PC has no haptics, and
//                                     scroll views stop where they're put
import AppKit
import Foundation

// ---- inspector

/// How wide an inspector would like to be, read off the view it shows.
protocol _InspectorWidth { var _inspectorWidth: CGFloat { get } }

/// A view with the width its inspector column is given.
public struct _InspectorWidthView<Content: View>: View, _InspectorWidth {
    var content: Content
    var width: CGFloat
    var _inspectorWidth: CGFloat { width }
    public var body: some View { content }
}

extension View {
    /// Shows the content in a column at the trailing side while
    /// isPresented is true, with a line between, as a Mac's inspector.
    public func inspector<V: View>(isPresented: Binding<Bool>, @ViewBuilder content: () -> V) -> some View {
        let panel = content()
        let width = (panel as? _InspectorWidth)?._inspectorWidth ?? 270
        let shown = isPresented.wrappedValue
        return HStack(spacing: 0) {
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
            if shown {
                Divider()
                panel.frame(width: width).frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
    public func inspectorColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View {
        _InspectorWidthView(content: self, width: ideal)
    }
    public func inspectorColumnWidth(_ width: CGFloat) -> some View {
        _InspectorWidthView(content: self, width: width)
    }
}

// ---- transitions of an app's own

/// Where a view is in its coming or going.
public enum TransitionPhase: Hashable, Sendable {
    case willAppear, identity, didDisappear
    public var isIdentity: Bool { self == .identity }
    /// -1 coming in, 0 shown, 1 going out.
    public var value: Double { self == .willAppear ? -1 : self == .identity ? 0 : 1 }
}

/// What a transition does besides changing the look.
public struct TransitionProperties: Sendable {
    public var hasMotion: Bool
    public init(hasMotion: Bool = true) { self.hasMotion = hasMotion }
}

/// The parts a transition's look at one phase comes to: how see-through,
/// how large and how far moved; read from the modifiers its body puts on
/// its content.
func _transitionParts<T: Transition>(_ t: T, _ phase: TransitionPhase) -> [_TransitionPart] {
    let look = t.body(content: PlaceholderContentView<T>(AnyView(EmptyView())), phase: phase)
    var parts: [_TransitionPart] = []
    var node: Any = look
    for _ in 0..<16 {
        let m = Mirror(reflecting: node)
        guard let content = m.descendant("content"), let modifier = m.descendant("modifier") else {
            // Through an if or a switch in the body, to the branch it took.
            guard m.children.count == 1, let only = m.children.first else { break }
            node = only.value
            continue
        }
        switch modifier {
        case let o as _OpacityEffect where o.opacity < 0.99: parts.append(.opacity)
        case let s as _ScaleEffect where abs(s.scale.width - 1) > 0.01 || abs(s.scale.height - 1) > 0.01:
            parts.append(.scale(s.scale.width, s.anchor))
        case let o as _OffsetEffect where o.offset != .zero: parts.append(.offset(o.offset))
        default: break
        }
        node = content
    }
    return parts
}

/// A view blurred and faded as it comes and goes.
public struct BlurReplaceTransition: Transition {
    public struct Configuration: Equatable {
        var up: Bool
        public static var downUp: Configuration { Configuration(up: false) }
        public static var upUp: Configuration { Configuration(up: true) }
    }
    public var configuration: Configuration
    public init(configuration: Configuration) { self.configuration = configuration }
    public func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0).scaleEffect(phase.isIdentity ? 1 : 0.8)
    }
}

extension BlurReplaceTransition: _TransitionParts {
    var _any: AnyTransition { AnyTransition.opacity.combined(with: .scale(scale: 0.8)) }
}

extension Transition where Self == BlurReplaceTransition {
    public static var blurReplace: BlurReplaceTransition { BlurReplaceTransition(configuration: .downUp) }
    public static func blurReplace(_ config: BlurReplaceTransition.Configuration = .downUp) -> BlurReplaceTransition {
        BlurReplaceTransition(configuration: config)
    }
}

// ---- visual effects

/// One change a visual effect makes to how its view is drawn.
enum _VisualOp {
    case offset(CGSize)
    case scale(CGSize, UnitPoint)
    case rotation(Angle, UnitPoint)
    case opacity(Double)
    case blur(CGFloat)
    case brightness(Double)
    case contrast(Double)
    case saturation(Double)
    case grayscale(Double)
    case hue(Angle)
}

protocol _VisualOps { var _ops: [_VisualOp] { get } }

/// Changes to how a view is drawn that leave its layout alone, which an
/// app works out from its place or from how far it is through a scroll.
public protocol VisualEffect: Sendable, Animatable {}

/// A visual effect that changes nothing, which effects start from.
public struct EmptyVisualEffect: VisualEffect, _VisualOps {
    public init() {}
    var _ops: [_VisualOp] { [] }
}

/// Visual effects one after another.
public struct _VisualEffects: VisualEffect, _VisualOps, @unchecked Sendable {
    var _ops: [_VisualOp]
}

extension VisualEffect {
    func _adding(_ op: _VisualOp) -> _VisualEffects {
        _VisualEffects(_ops: ((self as? _VisualOps)?._ops ?? []) + [op])
    }
    public func offset(_ offset: CGSize) -> some VisualEffect { _adding(.offset(offset)) }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some VisualEffect { _adding(.offset(CGSize(width: x, height: y))) }
    public func scaleEffect(_ scale: CGSize, anchor: UnitPoint = .center) -> some VisualEffect { _adding(.scale(scale, anchor)) }
    public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some VisualEffect {
        _adding(.scale(CGSize(width: s, height: s), anchor))
    }
    public func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some VisualEffect {
        _adding(.scale(CGSize(width: x, height: y), anchor))
    }
    public func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some VisualEffect { _adding(.rotation(angle, anchor)) }
    public func opacity(_ opacity: Double) -> some VisualEffect { _adding(.opacity(opacity)) }
    public func blur(radius: CGFloat, opaque: Bool = false) -> some VisualEffect { _adding(.blur(radius)) }
    public func brightness(_ amount: Double) -> some VisualEffect { _adding(.brightness(amount)) }
    public func contrast(_ amount: Double) -> some VisualEffect { _adding(.contrast(amount)) }
    public func saturation(_ amount: Double) -> some VisualEffect { _adding(.saturation(amount)) }
    public func grayscale(_ amount: Double) -> some VisualEffect { _adding(.grayscale(amount)) }
    public func hueRotation(_ angle: Angle) -> some VisualEffect { _adding(.hue(angle)) }
}

/// A view drawn with a visual effect's changes.
func _drawn<E: VisualEffect>(_ view: AnyView, _ effect: E) -> AnyView {
    var v = view
    for op in (effect as? _VisualOps)?._ops ?? [] {
        switch op {
        case .offset(let d): v = AnyView(v.offset(d))
        case .scale(let s, let a): v = AnyView(v.scaleEffect(s, anchor: a))
        case .rotation(let r, let a): v = AnyView(v.rotationEffect(r, anchor: a))
        case .opacity(let o): v = AnyView(v.opacity(o))
        case .blur(let r): v = AnyView(v.blur(radius: r))
        case .brightness(let b): v = AnyView(v.brightness(b))
        case .contrast(let c): v = AnyView(v.contrast(c))
        case .saturation(let s): v = AnyView(v.saturation(s))
        case .grayscale(let g): v = AnyView(v.grayscale(g))
        case .hue(let h): v = AnyView(v.hueRotation(h))
        }
    }
    return v
}

/// Where a view is as it scrolls past an edge of its scroll view.
public enum ScrollTransitionPhase: Hashable, Sendable {
    case topLeading, identity, bottomTrailing
    public var isIdentity: Bool { self == .identity }
    public var value: Double { self == .topLeading ? -1 : self == .identity ? 0 : 1 }
}

/// When a scroll transition takes effect, and how it animates.
public struct ScrollTransitionConfiguration: Sendable {
    var _animated: Bool
    public static var identity: ScrollTransitionConfiguration { ScrollTransitionConfiguration(_animated: false) }
    public static var animated: ScrollTransitionConfiguration { ScrollTransitionConfiguration(_animated: true) }
    public static func animated(_ animation: Animation = .default) -> ScrollTransitionConfiguration {
        ScrollTransitionConfiguration(_animated: true)
    }
    public static var interactive: ScrollTransitionConfiguration { ScrollTransitionConfiguration(_animated: false) }
    public static func interactive(timingCurve: UnitCurve = .easeInOut) -> ScrollTransitionConfiguration {
        ScrollTransitionConfiguration(_animated: false)
    }
    public func animation(_ animation: Animation) -> ScrollTransitionConfiguration { self }
    public func threshold(_ threshold: ScrollTransitionConfiguration.Threshold) -> ScrollTransitionConfiguration { self }

    /// How much of a view must show for it to count as shown.
    public struct Threshold: Sendable {
        var _amount: Double
        public static var visible: Threshold { Threshold(_amount: 0) }
        public static var hidden: Threshold { Threshold(_amount: 1) }
        public static var centered: Threshold { Threshold(_amount: 0.5) }
        public static func visible(_ amount: Double) -> Threshold { Threshold(_amount: amount) }
        public func interpolated(towards other: Threshold, amount: Double) -> Threshold {
            Threshold(_amount: _amount + (other._amount - _amount) * amount)
        }
        public func inset(by distance: Double) -> Threshold { self }
    }
}

extension View {
    /// Draws the view with an effect worked out from its geometry.
    public func visualEffect(_ effect: @escaping @Sendable (EmptyVisualEffect, GeometryProxy) -> some VisualEffect) -> some View {
        _VisualEffectView(content: AnyView(self), effect: { _drawn($0, effect(EmptyVisualEffect(), $1)) })
    }

    /// Draws the view with an effect for how far it is past an edge of its
    /// scroll view; Ferry draws views as they look fully in view.
    public func scrollTransition(_ configuration: ScrollTransitionConfiguration = .interactive, axis: Axis? = nil,
                                 transition: @escaping @Sendable (EmptyVisualEffect, ScrollTransitionPhase) -> some VisualEffect) -> some View {
        _drawn(AnyView(self), transition(EmptyVisualEffect(), .identity))
    }
    public func scrollTransition(topLeading: ScrollTransitionConfiguration, bottomTrailing: ScrollTransitionConfiguration,
                                 axis: Axis? = nil,
                                 transition: @escaping @Sendable (EmptyVisualEffect, ScrollTransitionPhase) -> some VisualEffect) -> some View {
        _drawn(AnyView(self), transition(EmptyVisualEffect(), .identity))
    }
}

/// A view whose effect is worked out from the room it has.
struct _VisualEffectView: View {
    var content: AnyView
    var effect: (AnyView, GeometryProxy) -> AnyView
    var body: some View {
        content.hidden().overlay(GeometryReader { proxy in effect(content, proxy) })
    }
}

// ---- taken

/// How a scroll view settles after a scroll.
public protocol ScrollTargetBehavior {}

public struct PagingScrollTargetBehavior: ScrollTargetBehavior {
    public init() {}
}

public struct ViewAlignedScrollTargetBehavior: ScrollTargetBehavior {
    public struct LimitBehavior {
        public static var automatic: LimitBehavior { LimitBehavior() }
        public static var always: LimitBehavior { LimitBehavior() }
        public static var never: LimitBehavior { LimitBehavior() }
    }
    public init(limitBehavior: LimitBehavior = .automatic) {}
}

extension ScrollTargetBehavior where Self == PagingScrollTargetBehavior {
    public static var paging: PagingScrollTargetBehavior { PagingScrollTargetBehavior() }
}

extension ScrollTargetBehavior where Self == ViewAlignedScrollTargetBehavior {
    public static var viewAligned: ViewAlignedScrollTargetBehavior { ViewAlignedScrollTargetBehavior() }
    public static func viewAligned(limitBehavior: ViewAlignedScrollTargetBehavior.LimitBehavior) -> ViewAlignedScrollTargetBehavior {
        ViewAlignedScrollTargetBehavior(limitBehavior: limitBehavior)
    }
}

/// Feedback a device gives by touch; a PC gives none.
public struct SensoryFeedback: Equatable, Sendable {
    var _kind: Int
    public static let success = SensoryFeedback(_kind: 0)
    public static let warning = SensoryFeedback(_kind: 1)
    public static let error = SensoryFeedback(_kind: 2)
    public static let selection = SensoryFeedback(_kind: 3)
    public static let increase = SensoryFeedback(_kind: 4)
    public static let decrease = SensoryFeedback(_kind: 5)
    public static let start = SensoryFeedback(_kind: 6)
    public static let stop = SensoryFeedback(_kind: 7)
    public static let alignment = SensoryFeedback(_kind: 8)
    public static let levelChange = SensoryFeedback(_kind: 9)
    public static let impact = SensoryFeedback(_kind: 10)
    public static func impact(weight: Weight = .medium, intensity: Double = 1.0) -> SensoryFeedback { SensoryFeedback(_kind: 10) }
    public static func impact(flexibility: Flexibility, intensity: Double = 1.0) -> SensoryFeedback { SensoryFeedback(_kind: 10) }
    public struct Weight: Equatable, Sendable {
        var _w: Int
        public static let light = Weight(_w: 0)
        public static let medium = Weight(_w: 1)
        public static let heavy = Weight(_w: 2)
    }
    public struct Flexibility: Equatable, Sendable {
        var _f: Int
        public static let rigid = Flexibility(_f: 0)
        public static let solid = Flexibility(_f: 1)
        public static let soft = Flexibility(_f: 2)
    }
}

extension View {
    public func scrollTargetBehavior(_ behavior: some ScrollTargetBehavior) -> some View { self }
    public func scrollTargetLayout(isEnabled: Bool = true) -> some View { self }
    public func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View { self }
    public func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                                              condition: @escaping (T, T) -> Bool) -> some View { self }
    public func sensoryFeedback<T: Equatable>(trigger: T, _ feedback: @escaping (T, T) -> SensoryFeedback?) -> some View { self }
    public func geometryGroup() -> some View { self }
    /// How a view's own content changes, such as a number counting up;
    /// Ferry shows the new content at once.
    public func contentTransition(_ transition: ContentTransition) -> some View { self }
    public func typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> some View { self }
}
