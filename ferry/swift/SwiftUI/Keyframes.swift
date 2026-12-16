// SPDX-License-Identifier: GPL-3.0-or-later
//
// Keyframe animations and springs (freemac 1.430), as macOS 14's SwiftUI
// declares them, written in Ferry's own words:
//   Spring, UnitCurve          a spring by its duration and bounce, and an
//                              easing curve from 0 to 1
//   Animation.smooth/.snappy/.bouncy, spring(duration:bounce:),
//   interpolatingSpring        the springs apps reach for since macOS 14
//   KeyframeAnimator, View.keyframeAnimator, KeyframeTrack,
//   LinearKeyframe, CubicKeyframe, SpringKeyframe, MoveKeyframe,
//   KeyframeTimeline           a value moved through keyframes, track by
//                              track, and the view drawn at each step
//   Double, CGFloat, CGPoint, CGSize, CGRect as Animatable
// Before, apps that used them could not start: the names were missing.
import AppKit
import Foundation

private func _ex(_ x: Double) -> Double { Double(exp(CGFloat(x))) }
private func _co(_ x: Double) -> Double { Double(cos(CGFloat(x))) }
private func _si(_ x: Double) -> Double { Double(sin(CGFloat(x))) }

/// How far a spring of this response and damping ratio has gone toward
/// its end after t seconds, from 0 (overshooting past 1 when it bounces).
func _springFraction(response: Double, damping: Double, _ t: Double) -> Double {
    let w = 2 * Double.pi / max(response, 0.001)
    let z = max(damping, 0)
    if abs(z - 1) < 0.001 { return 1 - (1 + w * t) * _ex(-w * t) }
    if z > 1 {
        let s = (z * z - 1).squareRoot()
        let r1 = -w * (z - s), r2 = -w * (z + s)
        let a = r2 / (r2 - r1), b = -r1 / (r2 - r1)
        return 1 - (a * _ex(r1 * t) + b * _ex(r2 * t))
    }
    let wd = w * (1 - z * z).squareRoot()
    return 1 - _ex(-z * w * t) * (_co(wd * t) + z * w / wd * _si(wd * t))
}

// ---- Spring

/// A spring, by how long it takes to settle and how much it bounces.
public struct Spring: Hashable, Sendable {
    /// The time one swing takes, and how far from bouncing it is (1 none).
    var _response: Double
    var _damping: Double

