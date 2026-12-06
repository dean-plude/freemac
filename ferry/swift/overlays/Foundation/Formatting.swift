// SPDX-License-Identifier: GPL-3.0-or-later
//
// Format styles (freemac 1.280, Ferry 0.103.0): the value-type way macOS 12
// formats dates, numbers and byte counts, as Apple's Foundation
// documentation describes it (FormatStyle, Date.FormatStyle,
// Date.RelativeFormatStyle, IntegerFormatStyle, FloatingPointFormatStyle,
// ByteCountFormatStyle and value.formatted(...)). Each style does its
// formatting with the NS formatter Ferry already has. Written for Ferry.

// ---- the protocols -----------------------------------------------------------------

/// A way to turn a value into something to show, usually a string.
public protocol FormatStyle: Codable, Hashable, Sendable {
    associatedtype FormatInput
    associatedtype FormatOutput
    func format(_ value: FormatInput) -> FormatOutput
    func locale(_ locale: Locale) -> Self
}

extension FormatStyle {
    public func locale(_ locale: Locale) -> Self { self }
}

/// A way to turn something shown back into a value.
public protocol ParseStrategy: Codable, Hashable, Sendable {
    associatedtype ParseInput
    associatedtype ParseOutput
    func parse(_ value: ParseInput) throws -> ParseOutput
}

/// A format style that can read back what it writes.
public protocol ParseableFormatStyle: FormatStyle {
    associatedtype Strategy: ParseStrategy where Strategy.ParseInput == FormatOutput, Strategy.ParseOutput == FormatInput
    var parseStrategy: Strategy { get }
}

/// Where in a sentence formatted words go, which says how to capitalize them.
public struct FormatStyleCapitalizationContext: Codable, Hashable, Sendable {
    let _raw: Int
    public static var unknown: FormatStyleCapitalizationContext { .init(_raw: 0) }
    public static var standalone: FormatStyleCapitalizationContext { .init(_raw: 1) }
    public static var listItem: FormatStyleCapitalizationContext { .init(_raw: 2) }
    public static var beginningOfSentence: FormatStyleCapitalizationContext { .init(_raw: 3) }
    public static var middleOfSentence: FormatStyleCapitalizationContext { .init(_raw: 4) }

    func _apply(_ s: String) -> String {
        guard _raw == 1 || _raw == 2 || _raw == 3, let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }
}

// ---- what styles are given locales, calendars and time zones as --------------------------

extension Locale: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self.init(identifier: try c.decode(String.self))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(identifier)
    }
}

extension TimeZone: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self = TimeZone(identifier: try c.decode(String.self)) ?? .current
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(identifier)
    }
}

extension Calendar: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let name = try c.decode(String.self)
        self.init(identifier: Identifier._all.first { $0._name == name } ?? .gregorian)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(identifier._name)
    }
}

// ---- numbers -------------------------------------------------------------------------

/// How number styles are set up.
public enum NumberFormatStyleConfiguration {
    /// Whether digits are put in groups (1,000).
    public struct Grouping: Codable, Hashable, Sendable {
        let _on: Bool
        public static var automatic: Grouping { Grouping(_on: true) }
        public static var never: Grouping { Grouping(_on: false) }
    }
}

private func _numberFormatter(_ locale: Locale, grouping: Bool, style: UInt = 1,
                              maxFraction: Int? = nil) -> NumberFormatter {
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = NSNumberFormatterStyle(rawValue: style) ?? f.numberStyle
    f.usesGroupingSeparator = grouping
    if let maxFraction { f.maximumFractionDigits = maxFraction }
    return f
}

/// Writes a whole number out, in a locale's way.
public struct IntegerFormatStyle<Value: BinaryInteger>: FormatStyle {
    public var locale: Locale
    var _grouping = true

    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }

    public func format(_ value: Value) -> String {
        _numberFormatter(locale, grouping: _grouping).string(from: NSNumber(value: Int64(clamping: value)))
            ?? "\(value)"
    }
    public func grouping(_ group: NumberFormatStyleConfiguration.Grouping) -> IntegerFormatStyle {
        var s = self
        s._grouping = group._on
        return s
    }
    public func locale(_ locale: Locale) -> IntegerFormatStyle {
        var s = self
        s.locale = locale
        return s
    }

    public static func == (a: Self, b: Self) -> Bool { a.locale == b.locale && a._grouping == b._grouping }
    public func hash(into h: inout Hasher) { h.combine(locale); h.combine(_grouping) }
    enum CodingKeys: String, CodingKey { case locale, grouping }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        locale = try c.decode(Locale.self, forKey: .locale)
        _grouping = try c.decodeIfPresent(Bool.self, forKey: .grouping) ?? true
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(locale, forKey: .locale)
        try c.encode(_grouping, forKey: .grouping)
    }
}

