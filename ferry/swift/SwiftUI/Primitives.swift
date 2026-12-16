// SPDX-License-Identifier: GPL-3.0-or-later
//
// The views Ferry's SwiftUI draws itself (freemac 1.227), with the names
// and initializers Apple's SwiftUI documentation gives them. Each one turns
// into an RNode (Render.swift), which becomes an AppKit control.

import AppKit
import CoreText

// ---- fonts, colors, alignment -----------------------------------------------------------

/// What a font is, kept in its box.
struct _FontSpec: Hashable {
    var size: CGFloat
    var weight: Font.Weight
    var design: Font.Design = .default
    var italic = false              // slanted (freemac 1.418)
    var name: String?               // a typeface by its name, Font.custom (freemac 1.419)
}

/// A font's box: as on a Mac a font is one reference to one (freemac 1.279).
@usableFromInline final class AnyFontBox: Hashable, @unchecked Sendable {
    let spec: _FontSpec
    init(_ spec: _FontSpec) { self.spec = spec }
    @usableFromInline static func == (a: AnyFontBox, b: AnyFontBox) -> Bool { a.spec == b.spec }
    @usableFromInline func hash(into h: inout Hasher) { h.combine(spec) }
}

/// A font, by its role or its size.
@frozen public struct Font: Hashable, Sendable {
    /// How heavy a font's strokes are, from -1 (thinnest) to 1.
    @frozen public struct Weight: Hashable, Sendable {
        @usableFromInline var value: CGFloat
        init(value: CGFloat) { self.value = value }
        public static let ultraLight = Weight(value: -0.8)
        public static let thin = Weight(value: -0.6)
        public static let light = Weight(value: -0.4)
        public static let regular = Weight(value: 0)
        public static let medium = Weight(value: 0.23)
        public static let semibold = Weight(value: 0.3)
        public static let bold = Weight(value: 0.4)
        public static let heavy = Weight(value: 0.56)
        public static let black = Weight(value: 0.62)
    }
    public enum Design: Hashable, Sendable { case `default`, serif, rounded, monospaced }
    public enum TextStyle: Hashable, Sendable {
        case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2
    }

    @usableFromInline let provider: AnyFontBox
    init(size: CGFloat, weight: Weight, design: Design = .default) {
        provider = AnyFontBox(_FontSpec(size: size, weight: weight, design: design))
    }
    init(spec: _FontSpec) { provider = AnyFontBox(spec) }
    var size: CGFloat {
        get { provider.spec.size }
        set { var s = provider.spec; s.size = newValue; self = Font(spec: s) }
    }
    var weight: Weight {
        get { provider.spec.weight }
        set { var s = provider.spec; s.weight = newValue; self = Font(spec: s) }
    }
    var design: Design {
        get { provider.spec.design }
        set { var s = provider.spec; s.design = newValue; self = Font(spec: s) }
    }
    var isItalic: Bool {
        get { provider.spec.italic }
        set { var s = provider.spec; s.italic = newValue; self = Font(spec: s) }
    }

    // The point sizes macOS's text styles are documented with.
    public static let largeTitle = Font(size: 26, weight: .regular)
    public static let title = Font(size: 22, weight: .regular)
    public static let title2 = Font(size: 17, weight: .regular)
    public static let title3 = Font(size: 15, weight: .regular)
    public static let headline = Font(size: 13, weight: .bold)
    public static let subheadline = Font(size: 11, weight: .regular)
    public static let body = Font(size: 13, weight: .regular)
    public static let callout = Font(size: 12, weight: .regular)
    public static let footnote = Font(size: 10, weight: .regular)
    public static let caption = Font(size: 10, weight: .regular)
    public static let caption2 = Font(size: 10, weight: .regular)

    @_disfavoredOverload
    public static func system(size: CGFloat, weight: Weight = .regular, design: Design = .default) -> Font {
        Font(size: size, weight: weight, design: design)
    }
    public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Font {
        Font(size: size, weight: weight ?? .regular, design: design ?? .default)
    }
    public static func system(_ style: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font {
        var f = _system(style, design: design ?? .default)
        if let weight { f.weight = weight }
        return f
    }
    /// A font made from a Core Text font: Ferry keeps its size.
    public init(_ font: CTFont) {
        self.init(spec: _FontSpec(size: CTFontGetSize(font), weight: .regular,
                                  name: CTFontCopyPostScriptName(font).map { $0.takeRetainedValue() as String }))
    }
    @_disfavoredOverload
    public static func system(_ style: TextStyle, design: Design = .default) -> Font { _system(style, design: design) }
    static func _system(_ style: TextStyle, design: Design) -> Font {
        var f: Font
        switch style {
        case .largeTitle: f = .largeTitle
        case .title: f = .title
        case .title2: f = .title2
        case .title3: f = .title3
        case .headline: f = .headline
        case .subheadline: f = .subheadline
        case .body: f = .body
        case .callout: f = .callout
        case .footnote: f = .footnote
        case .caption: f = .caption
        case .caption2: f = .caption2
        }
        f.design = design
        return f
    }
    /// A typeface by its name: one the system has, or one the app brings
    /// in its bundle; the system font when there is none (freemac 1.419).
    public static func custom(_ name: String, size: CGFloat) -> Font {
        Font(spec: _FontSpec(size: size, weight: .regular, name: name))
    }
    /// The same, its size scaled with a text style's: Ferry keeps it as given.
    public static func custom(_ name: String, size: CGFloat, relativeTo textStyle: TextStyle) -> Font {
        custom(name, size: size)
    }
    public static func custom(_ name: String, fixedSize: CGFloat) -> Font { custom(name, size: fixedSize) }

    public func weight(_ w: Weight) -> Font { var f = self; f.weight = w; return f }
    public func bold() -> Font { weight(.bold) }
    public func monospaced() -> Font { var f = self; f.design = .monospaced; return f }
    public func monospacedDigit() -> Font { self }
    /// The font slanted, as its italic face or an oblique one (freemac 1.418).
    public func italic() -> Font { var f = self; f.isItalic = true; return f }

    var nsFont: NSFont {
        let f = uprightFont
        return isItalic ? NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) : f
    }
    private var uprightFont: NSFont {
        if let name = provider.spec.name, design != .monospaced, let f = NSFont(name: name, size: size) {
            return weight.value >= Weight.semibold.value ? NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) : f
        }
        // the serif design: the system's serif face (freemac 1.419)
        if design == .serif, let f = NSFont(name: "serif", size: size) {
            return weight.value >= Weight.semibold.value ? NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) : f
        }
        if design == .monospaced, let f = NSFont.userFixedPitchFont(ofSize: size) {
            return weight.value >= Weight.semibold.value ? NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) : f
        }
        if weight == .regular { return NSFont.systemFont(ofSize: size) }
        if weight == .bold { return NSFont.boldSystemFont(ofSize: size) }
        return NSFont.systemFont(ofSize: size, weight: NSFont.Weight(rawValue: weight.value))
    }
}

/// A color's box: as on a Mac a color is one reference to one (freemac 1.279).
@usableFromInline final class AnyColorBox: Hashable, @unchecked Sendable {
    let kind: Color.Kind
    init(_ kind: Color.Kind) { self.kind = kind }
    @usableFromInline static func == (a: AnyColorBox, b: AnyColorBox) -> Bool { a.kind == b.kind }
    @usableFromInline func hash(into h: inout Hasher) { h.combine(kind) }
}

/// A color, which is also a view that fills its room with it.
@frozen public struct Color: View, _PrimitiveView, Hashable, Sendable {
    public typealias Body = Never
    enum Kind: Hashable, Sendable {
        case rgb(Double, Double, Double, Double)
        case named(String)
        case ns(NSColor)
    }
    @usableFromInline let provider: AnyColorBox
    var kind: Kind { provider.kind }
    init(kind: Kind) { provider = AnyColorBox(kind) }

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.init(kind: .rgb(red, green, blue, opacity))
    }
    public init(white: Double, opacity: Double = 1) { self.init(kind: .rgb(white, white, white, opacity)) }
    public init(nsColor: NSColor) { self.init(kind: .ns(nsColor)) }
    init(named: String) { self.init(kind: .named(named)) }

    public static let red = Color(named: "red")
    public static let orange = Color(named: "orange")
    public static let yellow = Color(red: 1, green: 0.8, blue: 0)
    public static let green = Color(named: "green")
    public static let mint = Color(red: 0, green: 0.78, blue: 0.75)
    public static let teal = Color(red: 0.19, green: 0.69, blue: 0.78)
    public static let cyan = Color(red: 0.2, green: 0.68, blue: 0.9)
    public static let blue = Color(named: "blue")
    public static let indigo = Color(red: 0.35, green: 0.34, blue: 0.84)
    public static let purple = Color(red: 0.69, green: 0.32, blue: 0.87)
    public static let pink = Color(red: 1, green: 0.18, blue: 0.33)
    public static let brown = Color(red: 0.64, green: 0.52, blue: 0.37)
    public static let white = Color(white: 1)
    public static let gray = Color(white: 0.56)
    public static let black = Color(white: 0)
    public static let clear = Color(white: 0, opacity: 0)
    public static let primary = Color(named: "label")
    public static let secondary = Color(named: "secondaryLabel")
    public static let accentColor = Color(named: "accent")

    public func opacity(_ o: Double) -> Color {
        if case .rgb(let r, let g, let b, let a) = kind { return Color(red: r, green: g, blue: b, opacity: a * o) }
        // a named or AppKit color keeps adapting to light and dark, at a fraction of its alpha
        let c = nsColor
        return Color(nsColor: c.withAlphaComponent(c.alphaComponent * CGFloat(o)))
    }

    var nsColor: NSColor {
        switch kind {
        case .rgb(let r, let g, let b, let a):
            return NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
        case .ns(let c):
            return c
        case .named(let n):
            switch n {
            case "red": return NSColor.systemRed
            case "green": return NSColor.systemGreen
            case "blue": return NSColor.systemBlue
            case "orange": return NSColor.systemOrange
            case "secondaryLabel": return NSColor.secondaryLabelColor
            case "accent": return NSColor.controlAccentColor
            default: return NSColor.labelColor
            }
        }
    }

    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.color(self)) }
}

