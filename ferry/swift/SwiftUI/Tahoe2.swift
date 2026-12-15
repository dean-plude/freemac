// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of SwiftUI as macOS 15 and 26 declare it (freemac 1.288, CotEditor):
// styles an app writes for labeled content and disclosure groups, how a
// sheet is sized, views redrawn on a schedule, a slider's tick marks, a
// share link, file documents with the save and open panels that export
// and import them, and drags whose sessions say what they carry. Written
// for Ferry from Apple's public documentation of these names.
import AppKit
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// ---- labeled content styles ------------------------------------------------------

/// How LabeledContent lays out its label and what it labels.
public protocol LabeledContentStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = LabeledContentStyleConfiguration
}

/// The label and content a labeled content style lays out.
public struct LabeledContentStyleConfiguration {
    /// The label, as a view.
    public struct Label: View {
        let _view: AnyView
        public var body: some View { _view }
    }
    /// What the label labels, as a view.
    public struct Content: View {
        let _view: AnyView
        public var body: some View { _view }
    }
    public let label: Label
    public let content: Content
}

public struct AutomaticLabeledContentStyle: LabeledContentStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
        }
    }
}
extension LabeledContentStyle where Self == AutomaticLabeledContentStyle {
    public static var automatic: AutomaticLabeledContentStyle { .init() }
}

struct _LabeledContentStyleKey: EnvironmentKey { static let defaultValue: (any LabeledContentStyle)? = nil }

func _makeLabeledContent(_ style: any LabeledContentStyle, _ label: AnyView, _ content: AnyView) -> AnyView {
    // shown without the style, which a LabeledContent in the style's body
    // would otherwise take again and again; the content keeps it
    func open<S: LabeledContentStyle>(_ s: S) -> AnyView {
        let inner = AnyView(content._environment { $0[_LabeledContentStyleKey.self] = s })
        return AnyView(s.makeBody(configuration: LabeledContentStyleConfiguration(label: .init(_view: label), content: .init(_view: inner)))
            ._environment { $0[_LabeledContentStyleKey.self] = nil })
    }
    return open(style)
}

extension View {
    public func labeledContentStyle<S: LabeledContentStyle>(_ style: S) -> some View {
        _environment { $0[_LabeledContentStyleKey.self] = style }
    }
}

// ---- disclosure group styles -----------------------------------------------------

/// How a DisclosureGroup shows its label and, when open, its content.
public protocol DisclosureGroupStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = DisclosureGroupStyleConfiguration
}

/// What a disclosure group style shows: the label, the content and
/// whether the content is shown.
public struct DisclosureGroupStyleConfiguration {
    public struct Label: View {
        let _view: AnyView
        public var body: some View { _view }
    }
    public struct Content: View {
        let _view: AnyView
        public var body: some View { _view }
    }
    public let label: Label
    public let content: Content
    @Binding public var isExpanded: Bool
    init(label: Label, content: Content, _isExpanded: Binding<Bool>) {
        self.label = label
        self.content = content
        self._isExpanded = _isExpanded
    }
}

public struct AutomaticDisclosureGroupStyle: DisclosureGroupStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { configuration.isExpanded.toggle() } label: {
                HStack(spacing: 4) {
                    Text(verbatim: configuration.isExpanded ? "\u{25BE}" : "\u{25B8}")
                    configuration.label
                }
            }
            .buttonStyle(.plain)
            if configuration.isExpanded { configuration.content.padding(.leading, 16) }
        }
    }
}
extension DisclosureGroupStyle where Self == AutomaticDisclosureGroupStyle {
    public static var automatic: AutomaticDisclosureGroupStyle { .init() }
}

struct _DisclosureGroupStyleKey: EnvironmentKey { static let defaultValue: (any DisclosureGroupStyle)? = nil }

/// The style's body for one group. A style commonly shows a plain
/// DisclosureGroup in its body, so the body is shown without the style,
/// which would otherwise draw that group with itself again and again; the
/// group's own content keeps the style for the groups inside it.
func _makeDisclosureGroup(_ style: any DisclosureGroupStyle, _ label: AnyView, _ content: AnyView, _ open: Binding<Bool>) -> AnyView {
    func make<S: DisclosureGroupStyle>(_ s: S) -> AnyView {
        let inner = AnyView(content._environment { $0[_DisclosureGroupStyleKey.self] = s })
        return AnyView(s.makeBody(configuration: DisclosureGroupStyleConfiguration(label: .init(_view: label), content: .init(_view: inner),
                                                                                   _isExpanded: open))
            ._environment { $0[_DisclosureGroupStyleKey.self] = nil })
    }
    return make(style)
}

