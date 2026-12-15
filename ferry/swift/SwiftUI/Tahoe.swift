// SPDX-License-Identifier: GPL-3.0-or-later
//
// What SwiftUI apps built for macOS 15 and 26 use of its newer parts
// (freemac 1.288, CotEditor): the small values its modifiers take (button
// shapes and sizes, glass, scroll edges, badges, menu order), the
// environment's newer values, Text's speech and scale, and the modifiers
// Ferry takes without drawing anything of its own yet. Written for Ferry
// from Apple's public documentation of these names.
import AppKit
import Foundation
import UniformTypeIdentifiers
import Symbols

// ---- small values ----------------------------------------------------------------

extension ButtonRole {
    /// A button that closes what it is in, as a sheet's Close.
    public static var close: ButtonRole { ButtonRole(name: "close") }
    /// A button that confirms what it is in, as a sheet's Done.
    public static var confirm: ButtonRole { ButtonRole(name: "confirm") }
}

/// The shape a bordered button is drawn in.
public struct ButtonBorderShape: Equatable, Sendable {
    let _kind: Int
    public static var automatic: ButtonBorderShape { ButtonBorderShape(_kind: 0) }
    public static var capsule: ButtonBorderShape { ButtonBorderShape(_kind: 1) }
    public static var roundedRectangle: ButtonBorderShape { ButtonBorderShape(_kind: 2) }
    public static var circle: ButtonBorderShape { ButtonBorderShape(_kind: 3) }
    public static func roundedRectangle(radius: CGFloat) -> ButtonBorderShape { ButtonBorderShape(_kind: 2) }
}

/// How a view's content changes from one value to the next.
public struct ContentTransition: Equatable, Sendable {
    let _kind: Int
    public static var identity: ContentTransition { ContentTransition(_kind: 0) }
    public static var opacity: ContentTransition { ContentTransition(_kind: 1) }
    public static var interpolate: ContentTransition { ContentTransition(_kind: 2) }
    public static func numericText(countsDown: Bool = false) -> ContentTransition { ContentTransition(_kind: 3) }
    public static func numericText(value: Double) -> ContentTransition { ContentTransition(_kind: 3) }
    public static var symbolEffect: ContentTransition { ContentTransition(_kind: 4) }
}

/// Whether the person asked for more contrast between colours.
public enum ColorSchemeContrast: CaseIterable, Sendable {
    case standard
    case increased
}

/// How strongly a badge is drawn.
public struct BadgeProminence: Hashable, Sendable {
    let _kind: Int
    public static var decreased: BadgeProminence { BadgeProminence(_kind: 0) }
    public static var standard: BadgeProminence { BadgeProminence(_kind: 1) }
    public static var increased: BadgeProminence { BadgeProminence(_kind: 2) }
}

/// The order a menu's items are shown in.
public struct MenuOrder: Equatable, Hashable, Sendable {
    let _kind: Int
    public static var automatic: MenuOrder { MenuOrder(_kind: 0) }
    public static var priority: MenuOrder { MenuOrder(_kind: 1) }
    public static var fixed: MenuOrder { MenuOrder(_kind: 2) }
}

/// How wide a button is: as its label, or as the room it is given.
public struct ButtonSizing: Hashable, Sendable {
    let _kind: Int
    public static var automatic: ButtonSizing { ButtonSizing(_kind: 0) }
    public static var flexible: ButtonSizing { ButtonSizing(_kind: 1) }
    public static var fitted: ButtonSizing { ButtonSizing(_kind: 2) }
}

/// The glass of macOS 26's controls. Ferry draws a view behind glass as it
/// is, with nothing over it.
public struct Glass: Equatable, Sendable {
    let _kind: Int
    var _tint: Color? = nil
    var _interactive = false
    public static var regular: Glass { Glass(_kind: 0) }
    public static var clear: Glass { Glass(_kind: 1) }
    public static var identity: Glass { Glass(_kind: 2) }
    public func tint(_ color: Color?) -> Glass { var g = self; g._tint = color; return g }
    public func interactive(_ isEnabled: Bool = true) -> Glass { var g = self; g._interactive = isEnabled; return g }
}

/// The shape glass takes when none is given: a capsule.
public struct DefaultGlassEffectShape: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path { Capsule().path(in: rect) }
}

/// How a scroll view's content fades at its edges.
public struct ScrollEdgeEffectStyle: Hashable, Sendable {
    let _kind: Int
    public static var automatic: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(_kind: 0) }
    public static var hard: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(_kind: 1) }
    public static var soft: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(_kind: 2) }
}

/// Whether a scroll view bounces at its ends always, or only when its
/// content is bigger than it.
public struct ScrollBounceBehavior: Sendable {
    let _kind: Int
    public static var automatic: ScrollBounceBehavior { ScrollBounceBehavior(_kind: 0) }
    public static var always: ScrollBounceBehavior { ScrollBounceBehavior(_kind: 1) }
    public static var basedOnSize: ScrollBounceBehavior { ScrollBounceBehavior(_kind: 2) }
}

