// SPDX-License-Identifier: GPL-3.0-or-later
//
// Decimal's format styles (freemac 1.288, CotEditor, whose tip jar shows
// prices with them): a decimal written out as a number, a percentage or an
// amount of money in a currency, in a locale's way. Written for Ferry from
// Apple's public documentation of these names.

func _formatDecimal(_ value: Decimal, locale: Locale, style: UInt, code: String? = nil,
                    precision: NumberFormatStyleConfiguration.Precision?) -> String {
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = NSNumberFormatterStyle(rawValue: style) ?? f.numberStyle
    if let code { f.currencyCode = code }
    f.usesGroupingSeparator = true
    precision?._apply(f)
    return f.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
}

extension Decimal {
    /// Writes a decimal as a number.
    public struct FormatStyle: Foundation.FormatStyle {
        public var locale: Locale
        var _precision: NumberFormatStyleConfiguration.Precision?
        public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
        public func format(_ value: Decimal) -> String {
            _formatDecimal(value, locale: locale, style: 1, precision: _precision)
        }
        public func locale(_ locale: Locale) -> FormatStyle {
            var s = self
            s.locale = locale
            return s
        }
        public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> FormatStyle {
            var s = self
            s._precision = p
            return s
        }

        /// Writes a decimal as a percentage: 0.25 is 25%.
        public struct Percent: Foundation.FormatStyle {
            public var locale: Locale
            var _precision: NumberFormatStyleConfiguration.Precision?
            public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
            public func format(_ value: Decimal) -> String {
                _formatDecimal(value, locale: locale, style: 3, precision: _precision)
            }
            public func locale(_ locale: Locale) -> Percent {
                var s = self
                s.locale = locale
                return s
            }
        }

        /// Writes a decimal as an amount of money in a currency.
        public struct Currency: Foundation.FormatStyle {
            public var locale: Locale
            public let currencyCode: String
            var _precision: NumberFormatStyleConfiguration.Precision?
            public init(code: String, locale: Locale = .autoupdatingCurrent) {
                currencyCode = code
                self.locale = locale
            }
            public func format(_ value: Decimal) -> String {
                _formatDecimal(value, locale: locale, style: 2, code: currencyCode, precision: _precision)
            }
            public func locale(_ locale: Locale) -> Currency {
                var s = self
                s.locale = locale
                return s
            }
            public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Currency {
                var s = self
                s._precision = p
                return s
            }
        }
    }

    /// The decimal written in a format style's way.
    public func formatted<S: Foundation.FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Decimal {
        style.format(self)
    }
    public func formatted() -> String { FormatStyle().format(self) }
}

extension FormatStyle where Self == Decimal.FormatStyle {
    public static var number: Decimal.FormatStyle { Decimal.FormatStyle() }
}
extension FormatStyle where Self == Decimal.FormatStyle.Percent {
    public static var percent: Decimal.FormatStyle.Percent { Decimal.FormatStyle.Percent() }
}
extension FormatStyle where Self == Decimal.FormatStyle.Currency {
    public static func currency(code: String) -> Decimal.FormatStyle.Currency { Decimal.FormatStyle.Currency(code: code) }
}