extension View {
    public func disclosureGroupStyle<S: DisclosureGroupStyle>(_ style: S) -> some View {
        _environment { $0[_DisclosureGroupStyleKey.self] = style }
    }
}

// ---- how a sheet is sized --------------------------------------------------------

/// The content of a sheet, as a sizing asks it how big it would be.
public struct PresentationSizingRoot {
    let _fits: (ProposedViewSize) -> CGSize
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { _fits(proposal) }
}

/// Where a sheet is shown.
public struct PresentationSizingContext {}

/// How big a sheet is.
public protocol PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize
}

/// A sheet as big as its content.
public struct FittedPresentationSizing: PresentationSizing {
    var _horizontal = true
    var _vertical = true
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(root.sizeThatFits(.unspecified))
    }
}
public struct AutomaticPresentationSizing: PresentationSizing {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(root.sizeThatFits(.unspecified))
    }
}
public struct FormPresentationSizing: PresentationSizing {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(root.sizeThatFits(.unspecified))
    }
}
public struct PagePresentationSizing: PresentationSizing {
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(root.sizeThatFits(.unspecified))
    }
}

extension PresentationSizing where Self == FittedPresentationSizing { public static var fitted: FittedPresentationSizing { .init() } }
extension PresentationSizing where Self == AutomaticPresentationSizing { public static var automatic: AutomaticPresentationSizing { .init() } }
extension PresentationSizing where Self == FormPresentationSizing { public static var form: FormPresentationSizing { .init() } }
extension PresentationSizing where Self == PagePresentationSizing { public static var page: PagePresentationSizing { .init() } }

/// A sizing with some of its directions changed.
public struct _AdjustedPresentationSizing<Base: PresentationSizing>: PresentationSizing {
    let base: Base
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        base.proposedSize(for: root, context: context)
    }
}

extension PresentationSizing {
    /// The sheet fits its content in the directions asked.
    public func fitted(horizontal: Bool, vertical: Bool) -> some PresentationSizing { _AdjustedPresentationSizing(base: self) }
    /// The sheet grows to its content but does not shrink.
    public func sticky(horizontal: Bool = false, vertical: Bool = false) -> some PresentationSizing { _AdjustedPresentationSizing(base: self) }
}

extension View {
    public func presentationSizing<S: PresentationSizing>(_ sizing: S) -> some View { _wrap { n, _ in n } }
}

// ---- views redrawn on a schedule -------------------------------------------------

/// How often a timeline asks to be redrawn.
public struct TimelineScheduleMode: Sendable, Equatable {
    let _kind: Int
    public static var normal: TimelineScheduleMode { TimelineScheduleMode(_kind: 0) }
    public static var lowFrequency: TimelineScheduleMode { TimelineScheduleMode(_kind: 1) }
}

/// The dates a TimelineView is redrawn at.
public protocol TimelineSchedule {
    typealias Mode = TimelineScheduleMode
    associatedtype Entries: Sequence where Entries.Element == Date
    func entries(from startDate: Date, mode: Mode) -> Entries
}

/// Every so many seconds from a date.
public struct PeriodicTimelineSchedule: TimelineSchedule, Sendable {
    let start: Date
    let interval: TimeInterval
    public init(from startDate: Date, by interval: TimeInterval) {
        start = startDate
        self.interval = max(interval, 0.01)
    }
    public struct Entries: Sequence, IteratorProtocol, Sendable {
        var _at: Date
        let interval: TimeInterval
        public mutating func next() -> Date? {
            defer { _at = _at.addingTimeInterval(interval) }
            return _at
        }
    }
    public func entries(from startDate: Date, mode: Mode) -> Entries {
        var first = start
        if startDate > start {
            first = start.addingTimeInterval((startDate.timeIntervalSince(start) / interval).rounded(.down) * interval)
        }
        return Entries(_at: first, interval: interval)
    }
}