/// Which alignment a guide is, as a Mac's SwiftUI keeps it: a number, its
/// low bit the axis and the rest an index into the kinds of alignment the
/// app has used (freemac 1.279). Ferry's own kinds come first, each with
/// where it falls, -1, 0 or 1, and an app's own AlignmentIDs after them,
/// which fall in the middle.
@frozen public struct AlignmentKey: Hashable, Comparable {
    let bits: UInt
    init(bits: UInt) { self.bits = bits }
    public static func < (a: AlignmentKey, b: AlignmentKey) -> Bool { a.bits < b.bits }

    /// Where each kind falls, -1, 0 or 1, by index, and its name.
    nonisolated(unsafe) static var kinds: [(value: Int, name: String)] = [
        (-1, "leading"), (0, "center"), (1, "trailing"), (-1, "top"), (1, "bottom"),
        (0, "firstTextBaseline"), (0, "lastTextBaseline"),
        (-1, "listRowSeparatorLeading"), (1, "listRowSeparatorTrailing"),
    ]
    nonisolated(unsafe) static var custom: [ObjectIdentifier: Int] = [:]
    nonisolated(unsafe) static var customTypes: [Int: any AlignmentID.Type] = [:]
    static let lock = NSLock()

    init(_ index: Int, axis: Int) { bits = UInt(index) << 1 | UInt(axis) }
    init(id: any AlignmentID.Type, axis: Int) {
        AlignmentKey.lock.lock(); defer { AlignmentKey.lock.unlock() }
        let i: Int
        if let known = AlignmentKey.custom[ObjectIdentifier(id)] { i = known } else {
            i = AlignmentKey.kinds.count
            AlignmentKey.kinds.append((0, String(reflecting: id)))
            AlignmentKey.custom[ObjectIdentifier(id)] = i
            AlignmentKey.customTypes[i] = id
        }
        self.init(i, axis: axis)
    }
    var index: Int { Int(bits >> 1) }
    /// Whether this is the first or last text baseline.
    var isBaseline: Bool { !isHorizontal && (index == 5 || index == 6) }
    var isLastBaseline: Bool { !isHorizontal && index == 6 }
    /// Whether this lines views up across (x), as a HorizontalAlignment does.
    var isHorizontal: Bool { bits & 1 == 0 }
    /// An app's own kind of alignment, if this is one.
    var customType: (any AlignmentID.Type)? {
        AlignmentKey.lock.lock(); defer { AlignmentKey.lock.unlock() }
        return AlignmentKey.customTypes[index]
    }
    /// Where this guide falls in a view of this size when nothing says otherwise.
    func defaultValue(_ d: ViewDimensions) -> CGFloat {
        if let t = customType { return t.defaultValue(in: d) }
        if isBaseline { return index == 5 ? d.height * 0.5 + 5 : d.height - 4 }
        let length = isHorizontal ? d.width : d.height
        return length * CGFloat(value + 1) / 2
    }
    var value: Int {
        AlignmentKey.lock.lock(); defer { AlignmentKey.lock.unlock() }
        return index < AlignmentKey.kinds.count ? AlignmentKey.kinds[index].value : 0
    }
    var name: String {
        AlignmentKey.lock.lock(); defer { AlignmentKey.lock.unlock() }
        return index < AlignmentKey.kinds.count ? AlignmentKey.kinds[index].name : ""
    }
}

/// Where a view sits in room bigger than it: across and down.
@frozen public struct Alignment: Hashable, Sendable {
    public var horizontal: HorizontalAlignment
    public var vertical: VerticalAlignment
    @inlinable public init(horizontal: HorizontalAlignment, vertical: VerticalAlignment) {
        self.horizontal = horizontal
        self.vertical = vertical
    }
    /// Across and down, -1, 0 or 1.
    var h: Int { horizontal.value }
    var v: Int { vertical.value }
    public static let center = Alignment(horizontal: .center, vertical: .center)
    public static let leading = Alignment(horizontal: .leading, vertical: .center)
    public static let trailing = Alignment(horizontal: .trailing, vertical: .center)
    public static let top = Alignment(horizontal: .center, vertical: .top)
    public static let bottom = Alignment(horizontal: .center, vertical: .bottom)
    public static let topLeading = Alignment(horizontal: .leading, vertical: .top)
    public static let topTrailing = Alignment(horizontal: .trailing, vertical: .top)
    public static let bottomLeading = Alignment(horizontal: .leading, vertical: .bottom)
    public static let bottomTrailing = Alignment(horizontal: .trailing, vertical: .bottom)
    public static let centerFirstTextBaseline = Alignment(horizontal: .center, vertical: .firstTextBaseline)
    public static let centerLastTextBaseline = Alignment(horizontal: .center, vertical: .lastTextBaseline)
    public static let leadingFirstTextBaseline = Alignment(horizontal: .leading, vertical: .firstTextBaseline)
    public static let trailingFirstTextBaseline = Alignment(horizontal: .trailing, vertical: .firstTextBaseline)
}

/// Where views line up across a vertical stack: their leading edges,
/// centres or trailing edges. One of an app's own (an AlignmentID's) lines
/// them up on their centres here (freemac 1.230).
@frozen public struct HorizontalAlignment: Hashable, Sendable {
    public let key: AlignmentKey
    init(key: AlignmentKey) { self.key = key }
    public init(_ id: any AlignmentID.Type) { key = AlignmentKey(id: id, axis: 0) }
    var value: Int { key.value }
    var name: String { key.name }
    public static let leading = HorizontalAlignment(key: AlignmentKey(0, axis: 0))
    public static let center = HorizontalAlignment(key: AlignmentKey(1, axis: 0))
    public static let trailing = HorizontalAlignment(key: AlignmentKey(2, axis: 0))
    public static let listRowSeparatorLeading = HorizontalAlignment(key: AlignmentKey(7, axis: 0))
    public static let listRowSeparatorTrailing = HorizontalAlignment(key: AlignmentKey(8, axis: 0))
}

/// Where views line up across a horizontal stack; the text baselines line
/// up as centres do here.
@frozen public struct VerticalAlignment: Hashable, Sendable {
    public let key: AlignmentKey
    init(key: AlignmentKey) { self.key = key }
    public init(_ id: any AlignmentID.Type) { key = AlignmentKey(id: id, axis: 1) }
    var value: Int { key.value }
    var name: String { key.name }
    public static let top = VerticalAlignment(key: AlignmentKey(3, axis: 1))
    public static let center = VerticalAlignment(key: AlignmentKey(1, axis: 1))
    public static let bottom = VerticalAlignment(key: AlignmentKey(4, axis: 1))
    public static let firstTextBaseline = VerticalAlignment(key: AlignmentKey(5, axis: 1))
    public static let lastTextBaseline = VerticalAlignment(key: AlignmentKey(6, axis: 1))
}

/// A kind of alignment of an app's own, and where it falls in a view by default.
public protocol AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat
    static func _combineExplicit(childValue: CGFloat, _ n: Int, into parentValue: inout CGFloat?)
}

/// A view's size, and where its alignments fall in it.
public struct ViewDimensions {
    public let width: CGFloat
    public let height: CGFloat
    init(width: CGFloat, height: CGFloat) { self.width = width; self.height = height }
    public subscript(guide: HorizontalAlignment) -> CGFloat { guide.key.defaultValue(self) }
    public subscript(guide: VerticalAlignment) -> CGFloat { guide.key.defaultValue(self) }
    public subscript(explicit guide: HorizontalAlignment) -> CGFloat? { nil }
    public subscript(explicit guide: VerticalAlignment) -> CGFloat? { nil }
}

@frozen public enum Edge: Int8, Hashable, Sendable, CaseIterable {
    case top, leading, bottom, trailing
    @frozen public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }
        public init(_ e: Edge) { rawValue = 1 << e.rawValue }
        public static let top = Set(rawValue: 1)
        public static let leading = Set(rawValue: 2)
        public static let bottom = Set(rawValue: 4)
        public static let trailing = Set(rawValue: 8)
        public static let horizontal: Set = [.leading, .trailing]
        public static let vertical: Set = [.top, .bottom]
        public static let all: Set = [.top, .leading, .bottom, .trailing]
    }
}