/// Whether a symbol's colours are flat or a gradient.
public struct SymbolColorRenderingMode: Equatable, Sendable {
    let _kind: Int
    public static var flat: SymbolColorRenderingMode { SymbolColorRenderingMode(_kind: 0) }
    public static var gradient: SymbolColorRenderingMode { SymbolColorRenderingMode(_kind: 1) }
}

/// How several dragged items are shown under the pointer.
public struct DragDropPreviewsFormation: Sendable {
    let _kind: Int
    public static var automatic: DragDropPreviewsFormation { DragDropPreviewsFormation(_kind: 0) }
    public static var list: DragDropPreviewsFormation { DragDropPreviewsFormation(_kind: 1) }
    public static var stack: DragDropPreviewsFormation { DragDropPreviewsFormation(_kind: 2) }
    public static var pile: DragDropPreviewsFormation { DragDropPreviewsFormation(_kind: 3) }
}

/// Whether a list or table shades every other row.
public struct AlternatingRowBackgroundBehavior: Hashable, Sendable {
    let _kind: Int
    public static var automatic: AlternatingRowBackgroundBehavior { AlternatingRowBackgroundBehavior(_kind: 0) }
    public static var enabled: AlternatingRowBackgroundBehavior { AlternatingRowBackgroundBehavior(_kind: 1) }
    public static var disabled: AlternatingRowBackgroundBehavior { AlternatingRowBackgroundBehavior(_kind: 2) }
}

/// Where a table column's values sit in it.
public struct TableColumnAlignment: Hashable, Sendable {
    let _kind: Int
    public static var automatic: TableColumnAlignment { TableColumnAlignment(_kind: 0) }
    public static var leading: TableColumnAlignment { TableColumnAlignment(_kind: 1) }
    public static var center: TableColumnAlignment { TableColumnAlignment(_kind: 2) }
    public static var trailing: TableColumnAlignment { TableColumnAlignment(_kind: 3) }
    public static var numeric: TableColumnAlignment { TableColumnAlignment(_kind: 3) }
}

/// Puts focus back where a focus scope would first put it.
public struct ResetFocusAction {
    public func callAsFunction(in namespace: Namespace.ID) {}
}

/// What kind of text a view holds, for a screen reader.
public struct AccessibilityTextContentType: Sendable {
    let _kind: Int
    public static var plain: AccessibilityTextContentType { .init(_kind: 0) }
    public static var console: AccessibilityTextContentType { .init(_kind: 1) }
    public static var fileSystem: AccessibilityTextContentType { .init(_kind: 2) }
    public static var messaging: AccessibilityTextContentType { .init(_kind: 3) }
    public static var narrative: AccessibilityTextContentType { .init(_kind: 4) }
    public static var sourceCode: AccessibilityTextContentType { .init(_kind: 5) }
    public static var spreadsheet: AccessibilityTextContentType { .init(_kind: 6) }
    public static var wordProcessing: AccessibilityTextContentType { .init(_kind: 7) }
}

/// The level of a heading, for a screen reader.
@frozen public enum AccessibilityHeadingLevel: UInt {
    case unspecified, h1, h2, h3, h4, h5, h6
}

/// Which side of a label and what it labels a view is.
@frozen public enum AccessibilityLabeledPairRole: Hashable, Sendable {
    case label
    case content
}

/// The assistive technologies a person may use.
public struct AccessibilityTechnologies: SetAlgebra, Sendable {
    var _bits: Int
    public init() { _bits = 0 }
    init(_bits: Int) { self._bits = _bits }
    public static var voiceOver: AccessibilityTechnologies { .init(_bits: 1) }
    public static var switchControl: AccessibilityTechnologies { .init(_bits: 2) }
    public func contains(_ member: AccessibilityTechnologies) -> Bool { _bits & member._bits == member._bits }
    public func union(_ other: AccessibilityTechnologies) -> AccessibilityTechnologies { .init(_bits: _bits | other._bits) }
    public func intersection(_ other: AccessibilityTechnologies) -> AccessibilityTechnologies { .init(_bits: _bits & other._bits) }
    public func symmetricDifference(_ other: AccessibilityTechnologies) -> AccessibilityTechnologies { .init(_bits: _bits ^ other._bits) }
    @discardableResult
    public mutating func insert(_ newMember: AccessibilityTechnologies) -> (inserted: Bool, memberAfterInsert: AccessibilityTechnologies) {
        let had = contains(newMember)
        _bits |= newMember._bits
        return (!had, newMember)
    }
    @discardableResult
    public mutating func remove(_ member: AccessibilityTechnologies) -> AccessibilityTechnologies? {
        let had = contains(member)
        _bits &= ~member._bits
        return had ? member : nil
    }
    @discardableResult
    public mutating func update(with newMember: AccessibilityTechnologies) -> AccessibilityTechnologies? {
        let had = contains(newMember)
        _bits |= newMember._bits
        return had ? newMember : nil
    }
    public mutating func formUnion(_ other: AccessibilityTechnologies) { _bits |= other._bits }
    public mutating func formIntersection(_ other: AccessibilityTechnologies) { _bits &= other._bits }
    public mutating func formSymmetricDifference(_ other: AccessibilityTechnologies) { _bits ^= other._bits }
}

