// SPDX-License-Identifier: GPL-3.0-or-later
//
// Shapes, views layered over and under others, GeometryReader, alerts and
// sheets (freemac 1.230), with the names Apple's SwiftUI documentation
// gives them; Ferry's own code. A shape fills the room it is offered and is
// drawn with AppKit's Bézier paths, filled with its colour (the foreground
// colour, or the text colour, when none is given) or stroked. An overlay or
// a background is offered the size of the view it is on and placed by its
// alignment. A GeometryReader takes the room it is offered and builds its
// content with that size; when the size changes, the bodies run again. An
// alert is an NSAlert, as a sheet on the view's window (or on its own when
// the view is in none), with the buttons of its actions; a sheet is a
// window of its own shown as a sheet on the view's window.

import AppKit

// ---- paths and shapes

/// The outline of a shape: lines, rectangles, ellipses and rounded
/// rectangles, in the coordinates of the room the shape is given.
///
/// An app built for a Mac makes, copies and lets go of paths in its own
/// code, as a Mac's SwiftUI lays a Path out (freemac 1.286, Ice): 33
/// bytes, the last saying which kind of outline the path holds, and the
/// kind that holds a reference to a box at the start. So Ferry's path is
/// laid out that way, with its outline always in a box: an app's copy
/// keeps the box, and letting go of it lets go of the box.
@frozen public struct Path {
    enum Element {
        case move(CGPoint), line(CGPoint), close
        case rect(CGRect), ellipse(CGRect), rounded(CGRect, CGFloat)
        case quad(CGPoint, CGPoint), curve(CGPoint, CGPoint, CGPoint)
    }
    @usableFromInline final class _Box {
        var elements: [Element]
        init(_ elements: [Element]) { self.elements = elements }
    }
    @usableFromInline var _box: _Box
    @usableFromInline var _rest: (Int, Int, Int) = (0, 0, 0)
    @usableFromInline var _kind: UInt8 = 5

    var elements: [Element] {
        get { _box.elements }
        _modify {
            if !isKnownUniquelyReferenced(&_box) { _box = _Box(_box.elements) }
            yield &_box.elements
        }
    }

    init(_elements: [Element]) { _box = _Box(_elements) }
    public init() { self.init(_elements: []) }
    public init(_ rect: CGRect) { self.init(_elements: [.rect(rect)]) }
    public init(ellipseIn rect: CGRect) { self.init(_elements: [.ellipse(rect)]) }
    public init(roundedRect rect: CGRect, cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) {
        self.init(_elements: [.rounded(rect, cornerRadius)])
    }
    public init(_ build: (inout Path) -> Void) { self.init(); build(&self) }

    public mutating func move(to p: CGPoint) { elements.append(.move(p)) }
    public mutating func addLine(to p: CGPoint) { elements.append(.line(p)) }
    public mutating func addLines(_ ps: [CGPoint]) {
        guard let first = ps.first else { return }
        move(to: first)
        for p in ps.dropFirst() { addLine(to: p) }
    }
    public mutating func addQuadCurve(to p: CGPoint, control: CGPoint) { elements.append(.quad(p, control)) }
    public mutating func addCurve(to p: CGPoint, control1: CGPoint, control2: CGPoint) {
        elements.append(.curve(p, control1, control2))
    }
    public mutating func addRect(_ r: CGRect) { elements.append(.rect(r)) }
    public mutating func addEllipse(in r: CGRect) { elements.append(.ellipse(r)) }
    public mutating func addRoundedRect(in r: CGRect, cornerSize: CGSize, style: RoundedCornerStyle = .continuous) {
        elements.append(.rounded(r, min(cornerSize.width, cornerSize.height)))
    }
    public mutating func closeSubpath() { elements.append(.close) }