@frozen public struct EdgeInsets: Hashable, Sendable {
    public var top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat
    @inlinable public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
        self.top = top; self.leading = leading; self.bottom = bottom; self.trailing = trailing
    }
    @inlinable public init() { self.init(top: 0, leading: 0, bottom: 0, trailing: 0) }
    public init(_all v: CGFloat) { self.init(top: v, leading: v, bottom: v, trailing: v) }
}

// ---- text and images ---------------------------------------------------------------------

/// Views whose words a button, a toggle or a picker can show as its title.
protocol _TitleView { var _title: String { get } }

func titleOf(_ v: Any) -> String {
    if let t = v as? _TitleView { return t._title }
    if let t = v as? TupleView<(Image, Text)> { return t.value.1._title }
    return ""
}

/// The words of any label view: its texts, in order, worked out where the
/// view is (a button's label may read state).
func titleOf(_ v: any View, in cx: ResolveContext) -> String {
    if let t = v as? _TitleView { return t._title }
    var words: [String] = []
    func walk(_ n: RNode) {
        if case .text(let s) = n.kind, !s.isEmpty { words.append(s) }
        for c in n.children { walk(c) }
    }
    walk(cx.child("label").resolve(v))
    return words.joined(separator: " ")
}

/// The key of a text in an app's strings tables (freemac 1.230). A key
/// written with values in it, "\(n) left", is looked up as "%lld left",
/// and the values go in the text the table gives.
@frozen public struct LocalizedStringKey: Equatable, ExpressibleByStringInterpolation {
    var key: String
    var hasFormatting: Bool = false
    var arguments: [FormatArgument] = []

    /// A value written into a key's text.
    @usableFromInline struct FormatArgument {
        let value: CVarArg
        /// The value as an object a plural rule can count.
        var number: AnyObject {
            switch value {
            case let v as Int64: return NSNumber(value: v)
            case let v as Int: return NSNumber(value: v)
            case let v as Int32: return NSNumber(value: Int64(v))
            case let v as UInt: return NSNumber(value: v)
            case let v as UInt32: return NSNumber(value: UInt64(v))
            case let v as UInt64: return NSNumber(value: v)
            case let v as Double: return NSNumber(value: v)
            case let v as NSString: return v
            default: return NSNull()
            }
        }
    }

    public init(_ value: String) { key = value }
    public init(stringLiteral value: String) { key = value }
    public init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key
        hasFormatting = true
        arguments = stringInterpolation.arguments.map { FormatArgument(value: $0) }
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [CVarArg] = []
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) { key += literal.replacingOccurrences(of: "%", with: "%%") }
        public mutating func appendInterpolation(_ string: String) { key += "%@"; arguments.append(string as NSString) }
        public mutating func appendInterpolation<T: BinaryInteger>(_ n: T) { key += "%lld"; arguments.append(Int64(n)) }
        public mutating func appendInterpolation(_ d: Double) { key += "%lf"; arguments.append(d) }
        public mutating func appendInterpolation(_ f: Float) { key += "%f"; arguments.append(Double(f)) }
        public mutating func appendInterpolation(_ text: Text) { key += "%@"; arguments.append(text.string as NSString) }
        public mutating func appendInterpolation<T>(_ value: T) {
            key += "%@"
            arguments.append(String(describing: value) as NSString)
        }
        /// A number written with a printf format of the app's own: "%.1f".
        public mutating func appendInterpolation<T: _FormatSpecifiable>(_ value: T, specifier: String) {
            key += specifier
            arguments.append(value._arg)
        }
    }

    func resolved(table: String?, bundle: Bundle) -> String {
        // A key with plural forms in the table's .stringsdict: the text its
        // count picks ("1 file", "2 files"), as on a Mac (freemac 1.305).
        if !arguments.isEmpty,
           let plural = bundle._ferryPluralFormat(forKey: key, table: table,
                                                   values: arguments.map { $0.number }) {
            return String(format: plural, arguments: arguments.map { $0.value })
        }
        let found = bundle.localizedString(forKey: key, value: key, table: table) ?? key
        return arguments.isEmpty ? found.replacingOccurrences(of: "%%", with: "%")
            : String(format: found, arguments: arguments.map { $0.value })
    }

    /// The key's text read as Markdown, when it has marks for it; the
    /// values put into it have their marks kept as plain characters.
    func markdown(table: String?, bundle: Bundle) -> AttributedString? {
        let found = bundle.localizedString(forKey: key, value: key, table: table) ?? key
        guard found.contains(where: { "*_~`[\\".contains($0) }) else { return nil }
        var escaped = self
        escaped.arguments = arguments.map { a in
            guard let s = a.value as? NSString else { return a }
            var e = ""
            for ch in s as String {
                if "\\`*_{}[]()#+-.!~".contains(ch) { e.append("\\") }
                e.append(ch)
            }
            return FormatArgument(value: e as NSString)
        }
        let text = escaped.resolved(table: table, bundle: bundle)
        guard let a = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return nil
        }
        // nothing marked: the plain text, unescaped
        if a.runs.count == 1, a.runs.first.map({ Text._modifiers(of: $0).isEmpty }) == true,
           String(a.characters) == resolved(table: table, bundle: bundle) { return nil }
        return a
    }

    public static func == (a: LocalizedStringKey, b: LocalizedStringKey) -> Bool { a.key == b.key }
}

/// A text's words, when they aren't given verbatim.
@usableFromInline class AnyTextStorage {
    let string: String
    init(_ string: String) { self.string = string }
}

/// Words in stretches that each look their own way: two texts joined with
/// +, Markdown's bold and italic, an attributed string's runs (freemac 1.418).
final class _RunsTextStorage: AnyTextStorage {
    let runs: [(String, [Text.Modifier])]
    init(_ runs: [(String, [Text.Modifier])]) {
        self.runs = runs
        super.init(runs.map { $0.0 }.joined())
    }
}

/// A change to how text looks that Text.Modifier has no case for: a line
/// under or through it, a typeface's design, a link's colour (freemac 1.418).
final class _TextLookModifier {
    enum Kind {
        case underline(Bool, Color?)
        case strikethrough(Bool, Color?)
        case design(Font.Design?)
        case link
    }
    let kind: Kind
    init(_ kind: Kind) { self.kind = kind }
}

/// How a stretch of text looks, from the changes made to it in order: a
/// later change of the same kind wins, and bold or italic apply to whatever
/// font it has, the environment's included, as on a Mac (freemac 1.418).
struct _TextLook: Equatable {
    var font: Font?
    var weight: Font.Weight?
    var italic = false
    var design: Font.Design?
    var color: Color?
    var underline = false
    var underlineColor: Color?
    var strikethrough = false
    var strikethroughColor: Color?
    var kerning: CGFloat = 0
    var baseline: CGFloat = 0
    var link = false

    init(_ modifiers: [Text.Modifier]) {
        for m in modifiers {
            switch m {
            case .color(let c): color = c
            case .font(let f): font = f
            case .italic: italic = true
            case .weight(let w): weight = w
            case .kerning(let k), .tracking(let k): kerning = k
            case .baseline(let b): baseline = b
            case .rounded: design = .rounded
            case .anyTextModifier(let o):
                guard let look = o as? _TextLookModifier else { continue }
                switch look.kind {
                case .underline(let on, let c): underline = on; underlineColor = c
                case .strikethrough(let on, let c): strikethrough = on; strikethroughColor = c
                case .design(let d): design = d
                case .link: link = true
                }
            }
        }
    }
    /// Its font, given the one around it; nil when it has none of its own.
    func font(over base: Font?) -> Font? {
        if weight == nil && !italic && design == nil { return font }
        var f = font ?? base ?? .body
        if let weight { f.weight = weight }
        if italic { f.isItalic = true }
        if let design { f.design = design }
        return f
    }
    /// Whether it draws more than a font and a colour show.
    var decorated: Bool { underline || strikethrough || kerning != 0 || baseline != 0 || link }
}

/// One stretch of a text as it is drawn.
struct _TextRun: Equatable {
    var string: String
    var font: Font?
    var look: _TextLook
}

/// The text changes a view gives the texts inside it (italic(),
/// underline(), kerning() and the like on a view), outermost first.
struct _TextLookKey: EnvironmentKey {
    static let defaultValue: [Text.Modifier] = []
    static func _valuesEqual(_ a: [Text.Modifier], _ b: [Text.Modifier]) -> Bool { a.count == b.count && a.isEmpty }
}

/// Words on the screen. As on a Mac (freemac 1.279) a text holds its words
/// and the changes made to how they look, in order.
@frozen public struct Text: View, _PrimitiveView, _TitleView {
    public typealias Body = Never
    @usableFromInline @frozen enum Storage {
        case verbatim(String)
        case anyTextStorage(AnyTextStorage)
    }
    @usableFromInline @frozen enum Modifier {
        case color(Color?)
        case font(Font?)
        case italic
        case weight(Font.Weight?)
        case kerning(CGFloat)
        case tracking(CGFloat)
        case baseline(CGFloat)
        case rounded
        case anyTextModifier(AnyObject)
    }
    @usableFromInline var storage: Storage
    @usableFromInline var modifiers: [Modifier] = []