    public init(duration: TimeInterval = 0.5, bounce: Double = 0.0) {
        _response = max(duration, 0.001)
        _damping = bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)
    }
    public init(response: Double, dampingRatio: Double) {
        _response = max(response, 0.001)
        _damping = dampingRatio
    }
    public init(mass: Double = 1.0, stiffness: Double, damping: Double, allowOverDamping: Bool = false) {
        let k = max(stiffness, 0.0001), m = max(mass, 0.0001)
        _response = 2 * .pi / (k / m).squareRoot()
        let z = damping / (2 * (k * m).squareRoot())
        _damping = allowOverDamping ? z : min(z, 1)
    }
    public init(settlingDuration: TimeInterval, dampingRatio: Double, epsilon: Double = 0.001) {
        _damping = dampingRatio
        _response = max(settlingDuration, 0.001) / 1.4
    }

    public var duration: TimeInterval { _response }
    public var response: Double { _response }
    public var dampingRatio: Double { _damping }
    public var bounce: Double { _damping <= 1 ? 1 - _damping : 1 / _damping - 1 }
    public var mass: Double { 1 }
    public var stiffness: Double { let w = 2 * .pi / _response; return w * w }
    public var damping: Double { 2 * _damping * (2 * .pi / _response) }
    /// About how long until it is still.
    public var settlingDuration: TimeInterval {
        let w = 2 * .pi / _response
        return min(10, max(_response, 6.9 / (max(_damping, 0.05) * w)))
    }

    public static var smooth: Spring { Spring(duration: 0.5, bounce: 0) }
    public static var snappy: Spring { Spring(duration: 0.5, bounce: 0.15) }
    public static var bouncy: Spring { Spring(duration: 0.5, bounce: 0.3) }
    public static func smooth(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Spring {
        Spring(duration: duration, bounce: extraBounce)
    }
    public static func snappy(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Spring {
        Spring(duration: duration, bounce: 0.15 + extraBounce)
    }
    public static func bouncy(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Spring {
        Spring(duration: duration, bounce: 0.3 + extraBounce)
    }

    /// Where the spring is after some time, going to a target from zero.
    public func value<V: VectorArithmetic>(target: V, initialVelocity: V = .zero, time: TimeInterval) -> V {
        target.scaled(by: _springFraction(response: _response, damping: _damping, time))
    }
    public func value<V: Animatable>(fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval) -> V {
        var out = fromValue
        let a = fromValue.animatableData, b = toValue.animatableData
        out.animatableData = a + (b - a).scaled(by: _springFraction(response: _response, damping: _damping, time))
        return out
    }
}

// ---- UnitCurve

/// An easing curve from 0 to 1 over time from 0 to 1.
public struct UnitCurve: Hashable, Sendable {
    /// 0 linear, 1 ease in, 2 ease out, 3 ease in and out, 4 a Bézier curve
    /// through the two control points, 5-7 circular in, out, in and out.
    var _kind: Int
    var _c1x = 0.0, _c1y = 0.0, _c2x = 0.0, _c2y = 0.0
    init(_ kind: Int, _ c1: CGPoint = .zero, _ c2: CGPoint = .zero) {
        _kind = kind
        _c1x = Double(c1.x); _c1y = Double(c1.y); _c2x = Double(c2.x); _c2y = Double(c2.y)
    }

    public static let linear = UnitCurve(0)
    public static let easeIn = UnitCurve(4, CGPoint(x: 0.42, y: 0), CGPoint(x: 1, y: 1))
    public static let easeOut = UnitCurve(4, CGPoint(x: 0, y: 0), CGPoint(x: 0.58, y: 1))
    public static let easeInOut = UnitCurve(4, CGPoint(x: 0.42, y: 0), CGPoint(x: 0.58, y: 1))
    public static let circularEaseIn = UnitCurve(5)
    public static let circularEaseOut = UnitCurve(6)
    public static let circularEaseInOut = UnitCurve(7)
    public static func bezier(startControlPoint: UnitPoint, endControlPoint: UnitPoint) -> UnitCurve {
        UnitCurve(4, CGPoint(x: startControlPoint.x, y: startControlPoint.y), CGPoint(x: endControlPoint.x, y: endControlPoint.y))
    }

    /// How far along the curve is at a moment, both from 0 to 1.
    public func value(at progress: Double) -> Double {
        let x = min(max(progress, 0), 1)
        switch _kind {
        case 4: return _bezierY(x)
        case 5: return 1 - (1 - x * x).squareRoot()
        case 6: return ((2 - x) * x).squareRoot()
        case 7:
            return x < 0.5 ? (1 - (1 - 4 * x * x).squareRoot()) / 2
                           : ((1 - (2 * x - 2) * (2 * x - 2)).squareRoot() + 1) / 2
        default: return x
        }
    }
    public func velocity(at progress: Double) -> Double {
        let h = 0.001, x = min(max(progress, h), 1 - h)
        return (value(at: x + h) - value(at: x - h)) / (2 * h)
    }
    public var inverse: UnitCurve {
        _kind == 4 ? UnitCurve(4, CGPoint(x: _c1y, y: _c1x), CGPoint(x: _c2y, y: _c2x)) : self
    }

    private func _bezierY(_ x: Double) -> Double {
        let ax = _c1x, bx = _c2x, ay = _c1y, by = _c2y
        func b(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
        }
        // the time along the curve whose x is the one given, by halving
        var lo = 0.0, hi = 1.0
        for _ in 0..<30 {
            let mid = (lo + hi) / 2
            if b(mid, ax, bx) < x { lo = mid } else { hi = mid }
        }
        return b((lo + hi) / 2, ay, by)
    }
}

extension Animation {
    public static var smooth: Animation { .spring(.smooth) }
    public static var snappy: Animation { .spring(.snappy) }
    public static var bouncy: Animation { .spring(.bouncy) }
    public static func smooth(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Animation {
        .spring(.smooth(duration: duration, extraBounce: extraBounce))
    }
    public static func snappy(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Animation {
        .spring(.snappy(duration: duration, extraBounce: extraBounce))
    }
    public static func bouncy(duration: TimeInterval = 0.5, extraBounce: Double = 0.0) -> Animation {
        .spring(.bouncy(duration: duration, extraBounce: extraBounce))
    }
    public static func spring(_ spring: Spring, blendDuration: TimeInterval = 0.0) -> Animation {
        Animation(duration: spring._response, curve: 4, damping: min(spring._damping, 1))
    }
    public static func spring(duration: TimeInterval = 0.5, bounce: Double = 0.0, blendDuration: Double = 0) -> Animation {
        .spring(Spring(duration: duration, bounce: bounce))
    }
    public static func interpolatingSpring(_ spring: Spring, initialVelocity: Double = 0.0) -> Animation {
        .spring(spring)
    }
    public static func interpolatingSpring(duration: TimeInterval = 0.5, bounce: Double = 0.0,
                                           initialVelocity: Double = 0.0) -> Animation {
        .spring(Spring(duration: duration, bounce: bounce))
    }
    public static func interpolatingSpring(mass: Double = 1.0, stiffness: Double, damping: Double,
                                           initialVelocity: Double = 0.0) -> Animation {
        .spring(Spring(mass: mass, stiffness: stiffness, damping: damping))
    }
    public static var interpolatingSpring: Animation { .spring(Spring(mass: 1, stiffness: 170, damping: 15)) }
}

// ---- values keyframes move

extension Double: Animatable {}
extension CGFloat: Animatable {}
extension Float: Animatable {}

extension CGPoint: Animatable {
    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(x, y) }
        set { x = newValue.first; y = newValue.second }
    }
}

extension CGSize: Animatable {
    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(width, height) }
        set { width = newValue.first; height = newValue.second }
    }
}

