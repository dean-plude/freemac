// SPDX-License-Identifier: GPL-3.0-or-later
//
// More format styles (freemac 1.287, CotEditor), with the names and shapes
// Apple's Foundation documentation gives them: a number style's precision;
// the floating-point and integer parse strategies; whole-number percents;
// lists ("a, b, and c"); durations as a clock ("1:05:09") and in units
// ("3 minutes, 5 seconds"); dates in ISO 8601; and URLs shown with only some
// of their parts. Each writes its text with Foundation's own formatters or
// plain Swift. Written for Ferry.

// ---- precision -------------------------------------------------------------------------

extension NumberFormatStyleConfiguration {
    /// How many digits a number is written with.
    public struct Precision: Codable, Hashable, Sendable {
        var _minFraction: Int?
        var _maxFraction: Int?
        var _minInteger: Int?
        var _maxInteger: Int?
        var _minSignificant: Int?
        var _maxSignificant: Int?

        static func _bounds<R: RangeExpression>(_ r: R) -> (Int, Int) where R.Bound == Int {
            let rr = r.relative(to: 0..<1000)
            return (Swift.max(0, rr.lowerBound), Swift.min(999, Swift.max(rr.lowerBound, rr.upperBound - 1)))
        }

        public static func significantDigits<R: RangeExpression>(_ limits: R) -> Precision where R.Bound == Int {
            let (a, b) = _bounds(limits)
            return Precision(_minSignificant: Swift.max(1, a), _maxSignificant: Swift.max(1, b))
        }
        public static func significantDigits(_ digits: Int) -> Precision {
            Precision(_minSignificant: digits, _maxSignificant: digits)
        }
        public static func fractionLength<R: RangeExpression>(_ limits: R) -> Precision where R.Bound == Int {
            let (a, b) = _bounds(limits)
            return Precision(_minFraction: a, _maxFraction: b)
        }
        public static func fractionLength(_ length: Int) -> Precision {
            Precision(_minFraction: length, _maxFraction: length)
        }
        public static func integerLength<R: RangeExpression>(_ limits: R) -> Precision where R.Bound == Int {
            let (a, b) = _bounds(limits)
            return Precision(_minInteger: a, _maxInteger: b)
        }
        public static func integerLength(_ length: Int) -> Precision {
            Precision(_minInteger: length, _maxInteger: length)
        }
        public static func integerAndFractionLength<R1: RangeExpression, R2: RangeExpression>(
            integerLimits: R1, fractionLimits: R2) -> Precision where R1.Bound == Int, R2.Bound == Int {
            let (a, b) = _bounds(integerLimits), (c, d) = _bounds(fractionLimits)
            return Precision(_minFraction: c, _maxFraction: d, _minInteger: a, _maxInteger: b)
        }
        public static func integerAndFractionLength(integer: Int, fraction: Int) -> Precision {
            Precision(_minFraction: fraction, _maxFraction: fraction, _minInteger: integer, _maxInteger: integer)
        }

        func _apply(_ f: NumberFormatter) {
            if let v = _minFraction { f.minimumFractionDigits = v }
            if let v = _maxFraction { f.maximumFractionDigits = v }
            if let v = _minInteger { f.minimumIntegerDigits = v }
            if let v = _maxInteger { f.maximumIntegerDigits = v }
            if _minSignificant != nil || _maxSignificant != nil {
                f.usesSignificantDigits = true
                if let v = _minSignificant { f.minimumSignificantDigits = v }
                if let v = _maxSignificant { f.maximumSignificantDigits = v }
            }
        }
    }
}

func _formatNumber(_ value: Double, locale: Locale, style: UInt, precision: NumberFormatStyleConfiguration.Precision?,
                   defaultMaxFraction: Int? = nil) -> String {
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = NSNumberFormatterStyle(rawValue: style) ?? f.numberStyle
    f.usesGroupingSeparator = true
    if let defaultMaxFraction { f.maximumFractionDigits = defaultMaxFraction }
    precision?._apply(f)
    return f.string(from: NSNumber(value: value)) ?? "\(value)"
}

extension FloatingPointFormatStyle {
    public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> FloatingPointFormatStyle {
        var s = self
        s._precision = p
        return s
    }
}

extension FloatingPointFormatStyle.Percent {
    public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> FloatingPointFormatStyle.Percent {
        var s = self
        s._precision = p
        return s
    }
}