    var bezier: NSBezierPath {
        let b = NSBezierPath()
        var last = CGPoint.zero
        for e in elements {
            switch e {
            case .move(let p): b.move(to: p); last = p
            case .line(let p): b.line(to: p); last = p
            case .close: b.close()
            case .rect(let r): b.appendRect(r)
            case .ellipse(let r): b.appendOval(in: r)
            case .rounded(let r, let c): b.appendRoundedRect(r, xRadius: c, yRadius: c)
            case .quad(let p, let c):
                // a quadratic curve as the cubic one it is
                let c1 = CGPoint(x: last.x + 2 / 3 * (c.x - last.x), y: last.y + 2 / 3 * (c.y - last.y))
                let c2 = CGPoint(x: p.x + 2 / 3 * (c.x - p.x), y: p.y + 2 / 3 * (c.y - p.y))
                b.curve(to: p, controlPoint1: c1, controlPoint2: c2)
                last = p
            case .curve(let p, let c1, let c2): b.curve(to: p, controlPoint1: c1, controlPoint2: c2); last = p
            }
        }
        return b
    }
}

extension Path {
    /// The path as runs of straight lines: curves, ovals and rounded corners
    /// cut into short ones. An oval starts at its right and goes round the
    /// way the clock does on screen, as a Mac's does.
    var _polylines: [(points: [CGPoint], closed: Bool)] {
        var runs: [(points: [CGPoint], closed: Bool)] = []
        var current: [CGPoint] = []
        func finish(closed: Bool) {
            if current.count > 1 { runs.append((current, closed)) }
            current = []
        }
        func arc(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ a0: CGFloat, _ a1: CGFloat, _ steps: Int) -> [CGPoint] {
            (0...steps).map { i in
                let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(steps)
                return CGPoint(x: c.x + rx * cos(a), y: c.y + ry * sin(a))
            }
        }
        for e in elements {
            let last = current.last ?? .zero
            switch e {
            case .move(let p): finish(closed: false); current = [p]
            case .line(let p): if current.isEmpty { current = [last] }; current.append(p)
            case .close:
                if let first = current.first { current.append(first) }
                finish(closed: true)
            case .rect(let r):
                finish(closed: false)
                current = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                           CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)]
                finish(closed: true)
            case .ellipse(let r):
                finish(closed: false)
                current = arc(CGPoint(x: r.midX, y: r.midY), r.width / 2, r.height / 2, 0, 2 * .pi, 96)
                finish(closed: true)
            case .rounded(let r, let radius):
                finish(closed: false)
                let c = min(radius, r.width / 2, r.height / 2)
                let h = CGFloat.pi / 2
                current = arc(CGPoint(x: r.maxX - c, y: r.minY + c), c, c, -h, 0, 8)
                    + arc(CGPoint(x: r.maxX - c, y: r.maxY - c), c, c, 0, h, 8)
                    + arc(CGPoint(x: r.minX + c, y: r.maxY - c), c, c, h, 2 * h, 8)
                    + arc(CGPoint(x: r.minX + c, y: r.minY + c), c, c, 2 * h, 3 * h, 8)
                current.append(current[0])
                finish(closed: true)
            case .quad(let p, let k):
                if current.isEmpty { current = [last] }
                let a = current.last!
                for i in 1...16 {
                    let t = CGFloat(i) / 16, u = 1 - t
                    current.append(CGPoint(x: u * u * a.x + 2 * u * t * k.x + t * t * p.x,
                                           y: u * u * a.y + 2 * u * t * k.y + t * t * p.y))
                }
            case .curve(let p, let k1, let k2):
                if current.isEmpty { current = [last] }
                let a = current.last!
                for i in 1...24 {
                    let t = CGFloat(i) / 24, u = 1 - t
                    let x = u * u * u * a.x + 3 * u * u * t * k1.x + 3 * u * t * t * k2.x + t * t * t * p.x
                    let y = u * u * u * a.y + 3 * u * u * t * k1.y + 3 * u * t * t * k2.y + t * t * t * p.y
                    current.append(CGPoint(x: x, y: y))
                }
            }
        }
        finish(closed: false)
        return runs
    }

    /// The part of the path between two fractions of its length, as a
    /// Mac's trim draws a ring filling round (freemac 1.434).
    public func trimmedPath(from: CGFloat, to: CGFloat) -> Path {
        let from = max(0, min(1, from)), to = max(0, min(1, to))
        if from <= 0 && to >= 1 { return self }
        guard to > from else { return Path() }
        let runs = _polylines
        func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }
        let total = runs.reduce(CGFloat(0)) { sum, run in
            sum + zip(run.points, run.points.dropFirst()).reduce(0) { $0 + dist($1.0, $1.1) }
        }
        guard total > 0 else { return Path() }
        let start = from * total, end = to * total
        var out = Path()
        var walked: CGFloat = 0
        for run in runs {
            var drawing = false
            for (a, b) in zip(run.points, run.points.dropFirst()) {
                let d = dist(a, b)
                let s0 = walked, s1 = walked + d
                walked = s1
                if s1 < start || s0 > end || d == 0 { drawing = false; continue }
                func at(_ s: CGFloat) -> CGPoint {
                    let t = (s - s0) / d
                    return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                }
                if !drawing { out.move(to: s0 < start ? at(start) : a); drawing = true }
                out.addLine(to: s1 > end ? at(end) : b)
            }
        }
        return out
    }
}

