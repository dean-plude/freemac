// SPDX-License-Identifier: GPL-3.0-or-later
//
// Decimal (freemac 1.287, CotEditor): Swift's name for NSDecimal, with the
// arithmetic, comparisons, literals, text and coding Apple's Foundation
// documentation gives it, worked out by the NSDecimal C functions in
// foundation/NSDecimalNumber.m. Written for Ferry; the shape of the API
// follows swift-corelibs-foundation's (Apache 2.0) public declarations.

public typealias Decimal = NSDecimal

extension NSDecimal {
    public typealias RoundingMode = NSDecimalNumber.RoundingMode
    public typealias CalculationError = NSDecimalNumber.CalculationError

    public static let leastFiniteMagnitude = -greatestFiniteMagnitude
    public static let greatestFiniteMagnitude = NSDecimalNumber.maximum.decimalValue
    public static let leastNormalMagnitude = NSDecimalNumber.minimum.decimalValue.magnitude
    public static let leastNonzeroMagnitude = leastNormalMagnitude
    public static let pi = Decimal(string: "3.14159265358979323846264338327950288419")!
    public static var nan: Decimal { NSDecimalNumber.notANumber.decimalValue }
    public static var quietNaN: Decimal { nan }

    public init(_ value: UInt64) { self = NSDecimalNumber(string: String(value)).decimalValue }
    public init(_ value: UInt8) { self.init(UInt64(value)) }
    public init(_ value: Int8) { self.init(Int64(value)) }
    public init(_ value: UInt16) { self.init(UInt64(value)) }
    public init(_ value: Int16) { self.init(Int64(value)) }
    public init(_ value: UInt32) { self.init(UInt64(value)) }
    public init(_ value: Int32) { self.init(Int64(value)) }
    public init(_ value: UInt) { self.init(UInt64(value)) }
    public init(_ value: Float) { self.init(Double(value)) }
    public init(sign: FloatingPointSign, exponent: Int, significand: Decimal) {
        var r = Decimal()
        var s = significand
        NSDecimalMultiplyByPowerOf10(&r, &s, Int16(clamping: exponent), .plain)
        if sign == .minus { r = -r }
        self = r
    }

    public var isNaN: Bool { var d = self; return NSDecimalIsNotANumber(&d) }
    public var isZero: Bool { !isNaN && _length == 0 }
    public var isFinite: Bool { !isNaN }
    public var isInfinite: Bool { false }
    public var isSignMinus: Bool { _isNegative != 0 }
    public var isNormal: Bool { !isZero && !isNaN }
    public var isSubnormal: Bool { false }
    public var isCanonical: Bool { true }
    public var isSignalingNaN: Bool { false }
    public var sign: FloatingPointSign { isSignMinus ? .minus : .plus }
    public var exponent: Int { Int(_exponent) }
    public var significand: Decimal {
        var d = self
        d._exponent = 0
        d._isNegative = 0
        return d
    }
    public var magnitude: Decimal { var d = self; d._isNegative = 0; return d }
    public var ulp: Decimal { Decimal(sign: .plus, exponent: exponent, significand: 1) }
    public var nextUp: Decimal { self + ulp }
    public var nextDown: Decimal { self - ulp }

    public var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }
    public var _ns: NSDecimalNumber { NSDecimalNumber(decimal: self) }

    public mutating func negate() { if !isZero { _isNegative = _isNegative == 0 ? 1 : 0 } }
    public mutating func add(_ other: Decimal) { self = self + other }
    public mutating func subtract(_ other: Decimal) { self = self - other }
    public mutating func multiply(by other: Decimal) { self = self * other }
    public mutating func divide(by other: Decimal) { self = self / other }
    public func isEqual(to other: Decimal) -> Bool { self == other }
    public func isLess(than other: Decimal) -> Bool { self < other }
    public func isLessThanOrEqualTo(_ other: Decimal) -> Bool { self <= other }
    public func isTotallyOrdered(belowOrEqualTo other: Decimal) -> Bool { self <= other }
    public func distance(to other: Decimal) -> Decimal { other - self }
    public func advanced(by n: Decimal) -> Decimal { self + n }

    static func _apply(_ a: Decimal, _ b: Decimal,
                       _ f: (UnsafeMutablePointer<Decimal>, UnsafePointer<Decimal>, UnsafePointer<Decimal>, NSDecimalNumber.RoundingMode) -> NSDecimalNumber.CalculationError) -> Decimal {
        var r = Decimal(), x = a, y = b
        _ = f(&r, &x, &y, .plain)
        return r
    }
    public static func + (a: Decimal, b: Decimal) -> Decimal { _apply(a, b, NSDecimalAdd) }
    public static func - (a: Decimal, b: Decimal) -> Decimal { _apply(a, b, NSDecimalSubtract) }
    public static func * (a: Decimal, b: Decimal) -> Decimal { _apply(a, b, NSDecimalMultiply) }
    public static func / (a: Decimal, b: Decimal) -> Decimal { _apply(a, b, NSDecimalDivide) }
    public static func += (a: inout Decimal, b: Decimal) { a = a + b }
    public static func -= (a: inout Decimal, b: Decimal) { a = a - b }
    public static func *= (a: inout Decimal, b: Decimal) { a = a * b }
    public static func /= (a: inout Decimal, b: Decimal) { a = a / b }
    public static prefix func - (a: Decimal) -> Decimal { var d = a; d.negate(); return d }
}

public func pow(_ x: Decimal, _ y: Int) -> Decimal {
    var r = Decimal(), b = x
    if y >= 0 {
        _ = NSDecimalPower(&r, &b, y, .plain)
        return r
    }
    _ = NSDecimalPower(&r, &b, -y, .plain)
    return 1 / r
}

extension NSDecimal: Equatable, Comparable, Hashable {
    public static func == (a: Decimal, b: Decimal) -> Bool {
        var x = a, y = b
        return NSDecimalCompare(&x, &y) == .orderedSame
    }
    public static func < (a: Decimal, b: Decimal) -> Bool {
        var x = a, y = b
        return NSDecimalCompare(&x, &y) == .orderedAscending
    }
    public func hash(into h: inout Hasher) {
        var d = self
        NSDecimalCompact(&d)
        h.combine(d.description)
    }
}

extension NSDecimal: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    public init(integerLiteral value: Int) { self.init(Int64(value)) }
    public init(floatLiteral value: Double) { self.init(value) }
}

extension NSDecimal: SignedNumeric {
    public init?<T: BinaryInteger>(exactly source: T) { self.init(string: String(source)) }
}

extension NSDecimal: Strideable {
    public typealias Stride = Decimal
}

extension NSDecimal: CustomStringConvertible {
    /// The number in plain notation, with a full stop for its separator.
    public var description: String {
        var d = self
        if NSDecimalIsNotANumber(&d) { return "NaN" }
        return NSDecimalString(&d, nil)
    }
}

extension NSDecimal: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self), let d = Decimal(string: s) {
            self = d
        } else {
            self.init(try c.decode(Double.self))
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(doubleValue)
    }
}

extension NSDecimal: @unchecked Sendable {}

extension Double {
    public init(truncating number: NSNumber) { self = number.doubleValue }
}
