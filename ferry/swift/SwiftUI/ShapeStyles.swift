// SPDX-License-Identifier: GPL-3.0-or-later
//
// Shape styles (freemac 1.280): what a shape, a background or text can be
// filled with, under the names and layouts a Mac's SwiftUI gives them, so
// that an app built for a Mac, which inlines most of them, finds them as
// it expects. Written from Apple's public SwiftUI documentation and
// OpenSwiftUI (MIT). For Ferry nearly every style stands for one colour;
// a linear gradient is drawn as one when it is shown as a view.

import AppKit

// ---- the hierarchical styles: primary, secondary, tertiary, quaternary

/// One of the levels text and shapes are drawn at, from most to least prominent.
@frozen public struct HierarchicalShapeStyle: ShapeStyle {
    @usableFromInline var id: UInt32
    @usableFromInline init(id: UInt32) { self.id = id }
    public static var primary: HierarchicalShapeStyle { HierarchicalShapeStyle(id: 0) }
    public static var secondary: HierarchicalShapeStyle { HierarchicalShapeStyle(id: 1) }
    public static var tertiary: HierarchicalShapeStyle { HierarchicalShapeStyle(id: 2) }
    public static var quaternary: HierarchicalShapeStyle { HierarchicalShapeStyle(id: 3) }
    public static var quinary: HierarchicalShapeStyle { HierarchicalShapeStyle(id: 4) }
}

extension HierarchicalShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? {
        let base = env.foreground ?? Color.primary
        switch id {
        case 0: return base
        case 1: return env.foreground == nil ? Color.secondary : base.opacity(0.5)
        case 2: return Color(nsColor: NSColor.tertiaryLabelColor)
        case 4: return Color(nsColor: NSColor.labelColor.withAlphaComponent(0.05))
        default: return Color(nsColor: NSColor.labelColor.withAlphaComponent(0.1))
        }
    }
}

extension ShapeStyle where Self == HierarchicalShapeStyle {
    @_alwaysEmitIntoClient public static var primary: HierarchicalShapeStyle { .primary }
    @_alwaysEmitIntoClient public static var secondary: HierarchicalShapeStyle { .secondary }
    @_alwaysEmitIntoClient public static var tertiary: HierarchicalShapeStyle { .tertiary }
    @_alwaysEmitIntoClient public static var quaternary: HierarchicalShapeStyle { .quaternary }
    @_alwaysEmitIntoClient public static var quinary: HierarchicalShapeStyle { .quinary }
}

// ---- a style at a lower opacity

@frozen public struct _OpacityShapeStyle<Style: ShapeStyle>: ShapeStyle {
    public var style: Style
    public var opacity: Float
    @inlinable public init(style: Style, opacity: Float) { self.style = style; self.opacity = opacity }
}

extension _OpacityShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? {
        guard let c = SwiftUI._color(of: style, env) else { return nil }
        return Color(nsColor: c.nsColor.withAlphaComponent(c.nsColor.alphaComponent * CGFloat(opacity)))
    }
}

extension ShapeStyle {
    @inlinable public func opacity(_ opacity: Double) -> some ShapeStyle {
        _OpacityShapeStyle(style: self, opacity: Float(opacity))
    }
}

extension ShapeStyle where Self == ForegroundStyle {
    @_alwaysEmitIntoClient public static var foreground: ForegroundStyle { ForegroundStyle() }
}

extension ShapeStyle where Self == BackgroundStyle {
    @_alwaysEmitIntoClient public static var background: BackgroundStyle { BackgroundStyle() }
}

extension ForegroundStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { env.foreground }
}

extension BackgroundStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { Color(nsColor: NSColor.windowBackgroundColor) }
}

// ---- the tint and the separator