public enum RoundedCornerStyle: Hashable, Sendable { case circular, continuous }

/// Something a shape is filled or stroked with: a colour, a gradient, a
/// material; for Ferry, the colour it stands for.
public protocol ShapeStyle {}
extension Color: ShapeStyle {}

/// How a shape's inside is worked out when it is filled.
@frozen public struct FillStyle: Equatable {
    public var isEOFilled: Bool
    public var isAntialiased: Bool
    @inlinable public init(eoFill: Bool = false, antialiased: Bool = true) {
        isEOFilled = eoFill; isAntialiased = antialiased
    }
}

/// The background a view is drawn on: the window's, for Ferry.
@frozen public struct BackgroundStyle: ShapeStyle {
    @inlinable public init() {}
}

/// The colour text and shapes in a view are drawn in.
@frozen public struct ForegroundStyle: ShapeStyle {
    @inlinable public init() {}
}

/// How a stroke is drawn, as on a Mac.
@frozen public struct StrokeStyle: Equatable {
    public var lineWidth: CGFloat
    public var lineCap: CGLineCap
    public var lineJoin: CGLineJoin
    public var miterLimit: CGFloat
    public var dash: [CGFloat]
    public var dashPhase: CGFloat
    public init(lineWidth: CGFloat = 1, lineCap: CGLineCap = .butt, lineJoin: CGLineJoin = .miter,
                miterLimit: CGFloat = 10, dash: [CGFloat] = [CGFloat](), dashPhase: CGFloat = 0) {
        self.lineWidth = lineWidth
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.miterLimit = miterLimit
        self.dash = dash
        self.dashPhase = dashPhase
    }
}

/// A view that is an outline, drawn in the room it is given. As on a
/// Mac it is animatable, and says what it is drawn as, whether it is
/// mirrored right to left, and what size it takes (freemac 1.286; the
/// defaults are in Animatable.swift).
public protocol Shape: Animatable, View {
    func path(in rect: CGRect) -> Path
    static var role: ShapeRole { get }
    var layoutDirectionBehavior: LayoutDirectionBehavior { get }
    func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize
}

