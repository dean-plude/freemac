// SPDX-License-Identifier: GPL-3.0-or-later
//
// Symbols (freemac 1.288, CotEditor): the effects a symbol image can show,
// a bounce, a pulse, appearing and disappearing, as values SwiftUI's
// symbolEffect modifiers and AppKit's image views take. Ferry draws its
// symbols still, so an effect is kept and shown as the symbol's end state.
// Written for Ferry from Apple's public documentation of these names.

/// How an effect runs: how often it repeats and how fast.
public struct SymbolEffectOptions: Equatable, Hashable, Sendable {
    var _repeat: Int?
    var _speed: Double = 1
    var _nonRepeating = false

    /// Run as the effect normally runs.
    public static var `default`: SymbolEffectOptions { SymbolEffectOptions() }
    public static var repeating: SymbolEffectOptions { SymbolEffectOptions(_repeat: Int.max) }
    public static var nonRepeating: SymbolEffectOptions { SymbolEffectOptions(_nonRepeating: true) }
    public static func `repeat`(_ count: Int) -> SymbolEffectOptions { SymbolEffectOptions(_repeat: count) }
    public static func speed(_ speed: Double) -> SymbolEffectOptions { SymbolEffectOptions(_speed: speed) }
    public func `repeat`(_ count: Int) -> SymbolEffectOptions { var o = self; o._repeat = count; return o }
    public func speed(_ speed: Double) -> SymbolEffectOptions { var o = self; o._speed = speed; return o }
    public var repeating: SymbolEffectOptions { var o = self; o._repeat = Int.max; return o }
    public var nonRepeating: SymbolEffectOptions { var o = self; o._nonRepeating = true; return o }
}

/// What an effect is, with the choices made for it, as the views that
/// show symbols take it.
public struct SymbolEffectConfiguration: Equatable, Hashable, Sendable {
    let _name: String
    let _layer: Int
    init(_ name: String, layer: Int = 0) {
        _name = name
        _layer = layer
    }
}

/// An effect a symbol image can show.
public protocol SymbolEffect: Hashable, Sendable {
    var configuration: SymbolEffectConfiguration { get }
}

/// An effect that goes on while it is active.
public protocol IndefiniteSymbolEffect: SymbolEffect {}
/// An effect that runs once each time a value changes.
public protocol DiscreteSymbolEffect: SymbolEffect {}
/// An effect that shows or hides a symbol.
public protocol TransitionSymbolEffect: SymbolEffect {}
/// An effect between one symbol and another.
public protocol ContentTransitionSymbolEffect: SymbolEffect {}

/// The symbol goes away, shrinking or dimming.
public struct DisappearSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, TransitionSymbolEffect {
    var _layer = 0
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("disappear", layer: _layer) }
    public var up: DisappearSymbolEffect { self }
    public var down: DisappearSymbolEffect { self }
    public var byLayer: DisappearSymbolEffect { var e = self; e._layer = 1; return e }
    public var wholeSymbol: DisappearSymbolEffect { var e = self; e._layer = 0; return e }
}

/// The symbol comes into view, growing or brightening.
public struct AppearSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, TransitionSymbolEffect {
    var _layer = 0
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("appear", layer: _layer) }
    public var up: AppearSymbolEffect { self }
    public var down: AppearSymbolEffect { self }
    public var byLayer: AppearSymbolEffect { var e = self; e._layer = 1; return e }
    public var wholeSymbol: AppearSymbolEffect { var e = self; e._layer = 0; return e }
}

/// The symbol bounces.
public struct BounceSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("bounce") }
    public var up: BounceSymbolEffect { self }
    public var down: BounceSymbolEffect { self }
    public var byLayer: BounceSymbolEffect { self }
    public var wholeSymbol: BounceSymbolEffect { self }
}

/// The symbol's opacity pulses.
public struct PulseSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("pulse") }
    public var byLayer: PulseSymbolEffect { self }
    public var wholeSymbol: PulseSymbolEffect { self }
}

/// The symbol's layers light up in turn.
public struct VariableColorSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("variableColor") }
    public var iterative: VariableColorSymbolEffect { self }
    public var cumulative: VariableColorSymbolEffect { self }
    public var reversing: VariableColorSymbolEffect { self }
    public var nonReversing: VariableColorSymbolEffect { self }
    public var dimInactiveLayers: VariableColorSymbolEffect { self }
    public var hideInactiveLayers: VariableColorSymbolEffect { self }
}

/// The symbol grows or shrinks.
public struct ScaleSymbolEffect: SymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("scale") }
    public var up: ScaleSymbolEffect { self }
    public var down: ScaleSymbolEffect { self }
    public var byLayer: ScaleSymbolEffect { self }
    public var wholeSymbol: ScaleSymbolEffect { self }
}

/// One symbol makes way for another.
public struct ReplaceSymbolEffect: SymbolEffect, ContentTransitionSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("replace") }
    public var downUp: ReplaceSymbolEffect { self }
    public var upUp: ReplaceSymbolEffect { self }
    public var offUp: ReplaceSymbolEffect { self }
    public var byLayer: ReplaceSymbolEffect { self }
    public var wholeSymbol: ReplaceSymbolEffect { self }
}

/// The symbol turns.
public struct RotateSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("rotate") }
    public var clockwise: RotateSymbolEffect { self }
    public var counterClockwise: RotateSymbolEffect { self }
    public var byLayer: RotateSymbolEffect { self }
    public var wholeSymbol: RotateSymbolEffect { self }
}

/// The symbol breathes, growing and shrinking slowly.
public struct BreatheSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("breathe") }
    public var plain: BreatheSymbolEffect { self }
    public var pulse: BreatheSymbolEffect { self }
    public var byLayer: BreatheSymbolEffect { self }
    public var wholeSymbol: BreatheSymbolEffect { self }
}

/// The symbol wiggles.
public struct WiggleSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {
    public init() {}
    public var configuration: SymbolEffectConfiguration { SymbolEffectConfiguration("wiggle") }
    public var byLayer: WiggleSymbolEffect { self }
    public var wholeSymbol: WiggleSymbolEffect { self }
}

extension SymbolEffect where Self == DisappearSymbolEffect { public static var disappear: DisappearSymbolEffect { .init() } }
extension SymbolEffect where Self == AppearSymbolEffect { public static var appear: AppearSymbolEffect { .init() } }
extension SymbolEffect where Self == BounceSymbolEffect { public static var bounce: BounceSymbolEffect { .init() } }
extension SymbolEffect where Self == PulseSymbolEffect { public static var pulse: PulseSymbolEffect { .init() } }
extension SymbolEffect where Self == VariableColorSymbolEffect { public static var variableColor: VariableColorSymbolEffect { .init() } }
extension SymbolEffect where Self == ScaleSymbolEffect { public static var scale: ScaleSymbolEffect { .init() } }
extension SymbolEffect where Self == ReplaceSymbolEffect { public static var replace: ReplaceSymbolEffect { .init() } }
extension SymbolEffect where Self == RotateSymbolEffect { public static var rotate: RotateSymbolEffect { .init() } }
extension SymbolEffect where Self == BreatheSymbolEffect { public static var breathe: BreatheSymbolEffect { .init() } }
extension SymbolEffect where Self == WiggleSymbolEffect { public static var wiggle: WiggleSymbolEffect { .init() } }