/// A key a view's trait says whether it can be selected under.
public struct IsSelectionEnabledTraitKey: _ViewTraitKey {
    public static var defaultValue: Bool { true }
}

/// The window's background as a style (macOS 15).
public struct WindowBackgroundShapeStyle: ShapeStyle {
    public init() {}
}
extension WindowBackgroundShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { Color(nsColor: .windowBackgroundColor) }
}

/// The colour of a text field's placeholder as a style.
@frozen public struct PlaceholderTextShapeStyle: ShapeStyle {
    @inlinable public init() {}
}
extension PlaceholderTextShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { Color(nsColor: .placeholderTextColor) }
}

extension Text {
    /// How big a text is beside the text around it.
    public struct Scale: Hashable, Sendable {
        let _kind: Int
        public static var `default`: Scale { Scale(_kind: 0) }
        public static var secondary: Scale { Scale(_kind: 1) }
    }

    @_disfavoredOverload public init(_ resource: LocalizedStringResource) {
        self.init(storage: .anyTextStorage(AnyTextStorage(String(localized: resource))), modifiers: [])
    }
    /// Spaces the text's letters apart by the points given.
    public func kerning(_ kerning: CGFloat) -> Text { adding(.kerning(kerning)) }
    /// A smaller text for a secondary scale, as a Mac's is.
    public func textScale(_ scale: Scale, isEnabled: Bool = true) -> Text {
        guard isEnabled, scale == .secondary else { return self }
        return adding(.font(.callout))
    }
    public func accessibilityHeading(_ level: AccessibilityHeadingLevel) -> Text { self }
    public func accessibilityLabel<S: StringProtocol>(_ label: S) -> Text { self }
    public func accessibilityTextContentType(_ value: AccessibilityTextContentType) -> Text { self }
    public func speechSpellsOutCharacters(_ value: Bool = true) -> Text { self }
    public func speechAlwaysIncludesPunctuation(_ value: Bool = true) -> Text { self }
    public func speechAdjustedPitch(_ value: Double) -> Text { self }
    public func speechAnnouncementsQueued(_ value: Bool = true) -> Text { self }
}

// ---- a value printed with a printf format: SwiftUI's own protocol for it, as a
// Mac's SwiftUI has, which Foundation's numbers already meet

/// A number a localized string key can show with a printf specifier.
public protocol _FormatSpecifiable: Equatable {
    associatedtype _Arg: CVarArg
    var _arg: _Arg { get }
    var _specifier: String { get }
}
extension Int: _FormatSpecifiable {}
extension Int8: _FormatSpecifiable {}
extension Int16: _FormatSpecifiable {}
extension Int32: _FormatSpecifiable {}
extension Int64: _FormatSpecifiable {}
extension UInt: _FormatSpecifiable {}
extension UInt8: _FormatSpecifiable {}
extension UInt16: _FormatSpecifiable {}
extension UInt32: _FormatSpecifiable {}
extension UInt64: _FormatSpecifiable {}
extension Float: _FormatSpecifiable {}
extension Double: _FormatSpecifiable {}
extension CGFloat: _FormatSpecifiable {
    public var _arg: Double { Double(self) }
    public var _specifier: String { "%lf" }
}

extension LocalizedStringKey.StringInterpolation {
    public mutating func appendInterpolation(_ attributedString: AttributedString) {
        key += "%@"
        arguments.append(String(attributedString.characters) as NSString)
    }
    public mutating func appendInterpolation(_ resource: LocalizedStringResource) {
        key += "%@"
        arguments.append(String(localized: resource) as NSString)
    }
    public mutating func appendInterpolation<F: FormatStyle>(_ input: F.FormatInput, format: F)
        where F.FormatInput: Equatable, F.FormatOutput == String {
        key += "%@"
        arguments.append(format.format(input) as NSString)
    }
}

// ---- the environment's newer values ----------------------------------------------

private struct _ButtonBorderShapeKey: EnvironmentKey { static var defaultValue: ButtonBorderShape { .automatic } }
private struct _ContentTransitionKey: EnvironmentKey { static var defaultValue: ContentTransition { .identity } }
private struct _BadgeProminenceKey: EnvironmentKey { static var defaultValue: BadgeProminence { .standard } }
private struct _LineSpacingKey: EnvironmentKey { static var defaultValue: CGFloat { 0 } }
private struct _AppearsActiveKey: EnvironmentKey { static var defaultValue: Bool { true } }
private struct _TextContentTypeKey: EnvironmentKey { static var defaultValue: String? { nil } }
private struct _TintColorKey: EnvironmentKey { static var defaultValue: Color? { nil } }
private struct _SymbolRenderingModeKey: EnvironmentKey { static var defaultValue: SymbolRenderingMode? { nil } }
private struct _SymbolColorRenderingModeKey: EnvironmentKey { static var defaultValue: SymbolColorRenderingMode? { nil } }
struct _UndoManagerKey: EnvironmentKey { static var defaultValue: UndoManager? { nil } }