extension IntegerFormatStyle: ParseableFormatStyle {
    public var parseStrategy: IntegerParseStrategy<IntegerFormatStyle<Value>> { IntegerParseStrategy(format: self) }
}

/// Reads a number a number style wrote.
public struct _NumberParseStrategy<Value>: ParseStrategy {
    public var locale: Locale
    public func parse(_ value: String) throws -> Value {
        let f = _numberFormatter(locale, grouping: true)
        if let n = f.number(from: value) ?? NSNumber?.none {
            if Value.self == Double.self { return n.doubleValue as! Value }
            if Value.self == Float.self { return n.floatValue as! Value }
            if Value.self == CGFloat.self { return CGFloat(n.doubleValue) as! Value }
            if Value.self == Int.self { return n.intValue as! Value }
            if let v = Int64(exactly: n.doubleValue).flatMap({ $0 as Any }) as? Value { return v }
        }
        throw CocoaError(.formatting)
    }
    public static func == (a: Self, b: Self) -> Bool { a.locale == b.locale }
    public func hash(into h: inout Hasher) { h.combine(locale) }
    public init(locale: Locale) { self.locale = locale }
    public init(from decoder: Decoder) throws { locale = try decoder.singleValueContainer().decode(Locale.self) }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(locale)
    }
}

/// Writes a number with a fraction out, in a locale's way.
public struct FloatingPointFormatStyle<Value: BinaryFloatingPoint>: FormatStyle {
    public var locale: Locale
    var _precision: NumberFormatStyleConfiguration.Precision?
    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }

    public func format(_ value: Value) -> String {
        _formatNumber(Double(value), locale: locale, style: 1, precision: _precision, defaultMaxFraction: 6)
    }
    public func locale(_ locale: Locale) -> FloatingPointFormatStyle {
        var s = self
        s.locale = locale
        return s
    }

    /// The number as a percentage: 0.25 is 25%.
    public struct Percent: FormatStyle {
        public var locale: Locale
        var _precision: NumberFormatStyleConfiguration.Precision?
        public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
        public func format(_ value: Value) -> String {
            _formatNumber(Double(value), locale: locale, style: 3, precision: _precision)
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

    public static func == (a: Self, b: Self) -> Bool { a.locale == b.locale && a._precision == b._precision }
    public func hash(into h: inout Hasher) { h.combine(locale); h.combine(_precision) }
    public init(from decoder: Decoder) throws { locale = try decoder.singleValueContainer().decode(Locale.self) }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(locale)
    }
}

extension FloatingPointFormatStyle: ParseableFormatStyle {
    public var parseStrategy: FloatingPointParseStrategy<FloatingPointFormatStyle<Value>> { FloatingPointParseStrategy(format: self) }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    public static var number: FloatingPointFormatStyle<Double> { FloatingPointFormatStyle() }
}
extension FormatStyle where Self == IntegerFormatStyle<Int> {
    public static var number: IntegerFormatStyle<Int> { IntegerFormatStyle() }
}
extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Percent {
    public static var percent: FloatingPointFormatStyle<Double>.Percent { .init() }
}

extension BinaryInteger {
    /// The number, written by a format style.
    public func formatted<S: FormatStyle>(_ format: S) -> S.FormatOutput where S.FormatInput: BinaryInteger {
        format.format(S.FormatInput(self))
    }
    public func formatted() -> String { IntegerFormatStyle<Int>().format(Int(clamping: self)) }
}

extension BinaryFloatingPoint {
    public func formatted<S: FormatStyle>(_ format: S) -> S.FormatOutput where S.FormatInput: BinaryFloatingPoint {
        format.format(S.FormatInput(self))
    }
    public func formatted() -> String { FloatingPointFormatStyle<Double>().format(Double(self)) }
}

