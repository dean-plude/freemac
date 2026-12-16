// SPDX-License-Identifier: GPL-3.0-or-later
//
// Effects and the modifiers a Mac's SwiftUI writes them as (freemac 1.280),
// with the names, shapes and fields Apple's SwiftUI documentation and an
// app built against it give them: an app built for a Mac makes most of its
// modifiers itself, inlined from SwiftUI's interface, as one of these types
// around its view, so Ferry's have to be laid out the same way. The names
// and layouts come from the app's own list of what it calls and from
// OpenSwiftUI (MIT), written from the public interface; nothing here is
// Apple's.
//
// Ferry draws few of them: an opacity is the views' own, hidden hides,
// overlays and backgrounds are layered; offsets, scaling, rotation, blurs,
// shadows, clipping and animation are taken and the views drawn as they are.

import AppKit

// ---- geometry

/// A point in a view's room, as fractions of its width and height.
@frozen public struct UnitPoint: Hashable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    @inlinable public init() { self.init(x: 0, y: 0) }
    @inlinable public init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }
    public static let zero = UnitPoint(x: 0, y: 0)
    public static let center = UnitPoint(x: 0.5, y: 0.5)
    public static let leading = UnitPoint(x: 0, y: 0.5)
    public static let trailing = UnitPoint(x: 1, y: 0.5)
    public static let top = UnitPoint(x: 0.5, y: 0)
    public static let bottom = UnitPoint(x: 0.5, y: 1)
    public static let topLeading = UnitPoint(x: 0, y: 0)
    public static let topTrailing = UnitPoint(x: 1, y: 0)
    public static let bottomLeading = UnitPoint(x: 0, y: 1)
    public static let bottomTrailing = UnitPoint(x: 1, y: 1)
}

/// An angle, in radians.
@frozen public struct Angle: Hashable, Comparable, Sendable {
    public var radians: Double
    @inlinable public var degrees: Double {
        get { radians * (180.0 / .pi) }
        set { radians = newValue * (.pi / 180.0) }
    }
    @inlinable public init() { self.init(radians: 0) }
    @inlinable public init(radians: Double) { self.radians = radians }
    @inlinable public init(degrees: Double) { self.init(radians: degrees * (.pi / 180.0)) }
    @inlinable public static func radians(_ radians: Double) -> Angle { Angle(radians: radians) }
    @inlinable public static func degrees(_ degrees: Double) -> Angle { Angle(degrees: degrees) }
    @inlinable public static func < (a: Angle, b: Angle) -> Bool { a.radians < b.radians }
    public static let zero = Angle()
}

/// The two edges across or down a view.
@frozen public enum VerticalEdge: Int8, Hashable, CaseIterable, Codable, Sendable {
    case top, bottom
    @frozen public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }
        public static let top = Set(.top)
        public static let bottom = Set(.bottom)
        public static let all: Set = [.top, .bottom]
        public init(_ e: VerticalEdge) { self.init(rawValue: 1 << e.rawValue) }
    }
}

@frozen public enum HorizontalEdge: Int8, Hashable, CaseIterable, Codable, Sendable {
    case leading, trailing
    @frozen public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }
        public static let leading = Set(.leading)
        public static let trailing = Set(.trailing)
        public static let all: Set = [.leading, .trailing]
        public init(_ e: HorizontalEdge) { self.init(rawValue: 1 << e.rawValue) }
    }
}

/// Whether something is shown, hidden, or as the system chooses.
@frozen public enum Visibility: Hashable, CaseIterable, Sendable { case automatic, visible, hidden }

/// How text lines up across the room it is given.
@frozen public enum TextAlignment: Hashable, CaseIterable, Sendable { case leading, center, trailing }

/// How a view fills the room an aspect ratio gives it.
@frozen public enum ContentMode: Hashable, CaseIterable, Sendable { case fit, fill }

/// The parts of a window's edges a view can draw under.
@frozen public struct SafeAreaRegions: OptionSet, Sendable {
    public let rawValue: UInt
    @inlinable public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let container = SafeAreaRegions(rawValue: 1 << 0)
    public static let keyboard = SafeAreaRegions(rawValue: 1 << 1)
    public static let all = SafeAreaRegions(rawValue: .max)
}

/// How a view's colours are mixed with what is behind it.
public enum BlendMode: Hashable, Sendable {
    case normal, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight
    case difference, exclusion, hue, saturation, color, luminosity, sourceAtop, destinationOver, destinationOut
    case plusDarker, plusLighter
}

// ---- animations and transitions (taken: views change at once)

@usableFromInline class AnimationBoxBase: @unchecked Sendable {
    let duration: Double
    /// How the change moves along: 0 ease in and out, 1 linear, 2 ease in,
    /// 3 ease out, 4 a spring (freemac 1.426), 5 the Bézier curve in
    /// `bezier` (freemac 1.437).
    let curve: Int
    let bezier: UnitCurve?
    let delay: Double
    let damping: Double
    /// How many times it runs (0 for ever), and whether every other run
    /// goes back (freemac 1.428).
    let repeats: Int
    let autoreverses: Bool
    init(duration: Double, curve: Int = 0, delay: Double = 0, damping: Double = 1,
         repeats: Int = 1, autoreverses: Bool = false, bezier: UnitCurve? = nil) {
        self.duration = duration; self.curve = curve; self.delay = delay; self.damping = damping
        self.repeats = repeats; self.autoreverses = autoreverses; self.bezier = bezier
    }
}

/// How a change is animated: Ferry draws views moving, growing, turning
/// and fading over the animation's time, along its curve (freemac 1.426;
/// before, it made every change at once).
@frozen public struct Animation: Equatable, Sendable {
    @usableFromInline var box: AnimationBoxBase
    init(duration: Double, curve: Int = 0, delay: Double = 0, damping: Double = 1,
         repeats: Int = 1, autoreverses: Bool = false, bezier: UnitCurve? = nil) {
        box = AnimationBoxBase(duration: duration, curve: curve, delay: delay, damping: damping,
                               repeats: repeats, autoreverses: autoreverses, bezier: bezier)
    }
    func with(duration: Double? = nil, delay: Double? = nil, repeats: Int? = nil, autoreverses: Bool? = nil) -> Animation {
        Animation(duration: duration ?? box.duration, curve: box.curve, delay: delay ?? box.delay, damping: box.damping,
                  repeats: repeats ?? box.repeats, autoreverses: autoreverses ?? box.autoreverses, bezier: box.bezier)
    }
    public static func == (a: Animation, b: Animation) -> Bool { a.box === b.box }
    public static let `default` = Animation(duration: 0.35, curve: 4, damping: 1)
    public static let linear = Animation(duration: 0.35, curve: 1)
    public static let easeIn = Animation(duration: 0.35, curve: 2)
    public static let easeOut = Animation(duration: 0.35, curve: 3)
    public static let easeInOut = Animation(duration: 0.35, curve: 0)
    public static var spring: Animation { Animation(duration: 0.5, curve: 4, damping: 1) }
    public static func linear(duration: Double) -> Animation { Animation(duration: duration, curve: 1) }
    public static func easeIn(duration: Double) -> Animation { Animation(duration: duration, curve: 2) }
    public static func easeOut(duration: Double) -> Animation { Animation(duration: duration, curve: 3) }
    public static func easeInOut(duration: Double) -> Animation { Animation(duration: duration, curve: 0) }
    public static func spring(response: Double = 0.55, dampingFraction: Double = 0.825,
                              blendDuration: Double = 0) -> Animation {
        Animation(duration: response, curve: 4, damping: dampingFraction)
    }
    public static func interactiveSpring(response: Double = 0.15, dampingFraction: Double = 0.86,
                                         blendDuration: Double = 0.25) -> Animation {
        Animation(duration: response, curve: 4, damping: dampingFraction)
    }
    public func delay(_ delay: Double) -> Animation { with(delay: box.delay + max(0, delay)) }
    public func speed(_ speed: Double) -> Animation {
        guard speed > 0, speed.isFinite else { return self }
        return with(duration: box.duration / speed, delay: box.delay / speed)
    }
    /// Runs the change this many times, going back every other time when
    /// it autoreverses, and then shows its end (freemac 1.428).
    public func repeatCount(_ repeatCount: Int, autoreverses: Bool = true) -> Animation {
        with(repeats: max(1, repeatCount), autoreverses: autoreverses)
    }
    /// Runs the change over and over, such as a pulsing dot or a turning
    /// spinner, until the view changes again (freemac 1.428).
    public func repeatForever(autoreverses: Bool = true) -> Animation { with(repeats: 0, autoreverses: autoreverses) }
}