/// At the start of every minute.
public struct EveryMinuteTimelineSchedule: TimelineSchedule, Sendable {
    public init() {}
    public struct Entries: Sequence, IteratorProtocol, Sendable {
        var _at: Date
        public mutating func next() -> Date? {
            defer { _at = _at.addingTimeInterval(60) }
            return _at
        }
    }
    public func entries(from startDate: Date, mode: Mode) -> Entries {
        let t = (startDate.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
        return Entries(_at: Date(timeIntervalSinceReferenceDate: t))
    }
}

/// Once, at the dates given.
public struct ExplicitTimelineSchedule<Entries: Sequence>: TimelineSchedule where Entries.Element == Date {
    let dates: Entries
    public init(_ dates: Entries) { self.dates = dates }
    public func entries(from startDate: Date, mode: Mode) -> Entries { dates }
}

/// Redrawn as often as the screen is: here, every tenth of a second.
public struct AnimationTimelineSchedule: TimelineSchedule, Sendable {
    let base: PeriodicTimelineSchedule
    public init(minimumInterval: Double? = nil, paused: Bool = false) {
        base = PeriodicTimelineSchedule(from: Date(), by: minimumInterval ?? 0.1)
    }
    public func entries(from startDate: Date, mode: Mode) -> PeriodicTimelineSchedule.Entries { base.entries(from: startDate, mode: mode) }
}

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    public static func periodic(from startDate: Date, by interval: TimeInterval) -> PeriodicTimelineSchedule {
        .init(from: startDate, by: interval)
    }
}
extension TimelineSchedule where Self == EveryMinuteTimelineSchedule { public static var everyMinute: EveryMinuteTimelineSchedule { .init() } }
extension TimelineSchedule where Self == AnimationTimelineSchedule {
    public static var animation: AnimationTimelineSchedule { .init() }
    public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> AnimationTimelineSchedule {
        .init(minimumInterval: minimumInterval, paused: paused)
    }
}

/// When the timeline was last redrawn.
final class _TimelineBox { var due: Date? }

/// A view worked out again at each of its schedule's dates.
public struct TimelineView<Schedule: TimelineSchedule, Content> {
    /// What the content is given: the date it is drawn for.
    public struct Context {
        public enum Cadence: Comparable, Sendable { case live, seconds, minutes }
        public let date: Date
        public let cadence: Cadence
        public func invalidateTimelineContent() {}
    }
    let schedule: Schedule
    let content: (Context) -> Content
}

extension TimelineView: View, _PrimitiveView where Content: View {
    public typealias Body = Never
    public init(_ schedule: Schedule, @ViewBuilder content: @escaping (Context) -> Content) {
        self.schedule = schedule
        self.content = content
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let now = Date()
        var drawnFor = now
        var next: Date? = nil
        var it = schedule.entries(from: now, mode: .normal).makeIterator()
        var count = 0
        while let d = it.next(), count < 10_000 {
            count += 1
            if d <= now { drawnFor = d } else { next = d; break }
        }
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        let box = (slot.values[-31] as? _TimelineBox) ?? _TimelineBox()
        slot.values[-31] = box
        if let next, box.due != next {
            box.due = next
            if let host = cx.hostIfAny {
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, next.timeIntervalSinceNow)) { [weak host] in
                    host?.invalidate()
                }
            }
        }
        return cx.resolve(content(Context(date: drawnFor, cadence: .seconds)), at: 0)
    }
}

// ---- a slider's tick marks -------------------------------------------------------

/// Tick marks along a slider.
public protocol SliderTickContent<Value> {
    associatedtype Value: BinaryFloatingPoint
}

/// One tick mark, at a value.
public struct SliderTick<V: BinaryFloatingPoint>: SliderTickContent {
    public typealias Value = V
    let value: V
    public init(_ value: V) { self.value = value }
}

/// A tick mark for each element of a collection.
public struct SliderTickContentForEach<Data, ID, Content>: SliderTickContent
    where Data: RandomAccessCollection, ID: Hashable, Content: SliderTickContent {
    public typealias Value = Content.Value
    let data: Data
    let content: (Data.Element) -> Content
    public init<V>(_ data: Data, id: KeyPath<V, ID>, content: @escaping (V) -> Content) where V == Data.Element, Data.Element == Content.Value {
        self.data = data
        self.content = content
    }
}