// ---- parse strategies -------------------------------------------------------------------

/// Reads back a floating-point number a style wrote.
public struct FloatingPointParseStrategy<Format: FormatStyle>: Codable, Hashable, Sendable
where Format.FormatInput: BinaryFloatingPoint {
    public var formatStyle: Format
    public var lenient: Bool
    public init(format: Format, lenient: Bool = true) {
        formatStyle = format
        self.lenient = lenient
    }
}

extension FloatingPointParseStrategy: ParseStrategy {
    public func parse(_ value: String) throws -> Format.FormatInput {
        let f = NumberFormatter()
        f.locale = (formatStyle as? _HasLocale)?._locale ?? .autoupdatingCurrent
        f.isLenient = lenient
        if formatStyle is _IsPercent { f.numberStyle = NSNumberFormatterStyle(rawValue: 3) ?? f.numberStyle }
        else { f.numberStyle = NSNumberFormatterStyle(rawValue: 1) ?? f.numberStyle }
        if let n = f.number(from: value.trimmingCharacters(in: .whitespaces)) {
            return Format.FormatInput(n.doubleValue)
        }
        if lenient, let d = Double(value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")) {
            return Format.FormatInput(formatStyle is _IsPercent ? d / 100 : d)
        }
        throw CocoaError(.formatting)
    }
}

/// Reads back a whole number a style wrote.
public struct IntegerParseStrategy<Format: FormatStyle>: Codable, Hashable, Sendable
where Format.FormatInput: BinaryInteger {
    public var formatStyle: Format
    public var lenient: Bool
    public init(format: Format, lenient: Bool = true) {
        formatStyle = format
        self.lenient = lenient
    }
}

extension IntegerParseStrategy: ParseStrategy {
    public func parse(_ value: String) throws -> Format.FormatInput {
        let f = NumberFormatter()
        f.locale = (formatStyle as? _HasLocale)?._locale ?? .autoupdatingCurrent
        f.isLenient = lenient
        f.numberStyle = NSNumberFormatterStyle(rawValue: formatStyle is _IsPercent ? 3 : 1) ?? f.numberStyle
        if let n = f.number(from: value.trimmingCharacters(in: .whitespaces)),
           let v = Format.FormatInput(exactly: n.doubleValue.rounded()) {
            return v
        }
        throw CocoaError(.formatting)
    }
}

protocol _HasLocale { var _locale: Locale { get } }
protocol _IsPercent {}
extension FloatingPointFormatStyle: _HasLocale { var _locale: Locale { locale } }
extension FloatingPointFormatStyle.Percent: _HasLocale, _IsPercent { var _locale: Locale { locale } }
extension IntegerFormatStyle: _HasLocale { var _locale: Locale { locale } }
extension IntegerFormatStyle.Percent: _HasLocale, _IsPercent { var _locale: Locale { locale } }

extension FloatingPointFormatStyle.Percent: ParseableFormatStyle {
    public var parseStrategy: FloatingPointParseStrategy<FloatingPointFormatStyle.Percent> {
        FloatingPointParseStrategy(format: self)
    }
}

// ---- whole-number percents ----------------------------------------------------------------

extension IntegerFormatStyle {
    /// The number as a percentage: 25 is 25%.
    public struct Percent: FormatStyle {
        public var locale: Locale
        var _precision: NumberFormatStyleConfiguration.Precision?
        public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
        public func format(_ value: Value) -> String {
            _formatNumber(Double(Int64(clamping: value)) / 100, locale: locale, style: 3, precision: _precision)
        }
        public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Percent {
            var s = self
            s._precision = p
            return s
        }
        public func locale(_ locale: Locale) -> Percent {
            var s = self
            s.locale = locale
            return s
        }
        public static func == (a: Self, b: Self) -> Bool { a.locale == b.locale && a._precision == b._precision }
        public func hash(into h: inout Hasher) { h.combine(locale); h.combine(_precision) }
        public init(from decoder: Decoder) throws { locale = try decoder.singleValueContainer().decode(Locale.self) }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(locale)
        }
    }
}

extension IntegerFormatStyle.Percent: ParseableFormatStyle {
    public var parseStrategy: IntegerParseStrategy<IntegerFormatStyle.Percent> { IntegerParseStrategy(format: self) }
}