/// Runs the body, as a change made with an animation: the views it
/// changes are drawn changing over the animation's time (freemac 1.426).
/// Changes made in two withAnimation calls one after the other each move
/// with their own animation (freemac 1.437).
public func withAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
    if _Animator.kept { Scheduler.shared.drainNow() }
    let was = _Animator.requested
    _Animator.requested = animation
    defer { _Animator.keep(animation, replacing: was) }
    return try body()
}

extension Transaction {
    /// The animation a change is made with; Ferry keeps it and makes the change at once.
    public var animation: Animation? {
        get { plist.values["animation"] as? Animation }
        set { plist.values["animation"] = newValue }
    }
    public init(animation: Animation?) {
        self.init()
        self.animation = animation
    }
    public var disablesAnimations: Bool {
        get { plist.values["disablesAnimations"] as? Bool ?? false }
        set { plist.values["disablesAnimations"] = newValue }
    }
}

/// One part of how a view comes or goes (freemac 1.427).
enum _TransitionPart {
    case opacity
    case scale(CGFloat, UnitPoint)
    case offset(CGSize)
    case move(Edge)
}

@usableFromInline class AnyTransitionBox: @unchecked Sendable {
    let insertion: [_TransitionPart]
    let removal: [_TransitionPart]
    let animation: Animation?
    init(_ insertion: [_TransitionPart] = [], _ removal: [_TransitionPart]? = nil, animation: Animation? = nil) {
        self.insertion = insertion; self.removal = removal ?? insertion; self.animation = animation
    }
}

/// How a view comes and goes: when an animated change adds or takes away
/// a view, Ferry draws it fading, growing or shrinking, or sliding in from
/// an edge or out to one (freemac 1.427; before, at once).
@frozen public struct AnyTransition {
    @usableFromInline var box: AnyTransitionBox
    init(_ insertion: [_TransitionPart] = [], _ removal: [_TransitionPart]? = nil, animation: Animation? = nil) {
        box = AnyTransitionBox(insertion, removal, animation: animation)
    }
    public static let identity = AnyTransition()
    public static let opacity = AnyTransition([.opacity])
    public static let slide = AnyTransition([.move(.leading)], [.move(.trailing)])
    public static let scale = AnyTransition([.scale(0, .center)])
    public static func move(edge: Edge) -> AnyTransition { AnyTransition([.move(edge)]) }
    public static func offset(_ offset: CGSize) -> AnyTransition { AnyTransition([.offset(offset)]) }
    public static func offset(x: CGFloat = 0, y: CGFloat = 0) -> AnyTransition { offset(CGSize(width: x, height: y)) }
    public static func scale(scale: CGFloat, anchor: UnitPoint = .center) -> AnyTransition {
        AnyTransition([.scale(scale, anchor)])
    }
    public static func push(from edge: Edge) -> AnyTransition {
        let other: Edge = edge == .leading ? .trailing : edge == .trailing ? .leading : edge == .top ? .bottom : .top
        return AnyTransition([.move(edge), .opacity], [.move(other), .opacity])
    }
    public static func asymmetric(insertion: AnyTransition, removal: AnyTransition) -> AnyTransition {
        AnyTransition(insertion.box.insertion, removal.box.removal,
                      animation: insertion.box.animation ?? removal.box.animation)
    }
    /// A transition of the app's own modifiers: Ferry fades the view.
    public static func modifier<E: ViewModifier>(active: E, identity: E) -> AnyTransition { .opacity }
    public func combined(with other: AnyTransition) -> AnyTransition {
        AnyTransition(box.insertion + other.box.insertion, box.removal + other.box.removal,
                      animation: box.animation ?? other.box.animation)
    }
    public func animation(_ animation: Animation?) -> AnyTransition {
        AnyTransition(box.insertion, box.removal, animation: animation)
    }
}

// ---- traits a view carries for its container

public struct ZIndexTraitKey: _ViewTraitKey { public static var defaultValue: Double { 0 } }
public struct LayoutPriorityTraitKey: _ViewTraitKey { public static var defaultValue: Double { 0 } }
public struct TransitionTraitKey: _ViewTraitKey { public static var defaultValue: AnyTransition { .opacity } }
public struct ListRowInsetsTraitKey: _ViewTraitKey { public static var defaultValue: EdgeInsets? { nil } }
public struct ListRowBackgroundTraitKey: _ViewTraitKey { public static var defaultValue: AnyView? { nil } }
public struct OnDeleteTraitKey: _ViewTraitKey { public static var defaultValue: ((IndexSet) -> Void)? { nil } }
public struct OnMoveTraitKey: _ViewTraitKey { public static var defaultValue: ((IndexSet, Int) -> Void)? { nil } }

// ---- effects: the modifier types

/// A modifier Ferry draws its content plainly for.
protocol _PassThroughModifier: _PrimitiveModifier {}
extension _PassThroughModifier {
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode { cx.resolve(content, at: 0) }
}

/// A modifier that changes each node of its content.
func _eachNode(_ n: RNode, _ f: (RNode) -> Void) {
    f(n)
    for c in n.children { _eachNode(c, f) }
}

@frozen public struct _OffsetEffect: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var offset: CGSize
    @inlinable public init(offset: CGSize) { self.offset = offset }
    /// Its content, moved where it is drawn but laid out where it was, in a
    /// node of its own so a list of views moves together (freemac 1.399).
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let inner = cx.resolve(content, at: 0)
        guard offset != .zero, offset.width.isFinite, offset.height.isFinite else { return inner }
        let n = RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [inner])
        n.shift = offset
        return n
    }
}