extension Shape {
    public var body: _ShapeView<Self, ForegroundStyle> { _ShapeView(shape: self, style: ForegroundStyle()) }
    @inlinable public func fill<S: ShapeStyle>(_ content: S, style: FillStyle = FillStyle()) -> some View {
        _ShapeView(shape: self, style: content, fillStyle: style)
    }
    @inlinable public func fill(style: FillStyle = FillStyle()) -> some View {
        _ShapeView(shape: self, style: ForegroundStyle(), fillStyle: style)
    }
    @inlinable public func stroke(style: StrokeStyle) -> some Shape { _StrokedShape(shape: self, style: style) }
    @inlinable public func stroke(lineWidth: CGFloat = 1) -> some Shape { stroke(style: StrokeStyle(lineWidth: lineWidth)) }
    @inlinable public func stroke<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> some View {
        stroke(style: style).fill(content)
    }
    @inlinable public func stroke<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1) -> some View {
        stroke(content, style: StrokeStyle(lineWidth: lineWidth))
    }
    @inlinable public func trim(from startFraction: CGFloat = 0, to endFraction: CGFloat = 1) -> some Shape {
        _TrimmedShape(shape: self, startFraction: startFraction, endFraction: endFraction)
    }
}

/// A shape that can be drawn inset from the room it is given.
public protocol InsettableShape: Shape {
    associatedtype InsetShape: InsettableShape
    func inset(by amount: CGFloat) -> InsetShape
}

extension InsettableShape {
    @inlinable @_disfavoredOverload
    public func strokeBorder<S: ShapeStyle>(_ content: S, style: StrokeStyle, antialiased: Bool = true) -> some View {
        inset(by: style.lineWidth * 0.5).stroke(style: style).fill(content, style: FillStyle(antialiased: antialiased))
    }
    @inlinable @_disfavoredOverload
    public func strokeBorder(style: StrokeStyle, antialiased: Bool = true) -> some View {
        inset(by: style.lineWidth * 0.5).stroke(style: style).fill(style: FillStyle(antialiased: antialiased))
    }
    @inlinable @_disfavoredOverload
    public func strokeBorder<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
        strokeBorder(content, style: StrokeStyle(lineWidth: lineWidth), antialiased: antialiased)
    }
    @inlinable @_disfavoredOverload
    public func strokeBorder(lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
        strokeBorder(style: StrokeStyle(lineWidth: lineWidth), antialiased: antialiased)
    }
}

/// A shape as it is drawn: the shape, what fills it, and how.
@frozen public struct _ShapeView<Content: Shape, Style: ShapeStyle>: View, _PrimitiveView {
    public typealias Body = Never
    public var shape: Content
    public var style: Style
    public var fillStyle: FillStyle
    @inlinable public init(shape: Content, style: Style, fillStyle: FillStyle = FillStyle()) {
        self.shape = shape; self.style = style; self.fillStyle = fillStyle
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let color = _color(of: style, cx.environment)
        if let stroked = shape as? _StrokedShapeInfo {
            let st = stroked._stroke
            return RNode(.shape(ShapeSpec(path: stroked._basePath, fill: nil,
                                          stroke: color ?? cx.environment.foreground ?? Color.primary,
                                          lineWidth: st.lineWidth, inset: false)))
        }
        let shape = shape
        return RNode(.shape(ShapeSpec(path: { shape.path(in: $0) }, fill: color, stroke: nil, lineWidth: 1, inset: false)))
    }
}

/// A shape's outline, as a shape of its own.
@frozen public struct _StrokedShape<S: Shape>: Shape {
    public var shape: S
    public var style: StrokeStyle
    @inlinable public init(shape: S, style: StrokeStyle) { self.shape = shape; self.style = style }
    public func path(in rect: CGRect) -> Path { shape.path(in: rect) }
}

protocol _StrokedShapeInfo {
    var _stroke: StrokeStyle { get }
    var _basePath: (CGRect) -> Path { get }
}
extension _StrokedShape: _StrokedShapeInfo {
    var _stroke: StrokeStyle { style }
    var _basePath: (CGRect) -> Path { let s = shape; return { s.path(in: $0) } }
}

/// Part of a shape's outline; Ferry draws the whole.
@frozen public struct _TrimmedShape<S: Shape>: Shape {
    public var shape: S
    public var startFraction: CGFloat
    public var endFraction: CGFloat
    @inlinable public init(shape: S, startFraction: CGFloat = 0, endFraction: CGFloat = 1) {
        self.shape = shape; self.startFraction = startFraction; self.endFraction = endFraction
    }
    public func path(in rect: CGRect) -> Path {
        shape.path(in: rect).trimmedPath(from: startFraction, to: endFraction)
    }
}