    @inlinable public init(verbatim content: String) { storage = .verbatim(content) }
    /// A string's words as they are. As on a Mac, a string literal is a
    /// LocalizedStringKey instead, looked up and read for Markdown (1.418).
    @_disfavoredOverload public init<S: StringProtocol>(_ s: S) { storage = .verbatim(String(s)) }
    /// Text with styled runs, each drawn as its attributes say: bold,
    /// italic and code from Markdown, SwiftUI's font, colour and lines
    /// (freemac 1.418).
    @_disfavoredOverload public init(_ attributedContent: AttributedString) {
        let runs = attributedContent.runs.map { r -> (String, [Modifier]) in
            (String(attributedContent[r.range].characters), Text._modifiers(of: r))
        }
        if runs.count == 1, runs[0].1.isEmpty { storage = .verbatim(runs[0].0); return }
        storage = .anyTextStorage(_RunsTextStorage(runs))
    }
    static func _modifiers(of r: AttributedString.Runs.Run) -> [Modifier] {
        var m: [Modifier] = []
        if let intent = r[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] {
            m += _modifiers(of: intent)
        }
        if r[AttributeScopes.FoundationAttributes.LinkAttribute.self] != nil {
            m.append(.anyTextModifier(_TextLookModifier(.link)))
        }
        if let f = r[AttributeScopes.SwiftUIAttributes.FontAttribute.self] { m.append(.font(f)) }
        if let c = r[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] { m.append(.color(c)) }
        if let u = r[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] {
            m.append(.anyTextModifier(_TextLookModifier(.underline(true, u.color))))
        }
        if let st = r[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self] {
            m.append(.anyTextModifier(_TextLookModifier(.strikethrough(true, st.color))))
        }
        return m
    }
    static func _modifiers(of intent: InlinePresentationIntent) -> [Modifier] {
        var m: [Modifier] = []
        if intent.contains(.stronglyEmphasized) { m.append(.weight(.bold)) }
        if intent.contains(.emphasized) { m.append(.italic) }
        if intent.contains(.code) { m.append(.anyTextModifier(_TextLookModifier(.design(.monospaced)))) }
        if intent.contains(.strikethrough) { m.append(.anyTextModifier(_TextLookModifier(.strikethrough(true, nil)))) }
        return m
    }
    /// A value put into words by a format style.
    public init<F: FormatStyle>(_ input: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
        storage = .verbatim(format.format(input))
    }
    /// The text a key gives in a strings table of the bundle (the main
    /// one unless another is given), or the key itself.
    /// Its words may use Markdown's inline marks, **bold**, *italic*,
    /// `code`, ~~struck~~ and [links](...), as on a Mac (freemac 1.418);
    /// the values put into it are taken as they are.
    public init(_ key: LocalizedStringKey, tableName: String? = nil, bundle: Bundle? = nil, comment: StaticString? = nil) {
        let b = bundle ?? Bundle.main
        guard let marked = key.markdown(table: tableName, bundle: b) else {
            storage = .anyTextStorage(AnyTextStorage(key.resolved(table: tableName, bundle: b)))
            return
        }
        let runs = marked.runs.map { r -> (String, [Modifier]) in
            (String(marked[r.range].characters), Text._modifiers(of: r))
        }
        storage = .anyTextStorage(_RunsTextStorage(runs))
    }

    var string: String {
        switch storage {
        case .verbatim(let s): return s
        case .anyTextStorage(let t): return t.string
        }
    }
    var font: Font? {
        var f: Font?
        for m in modifiers {
            switch m {
            case .font(let x): f = x
            case .weight(let w): f = (f ?? .body).weight(w ?? .regular)
            default: break
            }
        }
        return f
    }
    var color: Color? {
        var c: Color?
        for case .color(let x) in modifiers { c = x }
        return c
    }
    /// Its stretches, each with the changes made to it: the text's own
    /// first, then the stretch's, which win (freemac 1.418).
    var runs: [(String, [Modifier])] {
        if case .anyTextStorage(let t) = storage, let r = t as? _RunsTextStorage {
            return r.runs.map { ($0.0, modifiers + $0.1) }
        }
        return [(string, modifiers)]
    }

    var _title: String { string }

    func adding(_ m: Modifier) -> Text { var t = self; t.modifiers.append(m); return t }
    public func font(_ f: Font?) -> Text { adding(.font(f)) }
    public func bold() -> Text { adding(.weight(.bold)) }
    public func bold(_ isActive: Bool) -> Text { isActive ? bold() : self }
    public func fontWeight(_ w: Font.Weight?) -> Text { adding(.weight(w)) }
    public func fontDesign(_ design: Font.Design?) -> Text { adding(.anyTextModifier(_TextLookModifier(.design(design)))) }
    public func italic() -> Text { adding(.italic) }
    /// Raises the text above its baseline, or lowers it (freemac 1.286).
    public func baselineOffset(_ offset: CGFloat) -> Text { adding(.baseline(offset)) }
    public func italic(_ isActive: Bool) -> Text { isActive ? italic() : self }
    /// A line under the text, or through it (freemac 1.418).
    public func underline(_ isActive: Bool = true, color: Color? = nil) -> Text {
        adding(.anyTextModifier(_TextLookModifier(.underline(isActive, color))))
    }
    public func strikethrough(_ isActive: Bool = true, color: Color? = nil) -> Text {
        adding(.anyTextModifier(_TextLookModifier(.strikethrough(isActive, color))))
    }
    public func underline(_ isActive: Bool = true, pattern: LineStyle.Pattern, color: Color? = nil) -> Text {
        underline(isActive, color: color)
    }
    public func strikethrough(_ isActive: Bool = true, pattern: LineStyle.Pattern, color: Color? = nil) -> Text {
        strikethrough(isActive, color: color)
    }
    public func accessibilityLabel(_ label: LocalizedStringKey) -> Text { self }
    public func accessibilityLabel(_ label: Text) -> Text { self }
    public func monospacedDigit() -> Text { self }
    public func foregroundColor(_ c: Color?) -> Text { adding(.color(c)) }

    /// The two texts one after the other, each looking as it did
    /// (freemac 1.418; before, the second took on the first's look).
    public static func + (a: Text, b: Text) -> Text {
        Text(storage: .anyTextStorage(_RunsTextStorage(a.runs + b.runs)), modifiers: [])
    }
    init(storage: Storage, modifiers: [Modifier]) { self.storage = storage; self.modifiers = modifiers }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = RNode(.text(string))
        let around = cx.environment[_TextLookKey.self]
        let whole = _TextLook(around + modifiers)
        n.font = whole.font(over: cx.environment.font)
        n.foreground = whole.color
        // stretches that look different, or a line, spacing or a raised
        // baseline, are drawn as an attributed string (freemac 1.418)
        let runs = self.runs.map { (s, m) -> _TextRun in
            let look = _TextLook(around + m)
            return _TextRun(string: s, font: look.font(over: n.font ?? cx.environment.font), look: look)
        }
        if runs.count > 1 || runs.contains(where: { $0.look.decorated }) { n.textRuns = runs }
        return n
    }
}

/// A picture. Apple's symbol images may not be used, so a symbol is drawn
/// by Ferry's AppKit (NSImage(systemSymbolName:)), which has drawings of its
/// own for many names; in text, a symbol's name stands for one of a few
/// characters.
@frozen public struct Image: View, _PrimitiveView, _TitleView {
    public typealias Body = Never
    @usableFromInline let provider: AnyImageProviderBox
    var name: String { provider.name }
    public init(systemName: String) { provider = AnyImageProviderBox(systemName) }
    public init(_ name: String, bundle: Bundle? = nil) {
        provider = AnyImageProviderBox(name, picture: (bundle ?? Bundle.main).image(forResource: NSImage.Name(name)) ?? NSImage(named: NSImage.Name(name)))
    }
    public init(nsImage: NSImage) { provider = AnyImageProviderBox("", picture: nsImage) }
    /// A picture of so many pixels a point: one rendered at scale 2 is
    /// shown at half its pixels' size, as on a Mac (freemac 1.301, AeroSpace).
    public init(_ cgImage: CGImage, scale: CGFloat, orientation: Orientation = .up, label: Text) {
        let k = scale > 0 ? scale : 1
        let size = NSSize(width: CGFloat(CGImageGetWidth(cgImage)) / k, height: CGFloat(CGImageGetHeight(cgImage)) / k)
        provider = AnyImageProviderBox("", picture: NSImage(cgImage: cgImage, size: size))
        provider.label = label._title
    }
    init(provider: AnyImageProviderBox) { self.provider = provider }

    var _title: String { provider.label }