@frozen public struct _ScaleEffect: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var scale: CGSize
    public var anchor: UnitPoint
    @inlinable public init(scale: CGSize, anchor: UnitPoint = .center) { self.scale = scale; self.anchor = anchor }
    /// Its content drawn larger or smaller about the anchor, laid out at
    /// its own size, so nothing around it moves (freemac 1.422; before,
    /// drawn at its own size). A mirror (a negative scale) is drawn unmirrored.
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let inner = cx.resolve(content, at: 0)
        let sx = abs(scale.width), sy = abs(scale.height)
        guard sx.isFinite, sy.isFinite, sx != 1 || sy != 1 else { return inner }
        let n = RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [inner])
        n.scale = CGSize(width: sx, height: sy)
        n.scaleAnchor = CGPoint(x: anchor.x, y: anchor.y)
        return n
    }
}

@frozen public struct _RotationEffect: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var angle: Angle
    public var anchor: UnitPoint
    @inlinable public init(angle: Angle, anchor: UnitPoint = .center) { self.angle = angle; self.anchor = anchor }
    /// Its content drawn turned clockwise about the anchor, laid out as it
    /// was, so nothing around it moves (freemac 1.424; before, drawn the
    /// right way up).
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        // the whole angle, whole turns included, so that a spinner turned
        // from 0 to 360 is drawn going round (1.428)
        cx.host.turns[cx.path] = CGFloat(angle.degrees)
        let inner = cx.resolve(content, at: 0)
        var a = CGFloat(angle.radians).truncatingRemainder(dividingBy: 2 * .pi)
        if abs(a) < 1e-6 || !a.isFinite { return inner }
        if abs(abs(a) - 2 * .pi) < 1e-6 { a = 0; return inner }
        let n = RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [inner])
        n.turn = a
        n.scaleAnchor = CGPoint(x: anchor.x, y: anchor.y)
        return n
    }
}

/// Views drawn see-through: the views' own opacity.
@frozen public struct _OpacityEffect: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var opacity: Double
    @inlinable public init(opacity: Double) { self.opacity = opacity }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let o = CGFloat(opacity)
        _eachNode(n) { $0.alpha *= o }
        return n
    }
}

/// A colour filter and a blur that views are drawn through (freemac
/// 1.425): a colour matrix of four rows of five, as AppKit's FerryFilter
/// takes it, and a blur's deviation in points.
struct _ViewFilter: Equatable {
    var matrix: [Double] = _ViewFilter.identity
    var blur: Double = 0
    static let identity: [Double] = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0]
    init(matrix: [Double] = _ViewFilter.identity, blur: Double = 0) { self.matrix = matrix; self.blur = blur }
    /// This filter applied after the inner one.
    func after(_ inner: _ViewFilter) -> _ViewFilter {
        var m = [Double](repeating: 0, count: 20)
        for r in 0..<4 {
            for c in 0..<5 {
                var t = c == 4 ? matrix[r * 5 + 4] : 0
                for k in 0..<4 { t += matrix[r * 5 + k] * inner.matrix[k * 5 + c] }
                m[r * 5 + c] = t
            }
        }
        return _ViewFilter(matrix: m, blur: (blur * blur + inner.blur * inner.blur).squareRoot())
    }
    var data: Data { (matrix + [blur]).withUnsafeBufferPointer { Data(buffer: $0) } }
    static func saturation(_ s: Double) -> _ViewFilter {
        let (lr, lg, lb) = (0.2126, 0.7152, 0.0722)
        return _ViewFilter(matrix: [
            lr + (1 - lr) * s, lg - lg * s, lb - lb * s, 0, 0,
            lr - lr * s, lg + (1 - lg) * s, lb - lb * s, 0, 0,
            lr - lr * s, lg - lg * s, lb + (1 - lb) * s, 0, 0,
            0, 0, 0, 1, 0])
    }
    static func hue(_ a: Double) -> _ViewFilter {
        let c = Double(cos(CGFloat(a))), s = Double(sin(CGFloat(a)))
        return _ViewFilter(matrix: [
            0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0, 0,
            0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0, 0,
            0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0, 0,
            0, 0, 0, 1, 0])
    }
    static func scale(_ r: Double, _ g: Double, _ b: Double, _ a: Double, plus o: Double = 0) -> _ViewFilter {
        _ViewFilter(matrix: [r, 0, 0, 0, o, 0, g, 0, 0, o, 0, 0, b, 0, o, 0, 0, 0, a, 0])
    }
}

/// Its content drawn through a filter, or as it is when the filter
/// changes nothing.
func _filtered(_ content: any View, _ cx: ResolveContext, _ f: _ViewFilter) -> RNode {
    let inner = cx.resolve(content, at: 0)
    if f == _ViewFilter() || !f.blur.isFinite || f.matrix.contains(where: { !$0.isFinite }) { return inner }
    let n = RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [inner])
    n.filter = f
    return n
}

/// Its content blurred (freemac 1.425; before, drawn sharp).
@frozen public struct _BlurEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var radius: CGFloat
    public var isOpaque: Bool
    @inlinable public init(radius: CGFloat, opaque: Bool) { self.radius = radius; self.isOpaque = opaque }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, _ViewFilter(blur: Double(max(0, radius))))
    }
}

/// Its content lighter or darker: the amount added to each colour (1.425).
@frozen public struct _BrightnessEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var amount: Double
    @inlinable public init(amount: Double) { self.amount = amount }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, .scale(1, 1, 1, 1, plus: amount))
    }
}

/// Its content with more or less contrast, about the middle grey (1.425).
@frozen public struct _ContrastEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var amount: Double
    @inlinable public init(amount: Double) { self.amount = amount }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, .scale(amount, amount, amount, 1, plus: 0.5 * (1 - amount)))
    }
}

/// A colour the view's colours are multiplied by (freemac 1.398, SwiftBar;
/// drawn so since 1.425).
@frozen public struct _ColorMultiplyEffect: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var color: Color
    @inlinable public init(color: Color) { self.color = color }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        guard let c = color.nsColor.usingColorSpaceName("NSDeviceRGBColorSpace") else { return cx.resolve(content, at: 0) }
        return _filtered(content, cx, .scale(Double(c.redComponent), Double(c.greenComponent),
                                              Double(c.blueComponent), Double(c.alphaComponent)))
    }
}

/// Its content in grey, all the way at 1 (1.425).
@frozen public struct _GrayscaleEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var amount: Double
    @inlinable public init(amount: Double) { self.amount = amount }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, .saturation(1 - min(1, max(0, amount))))
    }
}

/// Its content's colours stronger or weaker: 0 is grey, 1 as it is (1.425).
@frozen public struct _SaturationEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var amount: Double
    @inlinable public init(amount: Double) { self.amount = amount }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, .saturation(max(0, amount)))
    }
}

/// Its content's colours turned round the colour wheel (1.425).
@frozen public struct _HueRotationEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var angle: Angle
    @inlinable public init(angle: Angle) { self.angle = angle }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, .hue(angle.radians))
    }
}

/// Its content's colours inverted (1.425; before, an app using it didn't start).
@frozen public struct _ColorInvertEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    @inlinable public init() {}
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, .scale(-1, -1, -1, 1, plus: 1))
    }
}

/// Its content as a mask: black, as opaque as it is light (1.425).
@frozen public struct _LuminanceToAlphaEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    @inlinable public init() {}
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _filtered(content, cx, _ViewFilter(matrix: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                                                    0.2125, 0.7154, 0.0721, 0, 0]))
    }
}