extension EnvironmentValues {
    public var _buttonBorderShape: ButtonBorderShape {
        get { self[_ButtonBorderShapeKey.self] }
        set { self[_ButtonBorderShapeKey.self] = newValue }
    }
    public var contentTransition: ContentTransition {
        get { self[_ContentTransitionKey.self] }
        set { self[_ContentTransitionKey.self] = newValue }
    }
    public var badgeProminence: BadgeProminence {
        get { self[_BadgeProminenceKey.self] }
        set { self[_BadgeProminenceKey.self] = newValue }
    }
    /// The space between a text's lines, which Ferry's texts leave as the
    /// font gives it.
    public var lineSpacing: CGFloat {
        get { self[_LineSpacingKey.self] }
        set { self[_LineSpacingKey.self] = newValue }
    }
    /// Whether the view's window is the active one; Ferry's are drawn as
    /// active.
    public var appearsActive: Bool {
        get { self[_AppearsActiveKey.self] }
        set { self[_AppearsActiveKey.self] = newValue }
    }
    public var textContentType: String? {
        get { self[_TextContentTypeKey.self] }
        set { self[_TextContentTypeKey.self] = newValue }
    }
    public var tintColor: Color? {
        get { self[_TintColorKey.self] }
        set { self[_TintColorKey.self] = newValue }
    }
    public var symbolRenderingMode: SymbolRenderingMode? {
        get { self[_SymbolRenderingModeKey.self] }
        set { self[_SymbolRenderingModeKey.self] = newValue }
    }
    /// (A Mac's SwiftUI declares this in another module than
    /// EnvironmentValues' own; aliases.txt gives it that name too.)
    public var symbolColorRenderingMode: SymbolColorRenderingMode? {
        get { self[_SymbolColorRenderingModeKey.self] }
        set { self[_SymbolColorRenderingModeKey.self] = newValue }
    }
    /// The undo manager of the view's window, from AppKit.
    public var undoManager: UndoManager? {
        self[_UndoManagerKey.self] ?? NSApp?.keyWindow?.undoManager
    }
    public var colorSchemeContrast: ColorSchemeContrast {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? .increased : .standard
    }
    public var accessibilityReduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    public var accessibilityDifferentiateWithoutColor: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
    }
    public var resetFocus: ResetFocusAction { ResetFocusAction() }
}

extension Binding {
    /// The same value, its changes made with the animation.
    public func animation(_ animation: Animation? = .default) -> Binding<Value> {
        let b = self
        return Binding(get: { b.wrappedValue }, set: { v in withAnimation(animation) { b.wrappedValue = v } })
    }
}

extension Transition {
    public func animation(_ animation: Animation?) -> some Transition { self }
}

// ---- where a scroll view is scrolled to --------------------------------------------

/// Where a scroll view is scrolled: to a view by its id, an edge or a
/// point. Ferry keeps it; its scroll views don't move to it yet.
public struct ScrollPosition: Equatable {
    var _id: AnyHashable?
    var _edge: Edge?
    var _point: CGPoint?
    public init(idType: (some Hashable & Sendable).Type = Never.self, edge: Edge) { _edge = edge }
    public init(idType: (some Hashable & Sendable).Type = Never.self) {}
    public init(edge: Edge) { _edge = edge }
    public init(point: CGPoint) { _point = point }
    public init(x: CGFloat = 0, y: CGFloat = 0) { _point = CGPoint(x: x, y: y) }
    public init(id: some Hashable & Sendable, anchor: UnitPoint? = nil) { _id = AnyHashable(id) }
    public mutating func scrollTo(id: some Hashable & Sendable, anchor: UnitPoint? = nil) {
        _id = AnyHashable(id); _edge = nil; _point = nil
    }
    public mutating func scrollTo(edge: Edge) { _edge = edge; _id = nil; _point = nil }
    public mutating func scrollTo(point: CGPoint) { _point = point; _id = nil; _edge = nil }
    public mutating func scrollTo(x: CGFloat) { _point = CGPoint(x: x, y: _point?.y ?? 0) }
    public mutating func scrollTo(y: CGFloat) { _point = CGPoint(x: _point?.x ?? 0, y: y) }
    public var isPositionedByUser: Bool { false }
    public var edge: Edge? { _edge }
    public var point: CGPoint? { _point }
    public var viewID: (any Hashable & Sendable)? {
        guard let id = _id else { return nil }
        return _SendableID(id)
    }
    public func viewID<T: Hashable>(type: T.Type) -> T? { _id?.base as? T }
}

/// A view's id, as a scroll position gives it back.
struct _SendableID: Hashable, @unchecked Sendable {
    let id: AnyHashable
    init(_ id: AnyHashable) { self.id = id }
}

// ---- accessibility focus ------------------------------------------------------------

/// Which view a screen reader's focus is on. Ferry has no screen reader
/// focus of its own; the value is kept as set.
@propertyWrapper public struct AccessibilityFocusState<Value: Hashable>: DynamicProperty {
    let _location: _AccessibilityFocusBox<Value>