    /// How big a symbol is drawn beside text.
    public enum Scale: Hashable, Sendable { case small, medium, large }
    /// How a resizable image fills its room.
    public enum ResizingMode: Hashable, Sendable { case tile, stretch }
    /// Whether an image is drawn in its own colours or as a shape in the foreground colour.
    public enum TemplateRenderingMode: Hashable, Sendable { case template, original }
    /// How an image is smoothed when it is scaled.
    public enum Interpolation: Hashable, Sendable { case none, low, medium, high }
    @frozen public enum Orientation: UInt8, CaseIterable, Hashable {
        case up, upMirrored, down, downMirrored, left, leftMirrored, right, rightMirrored
    }

    func with(_ f: (AnyImageProviderBox) -> Void) -> Image {
        let b = AnyImageProviderBox(provider.name, picture: provider.picture)
        b.resizable = provider.resizable
        b.template = provider.template
        f(b)
        return Image(provider: b)
    }
    public func resizable(capInsets: EdgeInsets = EdgeInsets(), resizingMode: ResizingMode = .stretch) -> Image {
        with { $0.resizable = true }
    }
    public func renderingMode(_ renderingMode: TemplateRenderingMode?) -> Image {
        with { $0.template = renderingMode == .template }
    }
    public func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> Image { self }
    public func interpolation(_ interpolation: Interpolation) -> Image { self }
    public func antialiased(_ isAntialiased: Bool) -> Image { self }

    static func glyph(_ name: String) -> String {
        let map: [String: String] = [
            "plus": "+", "minus": "\u{2212}", "xmark": "\u{2715}", "checkmark": "\u{2713}",
            "star": "\u{2606}", "star.fill": "\u{2605}", "heart": "\u{2661}", "heart.fill": "\u{2665}",
            "gear": "\u{2699}", "gearshape": "\u{2699}", "trash": "\u{2672}", "arrow.left": "\u{2190}",
            "arrow.right": "\u{2192}", "arrow.up": "\u{2191}", "arrow.down": "\u{2193}",
            "chevron.left": "\u{2039}", "chevron.right": "\u{203A}", "circle": "\u{25CB}",
            "circle.fill": "\u{25CF}", "square": "\u{25A1}", "square.fill": "\u{25A0}",
            "info.circle": "\u{24D8}", "exclamationmark.triangle": "\u{26A0}", "magnifyingglass": "\u{2315}",
            "pencil": "\u{270E}", "doc": "\u{25A4}", "folder": "\u{25A3}", "bolt": "\u{26A1}",
            "sun.max": "\u{2600}", "moon": "\u{263E}", "cloud": "\u{2601}", "bell": "\u{237E}",
            "plus.square": "\u{229E}", "plus.circle": "\u{2295}", "minus.circle": "\u{2296}",
            "xmark.circle": "\u{2297}", "checkmark.circle": "\u{2713}", "questionmark.circle": "?",
            "square.and.arrow.down": "\u{21E9}", "square.and.arrow.up": "\u{21E7}",
            "play": "\u{25B6}", "pause": "\u{23F8}", "stop": "\u{25A0}", "house": "\u{2302}",
            "ellipsis": "\u{2026}", "line.3.horizontal": "\u{2630}", "list.bullet": "\u{2630}",
            "arrow.clockwise": "\u{21BB}", "arrow.counterclockwise": "\u{21BA}",
            "chevron.up": "\u{02C4}", "chevron.down": "\u{02C5}", "sidebar.left": "\u{25E7}",
            "sidebar.right": "\u{25E8}", "lock": "\u{26BF}", "person": "\u{263A}", "tag": "\u{2302}",
            "clock": "\u{25F7}", "calendar": "\u{25A6}", "terminal": "\u{2318}", "command": "\u{2318}",
            "keyboard": "\u{2328}", "printer": "\u{2399}", "envelope": "\u{2709}", "flag": "\u{2691}",
            "eye": "\u{25C9}", "hammer": "\u{2692}", "wrench": "\u{2692}", "globe": "\u{25CE}",
            "photo": "\u{25A8}", "music.note": "\u{266A}", "paperclip": "\u{2702}",
            "scissors": "\u{2702}", "bookmark": "\u{2691}", "book": "\u{25A4}", "text.alignleft": "\u{2261}",
            "gearshape.2": "\u{2699}", "rectangle.topthird.inset": "\u{2B12}", "swatchpalette": "\u{25D1}",
            "paintpalette": "\u{25D1}", "paintbrush": "\u{270E}", "slider.horizontal.3": "\u{2261}",
        ]
        // a symbol's variants (".fill", ".circle", "...on.square") fall back to its nearest base name
        var parts = name.split(separator: ".").map(String.init)
        while !parts.isEmpty {
            let key = parts.joined(separator: ".")
            if let g = map[key] { return g }
            if parts.last == "fill" || parts.last == "slash" { parts.removeLast(); continue }
            parts.removeLast()
        }
        return ""
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        // a resizable symbol fills the room it is given, as a picture does
        // (freemac 1.317)
        let symbol = provider.picture == nil && provider.resizable && !name.isEmpty
            ? NSImage(systemSymbolName: name, accessibilityDescription: nil) : nil
        guard let picture = provider.picture ?? symbol else {
            let n = RNode(.image(name))
            n.picture = name.isEmpty ? nil : NSImage(systemSymbolName: name, accessibilityDescription: nil)
            return n
        }
        let resizable = provider.resizable, template = provider.template || symbol != nil
        let node = RNode(.hosted(make: {
            let v = NSImageView(image: picture) ?? NSImageView(frame: .zero)
            v.imageScaling = resizable ? .scaleProportionallyUpOrDown : .scaleNone
            return v
        }, update: { v in
            guard let v = v as? NSImageView else { return }
            v.image = picture
            picture.isTemplate = template
        }))
        // a resizable picture takes the room it is offered, and its own
        // size only where none is offered (freemac 1.305)
        if resizable {
            let own = picture.size
            node.fits = { p, _ in CGSize(width: p.width ?? own.width, height: p.height ?? own.height) }
        }
        node.picture = picture
        return node
    }
}

/// An image's box: as on a Mac an image is one reference to one (freemac
/// 1.279); a picture of its own, where it has one (freemac 1.280).
@usableFromInline class AnyImageProviderBox {
    let name: String
    let picture: NSImage?
    var resizable = false
    var template = false
    /// The words a picture stands for, as its label gives them.
    var label = ""
    init(_ name: String, picture: NSImage? = nil) { self.name = name; self.picture = picture }
}

/// A title with an icon.
public struct Label<Title: View, Icon: View>: View, _PrimitiveView, _TitleView {
    public typealias Body = Never
    let title: Title
    let icon: Icon
    public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {
        self.title = title()
        self.icon = icon()
    }
    var _title: String { titleOf(title) }
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let custom = cx.environment[_CustomLabelStyleKey.self] {
            let config = LabelStyleConfiguration(title: .init(AnyView(title)), icon: .init(AnyView(icon)))
            return cx.child("style").resolve(custom(config))
        }
        switch cx.environment[_LabelStyleKey.self] {
        case "iconOnly": return cx.resolve(icon, at: 0)
        case "titleOnly": return cx.resolve(title, at: 1)
        default:
            return RNode(.stack(.horizontal, 4, alignment: 0), children: [cx.resolve(icon, at: 0), cx.resolve(title, at: 1)])
        }
    }
}

extension Label where Title == Text, Icon == Image {
    public init(_ titleKey: LocalizedStringKey, systemImage: String) {
        self.init(title: { Text(titleKey) }, icon: { Image(systemName: systemImage) })
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage: String) {
        self.init(title: { Text(title) }, icon: { Image(systemName: systemImage) })
    }
    public init(_ titleKey: LocalizedStringKey, image name: String) {
        self.init(title: { Text(titleKey) }, icon: { Image(name) })
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, image name: String) {
        self.init(title: { Text(title) }, icon: { Image(name) })
    }
}

// ---- controls ----------------------------------------------------------------------------

