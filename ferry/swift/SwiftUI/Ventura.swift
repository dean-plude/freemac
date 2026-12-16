// SPDX-License-Identifier: GPL-3.0-or-later
// More of macOS 13, 14 and 15's SwiftUI that apps call (freemac 1.434):
// a view asking its window to be light or dark, and the names that tune
// how something looks or behaves where Ferry draws it one way. Each such
// one is taken, so an app that calls it starts; where it changes what a
// view inherits, the value is passed down for the app's own views to read.

import AppKit
import UniformTypeIdentifiers

// ---- light and dark

extension View {
    /// Draws the view's whole window light or dark, and the views inside
    /// with that colour scheme; nil leaves it to the system.
    public func preferredColorScheme(_ colorScheme: ColorScheme?) -> some View {
        _Modified(content: self,
                  environment: { if let colorScheme { $0.colorScheme = colorScheme } },
                  wrap: { n, cx in
                      if let colorScheme { cx.host.preferredScheme = colorScheme }
                      return n
                  })
    }
}

// ---- text

extension Font {
    /// How wide a font's letters are, from condensed to expanded.
    public struct Width: Hashable, Sendable {
        public var value: CGFloat
        public init(_ value: CGFloat) { self.value = value }
        public static let compressed = Width(-0.3)
        public static let condensed = Width(-0.2)
        public static let standard = Width(0)
        public static let expanded = Width(0.2)
    }
    /// The font with letters this wide; Ferry's fonts keep their width.
    public func width(_ width: Width) -> Font { self }
}

extension View {
    /// The room between a text's lines, which the views inside inherit.
    public func lineSpacing(_ lineSpacing: CGFloat) -> some View {
        _environment { $0.lineSpacing = lineSpacing }
    }
    public func allowsTightening(_ flag: Bool) -> some View { _wrap { n, _ in n } }
    public func fontWidth(_ width: Font.Width?) -> some View { _wrap { n, _ in n } }
    public func dynamicTypeSize(_ size: DynamicTypeSize) -> some View {
        _environment { $0.dynamicTypeSize = size }
    }
    public func dynamicTypeSize<T: RangeExpression>(_ range: T) -> some View where T.Bound == DynamicTypeSize {
        _environment { if !range.contains($0.dynamicTypeSize) { $0.dynamicTypeSize = .large } }
    }
}

/// How large text is drawn, as a person chose it.
public enum DynamicTypeSize: Hashable, Comparable, CaseIterable, Sendable {
    case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge
    case accessibility1, accessibility2, accessibility3, accessibility4, accessibility5
    public var isAccessibilitySize: Bool { self >= .accessibility1 }
}

private struct _DynamicTypeSizeKey: EnvironmentKey { static var defaultValue: DynamicTypeSize { .large } }
private struct _RefreshKey: EnvironmentKey { static var defaultValue: RefreshAction? { nil } }
private struct _DefaultAppStorageKey: EnvironmentKey { static var defaultValue: UserDefaults? { nil } }

extension EnvironmentValues {
    public var dynamicTypeSize: DynamicTypeSize {
        get { self[_DynamicTypeSizeKey.self] }
        set { self[_DynamicTypeSizeKey.self] = newValue }
    }
    /// What refreshable gave the views inside, for them to call.
    public var refresh: RefreshAction? {
        get { self[_RefreshKey.self] }
        set { self[_RefreshKey.self] = newValue }
    }
}

// ---- refreshing

/// Brings a view's content up to date, as refreshable gave it.
public struct RefreshAction: Sendable {
    let action: @Sendable () async -> Void
    public func callAsFunction() async { await action() }
}

extension View {
    /// Gives the views inside an action that brings their content up to
    /// date, which they find as the environment's refresh.
    public func refreshable(action: @escaping @Sendable () async -> Void) -> some View {
        _environment { $0.refresh = RefreshAction(action: action) }
    }
}

// ---- pickers and editors

/// A way of drawing a date picker; Ferry draws its own one way.
public protocol DatePickerStyle {}
public struct DefaultDatePickerStyle: DatePickerStyle { public init() {} }
public struct FieldDatePickerStyle: DatePickerStyle { public init() {} }
public struct StepperFieldDatePickerStyle: DatePickerStyle { public init() {} }
public struct GraphicalDatePickerStyle: DatePickerStyle { public init() {} }
public struct CompactDatePickerStyle: DatePickerStyle { public init() {} }
extension DatePickerStyle where Self == DefaultDatePickerStyle { public static var automatic: DefaultDatePickerStyle { .init() } }
extension DatePickerStyle where Self == FieldDatePickerStyle { public static var field: FieldDatePickerStyle { .init() } }
extension DatePickerStyle where Self == StepperFieldDatePickerStyle {
    public static var stepperField: StepperFieldDatePickerStyle { .init() }
}
extension DatePickerStyle where Self == GraphicalDatePickerStyle { public static var graphical: GraphicalDatePickerStyle { .init() } }
extension DatePickerStyle where Self == CompactDatePickerStyle { public static var compact: CompactDatePickerStyle { .init() } }

