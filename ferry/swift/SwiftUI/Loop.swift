// SPDX-License-Identifier: GPL-3.0-or-later
// What Loop (a window manager written in SwiftUI) asks of SwiftUI beyond
// the rest: effects that move or scale a view as it is drawn, arcs, and a
// few small pieces, each as Apple's documentation describes it
// (freemac 1.305).

import AppKit
import Foundation

// ---- geometry effects

/// A 3x3 transform, as an effect draws a view with: an affine transform
/// with the perspective row as well.
@frozen public struct ProjectionTransform: Equatable, Sendable {
    public var m11: CGFloat = 1, m12: CGFloat = 0, m13: CGFloat = 0
    public var m21: CGFloat = 0, m22: CGFloat = 1, m23: CGFloat = 0
    public var m31: CGFloat = 0, m32: CGFloat = 0, m33: CGFloat = 1

    @inlinable public init() {}
    public init(_ m: CGAffineTransform) {
        m11 = m.a; m12 = m.b
        m21 = m.c; m22 = m.d
        m31 = m.tx; m32 = m.ty
    }
    public var isIdentity: Bool { self == ProjectionTransform() }
    public var isAffine: Bool { m13 == 0 && m23 == 0 && m33 == 1 }
    public mutating func invert() -> Bool {
        let det = m11 * (m22 * m33 - m23 * m32) - m12 * (m21 * m33 - m23 * m31) + m13 * (m21 * m32 - m22 * m31)
        guard det != 0 else { return false }
        let r = ProjectionTransform(
            (m22 * m33 - m23 * m32) / det, (m13 * m32 - m12 * m33) / det, (m12 * m23 - m13 * m22) / det,
            (m23 * m31 - m21 * m33) / det, (m11 * m33 - m13 * m31) / det, (m13 * m21 - m11 * m23) / det,
            (m21 * m32 - m22 * m31) / det, (m12 * m31 - m11 * m32) / det, (m11 * m22 - m12 * m21) / det)
        self = r
        return true
    }
    public func inverted() -> ProjectionTransform {
        var r = self
        _ = r.invert()
        return r
    }
    public func concatenating(_ b: ProjectionTransform) -> ProjectionTransform {
        let a = self
        return ProjectionTransform(
            a.m11 * b.m11 + a.m12 * b.m21 + a.m13 * b.m31, a.m11 * b.m12 + a.m12 * b.m22 + a.m13 * b.m32,
            a.m11 * b.m13 + a.m12 * b.m23 + a.m13 * b.m33,
            a.m21 * b.m11 + a.m22 * b.m21 + a.m23 * b.m31, a.m21 * b.m12 + a.m22 * b.m22 + a.m23 * b.m32,
            a.m21 * b.m13 + a.m22 * b.m23 + a.m23 * b.m33,
            a.m31 * b.m11 + a.m32 * b.m21 + a.m33 * b.m31, a.m31 * b.m12 + a.m32 * b.m22 + a.m33 * b.m32,
            a.m31 * b.m13 + a.m32 * b.m23 + a.m33 * b.m33)
    }
    init(_ m11: CGFloat, _ m12: CGFloat, _ m13: CGFloat, _ m21: CGFloat, _ m22: CGFloat, _ m23: CGFloat,
         _ m31: CGFloat, _ m32: CGFloat, _ m33: CGFloat) {
        self.m11 = m11; self.m12 = m12; self.m13 = m13
        self.m21 = m21; self.m22 = m22; self.m23 = m23
        self.m31 = m31; self.m32 = m32; self.m33 = m33
    }
}

/// An effect that changes where a view is drawn, by a transform worked out
/// from its size. Ferry draws the view in its own place: the transform
/// moves only what is painted on a Mac, never the layout.
public protocol GeometryEffect: Animatable, ViewModifier where Body == Never {
    func effectValue(size: CGSize) -> ProjectionTransform
    static var _affectsLayout: Bool { get }
}

extension GeometryEffect {
    public static var _affectsLayout: Bool { true }
    public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                                 body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                                     body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs { _ViewListOutputs() }
    public static func _viewListCount(inputs: _ViewListCountInputs,
                                      body: (_ViewListCountInputs) -> Int?) -> Int? { nil }
}

// ---- shape styles

/// The style a shape is filled with when none is given: the foreground.
@frozen public struct _ImplicitShapeStyle: ShapeStyle {
    @inlinable init() {}
}

// ---- lists

extension DynamicViewContent {
    /// Lets a list's rows be dragged into a new order; Ferry's lists keep
    /// their order, so the action is never called. As on a Mac it is kept
    /// as a trait of the rows, and apps count on the type that makes.
    @inlinable public func onMove(perform action: ((IndexSet, Int) -> Void)?) -> some DynamicViewContent {
        modifier(_TraitWritingModifier<OnMoveTraitKey>(value: action))
    }
}