    public init() where Value == Bool { _location = _AccessibilityFocusBox(false) }
    public init<T: Hashable>() where Value == T? { _location = _AccessibilityFocusBox(nil) }
    public init(for technologies: AccessibilityTechnologies) where Value == Bool { self.init() }
    public init<T: Hashable>(for technologies: AccessibilityTechnologies) where Value == T? { self.init() }

    public var wrappedValue: Value {
        get { _location.value }
        nonmutating set { _location.value = newValue }
    }
    public var projectedValue: Binding {
        Binding(binding: SwiftUI.Binding(get: { self._location.value }, set: { self._location.value = $0 }))
    }

    @frozen @propertyWrapper public struct Binding {
        @usableFromInline let binding: SwiftUI.Binding<Value>
        init(binding: SwiftUI.Binding<Value>) { self.binding = binding }
        public var wrappedValue: Value {
            get { binding.wrappedValue }
            nonmutating set { binding.wrappedValue = newValue }
        }
        public var projectedValue: AccessibilityFocusState<Value>.Binding { self }
    }
}

final class _AccessibilityFocusBox<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

// ---- views ------------------------------------------------------------------------------

/// A shape filled with a style, over a background: what Shape.fill makes
/// on macOS 15.
@frozen public struct FillShapeView<Content, Style, Background>: View
    where Content: Shape, Style: ShapeStyle, Background: View {
    public var shape: Content
    public var style: Style
    public var fillStyle: FillStyle
    public var background: Background
    @inlinable public init(shape: Content, style: Style, fillStyle: FillStyle, background: Background) {
        self.shape = shape
        self.style = style
        self.fillStyle = fillStyle
        self.background = background
    }
    public var body: some View {
        ZStack {
            background
            shape.fill(style, style: fillStyle)
        }
    }
}

/// A shape's outline drawn inside its edge with a style, over a background:
/// what Shape.strokeBorder makes on macOS 14 and later. Apps built for it
/// make this value inline as two pieces: the shape itself, then the shape
/// inset by half the line width, stroked and filled, over the background.
@frozen public struct StrokeBorderShapeView<Content, Style, Background>: View
    where Content: InsettableShape, Style: ShapeStyle, Background: View {
    public var shape: Content {
        didSet { _storage.content.shape.shape = shape.inset(by: _storage.content.shape.style.lineWidth * 0.5) }
    }
    @usableFromInline var _storage: ModifiedContent<_ShapeView<_StrokedShape<Content.InsetShape>, Style>, _BackgroundModifier<Background>>
    @inlinable public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape
        _storage = ModifiedContent(
            content: _ShapeView(shape: _StrokedShape(shape: shape.inset(by: strokeStyle.lineWidth * 0.5), style: strokeStyle),
                                style: style, fillStyle: FillStyle(antialiased: isAntialiased)),
            modifier: _BackgroundModifier(background: background, alignment: .center))
    }
    public var style: Style {
        get { _storage.content.style } set { _storage.content.style = newValue }
    }
    public var strokeStyle: StrokeStyle {
        get { _storage.content.shape.style }
        set {
            _storage.content.shape.style = newValue
            _storage.content.shape.shape = shape.inset(by: newValue.lineWidth * 0.5)
        }
    }
    public var isAntialiased: Bool {
        get { _storage.content.fillStyle.isAntialiased } set { _storage.content.fillStyle.isAntialiased = newValue }
    }
    public var background: Background {
        get { _storage.modifier.background } set { _storage.modifier.background = newValue }
    }
    public var body: some View { _storage }
}

