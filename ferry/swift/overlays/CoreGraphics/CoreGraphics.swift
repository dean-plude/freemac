// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's Swift overlay for CoreGraphics (freemac 1.227): CGFloat (in
// CGFloat.swift, from swift-corelibs-foundation) and what Swift code
// expects of the geometry types: .zero, CGRect(x:y:width:height:), the
// min/mid/max edges, insetting and containment, and equality. Written for
// Ferry from Apple's public documentation of these members; not Apple's
// overlay.

@_exported import CoreGraphics

extension CGPoint {
    public static var zero: CGPoint { CGPoint(x: 0, y: 0) }
    public init(x: Int, y: Int) { self.init(x: CGFloat(x), y: CGFloat(y)) }
    public init(x: Double, y: Double) { self.init(x: CGFloat(x), y: CGFloat(y)) }
}

extension CGPoint: Equatable {
    public static func == (a: CGPoint, b: CGPoint) -> Bool { a.x == b.x && a.y == b.y }
}

extension CGPoint: CustomDebugStringConvertible {
    public var debugDescription: String { "(\(x), \(y))" }
}

extension CGSize {
    public static var zero: CGSize { CGSize(width: 0, height: 0) }
    public init(width: Int, height: Int) { self.init(width: CGFloat(width), height: CGFloat(height)) }
    public init(width: Double, height: Double) { self.init(width: CGFloat(width), height: CGFloat(height)) }
}

extension CGSize: Equatable {
    public static func == (a: CGSize, b: CGSize) -> Bool { a.width == b.width && a.height == b.height }
}

extension CGSize: CustomDebugStringConvertible {
    public var debugDescription: String { "(\(width), \(height))" }
}

extension CGVector {
    public static var zero: CGVector { CGVector(dx: 0, dy: 0) }
}

extension CGRect {
    public static var zero: CGRect { CGRect(origin: .zero, size: .zero) }
    public static var null: CGRect { CGRect(x: CGFloat.infinity, y: CGFloat.infinity, width: 0, height: 0) }

    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.init(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
    }
    public init(x: Int, y: Int, width: Int, height: Int) {
        self.init(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }

    /// The rectangle with a positive width and height.
    public var standardized: CGRect {
        var r = self
        if r.size.width < 0 { r.origin.x += r.size.width; r.size.width = -r.size.width }
        if r.size.height < 0 { r.origin.y += r.size.height; r.size.height = -r.size.height }
        return r
    }

    public var width: CGFloat { abs(size.width) }
    public var height: CGFloat { abs(size.height) }
    public var minX: CGFloat { standardized.origin.x }
    public var minY: CGFloat { standardized.origin.y }
    public var maxX: CGFloat { standardized.origin.x + width }
    public var maxY: CGFloat { standardized.origin.y + height }
    public var midX: CGFloat { minX + width / 2 }
    public var midY: CGFloat { minY + height / 2 }
    public var isNull: Bool { origin.x.isInfinite || origin.y.isInfinite }
    public var isEmpty: Bool { isNull || size.width == 0 || size.height == 0 }

    public func insetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        let r = standardized
        let out = CGRect(x: r.origin.x + dx, y: r.origin.y + dy,
                         width: r.size.width - 2 * dx, height: r.size.height - 2 * dy)
        return out.size.width < 0 || out.size.height < 0 ? .null : out
    }