extension FormatStyle where Self == IntegerFormatStyle<Int>.Percent {
    public static var percent: IntegerFormatStyle<Int>.Percent { .init() }
}

// ---- formatted(), as Apple declares it ------------------------------------------------------

extension BinaryInteger {
    public func formatted<Format: FormatStyle>(_ format: Format) -> Format.FormatOutput where Self == Format.FormatInput {
        format.format(self)
    }
}

extension BinaryFloatingPoint {
    public func formatted<Format: FormatStyle>(_ format: Format) -> Format.FormatOutput where Self == Format.FormatInput {
        format.format(self)
    }
}

extension Sequence {
    public func formatted<Format: FormatStyle>(_ format: Format) -> Format.FormatOutput where Self == Format.FormatInput {
        format.format(self)
    }
}

extension Sequence<String> {
    public func formatted() -> String {
        ListFormatStyle<StringStyle, [String]>(memberStyle: StringStyle()).format(Array(self))
    }
}

// ---- lists -------------------------------------------------------------------------------

/// A style that writes a string as it is, for the items of a list.
public struct StringStyle: FormatStyle {
    public init() {}
    public func format(_ value: String) -> String { value }
}

/// Writes a list out as a sentence does: "a, b, and c".
public struct ListFormatStyle<Style: FormatStyle, Base: Sequence>: FormatStyle
where Base.Element == Style.FormatInput, Style.FormatOutput == String {
    public enum ListType: Int, Codable, Hashable, Sendable {
        case and
        case or
    }
    public enum Width: Int, Codable, Hashable, Sendable {
        case standard
        case short
        case narrow
    }

    var memberStyle: Style
    public var width: Width
    public var listType: ListType
    public var locale: Locale

    public init(memberStyle: Style) {
        self.memberStyle = memberStyle
        width = .standard
        listType = .and
        locale = .autoupdatingCurrent
    }

    public func format(_ value: Base) -> String {
        let items = value.map { memberStyle.format($0) }
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        default:
            let word = listType == .and ? (width == .narrow ? "" : "and") : "or"
            if width == .narrow && listType == .and { return items.joined(separator: ", ") }
            if width == .short && listType == .and {
                return items.dropLast().joined(separator: ", ") + ", & " + items.last!
            }
            if items.count == 2 { return "\(items[0]) \(word) \(items[1])" }
            return items.dropLast().joined(separator: ", ") + ", \(word) " + items.last!
        }
    }

    public func locale(_ locale: Locale) -> ListFormatStyle {
        var s = self
        s.locale = locale
        return s
    }

    enum CodingKeys: String, CodingKey { case memberStyle, width, listType, locale }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        memberStyle = try c.decode(Style.self, forKey: .memberStyle)
        width = try c.decode(Width.self, forKey: .width)
        listType = try c.decode(ListType.self, forKey: .listType)
        locale = try c.decode(Locale.self, forKey: .locale)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(memberStyle, forKey: .memberStyle)
        try c.encode(width, forKey: .width)
        try c.encode(listType, forKey: .listType)
        try c.encode(locale, forKey: .locale)
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.memberStyle == b.memberStyle && a.width == b.width && a.listType == b.listType && a.locale == b.locale
    }
    public func hash(into h: inout Hasher) {
        h.combine(memberStyle)
        h.combine(width)
        h.combine(listType)
        h.combine(locale)
    }
}

extension FormatStyle {
    public static func list<MemberStyle, Base>(memberStyle: MemberStyle, type: Self.ListType, width: Self.Width) -> Self
    where Self == ListFormatStyle<MemberStyle, Base> {
        var s = ListFormatStyle<MemberStyle, Base>(memberStyle: memberStyle)
        s.listType = type
        s.width = width
        return s
    }

    public static func list<Base>(type: Self.ListType, width: Self.Width) -> Self
    where Self == ListFormatStyle<StringStyle, Base> {
        var s = ListFormatStyle<StringStyle, Base>(memberStyle: StringStyle())
        s.listType = type
        s.width = width
        return s
    }
}

// ---- durations ---------------------------------------------------------------------------