@frozen public struct _ShadowEffect: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var color: Color
    public var radius: CGFloat
    public var offset: CGSize
    @inlinable public init(color: Color, radius: CGFloat, offset: CGSize) {
        self.color = color; self.radius = radius; self.offset = offset
    }
    /// Its content drawn with a shadow under it (freemac 1.423; before,
    /// with none): each view inside casts one, but not a view lying on
    /// another one inside, such as a card's text on the card, whose shadow
    /// on a Mac falls under the card.
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let inner = cx.resolve(content, at: 0)
        let ns = color.nsColor
        guard ns.alphaComponent > 0, radius >= 0 || offset != .zero else { return inner }
        let n = RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [inner])
        let sh = NSShadow()
        sh.shadowColor = ns
        sh.shadowBlurRadius = 2 * max(0, radius)    // as a layer's shadow radius is drawn
        sh.shadowOffset = NSSize(width: offset.width, height: -offset.height)   // up the screen
        n.shadow = sh
        return n
    }
}

@frozen public struct _BlendModeEffect: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var blendMode: BlendMode
    @inlinable public init(blendMode: BlendMode) { self.blendMode = blendMode }
    /// A view drawn under what is already there, .destinationOver, is
    /// hidden under what covers it; Ice draws a picker so, under its own
    /// look of it, and the picker still takes the clicks (freemac 1.286).
    /// The other modes draw the view as it is.
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        if blendMode == .destinationOver { _eachNode(n) { $0.alpha = 0 } }
        return n
    }
}

/// A view kept in its place but not drawn.
@frozen public struct _HiddenModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @inlinable public init() {}
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        _eachNode(n) { $0.alpha = 0; $0.enabled = false }
        return n
    }
}

@frozen public struct _FixedSizeLayout: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    @usableFromInline var horizontal: Bool
    @usableFromInline var vertical: Bool
    @inlinable public init(horizontal: Bool = true, vertical: Bool = true) {
        self.horizontal = horizontal; self.vertical = vertical
    }
    // a text kept at its own width doesn't wrap (freemac 1.283)
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        if horizontal { _eachNode(n) { $0.keepsWidth = true } }
        // a scroll view kept at its own height is as tall as what it
        // holds, as a Mac's is (freemac 1.367, for Clipy's settings)
        if vertical {
            n.fixesHeight = true
            func mark(_ m: RNode) {
                if case .scroll = m.kind { m.keepsHeight = true; return }
                m.children.forEach(mark)
            }
            mark(n)
        }
        // a frame with an ideal size keeps to it, as with no size proposed
        // (freemac 1.399: CodeEdit's panel tab bars, 40 points wide)
        let w = horizontal ? n.idealWidth : nil, h = vertical ? n.idealHeight : nil
        if w != nil || h != nil {
            return RNode(.frame(width: w, height: h, minWidth: nil, maxWidth: nil, minHeight: nil, maxHeight: nil,
                                alignment: .center), children: [n])
        }
        return n
    }
}

@frozen public struct _AspectRatioLayout: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var aspectRatio: CGFloat?
    public var contentMode: ContentMode
    @inlinable public init(aspectRatio: CGFloat? = nil, contentMode: ContentMode) {
        self.aspectRatio = aspectRatio; self.contentMode = contentMode
    }
    // the content is offered the largest (fit) or smallest (fill) size of
    // the ratio in what it is offered (freemac 1.305)
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _customLayoutNode(_AspectLayout(ratio: aspectRatio, fill: contentMode == .fill), cx.resolve(content, at: 0))
    }
}

/// How aspectRatio lays its content out: at the ratio given, or else at the
/// ratio of the content's own size.
struct _AspectLayout: Layout {
    var ratio: CGFloat?
    var fill: Bool

    func target(_ p: ProposedViewSize, _ v: LayoutSubview) -> CGSize {
        let ideal = v.sizeThatFits(.unspecified)
        let r = ratio ?? (ideal.height > 0 ? ideal.width / ideal.height : 0)
        guard r > 0, r.isFinite else { return v.sizeThatFits(p) }
        let w = p.width.flatMap { $0.isFinite ? $0 : nil }, h = p.height.flatMap { $0.isFinite ? $0 : nil }
        switch (w, h) {
        case let (w?, h?):
            return (h > 0 && w / h > r) != fill ? CGSize(width: h * r, height: h) : CGSize(width: w, height: w / r)
        case let (w?, nil): return CGSize(width: w, height: w / r)
        case let (nil, h?): return CGSize(width: h * r, height: h)
        default: return CGSize(width: ideal.width, height: ideal.width / r)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        return v.sizeThatFits(ProposedViewSize(target(proposal, v)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let v = subviews.first else { return }
        v.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                proposal: ProposedViewSize(target(ProposedViewSize(bounds.size), v)))
    }
}

@frozen public struct _SafeAreaIgnoringLayout: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var edges: Edge.Set
    @inlinable public init(edges: Edge.Set = .all) { self.edges = edges }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        _ignoringSafeArea(cx.resolve(content, at: 0), edges)
    }
}

@frozen public struct _SafeAreaRegionsIgnoringLayout: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var regions: SafeAreaRegions
    public var edges: Edge.Set
    @inlinable init(regions: SafeAreaRegions, edges: Edge.Set) { self.regions = regions; self.edges = edges }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        regions.contains(.container) ? _ignoringSafeArea(cx.resolve(content, at: 0), edges) : cx.resolve(content, at: 0)
    }
}

/// A node marked as reaching past the safe area along some edges; a group
/// is wrapped first so the mark isn't lost when it is flattened.
func _ignoringSafeArea(_ n: RNode, _ edges: Edge.Set) -> RNode {
    let m = n.flattened.count == 1 && n.flattened[0] === n ? n
        : RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [n])
    m.ignoredEdges |= edges.rawValue
    return m
}

/// Views that don't take clicks while it is false.
@frozen public struct _AllowsHitTestingModifier: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var allowsHitTesting: Bool
    @inlinable public init(allowsHitTesting: Bool) { self.allowsHitTesting = allowsHitTesting }
    /// Clicks go through to what is under it (freemac 1.286), as on Ice's
    /// titles drawn over the pickers they name.
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        if !allowsHitTesting { _eachNode(n) { $0.hitTesting = false } }
        return n
    }
}

/// Runs an action when the view is first shown, and another when it goes.
@frozen public struct _AppearanceActionModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var appear: (() -> Void)?
    public var disappear: (() -> Void)?
    @inlinable public init(appear: (() -> Void)? = nil, disappear: (() -> Void)? = nil) {
        self.appear = appear; self.disappear = disappear
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        if !slot.appeared, let appear {
            slot.appeared = true
            cx.host.appearHandlers.append(appear)
        }
        return n
    }
}

/// Changes the transaction the view's changes are made in.
@frozen public struct _TransactionModifier: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var transform: (inout Transaction) -> Void
    @inlinable public init(transform: @escaping (inout Transaction) -> Void) { self.transform = transform }
    /// A transaction that sets an animation animates every change of the
    /// views inside it, as .animation(_:) does; one that takes it away
    /// changes them at once (freemac 1.426).
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        var t = Transaction()
        t.animation = _Animator.requested
        transform(&t)
        if t.animation != _Animator.requested || t.disablesAnimations {
            cx.host.implicitAnimations[cx.path] = t.disablesAnimations ? .some(nil) : .some(t.animation)
        }
        return cx.resolve(content, at: 0)
    }
}