/// A push button.
public struct Button<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let label: Label
    let action: () -> Void
    let role: ButtonRole?
    public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
        role = nil
    }
    public init(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
        self.role = role
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let custom = cx.environment[_CustomPrimitiveButtonStyleKey.self] {
            // a primitive style of the app's own makes the whole button; its
            // trigger presses it (freemac 1.286)
            let config = PrimitiveButtonStyleConfiguration(role: role, label: .init(AnyView(label)), action: action)
            return cx.child("primitive").resolve(custom(config))
        }
        if let custom = cx.environment[_CustomButtonStyleKey.self] {
            // the app's own style draws the button; a click anywhere on it presses it
            let config = ButtonStyleConfiguration(role: role, label: .init(AnyView(label)), isPressed: false)
            let body = cx.child("style").resolve(custom(config))
            let area = RNode(.clickArea((label as? _TitleView)?._title ?? body.allText, action))
            area.path = cx.path + "/click"
            area.enabled = cx.environment.isEnabled
            return RNode(.layered(primary: 0, alignment: .center), children: [body, area])
        }
        var labelNode = cx.child("label").resolve(label)
        var title = (label as? _TitleView)?._title ?? labelNode.allText
        // a button with only a symbol for its label, Button("", systemImage: "plus"),
        // shows the symbol (freemac 1.283)
        var picture: NSImage? = nil
        if title.isEmpty {
            var symbol = ""
            _eachNode(labelNode) {
                if symbol.isEmpty, case .image(let name) = $0.kind {
                    symbol = Image.glyph(name)
                    // the symbol itself, drawn as AppKit draws it, where it has
                    // one; the character only names it (freemac 1.398)
                    picture = $0.picture
                }
            }
            title = symbol
        }
        // a label of several views lays them out side by side, as a Mac's does
        if labelNode.flattened.count > 1 {
            labelNode = RNode(.stack(.horizontal, _LayoutEngine.defaultSpacing, alignment: 0), children: [labelNode])
        }
        switch cx.environment[_ButtonStyleKey.self] {
        case "plain", "borderless", "link":
            // the label's own views, with a clickable area over them (freemac 1.231)
            let area = RNode(.clickArea(title, action))
            area.path = cx.path + "/click"
            area.enabled = cx.environment.isEnabled
            return RNode(.layered(primary: 0, alignment: .center), children: [labelNode, area])
        default:
            let n = RNode(.button(title, action))
            n.picture = picture
            n.controlSize = cx.environment[_ControlSizeKey.self]
            // a prominent button is filled with the tint (freemac 1.419)
            if cx.environment[_ButtonStyleKey.self] == "prominent" {
                n.bezel = TintShapeStyle()._color(cx.environment)
            }
            // a label that takes the width it's given gives it to the button
            n.wide = _LayoutEngine.flexible(labelNode, .horizontal)
            return n
        }
    }
}

extension Button where Label == Text {
    public init(_ titleKey: LocalizedStringKey, action: @escaping () -> Void) {
        self.init(action: action) { Text(titleKey) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) {
        self.init(action: action) { Text(title) }
    }
    public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Text(titleKey) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Text(title) }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    public init(_ titleKey: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label(titleKey, systemImage: systemImage) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label(title, systemImage: systemImage) }
    }
}

public struct ButtonRole: Hashable, Sendable {
    let name: String
    public static let destructive = ButtonRole(name: "destructive")
    public static let cancel = ButtonRole(name: "cancel")
}


/// A checkbox, on or off.
public struct Toggle<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let label: Label
    let isOn: Binding<Bool>
    public init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
        self.isOn = isOn
        self.label = label()
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let custom = cx.environment[_CustomToggleStyleKey.self] {
            let config = ToggleStyleConfiguration(label: .init(AnyView(label)), isOn: isOn)
            return cx.child("style").resolve(custom(config))
        }
        let hidden = cx.environment[_LabelsHiddenKey.self]
        guard cx.environment[_ToggleStyleKey.self] == "switch" else {
            let n = RNode(.toggle(hidden ? "" : titleOf(label, in: cx), isOn))
            // a label text's own look: a done item struck through, in grey,
            // as a to-do list shows it (freemac 1.418)
            if !hidden, let t = Optional(cx.child("label").resolve(label)), case .text(let s) = t.kind {
                if let runs = t.textRuns {
                    n.textRuns = runs
                } else if t.foreground != nil || (t.font != nil && t.font != cx.environment.font) {
                    var look = _TextLook([])
                    look.color = t.foreground
                    n.textRuns = [_TextRun(string: s, font: t.font, look: look)]
                }
            }
            return n
        }
        // the switch style: the label's views, and a switch after them (freemac 1.231)
        let labelNode = cx.child("label").resolve(label)
        let control = RNode(.switchToggle(labelNode.allText, isOn))
        if hidden { return control }
        control.path = cx.path + "/control"
        return RNode(.stack(.horizontal, _LayoutEngine.defaultSpacing, alignment: 0), children: [labelNode, control])
    }
}

extension Toggle where Label == Text {
    public init(_ titleKey: LocalizedStringKey, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { Text(titleKey) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { Text(title) }
    }
}

extension Toggle where Label == ToggleStyleConfiguration.Label {
    /// A toggle as a style draws it from its configuration.
    public init(_ configuration: ToggleStyleConfiguration) {
        self.init(isOn: configuration.$isOn) { configuration.label }
    }
}

/// A field to type a line into.
public struct TextField<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let placeholder: String
    let text: Binding<String>
    let secure: Bool
    init(_ placeholder: String, text: Binding<String>, secure: Bool) {
        self.placeholder = placeholder
        self.text = text
        self.secure = secure
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        // a style of the app's own makes the field's body (freemac 1.304)
        if Label.self != _TextFieldStyleLabel.self, let custom = cx.environment[_CustomTextFieldStyleKey.self] {
            return cx.child("style").resolve(custom(TextField<_TextFieldStyleLabel>(placeholder, text: text, secure: secure)))
        }
        return RNode(.textField(placeholder, text, secure: secure))
    }
}

extension TextField where Label == Text {
    /// A field for a value of any kind, typed and shown through a format
    /// (freemac 1.304); what doesn't parse leaves the value as it was.
    public init<F: ParseableFormatStyle>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>, format: F,
                                         prompt: Text? = nil) where F.FormatOutput == String {
        let text = Binding<String>(get: { format.format(value.wrappedValue) },
                                   set: { if let v = try? format.parseStrategy.parse($0) { value.wrappedValue = v } })
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
    public init(_ placeholder: String, text: Binding<String>) {
        self.init(placeholder, text: text, secure: false)
    }
    public init(_ placeholder: String, text: Binding<String>, prompt: Text?) {
        self.init(placeholder, text: text, secure: false)
    }
}

/// A field to type a password into, its letters hidden.
public struct SecureField<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let placeholder: String
    let text: Binding<String>
    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.textField(placeholder, text, secure: true)) }
}

extension SecureField where Label == Text {
    public init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self.text = text
    }
}

/// A slider over a range of numbers. As on a Mac it has a label and a
/// label for its values (a Mac shows them only in a form; Ferry not yet).
public struct Slider<Label: View, ValueLabel: View>: View, _PrimitiveView {
    public typealias Body = Never
    let value: Binding<Double>
    let range: ClosedRange<Double>
    let onEditingChanged: (Bool) -> Void
    init<V: BinaryFloatingPoint>(_value value: Binding<V>, in range: ClosedRange<V>,
                                 onEditingChanged: @escaping (Bool) -> Void) where V.Stride: BinaryFloatingPoint {
        self.value = Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = V($0) })
        self.range = Double(range.lowerBound)...Double(range.upperBound)
        self.onEditingChanged = onEditingChanged
    }
    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.slider(value, range)) }
}

extension Slider where Label == EmptyView, ValueLabel == EmptyView {
    public init<V: BinaryFloatingPoint>(value: Binding<V>, in range: ClosedRange<V> = 0...1,
                                        onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {
        self.init(_value: value, in: range, onEditingChanged: onEditingChanged)
    }
}

extension Slider where Label == EmptyView, ValueLabel == EmptyView {
    /// A slider whose value moves in steps (freemac 1.304).
    public init<V: BinaryFloatingPoint>(value: Binding<V>, in range: ClosedRange<V>, step: V.Stride = 1,
                                        onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {
        let stepped = Binding<V>(get: { value.wrappedValue }, set: { v in
            let s = V(step)
            value.wrappedValue = s > 0 ? min(range.upperBound, range.lowerBound + ((v - range.lowerBound) / s).rounded() * s) : v
        })
        self.init(_value: stepped, in: range, onEditingChanged: onEditingChanged)
    }
}

extension Slider where ValueLabel == EmptyView {
    public init<V: BinaryFloatingPoint>(value: Binding<V>, in range: ClosedRange<V> = 0...1,
                                        onEditingChanged: @escaping (Bool) -> Void = { _ in },
                                        @ViewBuilder label: () -> Label) where V.Stride: BinaryFloatingPoint {
        self.init(_value: value, in: range, onEditingChanged: onEditingChanged)
    }
}

/// Buttons to count a number up and down, beside a label.
public struct Stepper<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let title: String
    var label: Label? = nil
    let up: () -> Void
    let down: () -> Void
    func _resolve(_ cx: ResolveContext) -> RNode {
        let control = RNode(.stepper(title, up, down))
        if cx.environment[_LabelsHiddenKey.self] { return control }
        let labelNode = label.map { cx.child("label").resolve($0) } ?? cx.child("label").resolve(Text(title))
        control.path = cx.path + "/control"
        return RNode(.stack(.horizontal, 6, alignment: 0), children: [labelNode, control])
    }
}

extension Stepper {
    public init<V: Strideable>(value: Binding<V>, in range: ClosedRange<V>, step: V.Stride = 1,
                               @ViewBuilder label: () -> Label) {
        title = ""
        self.label = label()
        up = { if value.wrappedValue.advanced(by: step) <= range.upperBound { value.wrappedValue = value.wrappedValue.advanced(by: step) } }
        down = { if value.wrappedValue.advanced(by: -step) >= range.lowerBound { value.wrappedValue = value.wrappedValue.advanced(by: -step) } }
    }
    public init<V: Strideable>(value: Binding<V>, in range: ClosedRange<V>, step: V.Stride = 1,
                               onEditingChanged: @escaping (Bool) -> Void = { _ in }, @ViewBuilder label: () -> Label) {
        self.init(value: value, in: range, step: step, label: label)
    }
    public init(onIncrement: (() -> Void)?, onDecrement: (() -> Void)?,
                onEditingChanged: @escaping (Bool) -> Void = { _ in }, @ViewBuilder label: () -> Label) {
        title = ""
        self.label = label()
        up = onIncrement ?? {}
        down = onDecrement ?? {}
    }
    public init(@ViewBuilder label: () -> Label, onIncrement: (() -> Void)?, onDecrement: (() -> Void)?) {
        title = ""
        self.label = label()
        up = onIncrement ?? {}
        down = onDecrement ?? {}
    }
}

extension Stepper where Label == Text {
    public init(_ title: String, onIncrement: (() -> Void)?, onDecrement: (() -> Void)?) {
        self.title = title
        up = onIncrement ?? {}
        down = onDecrement ?? {}
    }
    public init<V: Strideable>(_ title: String, value: Binding<V>, in range: ClosedRange<V>, step: V.Stride = 1) {
        self.title = title
        up = { if value.wrappedValue.advanced(by: step) <= range.upperBound { value.wrappedValue = value.wrappedValue.advanced(by: step) } }
        down = { if value.wrappedValue.advanced(by: -step) >= range.lowerBound { value.wrappedValue = value.wrappedValue.advanced(by: -step) } }
    }
    /// A stepper showing its value through a format, beside its title, as
    /// CodeEdit's settings use it (freemac 1.281)
    public init<F>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>,
                   step: F.FormatInput.Stride = 1, format: F, onEditingChanged: @escaping (Bool) -> Void = { _ in })
        where F: ParseableFormatStyle, F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(Text(titleKey).string + " " + format.format(value.wrappedValue), value: value, in: bounds, step: step)
    }
    public init<S, F>(_ title: S, value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>,
                      step: F.FormatInput.Stride = 1, format: F, onEditingChanged: @escaping (Bool) -> Void = { _ in })
        where S: StringProtocol, F: ParseableFormatStyle, F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(String(title) + " " + format.format(value.wrappedValue), value: value, in: bounds, step: step)
    }
    public init<V: Strideable>(_ title: String, value: Binding<V>, step: V.Stride = 1) {
        self.title = title
        up = { value.wrappedValue = value.wrappedValue.advanced(by: step) }
        down = { value.wrappedValue = value.wrappedValue.advanced(by: -step) }
    }
}