func _code(_ r: FloatingPointRoundingRule) -> Int {
    switch r {
    case .toNearestOrAwayFromZero: return 0
    case .toNearestOrEven: return 1
    case .up: return 2
    case .down: return 3
    case .towardZero: return 4
    case .awayFromZero: return 5
    @unknown default: return 1
    }
}
func _rule(_ c: Int) -> FloatingPointRoundingRule {
    [.toNearestOrAwayFromZero, .toNearestOrEven, .up, .down, .towardZero, .awayFromZero][Swift.max(0, Swift.min(5, c))]
}

extension Swift.Duration {
    var _seconds: Double {
        let c = components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    /// Writes a duration as a clock does: 1:05:09.
    public struct TimeFormatStyle: FormatStyle {
        public struct Pattern: Codable, Hashable, Sendable {
            enum _Fields: Int, Codable, Hashable, Sendable { case hourMinute, hourMinuteSecond, minuteSecond }
            var _fields: _Fields
            var _padFirst: Int = 1
            var _fraction: Int = 0
            var _round: Int = 1
            var _roundSeconds: FloatingPointRoundingRule { _rule(_round) }

            public static var hourMinute: Pattern { Pattern(_fields: .hourMinute) }
            public static func hourMinute(padHourToLength: Int, roundSeconds: FloatingPointRoundingRule = .toNearestOrEven) -> Pattern {
                Pattern(_fields: .hourMinute, _padFirst: padHourToLength, _round: _code(roundSeconds))
            }
            public static var hourMinuteSecond: Pattern { Pattern(_fields: .hourMinuteSecond) }
            public static func hourMinuteSecond(padHourToLength: Int, fractionalSecondsLength: Int = 0,
                                                roundFractionalSeconds: FloatingPointRoundingRule = .toNearestOrEven) -> Pattern {
                Pattern(_fields: .hourMinuteSecond, _padFirst: padHourToLength, _fraction: fractionalSecondsLength,
                        _round: _code(roundFractionalSeconds))
            }
            public static var minuteSecond: Pattern { Pattern(_fields: .minuteSecond) }
            public static func minuteSecond(padMinuteToLength: Int, fractionalSecondsLength: Int = 0,
                                            roundFractionalSeconds: FloatingPointRoundingRule = .toNearestOrEven) -> Pattern {
                Pattern(_fields: .minuteSecond, _padFirst: padMinuteToLength, _fraction: fractionalSecondsLength,
                        _round: _code(roundFractionalSeconds))
            }
        }

        public var pattern: Pattern
        public var locale: Locale

        public init(pattern: Pattern, locale: Locale = .autoupdatingCurrent) {
            self.pattern = pattern
            self.locale = locale
        }

        public func format(_ value: Swift.Duration) -> String {
            var total = abs(value._seconds)
            let sign = value < .zero ? "-" : ""
            func pad(_ n: Int, _ len: Int) -> String {
                let s = String(n)
                return s.count >= len ? s : String(repeating: "0", count: len - s.count) + s
            }
            func secs(_ s: Double) -> String {
                if pattern._fraction <= 0 { return pad(Int(s), 2) }
                let scale = pow(10.0, Double(pattern._fraction))
                let r = (s * scale).rounded(pattern._roundSeconds) / scale
                let whole = Int(r)
                let frac = Int(((r - Double(whole)) * scale).rounded())
                return pad(whole, 2) + "." + pad(frac, pattern._fraction)
            }
            switch pattern._fields {
            case .hourMinute:
                total = (total / 60).rounded(pattern._roundSeconds) * 60
                let h = Int(total) / 3600, m = (Int(total) % 3600) / 60
                return sign + pad(h, pattern._padFirst) + ":" + pad(m, 2)
            case .hourMinuteSecond:
                if pattern._fraction <= 0 { total = total.rounded(pattern._roundSeconds) }
                let h = Int(total) / 3600, m = (Int(total) % 3600) / 60
                return sign + pad(h, pattern._padFirst) + ":" + pad(m, 2) + ":" + secs(total - Double(h * 3600 + m * 60))
            case .minuteSecond:
                if pattern._fraction <= 0 { total = total.rounded(pattern._roundSeconds) }
                let m = Int(total) / 60
                return sign + pad(m, pattern._padFirst) + ":" + secs(total - Double(m * 60))
            }
        }

        public func locale(_ locale: Locale) -> TimeFormatStyle {
            var s = self
            s.locale = locale
            return s
        }
    }

    /// Writes a duration in units: "3 minutes, 5 seconds".
    public struct UnitsFormatStyle: FormatStyle {
        public struct Unit: Codable, Hashable, Sendable {
            let _seconds: Double
            let _name: String
            let _abbreviation: String
            let _narrow: String
            public static var weeks: Unit { Unit(_seconds: 604800, _name: "week", _abbreviation: "wk", _narrow: "w") }
            public static var days: Unit { Unit(_seconds: 86400, _name: "day", _abbreviation: "day", _narrow: "d") }
            public static var hours: Unit { Unit(_seconds: 3600, _name: "hour", _abbreviation: "hr", _narrow: "h") }
            public static var minutes: Unit { Unit(_seconds: 60, _name: "minute", _abbreviation: "min", _narrow: "m") }
            public static var seconds: Unit { Unit(_seconds: 1, _name: "second", _abbreviation: "sec", _narrow: "s") }
            public static var milliseconds: Unit { Unit(_seconds: 1e-3, _name: "millisecond", _abbreviation: "ms", _narrow: "ms") }
            public static var microseconds: Unit { Unit(_seconds: 1e-6, _name: "microsecond", _abbreviation: "μs", _narrow: "μs") }
            public static var nanoseconds: Unit { Unit(_seconds: 1e-9, _name: "nanosecond", _abbreviation: "ns", _narrow: "ns") }
        }
        public struct UnitWidth: Codable, Hashable, Sendable {
            let _raw: Int
            public static var wide: UnitWidth { UnitWidth(_raw: 0) }
            public static var abbreviated: UnitWidth { UnitWidth(_raw: 1) }
            public static var condensedAbbreviated: UnitWidth { UnitWidth(_raw: 2) }
            public static var narrow: UnitWidth { UnitWidth(_raw: 3) }
        }
        public struct ZeroValueUnitsDisplayStrategy: Codable, Hashable, Sendable {
            let _length: Int
            public static var hide: ZeroValueUnitsDisplayStrategy { .init(_length: 0) }
            public static func show(length: Int) -> ZeroValueUnitsDisplayStrategy { .init(_length: Swift.max(1, length)) }
        }
        public struct FractionalPartDisplayStrategy: Codable, Hashable, Sendable {
            let _length: Int
            let _round: Int
            let _increment: Double?
            var _rounding: FloatingPointRoundingRule { _rule(_round) }
            init(_length: Int, _rounding: FloatingPointRoundingRule, _increment: Double?) {
                self._length = _length
                _round = _code(_rounding)
                self._increment = _increment
            }
            public static var hide: FractionalPartDisplayStrategy { .init(_length: 0, _rounding: .toNearestOrEven, _increment: nil) }
            public static func hide(rounded: FloatingPointRoundingRule = .toNearestOrEven) -> FractionalPartDisplayStrategy {
                .init(_length: 0, _rounding: rounded, _increment: nil)
            }
            public static func show(length: Int, rounded: FloatingPointRoundingRule = .toNearestOrEven,
                                    increment: Double? = nil) -> FractionalPartDisplayStrategy {
                .init(_length: length, _rounding: rounded, _increment: increment)
            }
        }

        public var allowedUnits: Set<Unit>
        public var unitWidth: UnitWidth
        public var maximumUnitCount: Int?
        public var zeroValueUnitsDisplay: ZeroValueUnitsDisplayStrategy
        public var valueLengthLimits: Range<Int>?
        public var fractionalPartDisplay: FractionalPartDisplayStrategy
        public var locale: Locale

        public init(allowedUnits: Set<Unit>, width: UnitWidth, maximumUnitCount: Int? = nil,
                    zeroValueUnits: ZeroValueUnitsDisplayStrategy = .hide, valueLength: Int? = nil,
                    fractionalPart: FractionalPartDisplayStrategy = .hide) {
            self.allowedUnits = allowedUnits
            unitWidth = width
            self.maximumUnitCount = maximumUnitCount
            zeroValueUnitsDisplay = zeroValueUnits
            valueLengthLimits = valueLength.map { $0..<($0 + 1) }
            fractionalPartDisplay = fractionalPart
            locale = .autoupdatingCurrent
        }

        public func format(_ value: Swift.Duration) -> String {
            let units = allowedUnits.sorted { $0._seconds > $1._seconds }
            guard !units.isEmpty else { return "" }
            var rest = abs(value._seconds)
            var parts: [(Double, Unit)] = []
            for (i, u) in units.enumerated() {
                let last = i == units.count - 1 || (maximumUnitCount.map { parts.filter { $0.0 != 0 }.count + 1 >= $0 } ?? false)
                var n: Double
                if last {
                    n = rest / u._seconds
                    if fractionalPartDisplay._length == 0 { n = n.rounded(fractionalPartDisplay._rounding) }
                    else {
                        let s = pow(10.0, Double(fractionalPartDisplay._length))
                        n = (n * s).rounded(fractionalPartDisplay._rounding) / s
                    }
                    parts.append((n, u))
                    break
                }
                n = (rest / u._seconds).rounded(.towardZero)
                rest -= n * u._seconds
                parts.append((n, u))
            }
            if zeroValueUnitsDisplay._length == 0 {
                let kept = parts.filter { $0.0 != 0 }
                parts = kept.isEmpty ? [parts.last!] : kept
            }
            let sign = value < .zero ? "-" : ""
            let texts = parts.map { (n, u) -> String in
                let number: String
                if fractionalPartDisplay._length > 0 {
                    number = String(format: "%.\(fractionalPartDisplay._length)f", n)
                } else {
                    let whole = String(Int(n))
                    let len = zeroValueUnitsDisplay._length
                    number = whole.count < len ? String(repeating: "0", count: len - whole.count) + whole : whole
                }
                switch unitWidth._raw {
                case 0: return "\(number) \(u._name)\(n == 1 ? "" : "s")"
                case 1: return "\(number) \(u._abbreviation)"
                case 2: return "\(number)\(u._abbreviation)"
                default: return "\(number)\(u._narrow)"
                }
            }
            return sign + (unitWidth._raw >= 2 ? texts.joined(separator: " ") : texts.joined(separator: ", "))
        }

        public func locale(_ locale: Locale) -> UnitsFormatStyle {
            var s = self
            s.locale = locale
            return s
        }
    }

    public func formatted<S: FormatStyle>(_ v: S) -> S.FormatOutput where S.FormatInput == Swift.Duration {
        v.format(self)
    }
    public func formatted() -> String { TimeFormatStyle(pattern: .hourMinuteSecond).format(self) }
}

extension FormatStyle where Self == Swift.Duration.TimeFormatStyle {
    public static func time(pattern: Swift.Duration.TimeFormatStyle.Pattern) -> Self { Swift.Duration.TimeFormatStyle(pattern: pattern) }
}

extension FormatStyle where Self == Swift.Duration.UnitsFormatStyle {
    public static func units(allowed units: Set<Swift.Duration.UnitsFormatStyle.Unit> = [.hours, .minutes, .seconds],
                             width: Swift.Duration.UnitsFormatStyle.UnitWidth = .abbreviated,
                             maximumUnitCount: Int? = nil,
                             zeroValueUnits: Swift.Duration.UnitsFormatStyle.ZeroValueUnitsDisplayStrategy = .hide,
                             valueLength: Int? = nil,
                             fractionalPart: Swift.Duration.UnitsFormatStyle.FractionalPartDisplayStrategy = .hide) -> Self {
        Swift.Duration.UnitsFormatStyle(allowedUnits: units, width: width, maximumUnitCount: maximumUnitCount,
                                  zeroValueUnits: zeroValueUnits, valueLength: valueLength, fractionalPart: fractionalPart)
    }
}

// ---- ISO 8601 dates ------------------------------------------------------------------------

extension Date {
    /// Writes a date as ISO 8601 does: 2026-11-30T14:05:09Z.
    public struct ISO8601FormatStyle: Foundation.FormatStyle {
        public enum DateSeparator: String, Codable, Hashable, Sendable {
            case dash = "-"
            case omitted = ""
        }
        public enum DateTimeSeparator: String, Codable, Hashable, Sendable {
            case space = " "
            case standard = "'T'"
        }
        public enum TimeSeparator: String, Codable, Hashable, Sendable {
            case colon = ":"
            case omitted = ""
        }
        public enum TimeZoneSeparator: String, Codable, Hashable, Sendable {
            case colon = ":"
            case omitted = ""
        }