/// What a view shows when there is nothing to show: an icon and a title,
/// a description and actions under it, in the middle of the room it has.
public struct ContentUnavailableView<Label: View, Description: View, Actions: View>: View {
    let label: Label
    let description: Description
    let actions: Actions
    public init(@ViewBuilder label: () -> Label, @ViewBuilder description: () -> Description = { EmptyView() },
                @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.label = label()
        self.description = description()
        self.actions = actions()
    }
    public var body: some View {
        VStack(spacing: 8) {
            label.font(.title2).foregroundStyle(.secondary)
            description.font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            actions
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    public init(_ title: LocalizedStringKey, systemImage name: String, description: Text? = nil) {
        self.init(label: { SwiftUI.Label(title, systemImage: name) }, description: { description })
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage name: String, description: Text? = nil) {
        self.init(label: { SwiftUI.Label(title, systemImage: name) }, description: { description })
    }
}

/// The round question-mark button that opens the app's help.
public struct HelpLink: View {
    let action: () -> Void
    public init(action: @escaping () -> Void) { self.action = action }
    public init(anchor: String) {
        self.action = {
            let book = Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookName") as? String
            if let book { NSApp?.perform(NSSelectorFromString("showHelp:"), with: book as NSString) }
        }
    }
    public init(destination: URL) { self.action = { NSWorkspace.shared.open(destination) } }
    public var body: some View {
        Button("?", action: action).help("Help")
    }
}

/// Views one above another, each as tall as it wants; a Mac lets the
/// person drag the lines between them, Ferry not yet.
public struct VSplitView<Content: View>: View {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View {
        VStack(spacing: 0) { content }
    }
}

/// The label a button made with only a role gets: the role's own word.
public struct DefaultButtonLabel: View {
    let role: ButtonRole
    public var body: some View {
        switch role.name {
        case "cancel": Text(verbatim: "Cancel")
        case "destructive": Text(verbatim: "Delete")
        case "close": Text(verbatim: "Close")
        default: Text(verbatim: "OK")
        }
    }
}

extension Button where Label == DefaultButtonLabel {
    public init(role: ButtonRole, action: @escaping () -> Void) {
        self.init(role: role, action: action) { DefaultButtonLabel(role: role) }
    }
}

/// A view's mask, placed in it by an alignment.
@frozen public struct _MaskAlignmentEffect<Mask: View>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    // The alignment comes first, as on a Mac: apps build this value
    // themselves (freemac 1.305, Loop).
    public var alignment: Alignment
    public var mask: Mask
    @inlinable public init(mask: Mask, alignment: Alignment) {
        self.mask = mask
        self.alignment = alignment
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        guard let clip = _maskClip(cx.resolve(mask, at: 1)) else { return n }
        return _clipped(n, clip)
    }
}

/// A symbol effect that goes on while it is active. Laid out as a Mac's:
/// apps fill it in themselves, from its type's offsets.
@frozen public struct _IndefiniteSymbolEffectModifier: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var effect: SymbolEffectConfiguration
    public var options: SymbolEffectOptions
    public var isActive: Bool
    public init(effect: SymbolEffectConfiguration, options: SymbolEffectOptions, isActive: Bool) {
        self.effect = effect
        self.options = options
        self.isActive = isActive
    }
}

/// A symbol effect that plays once each time a value changes, laid out as
/// a Mac's for the same reason (freemac 1.399: CodeEdit).
@frozen public struct _DiscreteSymbolEffectModifier<U: Equatable>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    public var effect: SymbolEffectConfiguration
    public var options: SymbolEffectOptions
    public var value: U
    public init(effect: SymbolEffectConfiguration, options: SymbolEffectOptions, value: U) {
        self.effect = effect
        self.options = options
        self.value = value
    }
}

// ---- controls ----------------------------------------------------------------------------

extension TextField where Label == Text {
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, text: Binding<String>) {
        self.init(String(localized: titleResource), text: text, secure: false)
    }
}

extension TextField {
    public init(text: Binding<String>, prompt: Text? = nil, axis: Axis, @ViewBuilder label: () -> Label) {
        self.init(prompt?.string ?? titleOf(label()), text: text, secure: false)
    }
    /// A field for a value written in a format: what is typed is parsed
    /// into the value when it parses.
    public init<F>(value: Binding<F.FormatInput>, format: F, prompt: Text? = nil, @ViewBuilder label: () -> Label)
        where F: ParseableFormatStyle, F.FormatOutput == String {
        let text = Binding<String>(get: { format.format(value.wrappedValue) },
                                   set: { if let v = try? format.parseStrategy.parse($0) { value.wrappedValue = v } })
        self.init(prompt?.string ?? titleOf(label()), text: text, secure: false)
    }
    public init<F>(value: Binding<F.FormatInput?>, format: F, prompt: Text? = nil, @ViewBuilder label: () -> Label)
        where F: ParseableFormatStyle, F.FormatOutput == String {
        let text = Binding<String>(get: { value.wrappedValue.map { format.format($0) } ?? "" },
                                   set: { value.wrappedValue = $0.isEmpty ? nil : try? format.parseStrategy.parse($0) })
        self.init(prompt?.string ?? titleOf(label()), text: text, secure: false)
    }
}

extension Picker {
    public init<C: View>(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content,
                         @ViewBuilder label: () -> Label, @ViewBuilder currentValueLabel: () -> C) {
        self.init(selection: selection, label: label(), content: content)
    }
}

extension Stepper {
    public init<F>(value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>, step: F.FormatInput.Stride = 1,
                   format: F, @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in })
        where F: ParseableFormatStyle, F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(value: value, in: bounds, step: step, label: label)
    }
}

extension LabeledContent where Label == Text, Content: View {
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, @ViewBuilder content: () -> Content) {
        self.init(String(localized: titleResource), content: content)
    }
}

extension LabeledContent where Label == Text, Content == Text {
    @_disfavoredOverload
    public init<S: StringProtocol>(_ titleResource: LocalizedStringResource, value: S) {
        self.init(String(localized: titleResource), value: value)
    }
    @_disfavoredOverload
    public init<F: FormatStyle>(_ titleResource: LocalizedStringResource, value: F.FormatInput, format: F)
        where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(String(localized: titleResource), value: format.format(value))
    }
    public init<F: FormatStyle>(_ titleKey: LocalizedStringKey, value: F.FormatInput, format: F)
        where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(titleKey, value: format.format(value))
    }
}

extension BorderedListStyle {
    public init(alternatesRowBackgrounds: Bool) { self.init() }
}

