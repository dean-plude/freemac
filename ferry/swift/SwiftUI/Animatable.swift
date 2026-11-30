// SPDX-License-Identifier: GPL-3.0-or-later
//
// What an app's own shapes and button styles conform to on a Mac (freemac
// 1.286), as Ice, the menu bar organizer, writes them: so that an app
// built against a Mac's SwiftUI finds the requirements its conformances
// name. Written for Ferry from Apple's SwiftUI documentation and the
// public interface OpenSwiftUI (MIT) gives; nothing here is Apple's.
//   VectorArithmetic, Animatable, EmptyAnimatableData, AnimatablePair
//       what a shape's animatableData is; Ferry changes views at once, so
//       the values are kept but never stepped through
//   Shape's newer requirements: role, layoutDirectionBehavior and
//       sizeThatFits, with a Mac's defaults
//   PrimitiveButtonStyle as a style of the app's own: its body is made
//       from the button's label and a trigger that presses the button
import AppKit

// ---- values that can be animated

/// A value that can be added, scaled and measured, which an animation
/// steps through.
public protocol VectorArithmetic: AdditiveArithmetic {
    mutating func scale(by rhs: Double)
    var magnitudeSquared: Double { get }
}

extension VectorArithmetic {
    /// This value, scaled.
    public func scaled(by rhs: Double) -> Self {
        var v = self
        v.scale(by: rhs)
        return v
    }
}

extension Double: VectorArithmetic {
    public mutating func scale(by rhs: Double) { self *= rhs }
    public var magnitudeSquared: Double { self * self }
}

extension Float: VectorArithmetic {
    public mutating func scale(by rhs: Double) { self *= Float(rhs) }
    public var magnitudeSquared: Double { Double(self * self) }
}

extension CGFloat: VectorArithmetic {
    public mutating func scale(by rhs: Double) { self *= CGFloat(rhs) }
    public var magnitudeSquared: Double { Double(self * self) }
}

/// The animatable data of something with none.
@frozen public struct EmptyAnimatableData: VectorArithmetic {
    @inlinable public init() {}
    @inlinable public static var zero: EmptyAnimatableData { .init() }
    @inlinable public static func + (lhs: EmptyAnimatableData, rhs: EmptyAnimatableData) -> EmptyAnimatableData { .init() }
    @inlinable public static func += (lhs: inout EmptyAnimatableData, rhs: EmptyAnimatableData) {}
    @inlinable public static func - (lhs: EmptyAnimatableData, rhs: EmptyAnimatableData) -> EmptyAnimatableData { .init() }
    @inlinable public static func -= (lhs: inout EmptyAnimatableData, rhs: EmptyAnimatableData) {}
    @inlinable public mutating func scale(by rhs: Double) {}
    @inlinable public var magnitudeSquared: Double { 0 }
    public static func == (a: EmptyAnimatableData, b: EmptyAnimatableData) -> Bool { true }
}

/// Two animatable values as one.
@frozen public struct AnimatablePair<First: VectorArithmetic, Second: VectorArithmetic>: VectorArithmetic {
    public var first: First
    public var second: Second
    @inlinable public init(_ first: First, _ second: Second) { self.first = first; self.second = second }
    public static var zero: AnimatablePair { .init(.zero, .zero) }
    public static func + (lhs: AnimatablePair, rhs: AnimatablePair) -> AnimatablePair {
        .init(lhs.first + rhs.first, lhs.second + rhs.second)
    }
    public static func - (lhs: AnimatablePair, rhs: AnimatablePair) -> AnimatablePair {
        .init(lhs.first - rhs.first, lhs.second - rhs.second)
    }
    public mutating func scale(by rhs: Double) { first.scale(by: rhs); second.scale(by: rhs) }
    public var magnitudeSquared: Double { first.magnitudeSquared + second.magnitudeSquared }
}