    /// The smallest rectangle on whole numbers that holds this one (freemac 1.309).
    public var integral: CGRect {
        if isNull || isInfinite { return self }
        let r = standardized
        let x0 = r.origin.x.rounded(.down), y0 = r.origin.y.rounded(.down)
        return CGRect(x: x0, y: y0, width: (r.origin.x + r.size.width).rounded(.up) - x0,
                      height: (r.origin.y + r.size.height).rounded(.up) - y0)
    }
    public static var infinite: CGRect {
        CGRect(x: -CGFloat.greatestFiniteMagnitude / 2, y: -CGFloat.greatestFiniteMagnitude / 2,
               width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }
    public var isInfinite: Bool { self == .infinite }
    public func insetBy(_ insets: (dx: CGFloat, dy: CGFloat)) -> CGRect { insetBy(dx: insets.dx, dy: insets.dy) }
    public func contains(_ r: CGRect) -> Bool {
        !isNull && !r.isNull && r.minX >= minX && r.minY >= minY && r.maxX <= maxX && r.maxY <= maxY
    }
    /// The slice at the given distance from an edge, and what is left.
    public func divided(atDistance distance: CGFloat, from edge: CGRectEdge) -> (slice: CGRect, remainder: CGRect) {
        var slice = CGRect.zero, remainder = CGRect.zero
        CGRectDivide(self, &slice, &remainder, distance, edge)
        return (slice, remainder)
    }

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: origin.x + dx, y: origin.y + dy, width: size.width, height: size.height)
    }

    public func contains(_ p: CGPoint) -> Bool {
        !isNull && p.x >= minX && p.x < maxX && p.y >= minY && p.y < maxY
    }

    public func intersects(_ r: CGRect) -> Bool { !intersection(r).isEmpty }

    public func intersection(_ r: CGRect) -> CGRect {
        if isNull || r.isNull { return .null }
        let x0 = Swift.max(minX, r.minX), y0 = Swift.max(minY, r.minY)
        let x1 = Swift.min(maxX, r.maxX), y1 = Swift.min(maxY, r.maxY)
        return x1 < x0 || y1 < y0 ? .null : CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    public func union(_ r: CGRect) -> CGRect {
        if isNull { return r }
        if r.isNull { return self }
        let x0 = Swift.min(minX, r.minX), y0 = Swift.min(minY, r.minY)
        return CGRect(x: x0, y: y0, width: Swift.max(maxX, r.maxX) - x0, height: Swift.max(maxY, r.maxY) - y0)
    }
}

extension CGRect: Equatable {
    public static func == (a: CGRect, b: CGRect) -> Bool { a.origin == b.origin && a.size == b.size }
}

extension CGRect: CustomDebugStringConvertible {
    public var debugDescription: String { "(\(origin.x), \(origin.y), \(size.width), \(size.height))" }
}

extension CGAffineTransform {
    public static var identity: CGAffineTransform { CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
}

// The Swift spellings of the transform functions, as a Mac has them
// (freemac 1.424): made by moving, scaling or turning, combined, undone,
// and applied to points, sizes and rectangles. A point (x, y) goes to
// (a x + c y + tx, b x + d y + ty).
extension CGAffineTransform {
    public init(translationX tx: CGFloat, y ty: CGFloat) { self.init(a: 1, b: 0, c: 0, d: 1, tx: tx, ty: ty) }
    public init(scaleX sx: CGFloat, y sy: CGFloat) { self.init(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0) }
    public init(rotationAngle angle: CGFloat) {
        let c = cos(angle), s = sin(angle)
        self.init(a: c, b: s, c: -s, d: c, tx: 0, ty: 0)
    }
    public var isIdentity: Bool { a == 1 && b == 0 && c == 0 && d == 1 && tx == 0 && ty == 0 }
    /// This transform, then t.
    public func concatenating(_ t: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(a: a * t.a + b * t.c, b: a * t.b + b * t.d,
                          c: c * t.a + d * t.c, d: c * t.b + d * t.d,
                          tx: tx * t.a + ty * t.c + t.tx, ty: tx * t.b + ty * t.d + t.ty)
    }
    /// The transform that undoes this one, or this one if nothing can.
    public func inverted() -> CGAffineTransform {
        let det = a * d - b * c
        guard det != 0 else { return self }
        return CGAffineTransform(a: d / det, b: -b / det, c: -c / det, d: a / det,
                                 tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
    }
    public func translatedBy(x: CGFloat, y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: x, y: y).concatenating(self)
    }
    public func scaledBy(x: CGFloat, y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(scaleX: x, y: y).concatenating(self)
    }
    public func rotated(by angle: CGFloat) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: angle).concatenating(self)
    }
}

extension CGAffineTransform: Equatable {
    public static func == (l: CGAffineTransform, r: CGAffineTransform) -> Bool {
        l.a == r.a && l.b == r.b && l.c == r.c && l.d == r.d && l.tx == r.tx && l.ty == r.ty
    }
}

extension CGPoint {
    public func applying(_ t: CGAffineTransform) -> CGPoint {
        CGPoint(x: t.a * x + t.c * y + t.tx, y: t.b * x + t.d * y + t.ty)
    }
}

extension CGSize {
    /// Moved by the transform's scale and turn, not its move.
    public func applying(_ t: CGAffineTransform) -> CGSize {
        CGSize(width: t.a * width + t.c * height, height: t.b * width + t.d * height)
    }
}