/// Changes to the views inside animated whenever the value changes
/// (freemac 1.426; before, made at once).
@frozen public struct _AnimationModifier<Value: Equatable>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var animation: Animation?
    public var value: Value
    @inlinable public init(animation: Animation?, value: Value) { self.animation = animation; self.value = value }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let key = cx.path
        if let old = cx.host.animationValues[key] as? Value, old != value {
            cx.host.implicitAnimations[key] = .some(animation)
        }
        cx.host.animationValues[key] = value
        return cx.resolve(content, at: 0)
    }
}

@frozen public struct _AnimationView<Content: Equatable & View>: View, _PrimitiveView {
    public typealias Body = Never
    public var content: Content
    public var animation: Animation?
    @inlinable public init(content: Content, animation: Animation?) { self.content = content; self.animation = animation }
    /// Animated whenever the view itself changes (1.426).
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let old = cx.host.animationValues[cx.path] as? Content, old != content {
            cx.host.implicitAnimations[cx.path] = .some(animation)
        }
        cx.host.animationValues[cx.path] = content
        return cx.resolve(content, at: 0)
    }
}

/// A view drawn inside a shape: the shapes, colours and gradients in it
/// are cut to the shape (freemac 1.305).
@frozen public struct _ClipEffect<ClipShape: Shape>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var shape: ClipShape
    public var style: FillStyle
    @inlinable public init(shape: ClipShape, style: FillStyle = FillStyle()) { self.shape = shape; self.style = style }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let shape = self.shape, eo = style.isEOFilled
        return _clipped(cx.resolve(content, at: 0)) { r in
            let b = shape.path(in: r).bezier
            if eo { b.windingRule = .evenOdd }
            return b
        }
    }
}

/// A node whose views are drawn inside a shape.
func _clipped(_ n: RNode, _ clip: @escaping (CGRect) -> NSBezierPath) -> RNode {
    let w = RNode(.zstack(.center), children: [n])
    w.clip = clip
    return w
}

/// A mask's shape, where the mask is one: what it fills, or the band its
/// line draws.
func _maskClip(_ mask: RNode) -> ((CGRect) -> NSBezierPath)? {
    func find(_ n: RNode) -> ShapeSpec? {
        if case .shape(let spec) = n.kind { return spec }
        for c in n.children { if let s = find(c) { return s } }
        return nil
    }
    guard let spec = find(mask) else { return nil }
    if spec.stroke == nil { return { r in spec.path(r).bezier } }
    let w = spec.lineWidth
    return { r in
        let outer = spec.inset ? r : r.insetBy(dx: -w / 2, dy: -w / 2)
        let inner = outer.insetBy(dx: w, dy: w)
        let b = spec.path(outer).bezier
        if inner.width > 0, inner.height > 0 { b.append(spec.path(inner).bezier) }
        b.windingRule = .evenOdd
        return b
    }
}

@frozen public struct _MaskEffect<Mask: View>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var mask: Mask
    @inlinable public init(mask: Mask) { self.mask = mask }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        guard let clip = _maskClip(cx.resolve(mask, at: 1)) else { return n }
        return _clipped(n, clip)
    }
}

/// A view drawn over this one, offered its size and placed by the alignment.
@frozen public struct _OverlayModifier<Overlay: View>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var overlay: Overlay
    public var alignment: Alignment
    @inlinable public init(overlay: Overlay, alignment: Alignment = .center) {
        self.overlay = overlay; self.alignment = alignment
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let o = _layer(cx.child("overlay").resolve(overlay), alignment)
        return RNode(.layered(primary: 0, alignment: alignment), children: [n, o])
    }
}

/// An overlay's or background's views: several are drawn one on another,
/// as in a ZStack, as on a Mac (freemac 1.305).
func _layer(_ n: RNode, _ alignment: Alignment) -> RNode {
    let kids = n.flattened
    return kids.count > 1 ? RNode(.zstack(alignment), children: kids) : n
}

/// A view drawn behind this one, offered its size and placed by the alignment.
@frozen public struct _BackgroundModifier<Background: View>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var background: Background
    public var alignment: Alignment
    @inlinable public init(background: Background, alignment: Alignment = .center) {
        self.background = background; self.alignment = alignment
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        if let c = background as? Color { return RNode(.background(c), children: [n]) }
        let b = _layer(cx.child("background").resolve(background), alignment)
        return RNode(.layered(primary: 1, alignment: alignment), children: [b, n])
    }
}

/// A view's background filled with a style: its colour, where it is one.
@frozen public struct _BackgroundStyleModifier<Style: ShapeStyle>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var style: Style
    public var ignoresSafeAreaEdges: Edge.Set
    @inlinable public init(style: Style, ignoresSafeAreaEdges: Edge.Set) {
        self.style = style; self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        guard let c = _color(of: style, cx.environment) else { return n }
        return RNode(.background(c), children: [n])
    }
}

@frozen public struct _OverlayStyleModifier<Style: ShapeStyle>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var style: Style
    public var ignoresSafeAreaEdges: Edge.Set
    @inlinable public init(style: Style, ignoresSafeAreaEdges: Edge.Set) {
        self.style = style; self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
    }
}

/// What text and shapes in the view are drawn with: its colour, where it is one.
@frozen public struct _ForegroundStyleModifier<Style: ShapeStyle>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var style: Style
    @inlinable public init(style: Style) { self.style = style }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        if let c = _color(of: style, cx.environment) { cx.environment.foreground = c }
        return cx.resolve(content, at: 0)
    }
}

@frozen public struct _ForegroundStyleModifier2<S1: ShapeStyle, S2: ShapeStyle>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var primary: S1
    public var secondary: S2
    @inlinable public init(primary: S1, secondary: S2) { self.primary = primary; self.secondary = secondary }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        if let c = _color(of: primary, cx.environment) { cx.environment.foreground = c }
        return cx.resolve(content, at: 0)
    }
}

@frozen public struct _ContentShapeModifier<ContentShape: Shape>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var shape: ContentShape
    public var eoFill: Bool
    @inlinable public init(shape: ContentShape, eoFill: Bool = false) { self.shape = shape; self.eoFill = eoFill }
}

@frozen public struct _CoordinateSpaceModifier<Name: Hashable>: ViewModifier, Equatable, _PrimitiveModifier {
    public typealias Body = Never
    public var name: Name
    @inlinable public init(name: Name) { self.name = name }
    /// Where the view is, for frames measured from it (1.434).
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let key = AnyHashable(name)
        _whenPlaced(n) { [weak host = cx.host] r in
            guard let host else { return }
            if host.namedSpaces[key] != r {
                host.namedSpaces[key] = r
                if host.namedSpacesRead { host.invalidate() }
            }
        }
        return n
    }
}

/// Tells f where a node is placed each layout, after anything already told;
/// a node only views stand in for (a group) tells it where its first view is.
func _whenPlaced(_ n: RNode, _ f: @escaping (CGRect) -> Void) {
    guard let target = n.flattened.first else { return }
    let before = target.onPlace
    target.onPlace = { r in before?(r); f(r) }
}