        public var dateSeparator: DateSeparator
        public var dateTimeSeparator: DateTimeSeparator
        public var timeSeparator: TimeSeparator
        public var timeZoneSeparator: TimeZoneSeparator
        public var includingFractionalSeconds: Bool
        public var timeZone: TimeZone
        var _fields: Set<Int> = []

        public init(dateSeparator: DateSeparator = .dash, dateTimeSeparator: DateTimeSeparator = .standard,
                    timeSeparator: TimeSeparator = .colon, timeZoneSeparator: TimeZoneSeparator = .omitted,
                    includingFractionalSeconds: Bool = false, timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!) {
            self.dateSeparator = dateSeparator
            self.dateTimeSeparator = dateTimeSeparator
            self.timeSeparator = timeSeparator
            self.timeZoneSeparator = timeZoneSeparator
            self.includingFractionalSeconds = includingFractionalSeconds
            self.timeZone = timeZone
        }

        // 0 year, 1 month, 2 week of year, 3 day, 4 time, 5 time zone
        func _adding(_ f: Int) -> ISO8601FormatStyle {
            var s = self
            s._fields.insert(f)
            return s
        }
        public func year() -> ISO8601FormatStyle { _adding(0) }
        public func month() -> ISO8601FormatStyle { _adding(1) }
        public func weekOfYear() -> ISO8601FormatStyle { _adding(2) }
        public func day() -> ISO8601FormatStyle { _adding(3) }
        public func time(includingFractionalSeconds: Bool) -> ISO8601FormatStyle {
            var s = _adding(4)
            s.includingFractionalSeconds = includingFractionalSeconds
            return s
        }
        public func timeZone(separator: TimeZoneSeparator) -> ISO8601FormatStyle {
            var s = _adding(5)
            s.timeZoneSeparator = separator
            return s
        }
        public func dateSeparator(_ separator: DateSeparator) -> ISO8601FormatStyle {
            var s = self
            s.dateSeparator = separator
            return s
        }
        public func dateTimeSeparator(_ separator: DateTimeSeparator) -> ISO8601FormatStyle {
            var s = self
            s.dateTimeSeparator = separator
            return s
        }
        public func timeSeparator(_ separator: TimeSeparator) -> ISO8601FormatStyle {
            var s = self
            s.timeSeparator = separator
            return s
        }
        public func timeZoneSeparator(_ separator: TimeZoneSeparator) -> ISO8601FormatStyle {
            var s = self
            s.timeZoneSeparator = separator
            return s
        }