@resultBuilder public struct SliderTickBuilder<V: BinaryFloatingPoint> {
    public static func buildExpression<C: SliderTickContent>(_ c: C) -> C where C.Value == V { c }
    public static func buildBlock<C: SliderTickContent>(_ c: C) -> C where C.Value == V { c }
}

extension Slider {
    /// A slider with tick marks and labels for its ends and its value.
    public init<V, CurrentValueLabel, Ticks>(value: Binding<V>, in bounds: ClosedRange<V>, neutralValue: V? = nil,
                                             enabledBounds: ClosedRange<V>? = nil, @ViewBuilder label: () -> Label,
                                             @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
                                             @ViewBuilder minimumValueLabel: () -> ValueLabel,
                                             @ViewBuilder maximumValueLabel: () -> ValueLabel,
                                             @SliderTickBuilder<V> ticks: () -> Ticks,
                                             onEditingChanged: @escaping (Bool) -> Void = { _ in })
        where V == Ticks.Value, CurrentValueLabel: View, Ticks: SliderTickContent, V.Stride: BinaryFloatingPoint {
        self.init(_value: value, in: bounds, onEditingChanged: onEditingChanged)
    }
}

// ---- share links -----------------------------------------------------------------

/// What a share link shows when its app gives no label: a share symbol.
public struct DefaultShareLinkLabel: View {
    public var body: some View { SwiftUI.Label("Share\u{2026}", systemImage: "square.and.arrow.up") }
}

/// A button that offers its items to other apps. Pressed, it opens a menu
/// of the sharing services that take them (Email, where a mail app can be
/// opened), with Copy at the end, which puts them on the pasteboard as text
/// (freemac 1.401; before it, the button only copied).
public struct ShareLink<Data, PreviewImage, PreviewIcon, Label>: View
    where Data: RandomAccessCollection, Label: View {
    let _strings: [String]
    let _objects: [AnyObject]
    let _label: Label
    public var body: some View {
        let strings = _strings, objects = _objects
        return Button {
            _ShareLinkMenu.show(objects, strings)
        } label: { _label }
    }
}

/// The menu a share link opens where the pointer is.
enum _ShareLinkMenu {
    static func copy(_ strings: [String]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(strings.joined(separator: "\n"), forType: NSPasteboardTypeString)
    }