extension CGRect: Animatable {
    public var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(origin.animatableData, size.animatableData) }
        set { origin.animatableData = newValue.first; size.animatableData = newValue.second }
    }
}

// ---- keyframes on one value

/// One step of a track: where the value goes, how, and in what time.
struct _KeyframeStep<Value: Animatable> {
    enum How {
        case linear(UnitCurve)
        case cubic(start: Value.AnimatableData?, end: Value.AnimatableData?)
        case spring(Spring)
        case move
    }
    var to: Value
    var duration: Double
    var how: How
}

/// Keyframes along one value, one after another.
public protocol KeyframeTrackContent<Value> {
    associatedtype Value: Animatable = Body.Value
    associatedtype Body: KeyframeTrackContent
    var body: Body { get }
}

/// What keyframes of Ferry's own give as their steps.
protocol _KeyframeSteps {
    func _steps(_ into: inout [Any])
}

func _steps<C: KeyframeTrackContent>(_ c: C, depth: Int = 0) -> [_KeyframeStep<C.Value>] {
    if let own = c as? _KeyframeSteps {
        var out: [Any] = []
        own._steps(&out)
        return out.compactMap { $0 as? _KeyframeStep<C.Value> }
    }
    guard depth < 32 else { return [] }
    return _steps(c.body, depth: depth + 1).compactMap { $0 as Any as? _KeyframeStep<C.Value> }
}

/// Moves to a value at an even pace, or along a curve.
public struct LinearKeyframe<Value: Animatable>: KeyframeTrackContent, _KeyframeSteps {
    var step: _KeyframeStep<Value>
    public init(_ to: Value, duration: TimeInterval, timingCurve: UnitCurve = .linear) {
        step = _KeyframeStep(to: to, duration: max(duration, 0), how: .linear(timingCurve))
    }
    public var body: LinearKeyframe<Value> { self }
    func _steps(_ into: inout [Any]) { into.append(step) }
}

/// Moves to a value along a smooth curve through the keyframes around it.
public struct CubicKeyframe<Value: Animatable>: KeyframeTrackContent, _KeyframeSteps {
    var step: _KeyframeStep<Value>
    public init(_ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil) {
        step = _KeyframeStep(to: to, duration: max(duration, 0),
                             how: .cubic(start: startVelocity?.animatableData, end: endVelocity?.animatableData))
    }
    public var body: CubicKeyframe<Value> { self }
    func _steps(_ into: inout [Any]) { into.append(step) }
}

/// Springs to a value.
public struct SpringKeyframe<Value: Animatable>: KeyframeTrackContent, _KeyframeSteps {
    var step: _KeyframeStep<Value>
    public init(_ to: Value, duration: TimeInterval? = nil, spring: Spring = Spring(), startVelocity: Value? = nil) {
        step = _KeyframeStep(to: to, duration: max(duration ?? spring.settlingDuration, 0), how: .spring(spring))
    }
    public var body: SpringKeyframe<Value> { self }
    func _steps(_ into: inout [Any]) { into.append(step) }
}