struct ShapeSpec {
    let path: (CGRect) -> Path
    let fill: Color?
    let stroke: Color?
    let lineWidth: CGFloat
    let inset: Bool
}

@frozen public struct Rectangle: Shape {
    @inlinable public init() {}
    public func path(in rect: CGRect) -> Path { Path(rect) }
}

@frozen public struct RoundedRectangle: Shape {
    public var cornerSize: CGSize
    public var style: RoundedCornerStyle
    @inlinable public init(cornerSize: CGSize, style: RoundedCornerStyle = .continuous) {
        self.cornerSize = cornerSize
        self.style = style
    }
    @inlinable public init(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) {
        self.init(cornerSize: CGSize(width: cornerRadius, height: cornerRadius), style: style)
    }
    public func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: min(cornerSize.width, cornerSize.height))
    }
}

@frozen public struct Circle: Shape {
    @inlinable public init() {}
    public func path(in rect: CGRect) -> Path {
        let d = min(rect.width, rect.height)
        return Path(ellipseIn: CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d))
    }
}

@frozen public struct Ellipse: Shape {
    @inlinable public init() {}
    public func path(in rect: CGRect) -> Path { Path(ellipseIn: rect) }
}

@frozen public struct Capsule: Shape {
    public var style: RoundedCornerStyle
    @inlinable public init(style: RoundedCornerStyle = .continuous) { self.style = style }
    public func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2)
    }
}

// The shapes as they are drawn inset (freemac 1.280): a Mac's SwiftUI
// writes an inset shape as one of these, inlined into the app.

extension Rectangle: InsettableShape {
    @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(amount: amount) }
    @usableFromInline @frozen struct _Inset: InsettableShape {
        @usableFromInline var amount: CGFloat
        @inlinable init(amount: CGFloat) { self.amount = amount }
        @usableFromInline func path(in rect: CGRect) -> Path { Rectangle().path(in: rect.insetBy(dx: amount, dy: amount)) }
        @inlinable func inset(by amount: CGFloat) -> Self { var c = self; c.amount += amount; return c }
    }
}

extension RoundedRectangle: InsettableShape {
    @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(base: self, amount: amount) }
    @usableFromInline @frozen struct _Inset: InsettableShape {
        @usableFromInline var base: RoundedRectangle
        @usableFromInline var amount: CGFloat
        @inlinable init(base: RoundedRectangle, amount: CGFloat) { self.base = base; self.amount = amount }
        @usableFromInline func path(in rect: CGRect) -> Path {
            guard rect.width >= amount * 2, rect.height >= amount * 2 else { return Path() }
            let w = max(base.cornerSize.width - amount, 0), h = max(base.cornerSize.height - amount, 0)
            return RoundedRectangle(cornerSize: CGSize(width: w, height: h), style: base.style)
                .path(in: rect.insetBy(dx: amount, dy: amount))
        }
        @inlinable func inset(by amount: CGFloat) -> Self { var c = self; c.amount += amount; return c }
    }
}

extension Capsule: InsettableShape {
    @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(amount: amount) }
    @usableFromInline @frozen struct _Inset: InsettableShape {
        @usableFromInline var amount: CGFloat
        @inlinable init(amount: CGFloat) { self.amount = amount }
        @usableFromInline func path(in rect: CGRect) -> Path { Capsule().path(in: rect.insetBy(dx: amount, dy: amount)) }
        @inlinable func inset(by amount: CGFloat) -> Self { var c = self; c.amount += amount; return c }
    }
}

extension Ellipse: InsettableShape {
    @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(amount: amount) }
    @usableFromInline @frozen struct _Inset: InsettableShape {
        @usableFromInline var amount: CGFloat
        @inlinable init(amount: CGFloat) { self.amount = amount }
        @usableFromInline func path(in rect: CGRect) -> Path { Ellipse().path(in: rect.insetBy(dx: amount, dy: amount)) }
        @inlinable func inset(by amount: CGFloat) -> Self { var c = self; c.amount += amount; return c }
    }
}