// ---- byte counts ------------------------------------------------------------------------

/// Writes a number of bytes out as a size: 1.2 MB.
public struct ByteCountFormatStyle: FormatStyle {
    public typealias FormatInput = Int64
    public typealias FormatOutput = String

    /// Whether a kilobyte is a thousand bytes (file, decimal) or 1,024 (memory, binary).
    public enum Style: Int, Codable, Hashable, Sendable { case file, memory, decimal, binary }

    /// The units a size may be written in.
    public struct Units: OptionSet, Codable, Hashable, Sendable {
        public var rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static var bytes: Units { Units(rawValue: 1 << 0) }
        public static var kb: Units { Units(rawValue: 1 << 1) }
        public static var mb: Units { Units(rawValue: 1 << 2) }
        public static var gb: Units { Units(rawValue: 1 << 3) }
        public static var tb: Units { Units(rawValue: 1 << 4) }
        public static var pb: Units { Units(rawValue: 1 << 5) }
        public static var eb: Units { Units(rawValue: 1 << 6) }
        public static var zb: Units { Units(rawValue: 1 << 7) }
        public static var ybOrHigher: Units { Units(rawValue: 0x0FF << 8) }
        public static var all: Units { Units(rawValue: 0x0FFFF) }
        public static var `default`: Units { all }
    }

    public var style: Style
    public var allowedUnits: Units
    public var spellsOutZero: Bool
    public var includesActualByteCount: Bool
    public var locale: Locale

    public init(style: Style = .file, allowedUnits: Units = .all, spellsOutZero: Bool = true,
                includesActualByteCount: Bool = false, locale: Locale = .autoupdatingCurrent) {
        self.style = style
        self.allowedUnits = allowedUnits
        self.spellsOutZero = spellsOutZero
        self.includesActualByteCount = includesActualByteCount
        self.locale = locale
    }

    public func format(_ value: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = NSByteCountFormatterCountStyle(rawValue: style.rawValue) ?? f.countStyle
        f.allowedUnits = NSByteCountFormatterUnits(rawValue: allowedUnits.rawValue)
        f.allowsNonnumericFormatting = spellsOutZero
        f.includesActualByteCount = includesActualByteCount
        return f.string(fromByteCount: value)
    }
    public func locale(_ locale: Locale) -> ByteCountFormatStyle {
        var s = self
        s.locale = locale
        return s
    }
}

extension FormatStyle where Self == ByteCountFormatStyle {
    public static func byteCount(style: ByteCountFormatStyle.Style, allowedUnits: ByteCountFormatStyle.Units = .all,
                                 spellsOutZero: Bool = true, includesActualByteCount: Bool = false) -> ByteCountFormatStyle {
        ByteCountFormatStyle(style: style, allowedUnits: allowedUnits, spellsOutZero: spellsOutZero,
                             includesActualByteCount: includesActualByteCount)
    }
}

// ---- dates ---------------------------------------------------------------------------

extension Date {
    /// Writes a date out in a locale's way, from the parts asked for.
    public struct FormatStyle: Foundation.FormatStyle {
        public typealias FormatInput = Date
        public typealias FormatOutput = String

        /// How much of the date to show.
        public struct DateStyle: Codable, Hashable, Sendable {
            let _raw: UInt
            public static var omitted: DateStyle { .init(_raw: 0) }
            public static var numeric: DateStyle { .init(_raw: 1) }
            public static var abbreviated: DateStyle { .init(_raw: 2) }
            public static var long: DateStyle { .init(_raw: 3) }
            public static var complete: DateStyle { .init(_raw: 4) }
            var _ns: NSDateFormatterStyle { NSDateFormatterStyle(rawValue: [0, 1, 2, 3, 4][Int(_raw)])! }
        }

        /// How much of the time to show.
        public struct TimeStyle: Codable, Hashable, Sendable {
            let _raw: UInt
            public static var omitted: TimeStyle { .init(_raw: 0) }
            public static var shortened: TimeStyle { .init(_raw: 1) }
            public static var standard: TimeStyle { .init(_raw: 2) }
            public static var complete: TimeStyle { .init(_raw: 3) }
            var _ns: NSDateFormatterStyle { NSDateFormatterStyle(rawValue: [0, 1, 2, 4][Int(_raw)])! }
        }