        var _pattern: String {
            let all = _fields.isEmpty
            let has = { (f: Int) in all || self._fields.contains(f) }
            var date: [String] = []
            if has(0) { date.append(has(2) && !all ? "YYYY" : "yyyy") }
            if has(1) && !(has(2) && !all) { date.append("MM") }
            if has(2) && !all { date.append("'W'ww") }
            if has(3) { date.append("dd") }
            var out = date.joined(separator: dateSeparator.rawValue)
            if has(4) {
                if !out.isEmpty { out += dateTimeSeparator.rawValue }
                out += ["HH", "mm", "ss"].joined(separator: timeSeparator.rawValue)
                if includingFractionalSeconds { out += ".SSS" }
            }
            if has(5) {
                out += timeZoneSeparator == .colon ? "XXXXX" : "XXXX"
            }
            return out
        }

        public func format(_ value: Date) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = timeZone
            f.dateFormat = _pattern
            return f.string(from: value)
        }

        public func parse(_ value: String) throws -> Date {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = timeZone
            f.dateFormat = _pattern
            if let d = f.date(from: value) { return d }
            if let d = ISO8601DateFormatter().date(from: value) { return d }
            throw CocoaError(.formatting)
        }
    }
}

extension Date.ISO8601FormatStyle: ParseStrategy {}