extension Circle: InsettableShape {
    @inlinable public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(amount: amount) }
    @usableFromInline @frozen struct _Inset: InsettableShape {
        @usableFromInline var amount: CGFloat
        @inlinable init(amount: CGFloat) { self.amount = amount }
        @usableFromInline func path(in rect: CGRect) -> Path { Circle().path(in: rect.insetBy(dx: amount, dy: amount)) }
        @inlinable func inset(by amount: CGFloat) -> Self { var c = self; c.amount += amount; return c }
    }
}

/// Draws a shape node.
final class ShapeView: NSView {
    var spec: ShapeSpec? { didSet { needsDisplay = true } }
    var defaultColor = NSColor.labelColor { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let spec else { return }
        if let stroke = spec.stroke {
            let r = spec.inset ? bounds.insetBy(dx: spec.lineWidth / 2, dy: spec.lineWidth / 2) : bounds
            let b = spec.path(r).bezier
            b.lineWidth = spec.lineWidth
            stroke.nsColor.setStroke()
            b.stroke()
        } else {
            (spec.fill?.nsColor ?? defaultColor).setFill()
            spec.path(bounds).bezier.fill()
        }
    }

    /// As on a Mac, a shape takes clicks only where it draws: inside a
    /// filled shape, on a stroked one's line, and nowhere when its colour
    /// is clear, so a faded outline laid over a text field leaves the
    /// field its clicks (Pika's hex readout, freemac 1.389).
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let spec, !isHidden, alphaValue > 0, let sup = superview else { return nil }
        let p = convert(point, from: sup)
        guard bounds.contains(p) else { return nil }
        let color = spec.stroke?.nsColor ?? spec.fill?.nsColor ?? defaultColor
        if color.alphaComponent <= 0 { return nil }
        if spec.stroke != nil {
            let w = max(spec.lineWidth, 1)
            let r = spec.inset ? bounds.insetBy(dx: spec.lineWidth / 2, dy: spec.lineWidth / 2) : bounds
            let outer = spec.path(r.insetBy(dx: -w / 2, dy: -w / 2)).bezier
            let inner = spec.path(r.insetBy(dx: w / 2, dy: w / 2)).bezier
            return outer.contains(p) && !inner.contains(p) ? self : nil
        }
        return spec.path(bounds).bezier.contains(p) ? self : nil
    }
}

// ---- GeometryReader

/// The size a GeometryReader was given. As on a Mac, a proxy kept past its
/// body (in a task that reads it after a pause, as Maccy's popup sizes
/// itself) reads the reader's size as it is now, not as it was when the
/// body ran (freemac 1.284).
public struct GeometryProxy {
    let box: _GeometryBox?
    let fixed: CGSize
    init(size: CGSize) { box = nil; fixed = size }
    init(_ box: _GeometryBox) { self.box = box; fixed = box.size }
    public var size: CGSize { box?.size ?? fixed }
    public var safeAreaInsets: EdgeInsets { EdgeInsets() }
    /// Its frame: from its own top left, from its window's (global), or
    /// from a view's named with coordinateSpace (1.434). Reading where it
    /// is has it run its body again when it moves.
    public func frame(in space: CoordinateSpace) -> CGRect {
        guard let box, case let origin? = box.origin(in: space) else { return CGRect(origin: .zero, size: size) }
        return CGRect(origin: origin, size: size)
    }
    /// Where an anchor's rectangle or point is, from this reader's top left (1.434).
    public subscript<T>(anchor: Anchor<T>) -> T {
        let mine = box?.origin(in: .global) ?? .zero
        return anchor.box._value(from: mine) as! T
    }
    /// A named coordinate space's bounds, from this reader's top left;
    /// nil when no view is named so (1.434).
    public func bounds(of space: NamedCoordinateSpace) -> CGRect? {
        guard let box, let host = box.host else { return nil }
        host.namedSpacesRead = true
        guard let r = host.namedSpaces[space.name] else { return nil }
        let mine = box.origin(in: .global) ?? .zero
        return r.offsetBy(dx: -mine.x, dy: -mine.y)
    }
}