/// Jumps to a value at once.
public struct MoveKeyframe<Value: Animatable>: KeyframeTrackContent, _KeyframeSteps {
    var step: _KeyframeStep<Value>
    public init(_ to: Value) { step = _KeyframeStep(to: to, duration: 0, how: .move) }
    public var body: MoveKeyframe<Value> { self }
    func _steps(_ into: inout [Any]) { into.append(step) }
}

/// The keyframes of a track, as its builder puts them together.
public struct _KeyframeStepList<Value: Animatable>: KeyframeTrackContent, _KeyframeSteps {
    var steps: [_KeyframeStep<Value>]
    public var body: _KeyframeStepList<Value> { self }
    func _steps(_ into: inout [Any]) { into += steps.map { $0 as Any } }
}

@resultBuilder public struct KeyframeTrackContentBuilder<Value: Animatable> {
    public static func buildExpression<K: KeyframeTrackContent>(_ expression: K) -> _KeyframeStepList<Value>
        where K.Value == Value { _KeyframeStepList(steps: SwiftUI._steps(expression)) }
    public static func buildBlock(_ parts: _KeyframeStepList<Value>...) -> _KeyframeStepList<Value> {
        _KeyframeStepList(steps: parts.flatMap(\.steps))
    }
    public static func buildArray(_ parts: [_KeyframeStepList<Value>]) -> _KeyframeStepList<Value> {
        _KeyframeStepList(steps: parts.flatMap(\.steps))
    }
    public static func buildOptional(_ part: _KeyframeStepList<Value>?) -> _KeyframeStepList<Value> {
        part ?? _KeyframeStepList(steps: [])
    }
    public static func buildEither(first: _KeyframeStepList<Value>) -> _KeyframeStepList<Value> { first }
    public static func buildEither(second: _KeyframeStepList<Value>) -> _KeyframeStepList<Value> { second }
    public static func buildLimitedAvailability(_ part: _KeyframeStepList<Value>) -> _KeyframeStepList<Value> { part }
}

/// Where a track's value is at a time, starting from a value.
func _keyframeValue<Value: Animatable>(_ steps: [_KeyframeStep<Value>], from start: Value, at t: Double) -> Value {
    typealias D = Value.AnimatableData
    var from = start, begin = 0.0
    var velocity: D = .zero
    for (i, s) in steps.enumerated() {
        let end = begin + s.duration
        if t < end, s.duration > 0 {
            let p = (t - begin) / s.duration
            let a = from.animatableData, b = s.to.animatableData
            var out = s.to
            switch s.how {
            case .move:
                return s.to
            case .linear(let curve):
                out.animatableData = a + (b - a).scaled(by: curve.value(at: p))
            case .spring(let spring):
                out.animatableData = a + (b - a).scaled(by: _springFraction(response: spring._response,
                                                                            damping: spring._damping, t - begin))
            case .cubic(let v0, let v1):
                // a Hermite curve: its slopes the ones given, else through
                // the keyframes on either side
                let m0 = (v0 ?? velocity).scaled(by: s.duration)
                var m1: D = .zero
                if let v1 { m1 = v1.scaled(by: s.duration) }
                else if i + 1 < steps.count, case .cubic = steps[i + 1].how, steps[i + 1].duration > 0 {
                    let n = steps[i + 1]
                    m1 = (n.to.animatableData - a).scaled(by: s.duration / (s.duration + n.duration))
                }
                let p2 = p * p, p3 = p2 * p
                out.animatableData = a.scaled(by: 2 * p3 - 3 * p2 + 1) + m0.scaled(by: p3 - 2 * p2 + p)
                    + b.scaled(by: -2 * p3 + 3 * p2) + m1.scaled(by: p3 - p2)
            }
            return out
        }
        // the slope a cubic keyframe leaves with, for the next one
        if case .cubic(_, let v1) = s.how, s.duration > 0 {
            if let v1 { velocity = v1 }
            else if i + 1 < steps.count, case .cubic = steps[i + 1].how, steps[i + 1].duration > 0 {
                velocity = (steps[i + 1].to.animatableData - from.animatableData)
                    .scaled(by: 1 / (s.duration + steps[i + 1].duration))
            } else { velocity = .zero }
        } else { velocity = .zero }
        from = s.to
        begin = end
    }
    return from
}

// ---- keyframes on a whole value, track by track