extension Date.ISO8601FormatStyle: ParseableFormatStyle {
    public var parseStrategy: Date.ISO8601FormatStyle { self }
}

extension FormatStyle where Self == Date.ISO8601FormatStyle {
    public static var iso8601: Date.ISO8601FormatStyle { Date.ISO8601FormatStyle() }
}

extension ParseStrategy where Self == Date.ISO8601FormatStyle {
    public static var iso8601: Date.ISO8601FormatStyle { Date.ISO8601FormatStyle() }
}

// ---- URLs -------------------------------------------------------------------------------

extension URL {
    /// Writes a URL with only some of its parts: "apple.com/mac".
    public struct FormatStyle: Foundation.FormatStyle {
        /// Whether a part of the URL is shown.
        public struct ComponentDisplayOption: Codable, Hashable, Sendable {
            let _raw: Int
            public static var always: ComponentDisplayOption { .init(_raw: 0) }
            public static var never: ComponentDisplayOption { .init(_raw: 1) }
            public static var omitIfHTTPFamily: ComponentDisplayOption { .init(_raw: 2) }
        }
        /// Whether the host is shown, and without which subdomains.
        public struct HostDisplayOption: Codable, Hashable, Sendable {
            let _raw: Int
            let _omit: Set<String>
            public static var always: HostDisplayOption { .init(_raw: 0, _omit: []) }
            public static var never: HostDisplayOption { .init(_raw: 1, _omit: []) }
            public static func omitSpecificSubdomains(_ subdomainsToOmit: Set<String> = [],
                                                      includeMultiLevelSubdomains: Bool = false) -> HostDisplayOption {
                .init(_raw: 2, _omit: subdomainsToOmit.isEmpty ? ["www", "m", "mobile"] : subdomainsToOmit)
            }
        }