/// Where a frame is measured from; a GeometryReader's own room here.
public enum CoordinateSpace: Hashable {
    case global, local
    case named(AnyHashable)
}

final class _GeometryBox {
    var size = CGSize.zero
    var measured = false   // given its size by a layout yet
    /// Where it was placed in its window, and whether its body read that (1.434).
    var placedAt = CGPoint.zero
    var originRead = false
    weak var host: HostCore?
    func origin(in space: CoordinateSpace) -> CGPoint? {
        switch space {
        case .local: return nil
        case .global:
            originRead = true
            return placedAt
        case .named(let name):
            originRead = true
            host?.namedSpacesRead = true
            let base = host?.namedSpaces[name]?.origin ?? .zero
            return CGPoint(x: placedAt.x - base.x, y: placedAt.y - base.y)
        }
    }
}

/// A view built from the size it is given, which takes all the room it is offered.
@frozen public struct GeometryReader<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline let content: (GeometryProxy) -> Content
    public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) { self.content = content }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        let box = (slot.values[-5] as? _GeometryBox) ?? _GeometryBox()
        slot.values[-5] = box
        if !box.measured { cx.host.unmeasuredDepth += 1 }
        let inner = cx.resolve(content(GeometryProxy(box)), at: 0)
        if !box.measured { cx.host.unmeasuredDepth -= 1 }
        let host = cx.host
        let path = cx.path
        let node = RNode(.geometry({ [weak host] size in
            // the first size it is given runs the bodies again even when
            // it is zero, for the preferences held back until then
            if size != box.size || !box.measured {
                if _traceInvalidate { fputs("swiftui: geometry \(size.width)x\(size.height), was \(box.size.width)x\(box.size.height) at \(path)\n", stderr) }
                box.size = size
                box.measured = true
                host?.invalidate()
            }
        }), children: [inner])
        node.unmeasured = !box.measured
        box.host = host
        node.onPlace = { [weak host] r in
            if r.origin != box.placedAt {
                box.placedAt = r.origin
                if box.originRead { host?.invalidate() }
            }
        }
        return node
    }
}

// ---- alerts and sheets

/// What a view keeps of an alert or a sheet it shows.
final class _Presented {
    var alert: NSAlert?
    var sheet: NSWindow?
    weak var parent: NSWindow?
}

/// The buttons in an alert's actions: their titles and what they do.
private func buttons(in n: RNode) -> [(String, () -> Void)] {
    if case .button(let title, let action) = n.kind { return [(title, action)] }
    return n.children.flatMap { buttons(in: $0) }
}

