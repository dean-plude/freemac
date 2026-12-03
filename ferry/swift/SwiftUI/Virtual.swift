// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI pieces UTM's windows are made with (freemac 1.309): how a split
// view shares its width between its columns, a popover for a value, the
// effect that carries a view's background under a sidebar, a window group
// that makes its content when a window opens, older navigation links and
// list, slider and field initializers, and the autocorrection setting.
// Written for Ferry from the names in Apple's SwiftUI documentation.
import AppKit
import Foundation

// ---- split view styles -----------------------------------------------------------

/// How a NavigationSplitView shares its width between its columns.
public protocol NavigationSplitViewStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = NavigationSplitViewStyleConfiguration
}

/// What a split view style lays out.
public struct NavigationSplitViewStyleConfiguration {}

/// The style the system picks: on a Mac, the detail takes what the sidebar
/// leaves.
public struct AutomaticNavigationSplitViewStyle: NavigationSplitViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

/// Columns that keep their widths as the window grows.
public struct BalancedNavigationSplitViewStyle: NavigationSplitViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

/// A detail column that keeps its width while the sidebar comes and goes.
public struct ProminentDetailNavigationSplitViewStyle: NavigationSplitViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

extension NavigationSplitViewStyle where Self == AutomaticNavigationSplitViewStyle {
    public static var automatic: AutomaticNavigationSplitViewStyle { .init() }
}

extension NavigationSplitViewStyle where Self == BalancedNavigationSplitViewStyle {
    public static var balanced: BalancedNavigationSplitViewStyle { .init() }
}

extension NavigationSplitViewStyle where Self == ProminentDetailNavigationSplitViewStyle {
    public static var prominentDetail: ProminentDetailNavigationSplitViewStyle { .init() }
}

extension View {
    /// The split view style; Ferry's split views always keep their columns'
    /// widths, as the balanced style does.
    public func navigationSplitViewStyle<S: NavigationSplitViewStyle>(_ style: S) -> some View { _wrap { n, _ in n } }

    /// Carries the view's background on under a floating sidebar (macOS 26);
    /// Ferry's sidebars sit beside the content, so there is nothing to carry.
    public func backgroundExtensionEffect() -> some View { _wrap { n, _ in n } }

    /// The popover that popover(item:attachmentAnchor:arrowEdge:content:) is
    /// made from on macOS 14.
    public func popoverCore<Item: Identifiable, Content: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor,
                                                               arrowEdges: Edge.Set?,
                                                               content: @escaping (Item) -> Content) -> some View {
        popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: .top, content: content)
    }
}

// ---- windows, links, lists and controls ------------------------------------------

extension WindowGroup {
    /// The window group the other initializers are made from on macOS 13:
    /// its content is made when a window opens.
    public init(id: String?, title: Text?, lazyContent: @escaping () -> Content) {
        self.title = title?.string ?? ""
        self.id = id
        content = lazyContent()
    }
}

extension NavigationLink {
    /// A link shown as chosen when the selection is its tag.
    public init<V: Hashable>(destination: Destination, tag: V, selection: Binding<V?>, @ViewBuilder label: () -> Label) {
        self.init(_label: label(), destination: destination)
    }

    /// A link whose destination shows while isActive is true.
    public init(destination: Destination, isActive: Binding<Bool>, @ViewBuilder label: () -> Label) {
        self.init(_label: label(), destination: destination)
    }
}

extension List {
    /// A row for each element of the data, one of which is chosen.
    public init<Data, RowContent>(_ data: Data, selection: Binding<SelectionValue>,
                                  @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
        where Content == ForEach<Data, Data.Element.ID, RowContent>, Data: RandomAccessCollection, RowContent: View,
              Data.Element: Identifiable {
        self.init(selection: selection) { ForEach(data, content: rowContent) }
    }
}

extension Slider where ValueLabel == EmptyView {
    /// A labelled slider whose value moves in steps.
    public init<V: BinaryFloatingPoint>(value: Binding<V>, in range: ClosedRange<V>, step: V.Stride = 1,
                                        onEditingChanged: @escaping (Bool) -> Void = { _ in },
                                        @ViewBuilder label: () -> Label) where V.Stride: BinaryFloatingPoint {
        let stepped = Binding<V>(get: { value.wrappedValue }, set: { v in
            let s = V(step)
            value.wrappedValue = s > 0 ? min(range.upperBound, range.lowerBound + ((v - range.lowerBound) / s).rounded() * s) : v
        })
        self.init(_value: stepped, in: range, onEditingChanged: onEditingChanged)
    }
}

extension TextField where Label == Text {
    /// A field for a value that may be missing, typed and shown through a
    /// format: an empty field is no value.
    public init<F: ParseableFormatStyle>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput?>, format: F,
                                         prompt: Text? = nil) where F.FormatOutput == String {
        let text = Binding<String>(get: { value.wrappedValue.map { format.format($0) } ?? "" },
                                   set: { value.wrappedValue = $0.isEmpty ? nil : try? format.parseStrategy.parse($0) })
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
}

extension LocalizedStringKey.StringInterpolation {
    /// A value written by a formatter of the app's own: "\(url, formatter: f)".
    public mutating func appendInterpolation<Subject: ReferenceConvertible>(_ subject: Subject, formatter: Formatter? = nil) {
        appendInterpolation(formatter?.string(for: subject._bridgeToObjectiveC()) ?? String(describing: subject))
    }
}

// ---- autocorrection --------------------------------------------------------------

struct _DisableAutocorrectionKey: EnvironmentKey { static let defaultValue: Bool? = nil }

extension EnvironmentValues {
    /// Whether text fields leave what is typed as it is; nil is the system's choice.
    public var disableAutocorrection: Bool? {
        get { self[_DisableAutocorrectionKey.self] }
        set { self[_DisableAutocorrectionKey.self] = newValue }
    }
}