extension CGRect {
    /// The smallest rectangle holding this one's corners once transformed.
    public func applying(_ t: CGAffineTransform) -> CGRect {
        if isNull { return self }
        let ps = [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY),
                  CGPoint(x: minX, y: maxY), CGPoint(x: maxX, y: maxY)].map { $0.applying(t) }
        let xs = ps.map(\.x), ys = ps.map(\.y)
        let x0 = xs.min()!, y0 = ys.min()!
        return CGRect(x: x0, y: y0, width: xs.max()! - x0, height: ys.max()! - y0)
    }
}

// MARK: - dictionaries (freemac 1.260)

extension CGRect {
    /// The rectangle a dictionary made by dictionaryRepresentation holds.
    public init?(dictionaryRepresentation dict: CFDictionary) {
        var r = CGRect(x: 0, y: 0, width: 0, height: 0)
        guard CGRectMakeWithDictionaryRepresentation(dict, &r) else { return nil }
        self = r
    }
}

// ---- freemac 1.262 (IINA)

extension CGColor {
    /// Core Graphics' own black, white and clear colors.
    public static var black: CGColor { CGColorGetConstantColor(kCGColorBlack)!.takeUnretainedValue() }
    public static var white: CGColor { CGColorGetConstantColor(kCGColorWhite)!.takeUnretainedValue() }
    public static var clear: CGColor { CGColorGetConstantColor(kCGColorClear)!.takeUnretainedValue() }
}

// ---- freemac 1.271 (Stats)

// The geometry types encode as a Mac encodes them: a point as [x, y], a
// size as [width, height], a vector as [dx, dy] and a rectangle as its
// origin then its size.
extension CGPoint: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let x = try c.decode(CGFloat.self), y = try c.decode(CGFloat.self)
        self.init(x: x, y: y)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x)
        try c.encode(y)
    }
}

extension CGSize: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let w = try c.decode(CGFloat.self), h = try c.decode(CGFloat.self)
        self.init(width: w, height: h)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(width)
        try c.encode(height)
    }
}

extension CGVector: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let dx = try c.decode(CGFloat.self), dy = try c.decode(CGFloat.self)
        self.init(dx: dx, dy: dy)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(dx)
        try c.encode(dy)
    }
}

extension CGRect: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let o = try c.decode(CGPoint.self), s = try c.decode(CGSize.self)
        self.init(origin: o, size: s)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(origin)
        try c.encode(size)
    }
}

extension CGContext {
    /// An arc around a centre, from one angle to another (in radians).
    public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat,
                       clockwise: Bool) {
        CGContextAddArc(self, center.x, center.y, radius, startAngle, endAngle, clockwise ? 1 : 0)
    }
    public func addArc(tangent1End: CGPoint, tangent2End: CGPoint, radius: CGFloat) {
        CGContextAddArcToPoint(self, tangent1End.x, tangent1End.y, tangent2End.x, tangent2End.y, radius)
    }
    public func addLines(between points: [CGPoint]) {
        guard let first = points.first else { return }
        CGContextMoveToPoint(self, first.x, first.y)
        for p in points.dropFirst() { CGContextAddLineToPoint(self, p.x, p.y) }
    }
    public func addRects(_ rects: [CGRect]) {
        for r in rects { CGContextAddRect(self, r) }
    }
    /// An image drawn into a rectangle, or tiled across the clip from it (freemac 1.278, NetNewsWire)
    public func draw(_ image: CGImage, in rect: CGRect, byTiling: Bool = false) {
        if byTiling { CGContextDrawTiledImage(self, rect, image) } else { CGContextDrawImage(self, rect, image) }
    }
}

// ---- freemac 1.277, for LocalSend's window: building a path in Swift, as
// Apple's documentation of CGMutablePath gives it
extension CGMutablePath {
    public func move(to point: CGPoint, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathMoveToPoint(self, &t, point.x, point.y)
    }
    public func addLine(to point: CGPoint, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddLineToPoint(self, &t, point.x, point.y)
    }
    public func addCurve(to end: CGPoint, control1: CGPoint, control2: CGPoint,
                         transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddCurveToPoint(self, &t, control1.x, control1.y, control2.x, control2.y, end.x, end.y)
    }
    public func addQuadCurve(to end: CGPoint, control: CGPoint, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddQuadCurveToPoint(self, &t, control.x, control.y, end.x, end.y)
    }
    public func addRect(_ rect: CGRect, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddRect(self, &t, rect)
    }
    public func closeSubpath() { CGPathCloseSubpath(self) }
}