/// A view set along one of this view's edges (safeAreaInset): it takes its
/// own size along that edge, and the view beside it takes the rest, or all
/// of the room under it when it ignores the safe area there (freemac 1.399:
/// CodeEdit's tab bar over its editor).
@frozen public struct _InsetViewModifier<Content: View>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @usableFromInline var content: Content
    @usableFromInline var properties: (regions: SafeAreaRegions, spacing: CGFloat?, edge: Edge, alignmentKey: AlignmentKey)
    @inlinable public init(content: Content, regions: SafeAreaRegions, spacing: CGFloat?, edge: Edge, alignmentKey: AlignmentKey) {
        self.content = content
        self.properties = (regions, spacing, edge, alignmentKey)
    }
    func _resolve(_ main: any View, _ cx: ResolveContext) -> RNode {
        let zero = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        let n = cx.resolve(main, at: 0)
        let inset = cx.child("inset").resolve(content)
        let e = properties.edge
        let vertical = e == .top || e == .bottom
        let spacing = properties.spacing ?? 0
        let over = _ignoresEdge(n, Edge.Set(e))
        let mainBox = RNode(.padding(zero), children: [n]), insetBox = RNode(.padding(zero), children: [inset])
        // the inset's own extent along the edge's axis
        func extent(_ p: Proposal) -> CGSize {
            _insetSize(insetBox, vertical ? Proposal(p.width, nil) : Proposal(nil, p.height))
        }
        let layout = _CustomLayout(
            size: { p, _ in
                let i = extent(p)
                if vertical {
                    let along = i.height + spacing
                    let m = _LayoutEngine.size(mainBox, over ? p : Proposal(p.width, p.height.map { max(0, $0 - along) }))
                    return CGSize(width: max(m.width, i.width), height: over ? max(m.height, i.height) : m.height + along)
                }
                let along = i.width + spacing
                let m = _LayoutEngine.size(mainBox, over ? p : Proposal(p.width.map { max(0, $0 - along) }, p.height))
                return CGSize(width: over ? max(m.width, i.width) : m.width + along, height: max(m.height, i.height))
            },
            place: { r, _ in
                let i = extent(Proposal(r.width, r.height))
                var ir = r, mr = r
                switch e {
                case .top:
                    ir.size.height = min(i.height, r.height)
                    if !over { mr.origin.y += ir.height + spacing; mr.size.height = max(0, r.height - ir.height - spacing) }
                case .bottom:
                    ir.size.height = min(i.height, r.height); ir.origin.y = r.maxY - ir.height
                    if !over { mr.size.height = max(0, r.height - ir.height - spacing) }
                case .leading:
                    ir.size.width = min(i.width, r.width)
                    if !over { mr.origin.x += ir.width + spacing; mr.size.width = max(0, r.width - ir.width - spacing) }
                case .trailing:
                    ir.size.width = min(i.width, r.width); ir.origin.x = r.maxX - ir.width
                    if !over { mr.size.width = max(0, r.width - ir.width - spacing) }
                }
                _LayoutEngine.place(mainBox, mr)
                _LayoutEngine.place(insetBox, ir)
            })
        return RNode(.custom(layout), children: [mainBox, insetBox])
    }
}

/// Whether a node, or the one wrapper it sits in, ignores the safe area
/// along all of the given edges.
func _ignoresEdge(_ n: RNode, _ edges: Edge.Set) -> Bool {
    var c: RNode? = n
    while let x = c {
        if x.ignoredEdges & edges.rawValue == edges.rawValue { return true }
        c = _wrapped(x)
    }
    return false
}

/// The one node a group, a plain wrapper or an overlay's primary holds.
func _wrapped(_ n: RNode) -> RNode? {
    switch n.kind {
    case .group:
        let kids = n.children.flatMap { $0.flattened }
        return kids.count == 1 ? kids[0] : nil
    case .padding(let i) where i.top == 0 && i.left == 0 && i.bottom == 0 && i.right == 0:
        let kids = n.children.flatMap { $0.flattened }
        return kids.count == 1 ? kids[0] : nil
    case .layered(let primary, _):
        return primary < n.children.count ? n.children[primary] : nil
    default: return nil
    }
}

/// An inset's natural size: a GeometryReader in it, which would take any
/// room it is given, measures as what it holds.
func _insetSize(_ n: RNode, _ p: Proposal) -> CGSize {
    var c = n
    while true {
        if case .geometry = c.kind {
            var s = CGSize.zero
            for k in c.children.flatMap({ $0.flattened }) {
                let ks = _LayoutEngine.size(k, p)
                s = CGSize(width: max(s.width, ks.width), height: max(s.height, ks.height))
            }
            return CGSize(width: p.width ?? s.width, height: p.height ?? s.height)
        }
        guard let inner = _wrapped(c) else { return _LayoutEngine.size(n, p) }
        c = inner
    }
}

/// The same view in two places, moved from one to the other: a view that
/// takes another's place in an animated change comes from where that one
/// was, and one that is not the source takes the source's frame
/// (freemac 1.429; before, taken and left alone).
@frozen public struct _MatchedGeometryEffect<ID: Hashable>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var id: ID
    public var namespace: Namespace.ID
    public var args: (properties: MatchedGeometryProperties, anchor: UnitPoint, isSource: Bool)
    @inlinable public init(id: ID, namespace: Namespace.ID, properties: MatchedGeometryProperties,
                           anchor: UnitPoint, isSource: Bool) {
        self.id = id
        self.namespace = namespace
        self.args = (properties, anchor, isSource)
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        cx.host.matched.append(HostCore.Match(key: _MatchKey(namespace: namespace, id: AnyHashable(id)), path: cx.path,
                                              source: args.isSource, properties: args.properties, anchor: args.anchor,
                                              node: n))
        return n
    }
}

/// Which views are the same view: a name in a namespace.
struct _MatchKey: Hashable {
    var namespace: Namespace.ID
    var id: AnyHashable
}

@frozen public struct MatchedGeometryProperties: OptionSet, Sendable {
    public let rawValue: UInt32
    @inlinable public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let position = MatchedGeometryProperties(rawValue: 1 << 0)
    public static let size = MatchedGeometryProperties(rawValue: 1 << 1)
    public static let frame: MatchedGeometryProperties = [.position, .size]
}

/// A name for views that move between places together; each is its own.
@frozen @propertyWrapper public struct Namespace: DynamicProperty, Sendable {
    @usableFromInline var id: Int
    @inlinable public init() { id = 0 }
    nonisolated(unsafe) static var next = 1
    public var wrappedValue: ID {
        if id == 0 { Namespace.next += 1; return ID(id: Namespace.next) }
        return ID(id: id)
    }
    @frozen public struct ID: Hashable, Sendable { var id: Int }
}

/// A namespace keeps one name for as long as its view is there, as a
/// @State keeps its value (freemac 1.429; before, a new one each time).
extension Namespace: _AttachableProperty {
    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        if let kept = slot.values[key] as? _NamespaceName { id = kept.id; return }
        Namespace.next += 1
        let name = _NamespaceName(Namespace.next)
        slot.values[key] = name
        id = name.id
    }
}

final class _NamespaceName {
    let id: Int
    init(_ id: Int) { self.id = id }
}

/// Changes one value the view inherits.
@frozen public struct _EnvironmentKeyTransformModifier<Value>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var keyPath: WritableKeyPath<EnvironmentValues, Value>
    public var transform: (inout Value) -> Void
    @inlinable public init(keyPath: WritableKeyPath<EnvironmentValues, Value>, transform: @escaping (inout Value) -> Void) {
        self.keyPath = keyPath; self.transform = transform
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        transform(&cx.environment[keyPath: keyPath])
        return cx.resolve(content, at: 0)
    }
}