/// A way of drawing a text editor; Ferry draws its own one way.
public protocol TextEditorStyle {}
public struct AutomaticTextEditorStyle: TextEditorStyle { public init() {} }
public struct PlainTextEditorStyle: TextEditorStyle { public init() {} }
extension TextEditorStyle where Self == AutomaticTextEditorStyle { public static var automatic: AutomaticTextEditorStyle { .init() } }
extension TextEditorStyle where Self == PlainTextEditorStyle { public static var plain: PlainTextEditorStyle { .init() } }

extension View {
    public func datePickerStyle<S: DatePickerStyle>(_ style: S) -> some View { _wrap { n, _ in n } }
    public func textEditorStyle<S: TextEditorStyle>(_ style: S) -> some View { _wrap { n, _ in n } }
}

// ---- sheets and dialogs

/// How tall a sheet stands; a Mac's sheets fit their content.
public struct PresentationDetent: Hashable, Sendable {
    let _kind: Int
    let _amount: CGFloat
    public static var medium: PresentationDetent { .init(_kind: 0, _amount: 0.5) }
    public static var large: PresentationDetent { .init(_kind: 0, _amount: 1) }
    public static func fraction(_ fraction: CGFloat) -> PresentationDetent { .init(_kind: 1, _amount: fraction) }
    public static func height(_ height: CGFloat) -> PresentationDetent { .init(_kind: 2, _amount: height) }
}

/// How sure a dialog is that what it asks about matters.
public struct DialogSeverity: Equatable, Sendable {
    let _kind: Int
    public static var automatic: DialogSeverity { .init(_kind: 0) }
    public static var critical: DialogSeverity { .init(_kind: 1) }
    public static var standard: DialogSeverity { .init(_kind: 2) }
}

extension View {
    public func presentationDetents(_ detents: Set<PresentationDetent>) -> some View { _wrap { n, _ in n } }
    public func presentationDetents(_ detents: Set<PresentationDetent>,
                                    selection: Binding<PresentationDetent>) -> some View { _wrap { n, _ in n } }
    public func presentationDragIndicator(_ visibility: Visibility) -> some View { _wrap { n, _ in n } }
    public func dialogIcon(_ icon: Image?) -> some View { _wrap { n, _ in n } }
    public func dialogSeverity(_ severity: DialogSeverity) -> some View { _wrap { n, _ in n } }
}

// ---- focus and selection

/// When a default focus is worked out.
public struct DefaultFocusEvaluationPriority: Sendable {
    let _kind: Int
    public static var automatic: DefaultFocusEvaluationPriority { .init(_kind: 0) }
    public static var userInitiated: DefaultFocusEvaluationPriority { .init(_kind: 1) }
}

extension View {
    public func defaultFocus<V: Hashable>(_ binding: FocusState<V>.Binding, _ value: V,
                                          priority: DefaultFocusEvaluationPriority = .automatic) -> some View {
        _wrap { n, _ in n }
    }
    public func focusSection() -> some View { _wrap { n, _ in n } }
    public func privacySensitive(_ sensitive: Bool = true) -> some View { _wrap { n, _ in n } }
    public func selectionDisabled(_ isDisabled: Bool = true) -> some View { _wrap { n, _ in n } }
    public func moveDisabled(_ isDisabled: Bool) -> some View { _wrap { n, _ in n } }
    public func deleteDisabled(_ isDisabled: Bool) -> some View { _wrap { n, _ in n } }
}

// ---- lists

/// A list's header: as prominent as its section's, or more.
public enum Prominence: Hashable, Sendable { case standard, increased }

extension View {
    public func headerProminence(_ prominence: Prominence) -> some View { _wrap { n, _ in n } }
    public func listRowSeparatorTint(_ color: Color?, edges: VerticalEdge.Set = .all) -> some View { _wrap { n, _ in n } }
    public func listSectionSeparatorTint(_ color: Color?, edges: VerticalEdge.Set = .all) -> some View { _wrap { n, _ in n } }
}

extension DynamicViewContent {
    /// Lets the rows be deleted; kept as a trait of the rows, as on a Mac.
    @inlinable public func onDelete(perform action: ((IndexSet) -> Void)?) -> some DynamicViewContent {
        modifier(_TraitWritingModifier<OnDeleteTraitKey>(value: action))
    }
    public func onInsert(of supportedContentTypes: [UTType],
                         perform action: ((Int, [NSItemProvider]) -> Void)?) -> some DynamicViewContent {
        modifier(_TraitWritingModifier<OnInsertTraitKey>(value: action))
    }
}

/// What a list does with items dropped between its rows.
public struct OnInsertTraitKey: _ViewTraitKey {
    public static var defaultValue: ((Int, [NSItemProvider]) -> Void)? { nil }
}