// ---- freemac 1.280 (CodeEdit): the Swift calls an editor's views draw with,
// as Apple's documentation of CGContext, CGPath and CGColor gives them

/// How a path's inside is worked out where it crosses itself.
public enum CGPathFillRule: Int, Sendable {
    case winding = 0
    case evenOdd = 1
}

extension CGContext {
    /// Where the next run of text is drawn.
    public var textPosition: CGPoint {
        get { CGContextGetTextPosition(self) }
        set { CGContextSetTextPosition(self, newValue.x, newValue.y) }
    }
    public func fill(_ rects: [CGRect]) {
        rects.withUnsafeBufferPointer { CGContextFillRects(self, $0.baseAddress!, $0.count) }
    }
    public func clip(to rects: [CGRect]) {
        rects.withUnsafeBufferPointer { CGContextClipToRects(self, $0.baseAddress!, $0.count) }
    }
    public func clip(using rule: CGPathFillRule = .winding) {
        if rule == .evenOdd { CGContextEOClip(self) } else { CGContextClip(self) }
    }
    public func fillPath(using rule: CGPathFillRule = .winding) {
        if rule == .evenOdd { CGContextEOFillPath(self) } else { CGContextFillPath(self) }
    }
}

extension CGColor {
    /// The color's components, alpha last.
    public var components: [CGFloat]? {
        let n = CGColorGetNumberOfComponents(self)
        guard n > 0, let p = CGColorGetComponents(self) else { return nil }
        return Array(UnsafeBufferPointer(start: p, count: n))
    }
}

extension CGMutablePath {
    public func addPath(_ path: CGPath, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddPath(self, &t, path)
    }
}

extension CGPath {
    /// Whether two paths overlap. Ferry compares their bounding boxes.
    public func intersects(_ other: CGPath, using rule: CGPathFillRule = .winding) -> Bool {
        CGPathGetPathBoundingBox(self).intersects(CGPathGetPathBoundingBox(other))
    }

    /// The area either path covers (freemac 1.286, Ice). Ferry gives both
    /// outlines in one path, which fills the same where the two are drawn
    /// the same way round, as the shapes an app adds together are.
    public func union(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        let both = CGPathCreateMutableCopy(self)!.takeRetainedValue()
        CGPathAddPath(both, nil, other)
        return both
    }
}

// ---- freemac 1.305 (Loop)

/// What lets a color literal make a CGColor: Swift turns #colorLiteral(...)
/// into init(_colorLiteralRed:green:blue:alpha:).
public protocol _CGColorInitTrampoline {
    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)
}

extension _CGColorInitTrampoline {
    public init(_colorLiteralRed red: Float, green: Float, blue: Float, alpha: Float) {
        self.init(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
}

extension CGColor: _CGColorInitTrampoline {}

// ---- freemac 1.367 (Clipy's snippet editor): the rest of CGMutablePath's
// Swift calls, as Apple's documentation of CGMutablePath gives them
extension CGMutablePath {
    public func addEllipse(in rect: CGRect, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddEllipseInRect(self, &t, rect)
    }
    public func addRoundedRect(in rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat,
                               transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddRoundedRect(self, &t, rect, cornerWidth, cornerHeight)
    }
    public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat,
                       clockwise: Bool, transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddArc(self, &t, center.x, center.y, radius, startAngle, endAngle, clockwise)
    }
    public func addArc(tangent1End: CGPoint, tangent2End: CGPoint, radius: CGFloat,
                       transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddArcToPoint(self, &t, tangent1End.x, tangent1End.y, tangent2End.x, tangent2End.y, radius)
    }
    public func addRelativeArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, delta: CGFloat,
                               transform: CGAffineTransform = .identity) {
        var t = transform
        CGPathAddRelativeArc(self, &t, center.x, center.y, radius, startAngle, delta)
    }
    public func addLines(between points: [CGPoint], transform: CGAffineTransform = .identity) {
        var t = transform
        points.withUnsafeBufferPointer { CGPathAddLines(self, &t, $0.baseAddress, $0.count) }
    }
    public func addRects(_ rects: [CGRect], transform: CGAffineTransform = .identity) {
        var t = transform
        rects.withUnsafeBufferPointer { CGPathAddRects(self, &t, $0.baseAddress, $0.count) }
    }
}
