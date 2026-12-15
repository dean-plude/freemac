// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of what views inherit (freemac 1.280), under the names a Mac's
// SwiftUI gives them: an app built for a Mac writes most of these itself,
// inlined, as environment(\.name, value), so each needs its getter and
// setter here. Written from Apple's public SwiftUI documentation and
// OpenSwiftUI (MIT); Ferry's own work underneath.

import AppKit

/// Whether the window a view is in is the key window, the main one, or neither.
public enum ControlActiveState: Equatable, CaseIterable, Sendable { case key, active, inactive }

/// How a list row is tinted.
public struct ListItemTint: Sendable {
    let color: Color?
    public static func fixed(_ tint: Color) -> ListItemTint { ListItemTint(color: tint) }
    public static func preferred(_ tint: Color) -> ListItemTint { ListItemTint(color: tint) }
    public static let monochrome = ListItemTint(color: nil)
}
public struct ListItemTintTraitKey: _ViewTraitKey { public static var defaultValue: ListItemTint? { nil } }

/// The variant of a symbol a view shows: Ferry shows the plain one.
public struct SymbolVariants: Hashable, Sendable {
    let flags: UInt8
    public static let none = SymbolVariants(flags: 0)
    public static let circle = SymbolVariants(flags: 1)
    public static let square = SymbolVariants(flags: 2)
    public static let rectangle = SymbolVariants(flags: 4)
    public static let fill = SymbolVariants(flags: 8)
    public static let slash = SymbolVariants(flags: 16)
    public var circle: SymbolVariants { SymbolVariants(flags: flags | 1) }
    public var square: SymbolVariants { SymbolVariants(flags: flags | 2) }
    public var fill: SymbolVariants { SymbolVariants(flags: flags | 8) }
    public var slash: SymbolVariants { SymbolVariants(flags: flags | 16) }
    public func contains(_ other: SymbolVariants) -> Bool { flags & other.flags == other.flags }
}

/// How a symbol's layers are coloured; Ferry's symbols are one colour.
public struct SymbolRenderingMode: Sendable, Equatable {
    let kind: Int
    public static let monochrome = SymbolRenderingMode(kind: 0)
    public static let multicolor = SymbolRenderingMode(kind: 1)
    public static let hierarchical = SymbolRenderingMode(kind: 2)
    public static let palette = SymbolRenderingMode(kind: 3)
}

/// Opens a URL, as the system would; set by the app or the system's own.
public struct OpenURLAction {
    public struct Result: Sendable {
        let handled: Bool
        public static let handled = Result(handled: true)
        public static let discarded = Result(handled: true)
        public static let systemAction = Result(handled: false)
        public static func systemAction(_ url: URL) -> Result { Result(handled: false) }
    }
    let handler: (URL) -> Result
    public init(handler: @escaping (URL) -> Result) { self.handler = handler }
    public func callAsFunction(_ url: URL) {
        if !handler(url).handled { NSWorkspace.shared.open(url) }
    }
    public func callAsFunction(_ url: URL, completion: @escaping (Bool) -> Void) {
        callAsFunction(url)
        completion(true)
    }
}

/// Opens one of the app's windows, by the id its scene was given.
public struct OpenWindowAction {
    let open: (String?, AnyHashable?) -> Void
    public func callAsFunction(id: String) { open(id, nil) }
    public func callAsFunction<D: Decodable & Encodable & Hashable>(value: D) { open(nil, AnyHashable(value)) }
    public func callAsFunction<D: Decodable & Encodable & Hashable>(id: String, value: D) { open(id, AnyHashable(value)) }
}

/// Opens the app's own windows by id; App.swift sets it once the scenes are known.
nonisolated(unsafe) var _openWindowHandler: (String?, AnyHashable?) -> Void = { id, _ in
    fputs("ferry: openWindow(id: \(id ?? "?")): no window with that id\n", stderr)
}

/// Whether a view was shown as a sheet or pushed, and a way to take it back.
public struct PresentationMode {
    let close: () -> Void
    public var isPresented: Bool { true }
    public mutating func dismiss() { close() }
}