    static func item(_ title: String, _ image: NSImage?, _ action: @escaping () -> Void) -> NSMenuItem {
        let t = ActionTarget()
        t.action = action
        let mi = NSMenuItem(title: title, action: #selector(ActionTarget.fire(_:)), keyEquivalent: "")
        mi.target = t
        mi.representedObject = t   // the item keeps its target alive
        if let image { mi.image = image }
        return mi
    }

    static func show(_ objects: [AnyObject], _ strings: [String]) {
        let menu = NSMenu(title: "Share")
        var copies = false   // Ferry's services have a Copy of their own since 1.402
        for service in NSSharingService.sharingServices(forItems: objects) {
            if service.menuItemTitle == "Copy" { copies = true }
            menu.addItem(item(service.menuItemTitle, service.image) { service.perform(withItems: objects) })
        }
        if !copies {
            if menu.numberOfItems > 0 { menu.addItem(NSMenuItem.separator()) }
            menu.addItem(item("Copy", nil) { copy(strings) })
        }
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else {
            copy(strings)
            return
        }
        let at = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        _ = menu.popUp(positioning: nil, at: at, in: view)
    }
}

extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Label == DefaultShareLinkLabel {
    public init(item: URL, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<URL> {
        _strings = [item.absoluteString]
        _objects = [item as NSURL]
        _label = DefaultShareLinkLabel()
    }
    public init(item: String, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<String> {
        _strings = [item]
        _objects = [item as NSString]
        _label = DefaultShareLinkLabel()
    }
}

extension ShareLink where PreviewImage == Never, PreviewIcon == Never {
    public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) where Data == CollectionOfOne<URL> {
        _strings = [item.absoluteString]
        _objects = [item as NSURL]
        _label = label()
    }
    public init(item: String, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) where Data == CollectionOfOne<String> {
        _strings = [item]
        _objects = [item as NSString]
        _label = label()
    }
}

// ---- file documents --------------------------------------------------------------

/// What a FileDocument is read from.
public struct FileDocumentReadConfiguration {
    public let contentType: UTType
    public let file: NSFileWrapper
}

/// What a FileDocument is written over, when it was saved before.
public struct FileDocumentWriteConfiguration {
    public let contentType: UTType
    public let existingFile: NSFileWrapper?
}

/// A document read from and written to a file as a value.
public protocol FileDocument {
    static var readableContentTypes: [UTType] { get }
    static var writableContentTypes: [UTType] { get }
    init(configuration: ReadConfiguration) throws
    func fileWrapper(configuration: WriteConfiguration) throws -> NSFileWrapper
    typealias ReadConfiguration = FileDocumentReadConfiguration
    typealias WriteConfiguration = FileDocumentWriteConfiguration
}

extension FileDocument {
    public static var writableContentTypes: [UTType] { readableContentTypes }
}

final class _ExportResult: @unchecked Sendable { var value: Result<Data?, Error> = .success(nil) }

/// What a view keeps of the save panel it shows.
final class _ExporterBox { var showing = false }

/// Shows a save panel while isPresented is true, then writes what write
/// makes to the place chosen.
func _exporter<V: View>(_ view: V, isPresented: Binding<Bool>, contentTypes: [UTType], defaultFilename: String?,
                        write: @escaping (URL, UTType) throws -> Void,
                        onCompletion: @escaping (Result<URL, Error>) -> Void, onCancellation: @escaping () -> Void) -> some View {
    view._wrap { n, cx in
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        let box = (slot.values[-32] as? _ExporterBox) ?? _ExporterBox()
        slot.values[-32] = box
        if isPresented.wrappedValue, !box.showing {
            box.showing = true
            cx.host.appearHandlers.append {
                DispatchQueue.main.async {
                    let panel = NSSavePanel()
                    if !contentTypes.isEmpty { panel.allowedContentTypes = contentTypes }
                    if let defaultFilename { panel.nameFieldStringValue = defaultFilename }
                    let answer = panel.runModal()
                    box.showing = false
                    isPresented.wrappedValue = false
                    guard answer == .OK, let url = panel.url else { onCancellation(); return }
                    let type = UTType(filenameExtension: url.pathExtension) ?? contentTypes.first ?? .data
                    do {
                        try write(url, type)
                        onCompletion(.success(url))
                    } catch {
                        onCompletion(.failure(error))
                    }
                }
            }
        }
        return n
    }
}

extension View {
    public func fileExporter<D: FileDocument>(isPresented: Binding<Bool>, document: D?, contentTypes: [UTType] = [],
                                              defaultFilename: String? = nil,
                                              onCompletion: @escaping (Result<URL, Error>) -> Void,
                                              onCancellation: @escaping () -> Void = {}) -> some View {
        let types = contentTypes.isEmpty ? D.writableContentTypes : contentTypes
        return _exporter(self, isPresented: isPresented, contentTypes: types, defaultFilename: defaultFilename, write: { url, type in
            guard let document else { return }
            let wrapper = try document.fileWrapper(configuration: FileDocumentWriteConfiguration(contentType: type, existingFile: nil))
            try wrapper.write(to: url, options: .atomic, originalContentsURL: nil)
        }, onCompletion: onCompletion, onCancellation: onCancellation)
    }
    public func fileExporter<D: FileDocument>(isPresented: Binding<Bool>, document: D?, contentType: UTType,
                                              defaultFilename: String? = nil,
                                              onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
        fileExporter(isPresented: isPresented, document: document, contentTypes: [contentType], defaultFilename: defaultFilename,
                     onCompletion: onCompletion, onCancellation: {})
    }
    public func fileExporter<T: Transferable>(isPresented: Binding<Bool>, item: T?, contentTypes: [UTType] = [],
                                              defaultFilename: String? = nil,
                                              onCompletion: @escaping (Result<URL, Error>) -> Void,
                                              onCancellation: @escaping () -> Void = {}) -> some View {
        let box = _Unchecked(item)
        return _exporter(self, isPresented: isPresented, contentTypes: contentTypes, defaultFilename: defaultFilename, write: { url, type in
            guard let item = box.value else { return }
            let done = DispatchSemaphore(value: 0)
            let result = _ExportResult()
            Task.detached {
                do {
                    var data = try await _FerryTransfer.data(of: item, as: type)?.0
                    if data == nil { data = try await _FerryTransfer.data(of: item, as: UTType?.none)?.0 }
                    result.value = .success(data)
                } catch {
                    result.value = .failure(error)
                }
                done.signal()
            }
            while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            if let data = try result.value.get() { try data.write(to: url, options: .atomic) }
        }, onCompletion: onCompletion, onCancellation: onCancellation)
    }

    /// An open panel that may take several files.
    public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
                             onCompletion: @escaping (Result<[URL], Error>) -> Void) -> some View {
        _wrap { n, cx in
            let slot = cx.host.slot(cx.path)
            cx.host.visited.insert(cx.path)
            let box = (slot.values[-24] as? _ImporterBox) ?? _ImporterBox()
            slot.values[-24] = box
            if isPresented.wrappedValue, !box.showing {
                box.showing = true
                cx.host.appearHandlers.append {
                    DispatchQueue.main.async {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = allowedContentTypes.contains { $0.conforms(to: .folder) || $0.conforms(to: .directory) }
                        panel.allowsMultipleSelection = allowsMultipleSelection
                        let answer = panel.runModal()
                        box.showing = false
                        isPresented.wrappedValue = false
                        if answer == .OK { onCompletion(.success(panel.urls)) }
                    }
                }
            }
            return n
        }
    }
}

// ---- drags that say what they carry (macOS 26) -----------------------------------

extension DragConfiguration {
    public init(allowMove: Bool = true, allowDelete: Bool = false) {
        self.init(operationsWithinApp: .init(allowCopy: true, allowMove: allowMove, allowDelete: allowDelete),
                  operationsOutsideApp: .init(allowCopy: true, allowMove: false, allowDelete: allowDelete))
    }
}

extension DragSession {
    /// The identifiers of the items the drag carries.
    public func draggedItemIDs<ID: Hashable>(for type: ID.Type) -> [ID] { [] }
}

extension DropSession {
    /// A drop that started in this app: what it carries, by identifier.
    public struct LocalSession {
        public func draggedItemIDs<ID: Hashable>(for type: ID.Type) -> [ID] { [] }
    }
    /// The drag's own session, when it started in this app.
    public var localSession: LocalSession? { nil }
}

extension View {
    /// Values of a type dropped on the view go to the action.
    public func dropDestination<T: Transferable>(for type: T.Type = T.self, isEnabled: Bool = true,
                                                 action: @escaping ([T], DropSession) -> Void) -> some View {
        _wrap { n, _ in n }
    }
    /// The view can be dragged, as one of its container's items.
    public func draggable<ID: Hashable & Sendable>(containerItemID: ID, containerNamespace: Namespace.ID? = nil) -> some View {
        _wrap { n, _ in n }
    }
    /// The view can be dragged, carrying the item the closure gives.
    public func draggable<T: Transferable & Identifiable>(_ type: T.Type = T.self, containerNamespace: Namespace.ID? = nil,
                                                         _ payload: @escaping () -> T?) -> some View where T.ID: Sendable {
        _wrap { n, _ in n }
    }
    public func draggable<T: Transferable & Identifiable>(_ type: T.Type = T.self, item: @autoclosure @escaping () -> T?,
                                                         containerNamespace: Namespace.ID? = nil) -> some View where T.ID: Sendable {
        _wrap { n, _ in n }
    }
    /// What Copy puts on the pasteboard while the view is focused.
    public func copyable<T: Transferable>(_ payload: @autoclosure @escaping () -> [T]) -> some View {
        _wrap { n, _ in n }
    }
    /// The view holds items that can be dragged, by identifier.
    public func dragContainer<T, C>(for itemType: T.Type = T.self, in namespace: Namespace.ID? = nil,
                                    _ payload: @escaping ([T.ID]) -> C) -> some View
        where T: Transferable & Identifiable, T == C.Element, C: Collection, T.ID: Sendable {
        _wrap { n, _ in n }
    }
}