/// Keyframes for the parts of a value, as tracks side by side.
public protocol Keyframes<Value> {
    associatedtype Value = Body.Value
    associatedtype Body: Keyframes
    var body: Body { get }
}

/// One track made ready to run on a value.
struct _KeyframeTrackRun<Root> {
    var duration: Double
    var apply: (inout Root, Root, Double) -> Void
}

/// What tracks of Ferry's own give.
protocol _KeyframeTracks {
    func _runs(_ into: inout [Any])
}

func _runs<K: Keyframes>(_ k: K, depth: Int = 0) -> [_KeyframeTrackRun<K.Value>] {
    if let own = k as? _KeyframeTracks {
        var out: [Any] = []
        own._runs(&out)
        return out.compactMap { $0 as? _KeyframeTrackRun<K.Value> }
    }
    guard depth < 32 else { return [] }
    return _runs(k.body, depth: depth + 1).compactMap { $0 as Any as? _KeyframeTrackRun<K.Value> }
}

/// The keyframes of one part of a value, found by a key path.
/// Its keyframes are for the whole value (Root), as tracks side by side
/// are; their own value is the part the key path finds.
public struct KeyframeTrack<Root, Part, Content: KeyframeTrackContent>: Keyframes, _KeyframeTracks
    where Part == Content.Value {
    public typealias Value = Root
    public typealias Body = KeyframeTrack<Root, Part, Content>
    var run: _KeyframeTrackRun<Root>
    public init(_ keyPath: WritableKeyPath<Root, Part>, @KeyframeTrackContentBuilder<Part> content: () -> Content) {
        let steps = _steps(content())
        run = _KeyframeTrackRun(duration: steps.reduce(0) { $0 + $1.duration }) { root, start, t in
            root[keyPath: keyPath] = _keyframeValue(steps, from: start[keyPath: keyPath], at: t)
        }
    }
    public init(@KeyframeTrackContentBuilder<Root> content: () -> Content) where Root == Part {
        let steps = _steps(content())
        run = _KeyframeTrackRun(duration: steps.reduce(0) { $0 + $1.duration }) { root, start, t in
            root = _keyframeValue(steps, from: start, at: t)
        }
    }
    public var body: KeyframeTrack<Root, Part, Content> { self }
    func _runs(_ into: inout [Any]) { into.append(run) }
}

/// The tracks of a value, as its builder puts them together.
public struct _KeyframeTrackList<Value>: Keyframes, _KeyframeTracks {
    var runs: [_KeyframeTrackRun<Value>]
    public var body: _KeyframeTrackList<Value> { self }
    func _runs(_ into: inout [Any]) { into += runs.map { $0 as Any } }
}

@resultBuilder public struct KeyframesBuilder<Value> {
    public static func buildExpression<K: Keyframes>(_ expression: K) -> _KeyframeTrackList<Value> where K.Value == Value {
        _KeyframeTrackList(runs: SwiftUI._runs(expression))
    }
    public static func buildExpression<C: KeyframeTrackContent>(_ expression: C) -> _KeyframeTrackList<Value>
        where C.Value == Value {
        _KeyframeTrackList(runs: SwiftUI._runs(KeyframeTrack(content: { _KeyframeStepList(steps: SwiftUI._steps(expression)) })))
    }
    public static func buildBlock(_ parts: _KeyframeTrackList<Value>...) -> _KeyframeTrackList<Value> {
        _KeyframeTrackList(runs: parts.flatMap(\.runs))
    }
    public static func buildArray(_ parts: [_KeyframeTrackList<Value>]) -> _KeyframeTrackList<Value> {
        _KeyframeTrackList(runs: parts.flatMap(\.runs))
    }
    public static func buildOptional(_ part: _KeyframeTrackList<Value>?) -> _KeyframeTrackList<Value> {
        part ?? _KeyframeTrackList(runs: [])
    }
    public static func buildEither(first: _KeyframeTrackList<Value>) -> _KeyframeTrackList<Value> { first }
    public static func buildEither(second: _KeyframeTrackList<Value>) -> _KeyframeTrackList<Value> { second }
    public static func buildLimitedAvailability(_ part: _KeyframeTrackList<Value>) -> _KeyframeTrackList<Value> { part }
}