// ---- scrolling

/// What a scroll view is doing.
public enum ScrollPhase: Hashable, Sendable {
    case idle, tracking, interacting, decelerating, animating
    public var isScrolling: Bool { self != .idle }
}

extension View {
    public func onScrollPhaseChange(_ action: @escaping (ScrollPhase, ScrollPhase) -> Void) -> some View {
        _wrap { n, _ in n }
    }
    /// Room kept clear round the view as a safe area is: Ferry pads it.
    public func safeAreaPadding(_ insets: EdgeInsets) -> some View { padding(insets) }
    public func safeAreaPadding(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View { padding(edges, length) }
    public func safeAreaPadding(_ length: CGFloat) -> some View { padding(length) }
}

// ---- search

extension View {
    public func searchScopes<V: Hashable, S: View>(_ scope: Binding<V>, @ViewBuilder scopes: () -> S) -> some View {
        _wrap { n, _ in n }
    }
    public func searchSuggestions<S: View>(@ViewBuilder _ suggestions: () -> S) -> some View { _wrap { n, _ in n } }
    public func searchCompletion(_ completion: String) -> some View { _wrap { n, _ in n } }
}

// ---- windows and the toolbar

/// Whether a window can be resized, minimized, closed and the like.
public struct WindowInteractionBehavior: Sendable {
    let _kind: Int
    public static var automatic: WindowInteractionBehavior { .init(_kind: 0) }
    public static var enabled: WindowInteractionBehavior { .init(_kind: 1) }
    public static var disabled: WindowInteractionBehavior { .init(_kind: 2) }
}

/// How a toolbar's title is shown.
public struct ToolbarTitleDisplayMode: Sendable {
    let _kind: Int
    public static var automatic: ToolbarTitleDisplayMode { .init(_kind: 0) }
    public static var inline: ToolbarTitleDisplayMode { .init(_kind: 1) }
    public static var inlineLarge: ToolbarTitleDisplayMode { .init(_kind: 2) }
    public static var large: ToolbarTitleDisplayMode { .init(_kind: 3) }
}

/// Where a container's background goes.
public struct ContainerBackgroundPlacement: Sendable, Hashable {
    let _kind: Int
    public static var window: ContainerBackgroundPlacement { .init(_kind: 0) }
    public static var navigation: ContainerBackgroundPlacement { .init(_kind: 1) }
    public static var navigationSplitView: ContainerBackgroundPlacement { .init(_kind: 2) }
}

extension View {
    public func windowResizeBehavior(_ behavior: WindowInteractionBehavior) -> some View { _wrap { n, _ in n } }
    public func windowMinimizeBehavior(_ behavior: WindowInteractionBehavior) -> some View { _wrap { n, _ in n } }
    public func windowDismissBehavior(_ behavior: WindowInteractionBehavior) -> some View { _wrap { n, _ in n } }
    public func windowFullScreenBehavior(_ behavior: WindowInteractionBehavior) -> some View { _wrap { n, _ in n } }
    public func toolbarTitleDisplayMode(_ mode: ToolbarTitleDisplayMode) -> some View { _wrap { n, _ in n } }
    public func persistentSystemOverlays(_ visibility: Visibility) -> some View { _wrap { n, _ in n } }
    /// The container's background, drawn behind the view.
    public func containerBackground<S: ShapeStyle>(_ style: S, for container: ContainerBackgroundPlacement) -> some View {
        background(style)
    }
    public func containerBackground<V: View>(for container: ContainerBackgroundPlacement, alignment: Alignment = .center,
                                             @ViewBuilder content: () -> V) -> some View {
        background(alignment: alignment, content: content)
    }
    public func backgroundStyle<S: ShapeStyle>(_ style: S) -> some View { _wrap { n, _ in n } }
}

// ---- the pasteboard, files and activities

extension View {
    public func onPasteCommand(of supportedContentTypes: [UTType],
                               perform payloadAction: @escaping ([NSItemProvider]) -> Void) -> some View {
        _wrap { n, _ in n }
    }
    public func onPasteCommand<Payload>(of supportedContentTypes: [UTType],
                                        validator: @escaping ([NSItemProvider]) -> Payload?,
                                        perform payloadAction: @escaping (Payload) -> Void) -> some View {
        _wrap { n, _ in n }
    }
    public func userActivity(_ activityType: String, isActive: Bool = true,
                             _ update: @escaping (NSUserActivity) -> Void) -> some View { _wrap { n, _ in n } }
    public func onContinueUserActivity(_ activityType: String,
                                       perform action: @escaping (NSUserActivity) -> Void) -> some View {
        _wrap { n, _ in n }
    }
    public func fileMover(isPresented: Binding<Bool>, file: URL?,
                          onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View { _wrap { n, _ in n } }
    public func defaultAppStorage(_ store: UserDefaults) -> some View { _wrap { n, _ in n } }
}