extension Text {
    // (Ferry's Text.TruncationMode is declared with Text.)
}

private struct ForegroundColorKey: EnvironmentKey { static let defaultValue: Color? = nil }
private struct AccentColorKey: EnvironmentKey { static let defaultValue: Color? = nil }
private struct LineLimitKey: EnvironmentKey { static let defaultValue: Int? = nil }
private struct MultilineTextAlignmentKey: EnvironmentKey { static let defaultValue = TextAlignment.leading }
private struct TruncationModeKey: EnvironmentKey { static let defaultValue = Text.TruncationMode.tail }
private struct MinimumScaleFactorKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
private struct ImageScaleKey: EnvironmentKey { static let defaultValue = Image.Scale.medium }
private struct ControlActiveStateKey: EnvironmentKey { static let defaultValue = ControlActiveState.key }
private struct MenuIndicatorVisibilityKey: EnvironmentKey { static let defaultValue = Visibility.automatic }
private struct DefaultMinListRowHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 24 }
private struct SymbolVariantsKey: EnvironmentKey { static let defaultValue = SymbolVariants.none }
private struct OpenURLKey: EnvironmentKey {
    static var defaultValue: OpenURLAction { OpenURLAction { _ in .systemAction } }
}

extension EnvironmentValues {
    /// The colour text and shapes are drawn in (what foregroundColor sets).
    public var foregroundColor: Color? {
        get { foreground }
        set { foreground = newValue }
    }
    public var accentColor: Color? {
        get { self[AccentColorKey.self] }
        set { self[AccentColorKey.self] = newValue }
    }
    public var lineLimit: Int? {
        get { self[LineLimitKey.self] }
        set { self[LineLimitKey.self] = newValue }
    }
    public var multilineTextAlignment: TextAlignment {
        get { self[MultilineTextAlignmentKey.self] }
        set { self[MultilineTextAlignmentKey.self] = newValue }
    }
    public var truncationMode: Text.TruncationMode {
        get { self[TruncationModeKey.self] }
        set { self[TruncationModeKey.self] = newValue }
    }
    public var minimumScaleFactor: CGFloat {
        get { self[MinimumScaleFactorKey.self] }
        set { self[MinimumScaleFactorKey.self] = newValue }
    }
    public var imageScale: Image.Scale {
        get { self[ImageScaleKey.self] }
        set { self[ImageScaleKey.self] = newValue }
    }
    public var controlActiveState: ControlActiveState {
        get { self[ControlActiveStateKey.self] }
        set { self[ControlActiveStateKey.self] = newValue }
    }
    public var menuIndicatorVisibility: Visibility {
        get { self[MenuIndicatorVisibilityKey.self] }
        set { self[MenuIndicatorVisibilityKey.self] = newValue }
    }
    public var defaultMinListRowHeight: CGFloat {
        get { self[DefaultMinListRowHeightKey.self] }
        set { self[DefaultMinListRowHeightKey.self] = newValue }
    }
    public var symbolVariants: SymbolVariants {
        get { self[SymbolVariantsKey.self] }
        set { self[SymbolVariantsKey.self] = newValue }
    }
    public var openURL: OpenURLAction {
        get { self[OpenURLKey.self] }
        set { self[OpenURLKey.self] = newValue }
    }
    public var openWindow: OpenWindowAction { OpenWindowAction(open: { _openWindowHandler($0, $1) }) }
    public var presentationMode: Binding<PresentationMode> {
        let close = dismiss.close
        return .constant(PresentationMode(close: close))
    }
}

extension EnvironmentKey {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { false }
}