/// A value's keyframes laid out in time, to read the value at any moment.
public struct KeyframeTimeline<Value> {
    var start: Value
    var runs: [_KeyframeTrackRun<Value>]
    public init(initialValue: Value, @KeyframesBuilder<Value> content: () -> some Keyframes<Value>) {
        start = initialValue
        runs = _runs(content())
    }
    init(start: Value, runs: [_KeyframeTrackRun<Value>]) { self.start = start; self.runs = runs }
    /// How long until every track has ended.
    public var duration: TimeInterval { runs.map(\.duration).max() ?? 0 }
    public func value(time: Double) -> Value {
        var v = start
        for r in runs { r.apply(&v, start, max(time, 0)) }
        return v
    }
    public func value(progress: Double) -> Value { value(time: progress * duration) }
}

// ---- the animator

/// The clock a keyframe animator runs on.
final class _KeyframeRun {
    var timer: Timer?
    var began = 0.0
    func stop() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }
}

/// A view drawn at each moment of a value moved through keyframes: over
/// and over, or once each time a trigger changes.
public struct KeyframeAnimator<Value, KeyframePath: Keyframes, Content: View>: View where KeyframePath.Value == Value {
    let initialValue: Value
    let repeating: Bool
    let trigger: _PhaseTrigger?
    let content: (Value) -> Content
    let keyframes: (Value) -> KeyframePath
    @State private var shown: _Held<Value>? = nil
    @State private var run = _KeyframeRun()

    public init(initialValue: Value, repeating: Bool = true, @ViewBuilder content: @escaping (Value) -> Content,
                @KeyframesBuilder<Value> keyframes: @escaping (Value) -> KeyframePath) {
        self.initialValue = initialValue
        self.repeating = repeating
        self.trigger = nil
        self.content = content
        self.keyframes = keyframes
    }

    public init(initialValue: Value, trigger: some Equatable, @ViewBuilder content: @escaping (Value) -> Content,
                @KeyframesBuilder<Value> keyframes: @escaping (Value) -> KeyframePath) {
        self.initialValue = initialValue
        self.repeating = false
        self.trigger = _PhaseTrigger(trigger)
        self.content = content
        self.keyframes = keyframes
    }

    public var body: some View {
        let run = self.run, untriggered = trigger == nil
        return content(shown?.value ?? initialValue)
            .onAppear { if untriggered { play() } }
            .onDisappear { run.stop() }
            .onChange(of: trigger) { _ in play() }
    }

    /// Runs the keyframes from the value shown now, one step a frame.
    private func play() {
        let run = self.run, shown = $shown, repeating = self.repeating
        let from = shown.wrappedValue?.value ?? initialValue
        let timeline = KeyframeTimeline(start: from, runs: _runs(keyframes(from)))
        let length = timeline.duration
        run.stop()
        guard length > 0 else { return }
        run.began = Date().timeIntervalSinceReferenceDate
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            var e = Date().timeIntervalSinceReferenceDate - run.began
            if e >= length {
                if repeating { e = e.truncatingRemainder(dividingBy: length) } else {
                    run.stop()
                    shown.wrappedValue = _Held(timeline.value(time: length))
                    return
                }
            }
            shown.wrappedValue = _Held(timeline.value(time: e))
        }
        RunLoop.main.add(t, forMode: .common)
        run.timer = t
        shown.wrappedValue = _Held(timeline.value(time: 0))
    }
}

/// A value kept in a view's state.
struct _Held<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

extension View {
    /// Draws the view at each moment of a value moved through keyframes,
    /// over and over or once.
    public func keyframeAnimator<Value>(initialValue: Value, repeating: Bool = true,
                                        @ViewBuilder content: @escaping (PlaceholderContentView<Self>, Value) -> some View,
                                        @KeyframesBuilder<Value> keyframes: @escaping (Value) -> some Keyframes<Value>) -> some View {
        let me = PlaceholderContentView<Self>(AnyView(self))
        return KeyframeAnimator(initialValue: initialValue, repeating: repeating, content: { content(me, $0) },
                                keyframes: keyframes)
    }

    /// Draws the view through its keyframes each time the trigger changes.
    public func keyframeAnimator<Value>(initialValue: Value, trigger: some Equatable,
                                        @ViewBuilder content: @escaping (PlaceholderContentView<Self>, Value) -> some View,
                                        @KeyframesBuilder<Value> keyframes: @escaping (Value) -> some Keyframes<Value>) -> some View {
        let me = PlaceholderContentView<Self>(AnyView(self))
        return KeyframeAnimator(initialValue: initialValue, trigger: trigger, content: { content(me, $0) },
                                keyframes: keyframes)
    }
}
