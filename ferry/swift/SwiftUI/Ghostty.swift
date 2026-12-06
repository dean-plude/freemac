// SPDX-License-Identifier: GPL-3.0-or-later
//
// What Ghostty, the terminal, asks of SwiftUI (freemac 1.368): a focused
// value that may be nil, arrow-key move commands, an adjustable
// accessibility action, and gradients drawn out from a centre, as circles
// and as a sweep around it. Written for Ferry from Apple's SwiftUI
// documentation.

import AppKit

extension View {
    /// Offers a value, or takes it back when it is nil, while this view is shown.
    public func focusedValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> some View {
        _wrap { n, _ in
            FocusedValues.current[keyPath: keyPath] = value
            return n
        }
    }
}

/// Which way an arrow key asks a focused view to move.
public enum MoveCommandDirection: Hashable, Sendable {
    case up, down, left, right
}

extension View {
    /// Calls the action with the direction when an arrow key is pressed.
    public func onMoveCommand(perform action: ((MoveCommandDirection) -> Void)?) -> some View {
        _onKey([.down, .repeat], { [.upArrow, .downArrow, .leftArrow, .rightArrow].contains($0.key) }) { press in
            guard let action else { return .ignored }
            switch press.key {
            case .upArrow: action(.up)
            case .downArrow: action(.down)
            case .leftArrow: action(.left)
            default: action(.right)
            }
            return .handled
        }
    }
}

/// Which way an assistive app asks an adjustable view to step.
public enum AccessibilityAdjustmentDirection: Hashable, Sendable {
    case increment, decrement
}

extension View {
    public func accessibilityAdjustableAction(_ handler: @escaping (AccessibilityAdjustmentDirection) -> Void)
        -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
}
extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func accessibilityAdjustableAction(_ handler: @escaping (AccessibilityAdjustmentDirection) -> Void)
        -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
}

// ---- gradients from a centre

/// Colours blended in circles out from a centre, from one radius to another.
@frozen public struct RadialGradient: ShapeStyle, View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var gradient: Gradient
    @usableFromInline var center: UnitPoint
    @usableFromInline var startRadius: CGFloat
    @usableFromInline var endRadius: CGFloat
    public init(gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
        self.gradient = gradient
        self.center = center
        self.startRadius = startRadius
        self.endRadius = endRadius
    }
    public init(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
        self.init(gradient: Gradient(colors: colors), center: center, startRadius: startRadius, endRadius: endRadius)
    }
    public init(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
        self.init(gradient: Gradient(stops: stops), center: center, startRadius: startRadius, endRadius: endRadius)
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let g = gradient, c = center, r0 = startRadius, r1 = endRadius
        return RNode(.hosted(make: { _CentredGradientView() }, update: { v in
            guard let v = v as? _CentredGradientView else { return }
            v.gradient = g.nsGradient
            v.fallback = g.stops.first?.color.nsColor
            v.center = c
            v.kind = .radial(r0, r1)
        }))
    }
}
extension RadialGradient: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { gradient.middle }
}

/// Colours blended as a sweep around a centre, from one angle to another.
@frozen public struct AngularGradient: ShapeStyle, View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var gradient: Gradient
    @usableFromInline var center: UnitPoint
    @usableFromInline var startAngle: Angle
    @usableFromInline var endAngle: Angle
    public init(gradient: Gradient, center: UnitPoint, startAngle: Angle = .zero, endAngle: Angle = .zero) {
        self.gradient = gradient
        self.center = center
        self.startAngle = startAngle
        // the same angle at both ends is a whole turn
        self.endAngle = endAngle == startAngle ? Angle(radians: startAngle.radians + 2 * .pi) : endAngle
    }
    public init(gradient: Gradient, center: UnitPoint, angle: Angle = .zero) {
        self.init(gradient: gradient, center: center, startAngle: angle, endAngle: Angle(radians: angle.radians + 2 * .pi))
    }
    public init(colors: [Color], center: UnitPoint, startAngle: Angle, endAngle: Angle) {
        self.init(gradient: Gradient(colors: colors), center: center, startAngle: startAngle, endAngle: endAngle)
    }
    public init(colors: [Color], center: UnitPoint, angle: Angle = .zero) {
        self.init(gradient: Gradient(colors: colors), center: center, angle: angle)
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let g = gradient, c = center, a0 = startAngle.radians, a1 = endAngle.radians
        return RNode(.hosted(make: { _CentredGradientView() }, update: { v in
            guard let v = v as? _CentredGradientView else { return }
            v.gradient = g.nsGradient
            v.fallback = g.stops.first?.color.nsColor
            v.center = c
            v.kind = .angular(a0, a1)
        }))
    }
}
extension AngularGradient: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { gradient.middle }
}

/// Draws a gradient out from a point of its bounds.
final class _CentredGradientView: NSView {
    enum Kind { case radial(CGFloat, CGFloat), angular(Double, Double) }
    var gradient: NSGradient? { didSet { needsDisplay = true } }
    var fallback: NSColor? { didSet { needsDisplay = true } }
    var center = UnitPoint.center { didSet { needsDisplay = true } }
    var kind = Kind.radial(0, 0) { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let gradient else {
            if let fallback { fallback.setFill(); bounds.fill() }
            return
        }
        let p = NSPoint(x: bounds.minX + center.x * bounds.width, y: bounds.minY + center.y * bounds.height)
        switch kind {
        case let .radial(r0, r1):
            gradient.draw(fromCenter: p, radius: r0, toCenter: p, radius: r1,
                          options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
        case let .angular(a0, a1):
            // thin wedges, each in the colour partway round
            let reach = hypot(bounds.width, bounds.height)
            let steps = 180
            for i in 0..<steps {
                let t0 = Double(i) / Double(steps), t1 = Double(i + 1) / Double(steps)
                let b0 = CGFloat(a0 + (a1 - a0) * t0), b1 = CGFloat(a0 + (a1 - a0) * t1)
                let wedge = NSBezierPath()
                wedge.move(to: p)
                wedge.line(to: NSPoint(x: p.x + reach * cos(b0), y: p.y + reach * sin(b0)))
                wedge.line(to: NSPoint(x: p.x + reach * cos(b1), y: p.y + reach * sin(b1)))
                wedge.close()
                gradient.interpolatedColor(atLocation: CGFloat((t0 + t1) / 2)).setFill()
                wedge.fill()
            }
        }
    }
}