extension EnvironmentKey where Value: Equatable {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

// ---- the View methods a Mac inlines into environment(\.name, value)

extension View {
    @inlinable public func foregroundColor(_ color: Color?) -> some View { environment(\.foregroundColor, color) }
    @inlinable public func accentColor(_ accentColor: Color?) -> some View { environment(\.accentColor, accentColor) }
    @inlinable public func lineLimit(_ number: Int?) -> some View { environment(\.lineLimit, number) }
    public func lineLimit(_ limits: ClosedRange<Int>) -> some View { environment(\.lineLimit, limits.upperBound) }
    @inlinable public func multilineTextAlignment(_ alignment: TextAlignment) -> some View {
        environment(\.multilineTextAlignment, alignment)
    }
    @inlinable public func truncationMode(_ mode: Text.TruncationMode) -> some View { environment(\.truncationMode, mode) }
    @inlinable public func minimumScaleFactor(_ factor: CGFloat) -> some View { environment(\.minimumScaleFactor, factor) }
    @inlinable public func imageScale(_ scale: Image.Scale) -> some View { environment(\.imageScale, scale) }
    public func menuIndicator(_ visibility: Visibility) -> some View { environment(\.menuIndicatorVisibility, visibility) }
    public func symbolVariant(_ variant: SymbolVariants) -> some View { environment(\.symbolVariants, variant) }
    public func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> some View { self }
    public func fontWeight(_ weight: Font.Weight?) -> some View {
        transformEnvironment(\.font) { f in if let weight { f = (f ?? .body).weight(weight) } }
    }
    public func listItemTint(_ tint: ListItemTint?) -> some View { _trait(ListItemTintTraitKey.self, tint) }
    public func listItemTint(_ tint: Color?) -> some View { _trait(ListItemTintTraitKey.self, tint.map { .fixed($0) }) }
    public func listRowInsets(_ insets: EdgeInsets?) -> some View { _trait(ListRowInsetsTraitKey.self, insets) }
    public func listRowBackground<V: View>(_ view: V?) -> some View {
        _trait(ListRowBackgroundTraitKey.self, view.map { AnyView($0) })
    }
    public func listRowSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View { self }
    public func scrollContentBackground(_ visibility: Visibility) -> some View { self }
    public func scrollDisabled(_ disabled: Bool) -> some View { _environment { $0[_ScrollEnabledKey.self] = !disabled } }
    public func disableAutocorrection(_ disable: Bool?) -> some View { _environment { $0.disableAutocorrection = disable } }
    public func navigationBarBackButtonHidden(_ hidesBackButton: Bool = true) -> some View { self }
    public func navigationSplitViewColumnWidth(_ width: CGFloat) -> some View { self }
    public func navigationSplitViewColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View { self }
    /// A line through, or under, the texts inside (freemac 1.418).
    public func strikethrough(_ isActive: Bool = true, pattern: Text.LineStyle.Pattern = .solid, color: Color? = nil) -> some View {
        _textLook(.anyTextModifier(_TextLookModifier(.strikethrough(isActive, color))))
    }
    public func underline(_ isActive: Bool = true, pattern: Text.LineStyle.Pattern = .solid, color: Color? = nil) -> some View {
        _textLook(.anyTextModifier(_TextLookModifier(.underline(isActive, color))))
    }
    /// The letters of the texts inside spaced apart, and raised (1.418).
    public func kerning(_ kerning: CGFloat) -> some View { _textLook(.kerning(kerning)) }
    public func baselineOffset(_ baselineOffset: CGFloat) -> some View { _textLook(.baseline(baselineOffset)) }
    /// Adds a change to how the texts inside look; nil adds none.
    func _textLook(_ m: Text.Modifier?) -> _Modified<Self> {
        _environment { if let m { $0[_TextLookKey.self].append(m) } }
    }
}

extension Text {
    /// How a line through or under text is drawn.
    public struct LineStyle: Hashable, Sendable {
        public struct Pattern: Hashable, Sendable {
            let id: Int
            public static let solid = Pattern(id: 0)
            public static let dot = Pattern(id: 1)
            public static let dash = Pattern(id: 2)
            public static let dashDot = Pattern(id: 3)
            public static let dashDotDot = Pattern(id: 4)
        }
        let pattern: Pattern
        let color: Color?
        public init(pattern: Pattern = .solid, color: Color? = nil) { self.pattern = pattern; self.color = color }
        public static let single = LineStyle()
    }
}