        public var scheme: ComponentDisplayOption
        public var user: ComponentDisplayOption
        public var password: ComponentDisplayOption
        public var host: HostDisplayOption
        public var port: ComponentDisplayOption
        public var path: ComponentDisplayOption
        public var query: ComponentDisplayOption
        public var fragment: ComponentDisplayOption

        public init(scheme: ComponentDisplayOption = .always, user: ComponentDisplayOption = .never,
                    password: ComponentDisplayOption = .never, host: HostDisplayOption = .always,
                    port: ComponentDisplayOption = .omitIfHTTPFamily, path: ComponentDisplayOption = .always,
                    query: ComponentDisplayOption = .never, fragment: ComponentDisplayOption = .never) {
            self.scheme = scheme
            self.user = user
            self.password = password
            self.host = host
            self.port = port
            self.path = path
            self.query = query
            self.fragment = fragment
        }

        public func scheme(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.scheme = strategy; return s }
        public func user(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.user = strategy; return s }
        public func password(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.password = strategy; return s }
        public func host(_ strategy: HostDisplayOption = .always) -> FormatStyle { var s = self; s.host = strategy; return s }
        public func port(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.port = strategy; return s }
        public func path(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.path = strategy; return s }
        public func query(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.query = strategy; return s }
        public func fragment(_ strategy: ComponentDisplayOption = .always) -> FormatStyle { var s = self; s.fragment = strategy; return s }

        public func format(_ value: URL) -> String {
            guard let c = URLComponents(url: value, resolvingAgainstBaseURL: true) else { return value.absoluteString }
            let http = ["http", "https"].contains(c.scheme?.lowercased() ?? "")
            func shows(_ o: ComponentDisplayOption) -> Bool { o._raw == 0 || (o._raw == 2 && !http) }
            var out = ""
            if shows(scheme), let s = c.scheme { out += s + (c.host != nil ? "://" : ":") }
            if shows(user), let u = c.user {
                out += u
                if shows(password), let p = c.password { out += ":" + p }
                out += "@"
            }
            if host._raw != 1, var h = c.host {
                if host._raw == 2 {
                    let labels = h.split(separator: ".")
                    if labels.count > 2, let first = labels.first, host._omit.contains(String(first)) {
                        h = labels.dropFirst().joined(separator: ".")
                    }
                }
                out += h
            }
            if shows(port), let p = c.port { out += ":\(p)" }
            if shows(path) { out += c.path }
            if shows(query), let q = c.query { out += "?" + q }
            if shows(fragment), let f = c.fragment { out += "#" + f }
            return out
        }
    }

    public func formatted<F: Foundation.FormatStyle>(_ format: F) -> F.FormatOutput where F.FormatInput == URL {
        format.format(self)
    }
    public func formatted() -> String { FormatStyle().format(self) }

    /// The Applications folder.
    public static var applicationDirectory: URL {
        (try? URL(for: .applicationDirectory, in: .localDomainMask)) ?? URL(fileURLWithPath: "/Applications", isDirectory: true)
    }
}

extension FormatStyle where Self == URL.FormatStyle {
    public static var url: URL.FormatStyle { URL.FormatStyle() }
}