extension ModifiedContent: DynamicViewContent where Content: DynamicViewContent, Modifier: ViewModifier {
    public var data: Content.Data { content.data }
}

// ---- words

extension LocalizedStringKey.StringInterpolation {
    /// A picture among the words: a symbol's glyph, as Ferry draws symbols
    /// in text.
    public mutating func appendInterpolation(_ image: Image) {
        let glyph = Image.glyph(image.name)
        appendInterpolation(glyph)
    }
}

extension Text: Equatable {
    public static func == (a: Text, b: Text) -> Bool {
        a.string == b.string && a.modifiers.count == b.modifiers.count
    }
}

extension Image: Equatable {
    public static func == (a: Image, b: Image) -> Bool {
        a.provider === b.provider || (a.provider.name == b.provider.name && !a.provider.name.isEmpty
            && a.provider.picture === b.provider.picture)
    }
}

extension View {
    /// The design of the text in a view: monospaced and the rest (1.418).
    public func fontDesign(_ design: Font.Design?) -> some View {
        _textLook(.anyTextModifier(_TextLookModifier(.design(design))))
    }

    /// The accent colour of a view's controls, as any style. A Mac's
    /// SwiftUI writes it into the environment, and apps built for one count
    /// on that: the result must be exactly this type.
    @inlinable public func tint<S: ShapeStyle>(_ tint: S?) -> some View {
        modifier(_EnvironmentKeyWritingModifier(keyPath: \.tint, value: tint.map { AnyShapeStyle($0) }))
    }
}

// ---- values that animate

extension Angle: Animatable {
    public var animatableData: Double {
        get { radians }
        set { radians = newValue }
    }
}

extension Animation {
    /// An animation along a cubic Bézier curve through the two control
    /// points (freemac 1.437; before, Ferry eased it in and out).
    public static func timingCurve(_ c0x: Double, _ c0y: Double, _ c1x: Double, _ c1y: Double,
                                   duration: Double = 0.35) -> Animation {
        Animation(duration: duration, curve: 5,
                  bezier: UnitCurve(4, CGPoint(x: c0x, y: c0y), CGPoint(x: c1x, y: c1y)))
    }
    /// An animation along a unit curve (freemac 1.437).
    public static func timingCurve(_ curve: UnitCurve, duration: TimeInterval) -> Animation {
        Animation(duration: duration, curve: 5, bezier: curve)
    }
}

// ---- bindings

extension Binding {
    /// A binding to an optional value, made from one to the value.
    public init<V>(_ base: Binding<V>) where Value == V? {
        self.init(get: { base.wrappedValue }, set: { if let v = $0 { base.wrappedValue = v } })
    }
}

// ---- paths

extension Path {
    /// Adds an arc of a circle, as Core Graphics draws one: angles from the
    /// x axis, clockwise as the coordinates go. The arc starts with a line
    /// from the current point, or a move when there is none.
    public mutating func addArc(center: CGPoint, radius: CGFloat, startAngle: Angle, endAngle: Angle,
                                clockwise: Bool, transform: CGAffineTransform = .identity) {
        var a0 = startAngle.radians, a1 = endAngle.radians
        if clockwise {
            while a1 > a0 { a1 -= 2 * .pi }
        } else {
            while a1 < a0 { a1 += 2 * .pi }
        }
        let steps = max(2, Int((abs(a1 - a0) / (.pi / 32)).rounded(.up)))
        func point(_ a: Double) -> CGPoint {
            let p = CGPoint(x: center.x + radius * cos(CGFloat(a)), y: center.y + radius * sin(CGFloat(a)))
            return CGPoint(x: transform.a * p.x + transform.c * p.y + transform.tx, y: transform.b * p.x + transform.d * p.y + transform.ty)
        }
        let first = point(a0)
        if elements.isEmpty || elements.last.map({ if case .close = $0 { return true }; return false }) == true {
            move(to: first)
        } else {
            addLine(to: first)
        }
        for i in 1...steps {
            addLine(to: point(a0 + (a1 - a0) * Double(i) / Double(steps)))
        }
    }

    public mutating func addArc(center: CGPoint, radius: CGFloat, startAngle: Angle, delta: Angle,
                                transform: CGAffineTransform = .identity) {
        addArc(center: center, radius: radius, startAngle: startAngle,
               endAngle: Angle(radians: startAngle.radians + delta.radians),
               clockwise: delta.radians < 0, transform: transform)
    }
}