        /// The parts of a date a style can show, and how.
        public struct Symbol: Codable, Hashable, Sendable {
            public struct Year: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: Year { .init(_pattern: "y") }
                public static var twoDigits: Year { .init(_pattern: "yy") }
                public static func padded(_ length: Int) -> Year { .init(_pattern: String(repeating: "y", count: max(1, length))) }
            }
            public struct Month: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: Month { .init(_pattern: "M") }
                public static var twoDigits: Month { .init(_pattern: "MM") }
                public static var abbreviated: Month { .init(_pattern: "MMM") }
                public static var wide: Month { .init(_pattern: "MMMM") }
                public static var narrow: Month { .init(_pattern: "MMMMM") }
            }
            public struct Day: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: Day { .init(_pattern: "d") }
                public static var twoDigits: Day { .init(_pattern: "dd") }
                public static var ordinalOfDayInMonth: Day { .init(_pattern: "F") }
            }
            public struct Hour: Codable, Hashable, Sendable {
                let _pattern: String
                /// Whether and how a 12-hour clock's AM or PM is shown.
                public struct AMPMStyle: Codable, Hashable, Sendable {
                    let _raw: Int
                    public static var omitted: AMPMStyle { .init(_raw: 0) }
                    public static var narrow: AMPMStyle { .init(_raw: 1) }
                    public static var abbreviated: AMPMStyle { .init(_raw: 2) }
                    public static var wide: AMPMStyle { .init(_raw: 3) }
                }
                public static func defaultDigits(amPM: AMPMStyle) -> Hour { .init(_pattern: amPM._raw == 0 ? "j" : "j a") }
                public static func twoDigits(amPM: AMPMStyle) -> Hour { .init(_pattern: amPM._raw == 0 ? "jj" : "jj a") }
                public static var defaultDigitsNoAMPM: Hour { .init(_pattern: "j") }
            }
            public struct Minute: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: Minute { .init(_pattern: "m") }
                public static var twoDigits: Minute { .init(_pattern: "mm") }
            }
            public struct Second: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: Second { .init(_pattern: "s") }
                public static var twoDigits: Second { .init(_pattern: "ss") }
            }
            // more of a date's parts (freemac 1.367, Clipy's last update check)
            public struct Weekday: Codable, Hashable, Sendable {
                let _pattern: String
                public static var abbreviated: Weekday { .init(_pattern: "EEE") }
                public static var wide: Weekday { .init(_pattern: "EEEE") }
                public static var narrow: Weekday { .init(_pattern: "EEEEE") }
                public static var short: Weekday { .init(_pattern: "EEEEEE") }
                public static var oneDigit: Weekday { .init(_pattern: "e") }
                public static var twoDigits: Weekday { .init(_pattern: "ee") }
            }
            public struct Era: Codable, Hashable, Sendable {
                let _pattern: String
                public static var abbreviated: Era { .init(_pattern: "G") }
                public static var wide: Era { .init(_pattern: "GGGG") }
                public static var narrow: Era { .init(_pattern: "GGGGG") }
            }
            public struct Quarter: Codable, Hashable, Sendable {
                let _pattern: String
                public static var oneDigit: Quarter { .init(_pattern: "Q") }
                public static var twoDigits: Quarter { .init(_pattern: "QQ") }
                public static var abbreviated: Quarter { .init(_pattern: "QQQ") }
                public static var wide: Quarter { .init(_pattern: "QQQQ") }
                public static var narrow: Quarter { .init(_pattern: "QQQQQ") }
            }
            public struct Week: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: Week { .init(_pattern: "w") }
                public static var twoDigits: Week { .init(_pattern: "ww") }
                public static var weekOfMonth: Week { .init(_pattern: "W") }
            }
            public struct DayOfYear: Codable, Hashable, Sendable {
                let _pattern: String
                public static var defaultDigits: DayOfYear { .init(_pattern: "D") }
                public static var twoDigits: DayOfYear { .init(_pattern: "DD") }
                public static var threeDigits: DayOfYear { .init(_pattern: "DDD") }
            }
            public struct SecondFraction: Codable, Hashable, Sendable {
                let _pattern: String
                public static func fractional(_ val: Int) -> SecondFraction { .init(_pattern: String(repeating: "S", count: max(1, val))) }
                public static func milliseconds(_ val: Int) -> SecondFraction { .init(_pattern: String(repeating: "A", count: max(1, val))) }
            }
            public struct TimeZone: Codable, Hashable, Sendable {
                let _pattern: String
                public enum Width: Codable, Hashable, Sendable { case short, long }
                public static func specificName(_ width: Width) -> TimeZone { .init(_pattern: width == .short ? "z" : "zzzz") }
                public static func genericName(_ width: Width) -> TimeZone { .init(_pattern: width == .short ? "v" : "vvvv") }
                public static func iso8601(_ width: Width) -> TimeZone { .init(_pattern: width == .short ? "Z" : "ZZZZZ") }
                public static func localizedGMT(_ width: Width) -> TimeZone { .init(_pattern: width == .short ? "O" : "OOOO") }
                public static func identifier(_ width: Width) -> TimeZone { .init(_pattern: width == .short ? "V" : "VV") }
                public static var exemplarLocation: TimeZone { .init(_pattern: "VVV") }
                public static var genericLocation: TimeZone { .init(_pattern: "VVVV") }
            }
        }

        var _date: DateStyle?
        var _time: TimeStyle?
        var _fields: [String] = []
        public var locale: Locale
        public var calendar: Calendar
        public var timeZone: TimeZone
        public var capitalizationContext: FormatStyleCapitalizationContext

        public init(date: DateStyle? = nil, time: TimeStyle? = nil, locale: Locale = .autoupdatingCurrent,
                    calendar: Calendar = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent,
                    capitalizationContext: FormatStyleCapitalizationContext = .unknown) {
            _date = date
            _time = time
            self.locale = locale
            self.calendar = calendar
            self.timeZone = timeZone
            self.capitalizationContext = capitalizationContext
        }

        private func adding(_ pattern: String) -> FormatStyle {
            var s = self
            s._fields.append(pattern)
            return s
        }
        public func year(_ format: Symbol.Year = .defaultDigits) -> FormatStyle { adding(format._pattern) }
        public func month(_ format: Symbol.Month = .abbreviated) -> FormatStyle { adding(format._pattern) }
        public func day(_ format: Symbol.Day = .defaultDigits) -> FormatStyle { adding(format._pattern) }
        public func hour(_ format: Symbol.Hour = .defaultDigits(amPM: .abbreviated)) -> FormatStyle { adding(format._pattern) }
        public func minute(_ format: Symbol.Minute = .defaultDigits) -> FormatStyle { adding(format._pattern) }
        public func second(_ format: Symbol.Second = .defaultDigits) -> FormatStyle { adding(format._pattern) }
        public func weekday(_ format: Symbol.Weekday = .abbreviated) -> FormatStyle { adding(format._pattern) }
        public func era(_ format: Symbol.Era = .abbreviated) -> FormatStyle { adding(format._pattern) }
        public func quarter(_ format: Symbol.Quarter = .abbreviated) -> FormatStyle { adding(format._pattern) }
        public func week(_ format: Symbol.Week = .defaultDigits) -> FormatStyle { adding(format._pattern) }
        public func dayOfYear(_ format: Symbol.DayOfYear = .defaultDigits) -> FormatStyle { adding(format._pattern) }
        public func secondFraction(_ format: Symbol.SecondFraction) -> FormatStyle { adding(format._pattern) }
        public func timeZone(_ format: Symbol.TimeZone = .specificName(.short)) -> FormatStyle { adding(format._pattern) }

        public func format(_ value: Date) -> String {
            let f = DateFormatter()
            f.locale = locale
            f.calendar = calendar
            f.timeZone = timeZone
            if !_fields.isEmpty {
                f.setLocalizedDateFormatFromTemplate(_fields.joined().replacingOccurrences(of: " ", with: ""))
            } else if _date == nil && _time == nil {
                f.dateStyle = NSDateFormatterStyle(rawValue: 1)!
                f.timeStyle = NSDateFormatterStyle(rawValue: 1)!
            } else {
                f.dateStyle = _date?._ns ?? NSDateFormatterStyle(rawValue: 0)!
                f.timeStyle = _time?._ns ?? NSDateFormatterStyle(rawValue: 0)!
            }
            return capitalizationContext._apply(f.string(from: value))
        }
        public func locale(_ locale: Locale) -> FormatStyle {
            var s = self
            s.locale = locale
            return s
        }
    }

    /// Writes how long ago or how far off a date is: 3 hours ago, tomorrow.
    public struct RelativeFormatStyle: Foundation.FormatStyle {
        public typealias FormatInput = Date
        public typealias FormatOutput = String

        /// Whether to say "yesterday" or "1 day ago".
        public struct Presentation: Codable, Hashable, Sendable {
            let _named: Bool
            public static var numeric: Presentation { .init(_named: false) }
            public static var named: Presentation { .init(_named: true) }
        }
        /// How long the units' names are: "hours", "hr." or "h".
        public struct UnitsStyle: Codable, Hashable, Sendable {
            let _raw: Int
            public static var wide: UnitsStyle { .init(_raw: 0) }
            public static var spellOut: UnitsStyle { .init(_raw: 1) }
            public static var abbreviated: UnitsStyle { .init(_raw: 2) }
            public static var narrow: UnitsStyle { .init(_raw: 3) }
        }

        public var presentation: Presentation
        public var unitsStyle: UnitsStyle
        public var locale: Locale
        public var calendar: Calendar
        public var capitalizationContext: FormatStyleCapitalizationContext

        public init(presentation: Presentation = .numeric, unitsStyle: UnitsStyle = .wide,
                    locale: Locale = .autoupdatingCurrent, calendar: Calendar = .autoupdatingCurrent,
                    capitalizationContext: FormatStyleCapitalizationContext = .unknown) {
            self.presentation = presentation
            self.unitsStyle = unitsStyle
            self.locale = locale
            self.calendar = calendar
            self.capitalizationContext = capitalizationContext
        }

        public func format(_ destination: Date) -> String { _relative(destination, to: Date()) }

        func _relative(_ date: Date, to now: Date) -> String {
            let seconds = date.timeIntervalSince(now)
            let past = seconds < 0
            let s = abs(seconds)
            let units: [(Double, String, String, String)] = [
                (365 * 86400, "year", "yr.", "y"), (30 * 86400, "month", "mo.", "mo"), (7 * 86400, "week", "wk.", "w"),
                (86400, "day", "day", "d"), (3600, "hour", "hr.", "h"), (60, "minute", "min.", "m"), (1, "second", "sec.", "s"),
            ]
            if presentation._named && s < 1 { return capitalizationContext._apply("now") }
            for (size, wide, abbr, narrow) in units where s >= size || size == 1 {
                let n = Int(s / size)
                if presentation._named && size == 86400 && n == 1 {
                    return capitalizationContext._apply(past ? "yesterday" : "tomorrow")
                }
                let name: String
                switch unitsStyle._raw {
                case 2: name = abbr
                case 3: name = narrow
                default: name = n == 1 ? wide : wide + "s"
                }
                let amount = unitsStyle._raw == 3 ? "\(n)\(name)" : "\(n) \(name)"
                return capitalizationContext._apply(past ? "\(amount) ago" : "in \(amount)")
            }
            return ""
        }
    }

    /// The date, written by a format style.
    public func formatted<F: Foundation.FormatStyle>(_ format: F) -> F.FormatOutput where F.FormatInput == Date {
        format.format(self)
    }
    /// The date and time, at the lengths asked for.
    public func formatted(date: FormatStyle.DateStyle, time: FormatStyle.TimeStyle) -> String {
        FormatStyle(date: date, time: time).format(self)
    }
    public func formatted() -> String { FormatStyle(date: .numeric, time: .shortened).format(self) }
}

extension Foundation.FormatStyle where Self == Date.FormatStyle {
    public static var dateTime: Date.FormatStyle { Date.FormatStyle() }
}

extension Foundation.FormatStyle where Self == Date.RelativeFormatStyle {
    public static func relative(presentation: Date.RelativeFormatStyle.Presentation,
                                unitsStyle: Date.RelativeFormatStyle.UnitsStyle = .wide) -> Date.RelativeFormatStyle {
        Date.RelativeFormatStyle(presentation: presentation, unitsStyle: unitsStyle)
    }
}