// ---- preferences: values a view passes up to its containers

/// A value views pass up to the views they are in.
public protocol PreferenceKey {
    associatedtype Value
    static var defaultValue: Value { get }
    static func reduce(value: inout Value, nextValue: () -> Value)
    static var _includesRemovedValues: Bool { get }
    static var _isReadableByHost: Bool { get }
    /// Whether two of the key's values are the same, so its readers need not change.
    static func _preferenceValuesEqual(_ lhs: Value, _ rhs: Value) -> Bool
}

extension PreferenceKey {
    public static func _preferenceValuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { false }
}

extension PreferenceKey where Value: Equatable {
    public static func _preferenceValuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

extension PreferenceKey where Value: ExpressibleByNilLiteral {
    public static var defaultValue: Value { nil }
}

extension PreferenceKey {
    public static var _includesRemovedValues: Bool { false }
    public static var _isReadableByHost: Bool { false }
}

/// The preferences a pass has seen, by key, and the actions waiting on them.
final class _PreferenceBox { var value: Any?; var last: Any? }

@frozen public struct _PreferenceWritingModifier<Key: PreferenceKey>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var value: Key.Value
    @inlinable public init(key: Key.Type = Key.self, value: Key.Value) { self.value = value }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        n.preferences[ObjectIdentifier(Key.self)] = value
        return n
    }
}

/// Calls the action with the value the view's content passes up, when it changes.
@frozen public struct _PreferenceActionModifier<Key: PreferenceKey>: ViewModifier, _PrimitiveModifier
    where Key.Value: Equatable {
    public typealias Body = Never
    public var action: (Key.Value) -> Void
    @inlinable public init(action: @escaping (Key.Value) -> Void) { self.action = action }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        var value = Key.defaultValue
        var first = true
        var unmeasured = cx.host.unmeasuredDepth > 0
        _eachNode(n) { node in
            if node.unmeasured { unmeasured = true }
            guard let v = node.preferences[ObjectIdentifier(Key.self)] as? Key.Value else { return }
            if first { value = v; first = false } else { Key.reduce(value: &value) { v } }
        }
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        let box = (slot.values[-8] as? _PreferenceBox) ?? _PreferenceBox()
        slot.values[-8] = box
        // A GeometryReader just put in place hasn't been given its size, so
        // what it would report is held back until it has, as SwiftUI works
        // out preferences after layout: reporting its zero size first made
        // Ice's settings switch between a scrolling and a plain form many
        // times a second, each change undoing the last (freemac 1.293).
        if !unmeasured, (box.last as? Key.Value) != value {
            if _traceInvalidate { fputs("swiftui: preference \(Key.self) now \(value)\n", stderr) }
            box.last = value
            let action = action
            let v = value
            cx.host.appearHandlers.append { action(v) }
        }
        return n
    }
}

// ---- tasks

@frozen public struct _TaskModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    nonisolated(unsafe) public var action: @Sendable () async -> Void
    public var priority: TaskPriority
    @inlinable public init(priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
        self.priority = priority; self.action = action
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let work = cx.host.slot(cx.path).work(-3)
        cx.host.visited.insert(cx.path)
        if work.task == nil {
            let action = action, priority = priority
            cx.host.appearHandlers.append { work.start(priority, action) }
        }
        return n
    }
}

@frozen public struct _TaskValueModifier<Value: Equatable>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    nonisolated(unsafe) public var action: @Sendable () async -> Void
    public var priority: TaskPriority
    public var value: Value
    @inlinable public init(value: Value, priority: TaskPriority, action: @escaping @Sendable () async -> Void) {
        self.action = action; self.priority = priority; self.value = value
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let work = cx.host.slot(cx.path).work(-3)
        cx.host.visited.insert(cx.path)
        if work.task == nil || (work.value as? Value) != value {
            work.value = value
            let action = action, priority = priority
            cx.host.appearHandlers.append { work.start(priority, action) }
        }
        return n
    }
}

// ---- the View methods that make them