/// The app's tint, or the accent colour where none is set.
public struct TintShapeStyle: ShapeStyle {
    public init() {}
}
extension TintShapeStyle: _ColorStyle {
    /// what tint() set, then the accent colour (freemac 1.419)
    func _color(_ env: EnvironmentValues) -> Color? {
        if let tint = env.tint {
            var outer = env
            outer.tint = nil
            if let c = tint._color(outer) { return c }
        }
        return env.accentColor ?? Color.accentColor
    }
}
/// The colours as styles, as in .fill(.blue) or .foregroundStyle(.red)
/// (freemac 1.420).
extension ShapeStyle where Self == Color {
    @_alwaysEmitIntoClient public static var black: Color { Color.black }
    @_alwaysEmitIntoClient public static var white: Color { Color.white }
    @_alwaysEmitIntoClient public static var gray: Color { Color.gray }
    @_alwaysEmitIntoClient public static var red: Color { Color.red }
    @_alwaysEmitIntoClient public static var green: Color { Color.green }
    @_alwaysEmitIntoClient public static var blue: Color { Color.blue }
    @_alwaysEmitIntoClient public static var orange: Color { Color.orange }
    @_alwaysEmitIntoClient public static var yellow: Color { Color.yellow }
    @_alwaysEmitIntoClient public static var pink: Color { Color.pink }
    @_alwaysEmitIntoClient public static var purple: Color { Color.purple }
    @_alwaysEmitIntoClient public static var clear: Color { Color.clear }
    @_alwaysEmitIntoClient public static var mint: Color { Color.mint }
    @_alwaysEmitIntoClient public static var teal: Color { Color.teal }
    @_alwaysEmitIntoClient public static var cyan: Color { Color.cyan }
    @_alwaysEmitIntoClient public static var indigo: Color { Color.indigo }
    @_alwaysEmitIntoClient public static var brown: Color { Color.brown }
}
extension ShapeStyle where Self == TintShapeStyle {
    @_alwaysEmitIntoClient public static var tint: TintShapeStyle { TintShapeStyle() }
}

/// The colour of the lines between things.
public struct SeparatorShapeStyle: ShapeStyle {
    public init() {}
}
extension SeparatorShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { Color(nsColor: NSColor.separatorColor) }
}
extension ShapeStyle where Self == SeparatorShapeStyle {
    @_alwaysEmitIntoClient public static var separator: SeparatorShapeStyle { SeparatorShapeStyle() }
}

// ---- materials: on a Mac, a blur of what is behind; here, the window's colour

public struct Material: ShapeStyle {
    let level: Int
    public static var ultraThin: Material { Material(level: 0) }
    public static var thin: Material { Material(level: 1) }
    public static var regular: Material { Material(level: 2) }
    public static var thick: Material { Material(level: 3) }
    public static var ultraThick: Material { Material(level: 4) }
    public static var bar: Material { Material(level: 5) }
}
extension Material: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? {
        let alpha: [CGFloat] = [0.55, 0.7, 0.82, 0.92, 0.97, 0.9]
        return Color(nsColor: NSColor.windowBackgroundColor.withAlphaComponent(alpha[min(level, 5)]))
    }
}
extension ShapeStyle where Self == Material {
    @_alwaysEmitIntoClient public static var ultraThinMaterial: Material { .ultraThin }
    @_alwaysEmitIntoClient public static var thinMaterial: Material { .thin }
    @_alwaysEmitIntoClient public static var regularMaterial: Material { .regular }
    @_alwaysEmitIntoClient public static var thickMaterial: Material { .thick }
    @_alwaysEmitIntoClient public static var ultraThickMaterial: Material { .ultraThick }
    @_alwaysEmitIntoClient public static var bar: Material { .bar }
}

// ---- any style, its type hidden

@usableFromInline class AnyShapeStyleBox {
    let color: (EnvironmentValues) -> Color?
    init(_ color: @escaping (EnvironmentValues) -> Color?) { self.color = color }
}

@frozen public struct AnyShapeStyle: ShapeStyle {
    @usableFromInline var storage: AnyShapeStyleBox
    public init<S: ShapeStyle>(_ style: S) {
        storage = AnyShapeStyleBox { env in SwiftUI._color(of: style, env) }
    }
}
extension AnyShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { storage.color(env) }
}

// ---- gradients

/// Colours and where each falls, from 0 to 1.
@frozen public struct Gradient: Hashable {
    @frozen public struct Stop: Hashable {
        public var color: Color
        public var location: CGFloat
        public init(color: Color, location: CGFloat) { self.color = color; self.location = location }
    }
    public var stops: [Stop]
    public init(stops: [Stop]) { self.stops = stops }
    public init(colors: [Color]) {
        let n = colors.count
        stops = colors.enumerated().map { Stop(color: $1, location: n > 1 ? CGFloat($0) / CGFloat(n - 1) : 0) }
    }

    var nsGradient: NSGradient? {
        guard stops.count > 1 else { return nil }
        var locations = stops.map { $0.location }
        return NSGradient(colors: stops.map { $0.color.nsColor }, atLocations: &locations,
                          colorSpace: NSColorSpace.sRGB)
    }
    /// The colour halfway along, for where one colour has to stand for the whole.
    var middle: Color? {
        guard let first = stops.first else { return nil }
        guard stops.count > 1, let last = stops.last else { return first.color }
        return Color(nsColor: first.color.nsColor.blendedColor(withFraction: 0.5, of: last.color.nsColor) ?? first.color.nsColor)
    }
}