/// A pop-up menu choosing one of its tagged views.
public struct Picker<Label: View, SelectionValue: Hashable, Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let title: String
    let selection: Binding<SelectionValue>
    let content: Content

    func _resolve(_ cx: ResolveContext) -> RNode {
        // the choices are the content's views, each with its tag
        let tree = cx.child("choices").resolve(content)
        var titles: [String] = []
        var tags: [AnyHashable] = []
        var pictures: [NSImage?] = []
        func walk(_ n: RNode) {
            if let tag = n.tag ?? n.implicitTag.flatMap({ _unwrapped($0).base is SelectionValue || $0.base is SelectionValue ? $0 : nil }) {
                let text = n.firstText
                titles.append(text ?? "\(tag)")
                pictures.append(text == nil ? n.firstPicture : nil)
                tags.append(tag)
                return
            }
            for c in n.children { walk(c) }
        }
        walk(tree)
        // (an app built for a Mac tags each choice as itself and as an
        // optional, for a selection of either type; they match either way)
        let current = _unwrapped(AnyHashable(selection.wrappedValue))
        let selected = tags.firstIndex { _unwrapped($0) == current } ?? -1
        let sel = selection
        let node = RNode(.picker(title, titles, selected, { i in
            guard i >= 0 && i < tags.count else { return }
            if let v = tags[i].base as? SelectionValue { sel.wrappedValue = v }
            else if let v = Optional(tags[i].base) as Any as? SelectionValue { sel.wrappedValue = v }
        }, segmented: cx.environment[_PickerStyleKey.self] == "segmented"))
        node.itemPictures = pictures
        // an app that draws its own arrows hides the pop-up's (freemac 1.286)
        node.menuIndicator = cx.environment.menuIndicatorVisibility != .hidden
        node.borderless = ["plain", "borderless", "link"].contains(cx.environment[_ButtonStyleKey.self])
        if title.isEmpty || cx.environment[_LabelsHiddenKey.self] { return node }
        node.path = cx.path + "/control"
        return RNode(.stack(.horizontal, 6, alignment: 0), children: [cx.child("label").resolve(Text(title)), node])
    }
}

/// A tag or selection with any optional taken off, so that .some(x) and x match.
func _unwrapped(_ h: AnyHashable) -> AnyHashable {
    if let o = h.base as? _OptionalHashable, let w = o._wrappedHashable { return _unwrapped(w) }
    return h
}
protocol _OptionalHashable { var _wrappedHashable: AnyHashable? { get } }
extension Optional: _OptionalHashable where Wrapped: Hashable {
    var _wrappedHashable: AnyHashable? { map { AnyHashable($0) } }
}

extension Picker {
    public init(selection: Binding<SelectionValue>, label: Label, @ViewBuilder content: () -> Content) {
        self.title = titleOf(label)
        self.selection = selection
        self.content = content()
    }
    public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(selection: selection, label: label(), content: content)
    }
}

extension Picker where Label == Text {
    public init<S: StringProtocol>(_ title: S, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.title = String(title)
        self.selection = selection
        self.content = content()
    }
    public init(_ titleKey: LocalizedStringKey, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.title = titleKey.resolved(table: nil, bundle: Bundle.main)
        self.selection = selection
        self.content = content()
    }
}

/// A bar showing how far something has got, or that it is going on.
public struct ProgressView<Label: View, CurrentValueLabel: View>: View, _PrimitiveView {
    public typealias Body = Never
    let value: Double?
    var _label: AnyView? = nil
    var _currentValueLabel: AnyView? = nil
    init(_value value: Double?) { self.value = value }
    init(_value value: Double?, label: Label?, current: CurrentValueLabel? = nil) {
        self.value = value
        _label = label.map { AnyView($0) }
        _currentValueLabel = current.map { AnyView($0) }
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        // a style of the app's own draws it from its configuration (freemac 1.304)
        if let custom = cx.environment[_CustomProgressViewStyleKey.self] {
            let config = ProgressViewStyleConfiguration(fractionCompleted: value,
                                                        label: _label.map { .init(view: $0) },
                                                        currentValueLabel: _currentValueLabel.map { .init(view: $0) })
            return cx.child("style").resolve(custom(config))
        }
        let n = RNode(.progress(value))
        if cx.environment[_ProgressViewStyleKey.self] == "circular" { n.controlSize = .small }
        return n
    }
    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0, @ViewBuilder label: () -> Label,
                                        @ViewBuilder currentValueLabel: () -> CurrentValueLabel) {
        self.init(_value: value.map { Double($0) / Double(total) }, label: label(), current: currentValueLabel())
    }
    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) where Label == EmptyView, CurrentValueLabel == EmptyView {
        self.init(_value: value.map { Double($0) / Double(total) })
    }
    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0, @ViewBuilder label: () -> Label) where CurrentValueLabel == EmptyView {
        self.init(_value: value.map { Double($0) / Double(total) }, label: label())
    }
    public init<S: StringProtocol, V: BinaryFloatingPoint>(_ title: S, value: V?, total: V = 1.0)
        where Label == Text, CurrentValueLabel == EmptyView {
        self.init(_value: value.map { Double($0) / Double(total) }, label: Text(title))
    }
    public init<V: BinaryFloatingPoint>(_ titleKey: LocalizedStringKey, value: V?, total: V = 1.0)
        where Label == Text, CurrentValueLabel == EmptyView {
        self.init(_value: value.map { Double($0) / Double(total) }, label: Text(titleKey))
    }
}

extension ProgressView where CurrentValueLabel == EmptyView {
    public init() where Label == EmptyView { self.init(_value: nil) }
    public init(@ViewBuilder label: () -> Label) { self.init(_value: nil, label: label()) }
    public init(_ titleKey: LocalizedStringKey) where Label == Text { self.init(_value: nil, label: Text(titleKey)) }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S) where Label == Text { self.init(_value: nil, label: Text(title)) }
}

/// Room that grows along its stack.
@frozen public struct Spacer: View, _PrimitiveView {
    public typealias Body = Never
    public var minLength: CGFloat?
    @inlinable public init(minLength: CGFloat? = nil) { self.minLength = minLength }
    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.spacer(minLength)) }
}

/// A line between views.
public struct Divider: View, _PrimitiveView {
    public typealias Body = Never
    public init() {}
    func _resolve(_ cx: ResolveContext) -> RNode { RNode(.divider) }
}

// ---- stacks and containers ---------------------------------------------------------------

@frozen public enum Axis: Int8, Hashable, Sendable, CaseIterable {
    case horizontal, vertical
    @frozen public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }
        public static let horizontal = Set(rawValue: 1)
        public static let vertical = Set(rawValue: 2)
    }
}