// ---- modifiers Ferry takes, drawing nothing of its own for them yet ----------------------

extension View {
    public func buttonSizing(_ sizing: ButtonSizing) -> some View { _wrap { n, _ in n } }
    public func menuOrder(_ order: MenuOrder) -> some View { _wrap { n, _ in n } }
    public func glassEffect<S: Shape>(_ glass: Glass = .regular, in shape: S = DefaultGlassEffectShape()) -> some View {
        _wrap { n, _ in n }
    }
    public func scrollEdgeEffectStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) -> some View { _wrap { n, _ in n } }
    public func scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View {
        _wrap { n, _ in n }
    }
    public func scrollPosition(_ position: Binding<ScrollPosition>, anchor: UnitPoint? = nil) -> some View { _wrap { n, _ in n } }
    public func scenePadding(_ edges: Edge.Set = .all) -> some View { padding(edges) }
    public func monospacedDigit() -> some View { _wrap { n, _ in n } }
    public func labelsVisibility(_ visibility: Visibility) -> some View { _environment { $0[_LabelsHiddenKey.self] = visibility == .hidden } }
    public func tableColumnHeaders(_ visibility: Visibility) -> some View { _wrap { n, _ in n } }
    public func alternatingRowBackgrounds(_ behavior: AlternatingRowBackgroundBehavior = .automatic) -> some View {
        _wrap { n, _ in n }
    }
    public func focusScope(_ namespace: Namespace.ID) -> some View { _wrap { n, _ in n } }
    public func prefersDefaultFocus(_ prefersDefaultFocus: Bool = true, in namespace: Namespace.ID) -> some View {
        _wrap { n, _ in n }
    }
    public func containerCornerOffset(_ edges: Edge.Set, sizeToFit: Bool = false) -> some View { _wrap { n, _ in n } }
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View {
        frame(maxWidth: axes.contains(.horizontal) ? .infinity : nil,
              maxHeight: axes.contains(.vertical) ? .infinity : nil, alignment: alignment)
    }
    public func dragPreviewsFormation(_ formation: DragDropPreviewsFormation) -> some View { _wrap { n, _ in n } }
    public func onModifierKeysChanged(mask: EventModifiers = .all, initial: Bool = true,
                                      _ action: @escaping (EventModifiers, EventModifiers) -> Void) -> some View {
        _wrap { n, _ in n }
    }
    public func modifierKeyAlternate<V: View>(_ modifiers: EventModifiers, @ViewBuilder _ alternate: () -> V) -> some View {
        _wrap { n, _ in n }
    }
    public func labelReservedIconWidth(_ value: CGFloat) -> some View { _wrap { n, _ in n } }
    public func labelIconToTitleSpacing(_ value: CGFloat) -> some View { _wrap { n, _ in n } }
    public func horizontalRadioGroupLayout() -> some View { _wrap { n, _ in n } }
    public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View { _wrap { n, _ in n } }
    public func fileDialogMessage(_ message: Text?) -> some View { _wrap { n, _ in n } }
    public func fileDialogConfirmationLabel(_ label: Text?) -> some View { _wrap { n, _ in n } }
    public func badge(_ count: Int) -> some View { _wrap { n, _ in n } }
    public func lineLimit(_ limit: Int, reservesSpace: Bool) -> some View { lineLimit(limit) }
    public func textScale(_ scale: Text.Scale, isEnabled: Bool = true) -> some View {
        _environment { if isEnabled && scale == .secondary { $0.font = .callout } }
    }
    /// The action of a menu command with this selector, sent to the view.
    public func onCommand(_ selector: Selector, perform action: (() -> Void)?) -> some View { _wrap { n, _ in n } }
    public func safeAreaBar<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
                                     @ViewBuilder content: () -> V) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing, content: content)
    }
    public func accessibilityRotor<Entry, ID: Hashable>(_ label: Text, entries: [Entry], entryID: KeyPath<Entry, ID>,
                                                        entryLabel: KeyPath<Entry, String>) -> some View {
        _wrap { n, _ in n }
    }
    public func accessibilityFocused<V: Hashable>(_ binding: AccessibilityFocusState<V>.Binding, equals value: V) -> some View {
        _wrap { n, _ in n }
    }
    public func accessibilityFocused(_ condition: AccessibilityFocusState<Bool>.Binding) -> some View { _wrap { n, _ in n } }
    public func accessibilityLabeledPair<ID: Hashable>(role: AccessibilityLabeledPairRole, id: ID,
                                                       in namespace: Namespace.ID) -> some View {
        _wrap { n, _ in n }
    }
    public func accessibilityRepresentation<V: View>(@ViewBuilder representation: () -> V) -> some View { _wrap { n, _ in n } }
    public func accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityLabel(label)
    }

    // ---- alerts and dialogs with Text titles, and given a value

    public func alert<A: View, M: View, T>(_ title: Text, isPresented: Binding<Bool>, presenting data: T?,
                                           @ViewBuilder actions: (T) -> A, @ViewBuilder message: (T) -> M) -> some View {
        let a = data.map { AnyView(actions($0)) } ?? AnyView(EmptyView())
        let m = data.map { AnyView(message($0)) } ?? AnyView(EmptyView())
        return alert(title.string, isPresented: isPresented, actions: { a }, message: { m })
    }
    public func alert<E: LocalizedError, A: View, M: View>(isPresented: Binding<Bool>, error: E?,
                                                           @ViewBuilder actions: (E) -> A,
                                                           @ViewBuilder message: (E) -> M) -> some View {
        let title = error?.errorDescription ?? ""
        let a = error.map { AnyView(actions($0)) } ?? AnyView(EmptyView())
        let m = error.map { AnyView(message($0)) } ?? AnyView(EmptyView())
        return alert(title, isPresented: isPresented, actions: { a }, message: { m })
    }
    public func confirmationDialog<A: View, M: View>(_ title: Text, isPresented: Binding<Bool>,
                                                     titleVisibility: Visibility = .automatic,
                                                     @ViewBuilder actions: () -> A,
                                                     @ViewBuilder message: () -> M) -> some View {
        confirmationDialog(LocalizedStringKey(title.string), isPresented: isPresented, titleVisibility: titleVisibility,
                           actions: actions, message: message)
    }
    public func confirmationDialog<A: View, M: View, T>(_ title: Text, isPresented: Binding<Bool>,
                                                        titleVisibility: Visibility = .automatic, presenting data: T?,
                                                        @ViewBuilder actions: (T) -> A,
                                                        @ViewBuilder message: (T) -> M) -> some View {
        let a = data.map { AnyView(actions($0)) } ?? AnyView(EmptyView())
        let m = data.map { AnyView(message($0)) } ?? AnyView(EmptyView())
        return confirmationDialog(LocalizedStringKey(title.string), isPresented: isPresented,
                                  titleVisibility: titleVisibility, actions: { a }, message: { m })
    }
    public func confirmationDialog<A: View, M: View, T>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                                        titleVisibility: Visibility = .automatic, presenting data: T?,
                                                        @ViewBuilder actions: (T) -> A,
                                                        @ViewBuilder message: (T) -> M) -> some View {
        let a = data.map { AnyView(actions($0)) } ?? AnyView(EmptyView())
        let m = data.map { AnyView(message($0)) } ?? AnyView(EmptyView())
        return confirmationDialog(titleKey, isPresented: isPresented,
                                  titleVisibility: titleVisibility, actions: { a }, message: { m })
    }

    /// An alert for a value that is there: it shows while the item is set,
    /// and clears it when dismissed (UTM).
    public func alert<Item: Identifiable>(item: Binding<Item?>, content: (Item) -> Alert) -> some View {
        let shown = Binding<Bool>(get: { item.wrappedValue != nil },
                                  set: { if !$0 { item.wrappedValue = nil } })
        let a = item.wrappedValue.map(content)
        return _alertNode(isPresented: shown, key: -14) { _ in
            guard let a else { return ("", "", []) }
            return (a.title.string, a.message?.string ?? "",
                    a.buttons.map { b in (b.label.string, { b.action?() }) })
        }
    }

    /// A popover for a value; taken, not shown yet, like Ferry's other popovers.
    public func popover<Item: Identifiable, Content: View>(item: Binding<Item?>,
                                                           attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                           arrowEdge: Edge = .top,
                                                           @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        _wrap { n, _ in n }
    }

    /// Actions a row shows when swiped; a Mac list shows them on a trackpad
    /// swipe, which Ferry's lists don't take yet.
    public func swipeActions<T: View>(edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true,
                                      @ViewBuilder content: () -> T) -> some View {
        _wrap { n, _ in n }
    }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func accessibilityHeading(_ level: AccessibilityHeadingLevel) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        self
    }
}

// ---- a sheet of SwiftUI content on an AppKit window --------------------------------------

extension NSWindow {
    /// A sheet showing SwiftUI content, which beginSheet puts on a window.
    public final class HostingSheetRepresentation<Content: View> {
        let _sheet: NSWindow
        init(_sheet: NSWindow) { self._sheet = _sheet }
        /// Takes the sheet off its window.
        public func dismiss() {
            _sheet.sheetParent?.endSheet(_sheet)
        }
    }

    /// Shows the content as a sheet on this window; the handler is called
    /// when it is taken off.
    public func beginSheet<Content: View>(@ViewBuilder content: () -> Content,
                                          completionHandler: (() -> Void)? = nil) -> HostingSheetRepresentation<Content> {
        let made = content()
        let view = _HostingViewBase(root: { made })
        let size = view.idealSize
        let sheet = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        view.frame = NSRect(origin: .zero, size: size)
        sheet.contentView = view
        view.core.environment.dismiss = DismissAction(close: { [weak sheet] in
            if let sheet { sheet.sheetParent?.endSheet(sheet) }
        })
        view.core.environment._inSheet = true
        beginSheet(sheet) { _ in completionHandler?() }
        return HostingSheetRepresentation(_sheet: sheet)
    }
}