@usableFromInline class AnyGradientBox: Hashable {
    let gradient: Gradient
    init(_ gradient: Gradient) { self.gradient = gradient }
    @usableFromInline static func == (a: AnyGradientBox, b: AnyGradientBox) -> Bool { a.gradient == b.gradient }
    @usableFromInline func hash(into h: inout Hasher) { h.combine(gradient) }
}

/// A gradient worked out from one colour, as Color.gradient makes.
@frozen public struct AnyGradient: Hashable, ShapeStyle {
    @usableFromInline var provider: AnyGradientBox
    public init(_ gradient: Gradient) { provider = AnyGradientBox(gradient) }
}
extension AnyGradient: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { provider.gradient.middle }
}

/// Colours blended along a line across the room a view is given.
@frozen public struct LinearGradient: ShapeStyle, View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var gradient: Gradient
    @usableFromInline var startPoint: UnitPoint
    @usableFromInline var endPoint: UnitPoint
    public init(gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) {
        self.gradient = gradient
        self.startPoint = startPoint
        self.endPoint = endPoint
    }
    public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {
        self.init(gradient: Gradient(colors: colors), startPoint: startPoint, endPoint: endPoint)
    }
    public init(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) {
        self.init(gradient: Gradient(stops: stops), startPoint: startPoint, endPoint: endPoint)
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let g = gradient
        // The angle, flipped views being y-down: 0 runs left to right.
        let dx = endPoint.x - startPoint.x, dy = endPoint.y - startPoint.y
        let angle = -atan2(dy, dx) * 180 / .pi
        return RNode(.hosted(make: { _GradientView() }, update: { v in
            guard let v = v as? _GradientView else { return }
            v.gradient = g.nsGradient
            v.fallback = g.stops.first?.color.nsColor
            v.angle = angle
        }))
    }
}
extension LinearGradient: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { gradient.middle }
}

/// Draws a gradient into its bounds.
final class _GradientView: NSView {
    var gradient: NSGradient? { didSet { needsDisplay = true } }
    var fallback: NSColor? { didSet { needsDisplay = true } }
    var angle: CGFloat = 0 { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        if let gradient { gradient.draw(in: bounds, angle: angle) }
        else if let fallback { fallback.setFill(); bounds.fill() }
    }
}

// ---- more of Color

extension Color {
    /// The colour spaces a colour can be given in; Ferry draws each as sRGB.
    public enum RGBColorSpace: Hashable, Sendable {
        case sRGB, sRGBLinear, displayP3
    }
    public init(_ colorSpace: RGBColorSpace, red: Double, green: Double, blue: Double, opacity: Double = 1) {
        if colorSpace == .sRGBLinear {
            func g(_ v: Double) -> Double { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
            self.init(red: g(red), green: g(green), blue: g(blue), opacity: opacity)
        } else {
            self.init(red: red, green: green, blue: blue, opacity: opacity)
        }
    }
    public init(_ colorSpace: RGBColorSpace = .sRGB, white: Double, opacity: Double = 1) {
        self.init(colorSpace, red: white, green: white, blue: white, opacity: opacity)
    }
    public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1) {
        self.init(nsColor: NSColor(hue: CGFloat(hue), saturation: CGFloat(saturation),
                                   brightness: CGFloat(brightness), alpha: CGFloat(opacity)))
    }
    /// A colour from the app's asset catalogue.
    public init(_ name: String, bundle: Bundle? = nil) {
        if let c = NSColor(named: name, bundle: bundle ?? Bundle.main) { self.init(nsColor: c) }
        else { self.init(kind: .named(name)) }
    }
    public init(_ color: NSColor) { self.init(nsColor: color) }
    public init(_ cgColor: CGColor) { self.init(nsColor: NSColor(cgColor: cgColor) ?? NSColor.labelColor) }
    public init(cgColor: CGColor) { self.init(cgColor) }
    public var cgColor: CGColor? { nsColor.cgColor }
    public var gradient: AnyGradient {
        let c = nsColor
        let top = c.blendedColor(withFraction: 0.15, of: NSColor.white) ?? c
        return AnyGradient(Gradient(colors: [Color(nsColor: top), self]))
    }
}

extension NSColor {
    /// The AppKit colour a SwiftUI colour stands for.
    public convenience init(_ color: Color) {
        let c = color.nsColor.usingColorSpace(NSColorSpace.sRGB) ?? color.nsColor
        self.init(srgbRed: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)
    }
}
