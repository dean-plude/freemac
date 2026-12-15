// SPDX-License-Identifier: GPL-3.0-or-later
//
// More gestures (freemac 1.421), written in Ferry's own words after the
// shapes Apple's SwiftUI documentation gives them: a state that lasts as
// long as a gesture does and goes back when it ends (@GestureState and
// updating), gestures made of two others (simultaneously, sequenced,
// exclusively), a tap that is told where it was, a press held for a
// while, and pinches and turns, which a PC's mouse doesn't make, so an
// app that asks for them loads and its other gestures work.

import AppKit

// ---- a gesture's own state

/// A value a view keeps while a gesture is under way, which goes back to
/// the value it started with once the gesture ends.
@propertyWrapper
public struct GestureState<Value>: DynamicProperty {
    var _state: State<Value>
    let _initial: Value
    let _onReset: ((Value, inout Transaction) -> Void)?

    public init(wrappedValue: Value) {
        _state = State(wrappedValue: wrappedValue); _initial = wrappedValue; _onReset = nil
    }
    public init(initialValue: Value) { self.init(wrappedValue: initialValue) }
    public init(wrappedValue: Value, resetTransaction: Transaction) { self.init(wrappedValue: wrappedValue) }
    public init(initialValue: Value, resetTransaction: Transaction) { self.init(wrappedValue: initialValue) }
    public init(wrappedValue: Value, reset: @escaping (Value, inout Transaction) -> Void) {
        _state = State(wrappedValue: wrappedValue); _initial = wrappedValue; _onReset = reset
    }
    public init(initialValue: Value, reset: @escaping (Value, inout Transaction) -> Void) {
        self.init(wrappedValue: initialValue, reset: reset)
    }

    public var wrappedValue: Value { _state.wrappedValue }
    public var projectedValue: GestureState<Value> { self }

    func _set(_ v: Value) { _state.wrappedValue = v }
    func _reset() {
        let was = _state.wrappedValue
        _state.wrappedValue = _initial
        if let r = _onReset { var t = Transaction(); r(was, &t) }
    }
}

extension GestureState where Value: ExpressibleByNilLiteral {
    public init(resetTransaction: Transaction = Transaction()) { self.init(wrappedValue: nil) }
    public init(reset: @escaping (Value, inout Transaction) -> Void) { self.init(wrappedValue: nil, reset: reset) }
}

/// A gesture that changes a gesture state as its value changes.
public struct GestureStateGesture<Base: Gesture, State>: Gesture {
    public typealias Value = Base.Value
    public typealias Body = Never
    public var base: Base
    public var state: GestureState<State>
    public var body: (GestureStateGesture<Base, State>.Value, inout State, inout Transaction) -> Void
    public init(base: Base, state: GestureState<State>,
                body: @escaping (GestureStateGesture<Base, State>.Value, inout State, inout Transaction) -> Void) {
        self.base = base; self.state = state; self.body = body
    }
}

extension GestureStateGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        (base as? _GestureReading)?._read(into: &parts)
        let base = base, state = state, body = body
        parts.changed.append { raw in
            guard let v = _liftGesture(base, raw) else { return }
            var s = state.wrappedValue
            var t = Transaction()
            body(v, &s, &t)
            state._set(s)
        }
        parts.resets.append { state._reset() }
    }
    func _lift(_ raw: Any) -> Any? { _liftGesture(base, raw) }
}

extension Gesture {
    public func updating<State>(_ state: GestureState<State>,
                                body: @escaping (Self.Value, inout State, inout Transaction) -> Void) -> GestureStateGesture<Self, State> {
        GestureStateGesture(base: self, state: state, body: body)
    }
}

// ---- a gesture's value turned into another

public struct _MapGesture<Content: Gesture, Value>: Gesture {
    public typealias Body = Never
    let content: Content
    let transform: (Content.Value) -> Value
}

extension _MapGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) { (content as? _GestureReading)?._read(into: &parts) }
    func _lift(_ raw: Any) -> Any? { _liftGesture(content, raw).map(transform) }
}

extension Gesture {
    public func map<T>(_ body: @escaping (Self.Value) -> T) -> _MapGesture<Self, T> {
        _MapGesture(content: self, transform: body)
    }
}

// ---- gestures made of two

/// Two gestures that can both happen at once.
public struct SimultaneousGesture<First: Gesture, Second: Gesture>: Gesture {
    public struct Value {
        public var first: First.Value?
        public var second: Second.Value?
    }
    public typealias Body = Never
    public var first: First
    public var second: Second
    public init(_ first: First, _ second: Second) { self.first = first; self.second = second }
}
extension SimultaneousGesture.Value: Equatable where First.Value: Equatable, Second.Value: Equatable {}
extension SimultaneousGesture.Value: Hashable where First.Value: Hashable, Second.Value: Hashable {}

/// A gesture, and another that can start only once the first has ended.
public struct SequenceGesture<First: Gesture, Second: Gesture>: Gesture {
    public enum Value {
        case first(First.Value)
        case second(First.Value, Second.Value?)
    }
    public typealias Body = Never
    public var first: First
    public var second: Second
    public init(_ first: First, _ second: Second) { self.first = first; self.second = second }
}
extension SequenceGesture.Value: Equatable where First.Value: Equatable, Second.Value: Equatable {}