/// Something whose look can be animated, through the data it gives.
public protocol Animatable {
    associatedtype AnimatableData: VectorArithmetic = EmptyAnimatableData
    var animatableData: AnimatableData { get set }
    static func _makeAnimatable(value: inout _GraphValue<Self>, inputs: _GraphInputs)
}

extension Animatable {
    public static func _makeAnimatable(value: inout _GraphValue<Self>, inputs: _GraphInputs) {}
}

extension Animatable where AnimatableData == EmptyAnimatableData {
    public var animatableData: EmptyAnimatableData {
        get { EmptyAnimatableData() }
        set {}
    }
    public static func _makeAnimatable(value: inout _GraphValue<Self>, inputs: _GraphInputs) {}
}

extension Animatable where Self: VectorArithmetic {
    public var animatableData: Self {
        get { self }
        set { self = newValue }
    }
}

// ---- what a shape is, besides its outline

/// What a shape is drawn as, when SwiftUI draws it for a style.
public enum ShapeRole: Hashable, Sendable {
    case fill, stroke, separator
}

/// Whether a shape is drawn the other way round in a right-to-left layout.
public enum LayoutDirectionBehavior: Hashable, Sendable {
    case fixed
    case mirrors(in: LayoutDirection)
    public static var mirrors: LayoutDirectionBehavior { .mirrors(in: .rightToLeft) }
}

extension Shape {
    public static var role: ShapeRole { .fill }
    public var layoutDirectionBehavior: LayoutDirectionBehavior { .mirrors }
    /// A shape takes the size it is offered, or a Mac's 10 by 10 where
    /// none is offered.
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs { _ViewListOutputs() }
}

// ---- a button style of the app's own, made whole

/// What a primitive button style is given: the button's label, its role,
/// and a way to press it.
public struct PrimitiveButtonStyleConfiguration {
    /// The button's label, as a view.
    public struct Label: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        init(_ view: AnyView) { self.view = view }
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public let role: ButtonRole?
    public let label: Label
    let action: () -> Void
    init(role: ButtonRole?, label: Label, action: @escaping () -> Void) {
        self.role = role
        self.label = label
        self.action = action
    }
    /// Presses the button: runs its action.
    public func trigger() { action() }
}

extension Button where Label == PrimitiveButtonStyleConfiguration.Label {
    /// A button made from a primitive style's configuration, as a style's
    /// body makes the button it draws.
    public init(_ configuration: PrimitiveButtonStyleConfiguration) {
        self.init(role: configuration.role, action: configuration.action) { configuration.label }
    }
}

struct _CustomPrimitiveButtonStyleKey: EnvironmentKey {
    static var defaultValue: ((PrimitiveButtonStyleConfiguration) -> AnyView)? { nil }
}

/// The built-in styles, which Ferry draws itself.
protocol _BuiltinButtonStyle {}

/// A built-in style's body: the button as Ferry draws it in that style.
public struct _BuiltinButtonBody: View, _PrimitiveView {
    public typealias Body = Never
    let configuration: PrimitiveButtonStyleConfiguration
    let style: String
    func _resolve(_ cx: ResolveContext) -> RNode {
        let c = configuration
        let style = self.style
        return cx.child("button").resolve(Button(c)._environment {
            $0[_ButtonStyleKey.self] = style
            $0[_CustomPrimitiveButtonStyleKey.self] = nil
            $0[_CustomButtonStyleKey.self] = nil
        })
    }
}

extension _BuiltinButtonStyle {
    var _styleName: String {
        self is PlainButtonStyle ? "plain" : self is BorderlessButtonStyle || self is AccessoryBarActionButtonStyle ? "borderless"
            : self is LinkButtonStyle ? "link" : self is BorderedProminentButtonStyle ? "prominent" : ""
    }
    var _body: (PrimitiveButtonStyleConfiguration) -> _BuiltinButtonBody {
        let name = _styleName
        return { _BuiltinButtonBody(configuration: $0, style: name) }
    }
}