extension View {
    @inlinable public func opacity(_ opacity: Double) -> some View { modifier(_OpacityEffect(opacity: opacity)) }
    @inlinable public func hidden() -> some View { modifier(_HiddenModifier()) }
    @inlinable public func offset(_ offset: CGSize) -> some View { modifier(_OffsetEffect(offset: offset)) }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View { offset(CGSize(width: x, height: y)) }
    @inlinable public func scaleEffect(_ scale: CGSize, anchor: UnitPoint = .center) -> some View {
        modifier(_ScaleEffect(scale: scale, anchor: anchor))
    }
    @inlinable public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some View {
        scaleEffect(CGSize(width: s, height: s), anchor: anchor)
    }
    public func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some View {
        scaleEffect(CGSize(width: x, height: y), anchor: anchor)
    }
    public func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some View {
        modifier(_RotationEffect(angle: angle, anchor: anchor))
    }
    public func blur(radius: CGFloat, opaque: Bool = false) -> some View {
        modifier(_BlurEffect(radius: radius, opaque: opaque))
    }
    @inlinable public func brightness(_ amount: Double) -> some View { modifier(_BrightnessEffect(amount: amount)) }
    @inlinable public func grayscale(_ amount: Double) -> some View { modifier(_GrayscaleEffect(amount: amount)) }
    @inlinable public func colorMultiply(_ color: Color) -> some View { modifier(_ColorMultiplyEffect(color: color)) }
    @inlinable public func saturation(_ amount: Double) -> some View { modifier(_SaturationEffect(amount: amount)) }
    @inlinable public func hueRotation(_ angle: Angle) -> some View { modifier(_HueRotationEffect(angle: angle)) }
    @inlinable public func contrast(_ amount: Double) -> some View { modifier(_ContrastEffect(amount: amount)) }
    @inlinable public func colorInvert() -> some View { modifier(_ColorInvertEffect()) }
    @inlinable public func luminanceToAlpha() -> some View { modifier(_LuminanceToAlphaEffect()) }
    @inlinable public func shadow(color: Color = Color(white: 0, opacity: 0.33), radius: CGFloat,
                                  x: CGFloat = 0, y: CGFloat = 0) -> some View {
        modifier(_ShadowEffect(color: color, radius: radius, offset: CGSize(width: x, height: y)))
    }
    public func blendMode(_ blendMode: BlendMode) -> some View { modifier(_BlendModeEffect(blendMode: blendMode)) }
    @inlinable public func fixedSize(horizontal: Bool, vertical: Bool) -> some View {
        modifier(_FixedSizeLayout(horizontal: horizontal, vertical: vertical))
    }
    @inlinable public func fixedSize() -> some View { fixedSize(horizontal: true, vertical: true) }
    @inlinable public func aspectRatio(_ aspectRatio: CGFloat? = nil, contentMode: ContentMode) -> some View {
        modifier(_AspectRatioLayout(aspectRatio: aspectRatio, contentMode: contentMode))
    }
    @inlinable public func aspectRatio(_ aspectRatio: CGSize, contentMode: ContentMode) -> some View {
        self.aspectRatio(aspectRatio.width / aspectRatio.height, contentMode: contentMode)
    }
    @inlinable public func scaledToFit() -> some View { aspectRatio(contentMode: .fit) }
    @inlinable public func scaledToFill() -> some View { aspectRatio(contentMode: .fill) }
    public func edgesIgnoringSafeArea(_ edges: Edge.Set) -> some View { modifier(_SafeAreaIgnoringLayout(edges: edges)) }
    public func ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View {
        modifier(_SafeAreaRegionsIgnoringLayout(regions: regions, edges: edges))
    }
    @inlinable public func allowsHitTesting(_ enabled: Bool) -> some View {
        modifier(_AllowsHitTestingModifier(allowsHitTesting: enabled))
    }
    @inlinable public func onAppear(perform action: (() -> Void)? = nil) -> some View {
        modifier(_AppearanceActionModifier(appear: action, disappear: nil))
    }
    @inlinable public func onDisappear(perform action: (() -> Void)? = nil) -> some View {
        modifier(_AppearanceActionModifier(appear: nil, disappear: action))
    }
    @inlinable public func transaction(_ transform: @escaping (inout Transaction) -> Void) -> some View {
        modifier(_TransactionModifier(transform: transform))
    }
    public func animation<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(_AnimationModifier(animation: animation, value: value))
    }
    @inlinable public func animation(_ animation: Animation?) -> some View {
        transaction { $0.animation = animation }
    }
    public func transition(_ t: AnyTransition) -> some View { _trait(TransitionTraitKey.self, t) }
    /// How the view comes and goes, as a transition type of its own (macOS 14).
    public func transition<T: Transition>(_ t: T) -> some View { _trait(TransitionTraitKey.self, AnyTransition(t)) }
    @inlinable public func zIndex(_ value: Double) -> some View { _trait(ZIndexTraitKey.self, value) }
    @inlinable public func layoutPriority(_ value: Double) -> some View { _trait(LayoutPriorityTraitKey.self, value) }
    @inlinable public func clipShape<S: Shape>(_ shape: S, style: FillStyle = FillStyle()) -> some View {
        modifier(_ClipEffect(shape: shape, style: style))
    }
    public func clipped(antialiased: Bool = false) -> some View {
        clipShape(Rectangle(), style: FillStyle(eoFill: false, antialiased: antialiased))
    }
    public func cornerRadius(_ radius: CGFloat, antialiased: Bool = true) -> some View {
        clipShape(RoundedRectangle(cornerRadius: radius), style: FillStyle(eoFill: false, antialiased: antialiased))
    }
    @inlinable public func mask<Mask: View>(_ mask: Mask) -> some View { modifier(_MaskEffect(mask: mask)) }
    @inlinable public func mask<Mask: View>(alignment: Alignment = .center, @ViewBuilder _ mask: () -> Mask) -> some View {
        modifier(_MaskAlignmentEffect(mask: mask(), alignment: alignment))
    }
    @inlinable public func overlay<Overlay: View>(_ overlay: Overlay, alignment: Alignment = .center) -> some View {
        modifier(_OverlayModifier(overlay: overlay, alignment: alignment))
    }
    public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        modifier(_OverlayModifier(overlay: content(), alignment: alignment))
    }
    @inlinable public func background<Background: View>(_ background: Background, alignment: Alignment = .center) -> some View {
        modifier(_BackgroundModifier(background: background, alignment: alignment))
    }
    public func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        modifier(_BackgroundModifier(background: content(), alignment: alignment))
    }
    @_disfavoredOverload
    public func background<S: ShapeStyle>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
        modifier(_BackgroundStyleModifier(style: style, ignoresSafeAreaEdges: edges))
    }
    @inlinable public func background(ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
        modifier(_BackgroundStyleModifier(style: BackgroundStyle(), ignoresSafeAreaEdges: edges))
    }
    @_disfavoredOverload
    public func overlay<S: ShapeStyle>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
        modifier(_OverlayStyleModifier(style: style, ignoresSafeAreaEdges: edges))
    }
    @inlinable public func foregroundStyle<S: ShapeStyle>(_ style: S) -> some View {
        modifier(_ForegroundStyleModifier(style: style))
    }
    @inlinable public func foregroundStyle<S1: ShapeStyle, S2: ShapeStyle>(_ primary: S1, _ secondary: S2) -> some View {
        modifier(_ForegroundStyleModifier2(primary: primary, secondary: secondary))
    }
    public func contentShape<S: Shape>(_ shape: S, eoFill: Bool = false) -> some View {
        modifier(_ContentShapeModifier(shape: shape, eoFill: eoFill))
    }
    public func coordinateSpace<T: Hashable>(name: T) -> some View { modifier(_CoordinateSpaceModifier(name: name)) }
    public func matchedGeometryEffect<ID: Hashable>(id: ID, in namespace: Namespace.ID,
                                                    properties: MatchedGeometryProperties = .frame,
                                                    anchor: UnitPoint = .center, isSource: Bool = true) -> some View {
        modifier(_MatchedGeometryEffect(id: id, namespace: namespace, properties: properties, anchor: anchor, isSource: isSource))
    }
    public func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center,
                                       spacing: CGFloat? = nil, @ViewBuilder content: () -> V) -> some View {
        modifier(_InsetViewModifier(content: content(), regions: .container, spacing: spacing,
                                    edge: edge == .top ? .top : .bottom, alignmentKey: alignment.key))
    }
    public func safeAreaInset<V: View>(edge: HorizontalEdge, alignment: VerticalAlignment = .center,
                                       spacing: CGFloat? = nil, @ViewBuilder content: () -> V) -> some View {
        modifier(_InsetViewModifier(content: content(), regions: .container, spacing: spacing,
                                    edge: edge == .leading ? .leading : .trailing, alignmentKey: alignment.key))
    }
    @inlinable public func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> some View {
        modifier(_PreferenceWritingModifier<K>(value: value))
    }
    public func onPreferenceChange<K: PreferenceKey>(_ key: K.Type = K.self,
                                                     perform action: @escaping (K.Value) -> Void) -> some View
        where K.Value: Equatable {
        modifier(_PreferenceActionModifier<K>(action: action))
    }
    @inlinable public func transformEnvironment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>,
                                                   transform: @escaping (inout V) -> Void) -> some View {
        modifier(_EnvironmentKeyTransformModifier(keyPath: keyPath, transform: transform))
    }
    @inlinable public func disabled(_ disabled: Bool) -> some View {
        modifier(_EnvironmentKeyTransformModifier(keyPath: \.isEnabled, transform: { $0 = $0 && !disabled }))
    }
    @inlinable public func task(priority: TaskPriority = .userInitiated,
                                _ action: @escaping @Sendable () async -> Void) -> some View {
        modifier(_TaskModifier(priority: priority, action: action))
    }
    public func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated,
                                   _ action: @escaping @Sendable () async -> Void) -> some View {
        modifier(_TaskValueModifier(value: value, priority: priority, action: action))
    }
}

/// The colour a shape style stands for, where it stands for one.
func _color<S: ShapeStyle>(of style: S, _ env: EnvironmentValues) -> Color? {
    if let c = style as? Color { return c }
    if let s = style as? _ColorStyle { return s._color(env) }
    return nil
}

/// Shape styles that are, for Ferry, one colour.
protocol _ColorStyle { func _color(_ env: EnvironmentValues) -> Color? }