extension View {
    /// An alert with a title, the buttons of its actions (OK when there
    /// are none) and a message, shown while isPresented is true.
    public func alert<A: View, M: View>(_ title: String, isPresented: Binding<Bool>,
                                        @ViewBuilder actions: () -> A,
                                        @ViewBuilder message: () -> M) -> some View {
        let actionsView = actions(), messageView = message()
        return _wrap { n, cx in
            let shown = cx.host.slot(cx.path).presented(-6)
            cx.host.visited.insert(cx.path)
            let wanted = isPresented.wrappedValue
            if wanted && shown.alert == nil {
                let found = buttons(in: cx.child("actions").resolve(actionsView))
                let text = cx.child("message").resolve(messageView).firstText ?? ""
                let host = cx.host
                cx.host.appearHandlers.append {
                    let alert = NSAlert()
                    alert.messageText = title
                    alert.informativeText = text
                    let all = found.isEmpty ? [("OK", {})] : found
                    for (t, _) in all { alert.addButton(withTitle: t) }
                    shown.alert = alert
                    let done: (NSApplication.ModalResponse) -> Void = { response in
                        let i = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
                        shown.alert = nil
                        isPresented.wrappedValue = false
                        if i >= 0 && i < all.count { all[i].1() }
                    }
                    if let w = host.container?.window {
                        shown.parent = w
                        alert.beginSheetModal(for: w, completionHandler: done)
                    } else {
                        done(alert.runModal())
                    }
                }
            } else if !wanted, let alert = shown.alert {
                shown.alert = nil
                if let w = shown.parent, let sheet = alert.window as NSWindow? { w.endSheet(sheet) }
            }
            return n
        }
    }
    public func alert<A: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View {
        alert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }
    public func alert<A: View, M: View>(_ title: LocalizedStringKey, isPresented: Binding<Bool>,
                                        @ViewBuilder actions: () -> A,
                                        @ViewBuilder message: () -> M) -> some View {
        alert(title.resolved(table: nil, bundle: Bundle.main), isPresented: isPresented, actions: actions, message: message)
    }
    public func alert<A: View>(_ title: LocalizedStringKey, isPresented: Binding<Bool>,
                               @ViewBuilder actions: () -> A) -> some View {
        alert(title.resolved(table: nil, bundle: Bundle.main), isPresented: isPresented, actions: actions,
              message: { EmptyView() })
    }
    public func alert<A: View, M: View>(_ title: Text, isPresented: Binding<Bool>,
                                        @ViewBuilder actions: () -> A,
                                        @ViewBuilder message: () -> M) -> some View {
        alert(title.string, isPresented: isPresented, actions: actions, message: message)
    }

    /// A sheet showing the content, on the view's window, while isPresented
    /// is true; the content's dismiss action sets it false.
    public func sheet<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                               @ViewBuilder content: @escaping () -> C) -> some View {
        _wrap { n, cx in
            let shown = cx.host.slot(cx.path).presented(-7)
            cx.host.visited.insert(cx.path)
            let wanted = isPresented.wrappedValue
            let host = cx.host
            if wanted && shown.sheet == nil {
                // A sheet sees the environment of the view it is shown from, its objects included (UTM's new-machine wizard reads the app's data object on its summary page, freemac 1.309).
                let inherited = cx.environment
                cx.host.appearHandlers.append {
                    guard shown.sheet == nil else { return }
                    let view = _HostingViewBase(root: { content() })
                    view.core.environment = inherited
                    view.core.environment.dismiss = DismissAction(close: { isPresented.wrappedValue = false })
                    view.core.environment._inSheet = true
                    let size = view.idealSize
                    let w = NSWindow(contentRect: NSMakeRect(0, 0, max(size.width, 120), max(size.height, 40)),
                                     styleMask: [.titled], backing: .buffered, defer: false)
                    w.isReleasedWhenClosed = false
                    w.contentView = view
                    shown.sheet = w
                    if let parent = host.container?.window {
                        shown.parent = parent
                        parent.beginSheet(w, completionHandler: nil)
                    } else {
                        w.makeKeyAndOrderFront(nil)
                    }
                }
            } else if !wanted, let w = shown.sheet {
                shown.sheet = nil
                cx.host.appearHandlers.append {
                    if let parent = shown.parent { parent.endSheet(w) } else { w.orderOut(nil) }
                    onDismiss?()
                }
            }
            return n
        }
    }

    /// A sheet for an item, while the item is there.
    public func sheet<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                    @ViewBuilder content: @escaping (Item) -> C) -> some View {
        let presented = Binding<Bool>(get: { item.wrappedValue != nil },
                                      set: { if !$0 { item.wrappedValue = nil } })
        return sheet(isPresented: presented, onDismiss: onDismiss) {
            if let i = item.wrappedValue { content(i) }
        }
    }
}

extension Slot {
    func presented(_ key: Int) -> _Presented {
        if let p = values[key] as? _Presented { return p }
        let p = _Presented()
        values[key] = p
        return p
    }
}