/// Views that can be scrolled with the wheel or a touchpad: up and down
/// (freemac 1.413), and sideways (freemac 1.414).
public struct ScrollView<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let content: Content
    let axes: Axis.Set
    public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.axes = axes
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = RNode(.scroll, children: [cx.resolve(content, at: 0)])
        n.scrollsAcross = axes.contains(.horizontal)
        n.scrollsDown = axes.contains(.vertical) || !n.scrollsAcross
        return n
    }
}

/// Rows, one under the other, leading-aligned.
public struct List<SelectionValue: Hashable, Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let content: Content
    var isSelected: ((AnyHashable) -> Bool)? = nil
    var select: ((AnyHashable) -> Void)? = nil
    func _resolve(_ cx: ResolveContext) -> RNode {
        // a list fills the room it's given and scrolls, as on a Mac
        var tree = _rowBackgrounds(cx.resolve(content, at: 0))
        if let isSelected, let select { tree = _selectable(tree, cx, isSelected, select) }
        return RNode(.scroll, children: [RNode(.stack(.vertical, 4, alignment: -1), children: [tree])])
    }

    /// Each row given a background with .listRowBackground has it drawn
    /// behind the whole row, across the list (freemac 1.398): SwiftBar
    /// marks the chosen plugin this way, its name in white on the accent.
    private func _rowBackgrounds(_ n: RNode) -> RNode {
        n.children = n.children.map(_rowBackgrounds)
        guard let background = n.rowBackground else { return n }
        n.rowBackground = nil
        let row = RNode(.frame(width: nil, height: nil, minWidth: nil, maxWidth: .infinity,
                               minHeight: nil, maxHeight: nil, alignment: .leading), children: [n])
        let wrapped = RNode(.layered(primary: 1, alignment: .center), children: [background, row])
        wrapped.tag = n.tag
        wrapped.implicitTag = n.implicitTag
        return wrapped
    }

    /// Each row with a tag of the selection's type, or a ForEach's row with
    /// an identifier of it, is a row to choose: a click on it chooses it, and
    /// the chosen row is shaded across the list (freemac 1.286), as Ice's
    /// settings sidebar picks its panes.
    private func _selectable(_ tree: RNode, _ cx: ResolveContext, _ isSelected: @escaping (AnyHashable) -> Bool,
                             _ select: @escaping (AnyHashable) -> Void) -> RNode {
        var count = 0
        var deleteChosen: (() -> Void)? = nil
        func mark(_ n: RNode, _ deleting: (() -> Void)? = nil) -> RNode {
            let deleting = n.deleteRow ?? deleting
            if let tag = n.tag ?? n.implicitTag.flatMap({ _unwrapped($0).base is SelectionValue || $0.base is SelectionValue ? $0 : nil }) {
                count += 1
                let path = cx.path + "/row\(count)"
                let on = isSelected(tag)
                if on, let deleting, deleteChosen == nil { deleteChosen = deleting }
                let shade = RNode(.color(on ? Color(nsColor: NSColor.labelColor.withAlphaComponent(0.1)) : .clear))
                shade.path = path + "/shade"
                let row = RNode(.frame(width: nil, height: nil, minWidth: nil, maxWidth: .infinity,
                                       minHeight: nil, maxHeight: nil, alignment: .leading), children: [n])
                let area = RNode(.clickArea(n.allText, { select(tag) }))
                area.path = path + "/click"
                area.enabled = cx.environment.isEnabled
                return RNode(.layered(primary: 1, alignment: .center), children: [shade, row, area])
            }
            n.children = n.children.map { mark($0, deleting) }
            return n
        }
        let marked = mark(tree)
        // the Delete key deletes the chosen row, as on a Mac, unless text
        // is being typed (1.435)
        if let deleteChosen, cx.environment.isEnabled {
            let host = cx.host
            host.keyHandlers.append(_KeyHandler(phases: [.down, .repeat], accepts: { press in
                guard press.modifiers.isEmpty || press.modifiers == [.command] else { return false }
                let c = press.key.character
                guard c == "\u{8}" || c == "\u{7F}" || c == "\u{F728}" else { return false }
                let responder = host.container?.window?.firstResponder
                return !(responder is NSText) && !(responder is NSTextField)
            }, action: { _ in deleteChosen(); return .handled }))
            host.listenToKeys()
        }
        return marked
    }
}

extension List where SelectionValue == Never {
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public init<Data: RandomAccessCollection, RowContent: View>(_ data: Data, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
        where Content == ForEach<Data, Data.Element.ID, RowContent>, Data.Element: Identifiable {
        self.content = ForEach(data, content: rowContent)
    }
    public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(_ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
        where Content == ForEach<Data, ID, RowContent> {
        self.content = ForEach(data, id: id, content: rowContent)
    }
}

/// Controls for settings, one under the other.
public struct Form<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    func _resolve(_ cx: ResolveContext) -> RNode {
        if let custom = cx.environment[_CustomFormStyleKey.self] {
            return cx.child("style").resolve(custom(FormStyleConfiguration(content: .init(AnyView(content)))))
        }
        return _formNode(content, cx)
    }
}

/// A form as Ferry lays it out: its controls one under the other.
func _formNode(_ content: any View, _ cx: ResolveContext) -> RNode {
    let form = RNode(.padding(NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)), children: [
        RNode(.stack(.vertical, 12, alignment: -1), children: [cx.resolve(content, at: 0)]),
    ])
    // a grouped form scrolls in the room it has, asking for all of its
    // height; its window is no taller than the screen
    guard cx.environment[_GroupedFormKey.self] else { return form }
    let scroll = RNode(.scroll, children: [form])
    scroll.keepsHeight = true
    return scroll
}

/// Views under a header, and over a footer, in a list or a form. As on a
/// Mac its parts need not be views; it is a view when they are.
public struct Section<Parent, Content, Footer> {
    // Stored in the order, and with the sizes, of the section an app's
    // inlined inits put together field by field and check by size: a
    // header, the content, a footer and, from macOS 14, the binding that
    // says whether it is expanded (UTM's new-machine wizard, freemac 1.309).
    // An empty header or footer is an EmptyView, as in those inits.
    let _header: Parent
    let content: Content
    let _footer: Footer
    let isExpanded: Binding<Bool>?
    init(_header header: Parent, content: Content, footer: Footer, isExpanded: Binding<Bool>? = nil) {
        self._header = header
        self.content = content
        self._footer = footer
        self.isExpanded = isExpanded
    }
    var header: Parent? { _header is EmptyView ? nil : _header }
    var footer: Footer? { _footer is EmptyView ? nil : _footer }
}

extension Section: View where Parent: View, Content: View, Footer: View {
    public typealias Body = Never
}

extension Section: _PrimitiveView where Parent: View, Content: View, Footer: View {
    func _resolve(_ cx: ResolveContext) -> RNode {
        var title: String? = nil
        var font: Font? = nil
        if let header {
            let h = cx.child("header").resolve(header)
            title = h.allText
            if title?.isEmpty == true { title = nil }
            // a header in a font of its own keeps it, as Ice's big "Ice"
            // over its settings' sidebar (freemac 1.286)
            func fontIn(_ n: RNode) -> Font? { n.font ?? n.children.lazy.compactMap(fontIn).first }
            font = fontIn(h)
        }
        var children = [cx.resolve(content, at: 0)]
        if let footer, !(footer is EmptyView) { children.append(cx.child("footer").resolve(footer)) }
        let n = RNode(.section(title), children: children)
        n.font = font
        return n
    }
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(_header: Text(titleKey), content: content(), footer: EmptyView())
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.init(_header: Text(title), content: content(), footer: EmptyView())
    }
}

extension Section where Parent: View, Content: View, Footer == EmptyView {
    public init(header: Parent, @ViewBuilder content: () -> Content) {
        self.init(_header: header, content: content(), footer: EmptyView())
    }
    public init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
        self.init(_header: header(), content: content(), footer: EmptyView())
    }
}

extension Section where Parent: View, Content: View, Footer: View {
    public init(header: Parent, footer: Footer, @ViewBuilder content: () -> Content) {
        self.init(_header: header, content: content(), footer: footer)
    }
    public init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent, @ViewBuilder footer: () -> Footer) {
        self.init(_header: header(), content: content(), footer: footer())
    }
}

extension Section where Parent == EmptyView, Content: View, Footer == EmptyView {
    public init(@ViewBuilder content: () -> Content) {
        self.init(_header: EmptyView(), content: content(), footer: EmptyView())
    }
}

extension Section where Parent == EmptyView, Content: View, Footer: View {
    public init(footer: Footer, @ViewBuilder content: () -> Content) {
        self.init(_header: EmptyView(), content: content(), footer: footer)
    }
    public init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(_header: EmptyView(), content: content(), footer: footer())
    }
}

// ---- the views kept from Apple's API that Ferry shows plainly ------------------------------

/// Navigation: Ferry shows the content, without a sidebar or a stack.
public struct NavigationView<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    func _resolve(_ cx: ResolveContext) -> RNode {
        RNode(.stack(.horizontal, 0, alignment: -1), children: [cx.resolve(content, at: 0)])
    }
}