/// Two gestures of which only one happens, the first if it can.
public struct ExclusiveGesture<First: Gesture, Second: Gesture>: Gesture {
    public enum Value {
        case first(First.Value)
        case second(Second.Value)
    }
    public typealias Body = Never
    public var first: First
    public var second: Second
    public init(_ first: First, _ second: Second) { self.first = first; self.second = second }
}
extension ExclusiveGesture.Value: Equatable where First.Value: Equatable, Second.Value: Equatable {}

extension SimultaneousGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        parts.merge(_gestureParts(first)); parts.merge(_gestureParts(second))
    }
    func _lift(_ raw: Any) -> Any? {
        let a = _liftGesture(first, raw), b = _liftGesture(second, raw)
        if a == nil && b == nil { return nil }
        return Value(first: a, second: b)
    }
}

extension SequenceGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        let a = _gestureParts(first), b = _gestureParts(second)
        parts.merge(a); parts.merge(b)
        // a drag after a held press starts only once the press is held
        if a.press && b.drag { parts.dragAfterPress = true }
    }
    func _lift(_ raw: Any) -> Any? {
        if let b = _liftGesture(second, raw), let a = _done(First.Value.self) { return Value.second(a, b) }
        if let a = _liftGesture(first, raw) { return Value.first(a) }
        return nil
    }
    /// The first gesture's value once it is done: a held press's true, a tap's nothing.
    private func _done<T>(_ t: T.Type) -> T? { (true as? T) ?? (() as? T) }
}

extension ExclusiveGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        parts.merge(_gestureParts(first)); parts.merge(_gestureParts(second))
    }
    func _lift(_ raw: Any) -> Any? {
        if let a = _liftGesture(first, raw) { return Value.first(a) }
        if let b = _liftGesture(second, raw) { return Value.second(b) }
        return nil
    }
}

extension Gesture {
    public func simultaneously<Other: Gesture>(with other: Other) -> SimultaneousGesture<Self, Other> {
        SimultaneousGesture(self, other)
    }
    public func sequenced<Other: Gesture>(before other: Other) -> SequenceGesture<Self, Other> {
        SequenceGesture(self, other)
    }
    public func exclusively<Other: Gesture>(before other: Other) -> ExclusiveGesture<Self, Other> {
        ExclusiveGesture(self, other)
    }
}

// ---- a tap told where it was

public struct SpatialTapGesture: Gesture {
    public struct Value: Equatable, @unchecked Sendable {
        public var location: CGPoint
    }
    public typealias Body = Never
    public var count: Int
    public var coordinateSpace: CoordinateSpace
    public init(count: Int = 1, coordinateSpace: CoordinateSpace = .local) {
        self.count = count; self.coordinateSpace = coordinateSpace
    }
    public init(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local) {
        self.init(count: count, coordinateSpace: coordinateSpace.coordinateSpace)
    }
}

extension SpatialTapGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        parts.taps = true; parts.spatial = true
        parts.tapCounts.append(max(1, count))
        if case .global = coordinateSpace { parts.global = true }
    }
    func _lift(_ raw: Any) -> Any? {
        guard let t = raw as? _TapRaw, t.clicks >= max(1, count), t.clicks % max(1, count) == 0 else { return nil }
        return Value(location: t.location)
    }
}

extension View {
    /// A tap told where it was, from the view's top left (1.421).
    public func onTapGesture(count: Int = 1, coordinateSpace: CoordinateSpace = .local,
                             perform action: @escaping (CGPoint) -> Void) -> some View {
        gesture(SpatialTapGesture(count: count, coordinateSpace: coordinateSpace).onEnded { action($0.location) })
    }
    public func onTapGesture(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local,
                             perform action: @escaping (CGPoint) -> Void) -> some View {
        onTapGesture(count: count, coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }
}

// ---- a press held for a while

extension View {
    /// A press held for its time, told as it starts and stops (1.421).
    public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                   perform action: @escaping () -> Void,
                                   onPressingChanged: ((Bool) -> Void)? = nil) -> some View {
        var p = _GestureParts()
        p.press = true
        p.pressDuration = max(0, minimumDuration)
        p.pressDistance = maximumDistance
        p.changed = [{ raw in if raw is Bool { onPressingChanged?(true) } }]
        p.ended = [{ raw in if raw is Bool { action() } }]
        p.resets = [{ onPressingChanged?(false) }]
        return _TapView(content: self, parts: p)
    }
}

// ---- pinches and turns: a Mac trackpad's, which a PC's mouse doesn't make

public struct MagnifyGesture: Gesture {
    public struct Value: Equatable, @unchecked Sendable {
        public var time: Date
        public var magnification: CGFloat
        public var velocity: CGFloat
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint
    }
    public typealias Body = Never
    public var minimumScaleDelta: CGFloat
    public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
}

public struct MagnificationGesture: Gesture {
    public typealias Value = CGFloat
    public typealias Body = Never
    public var minimumScaleDelta: CGFloat
    public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
}

public struct RotateGesture: Gesture {
    public struct Value: Equatable, @unchecked Sendable {
        public var time: Date
        public var rotation: Angle
        public var velocity: Angle
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint
    }
    public typealias Body = Never
    public var minimumAngleDelta: Angle
    public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
}

public struct RotationGesture: Gesture {
    public typealias Value = Angle
    public typealias Body = Never
    public var minimumAngleDelta: Angle
    public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
}
