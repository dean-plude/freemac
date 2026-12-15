// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of the controls and helpers Apple's SwiftUI documentation names
// (freemac 1.280): a text editor and a color well made of AppKit's own
// views, links, images loaded from an address, scroll readers, drag
// gestures, layouts that can be swapped, bindings to a collection's
// elements, and the older text field and list initializers.

import AppKit

// ---- a text editor: an NSTextView in a scroll view

final class _TextEditorView: NSScrollView, NSTextViewDelegate {
    let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    var onChange: ((String) -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = true
        textView.isRichText = false
        textView.autoresizingMask = [.width]
        textView.delegate = self
        documentView = textView
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }
    func textDidChange(_ notification: Notification) { onChange?(textView.string) }
}

/// A view to type many lines into.
public struct TextEditor: View, _PrimitiveView {
    public typealias Body = Never
    let text: Binding<String>
    public init(text: Binding<String>) { self.text = text }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let text = self.text
        return RNode(.hosted(make: { _TextEditorView(frame: NSRect(x: 0, y: 0, width: 200, height: 100)) },
                             update: { v in
                                 guard let v = v as? _TextEditorView else { return }
                                 if v.textView.string != text.wrappedValue { v.textView.string = text.wrappedValue }
                                 v.onChange = { text.wrappedValue = $0 }
                             }))
    }
}

// ---- a color picker: AppKit's color well beside its label

final class _ColorWell: NSColorWell {
    var onChange: ((NSColor) -> Void)?
    @objc func _changed(_ sender: Any?) { onChange?(color) }
}

public struct ColorPicker<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let selection: Binding<Color>
    let supportsOpacity: Bool
    let label: Label
    public init(selection: Binding<Color>, supportsOpacity: Bool = true, @ViewBuilder label: () -> Label) {
        self.selection = selection
        self.supportsOpacity = supportsOpacity
        self.label = label()
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let selection = self.selection
        let well = RNode(.hosted(make: {
            let w = _ColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 24))
            w.target = w
            w.action = #selector(_ColorWell._changed(_:))
            return w
        }, update: { v in
            guard let w = v as? _ColorWell else { return }
            w.color = selection.wrappedValue.nsColor
            w.onChange = { selection.wrappedValue = Color(nsColor: $0) }
        }))
        let framed = RNode(.frame(width: 44, height: 24, minWidth: nil, maxWidth: nil, minHeight: nil, maxHeight: nil,
                                  alignment: .center), children: [well])
        return RNode(.stack(.horizontal, _LayoutEngine.defaultSpacing, alignment: 0), children: [cx.resolve(label, at: 0), framed])
    }
}

extension ColorPicker where Label == Text {
    public init(_ titleKey: LocalizedStringKey, selection: Binding<Color>, supportsOpacity: Bool = true) {
        self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(titleKey) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, selection: Binding<Color>, supportsOpacity: Bool = true) {
        self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(title) }
    }
}

// ---- links

/// A control that opens an address in the browser or the app for it.
public struct Link<Label: View>: View {
    let destination: URL
    let label: Label
    public init(destination: URL, @ViewBuilder label: () -> Label) {
        self.destination = destination
        self.label = label()
    }
    public var body: some View {
        let url = destination
        return Button(action: { NSWorkspace.shared.open(url) }) { label }.buttonStyle(.link)
    }
}

extension Link where Label == Text {
    public init(_ titleKey: LocalizedStringKey, destination: URL) {
        self.init(destination: destination) { Text(titleKey) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, destination: URL) {
        self.init(destination: destination) { Text(title) }
    }
}

// ---- images from an address

/// Where an AsyncImage's loading is.
public enum AsyncImagePhase {
    case empty
    case success(Image)
    case failure(Error)
    public var image: Image? { if case .success(let i) = self { return i } else { return nil } }
    public var error: Error? { if case .failure(let e) = self { return e } else { return nil } }
}

/// An image loaded from an address. Ferry reads files at once; other
/// addresses show the empty phase.
public struct AsyncImage<Content: View>: View {
    let url: URL?
    let scale: CGFloat
    let content: (AsyncImagePhase) -> Content
    public init(url: URL?, scale: CGFloat = 1, transaction: Transaction = Transaction(),
                @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.scale = scale
        self.content = content
    }
    var _phase: AsyncImagePhase {
        guard let url, url.isFileURL else { return .empty }
        if let img = NSImage(contentsOf: url) { return .success(Image(nsImage: img)) }
        return .failure(CocoaError(.fileReadCorruptFile))
    }
    public var body: some View { content(_phase) }
}

// ---- scroll readers

/// Scrolls to a view by its identity, its id or its ForEach element's,
/// in the innermost scroll view around it (freemac 1.415).
public struct ScrollViewProxy {
    weak var _host: HostCore?
    public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {
        _host?.scrollTo(AnyHashable(id), anchor: anchor)
    }
}

public struct ScrollViewReader<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    public var content: (ScrollViewProxy) -> Content
    public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) { self.content = content }
    func _resolve(_ cx: ResolveContext) -> RNode {
        cx.resolve(content(ScrollViewProxy(_host: cx.hostIfAny)), at: 0)
    }
}

// ---- drag gestures

public struct DragGesture: Gesture {
    public struct Value: Equatable {
        public var time: Date
        public var location: CGPoint
        public var startLocation: CGPoint
        public var translation: CGSize {
            CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
        }
        public var velocity: CGSize { .zero }
        public var predictedEndLocation: CGPoint { location }
        public var predictedEndTranslation: CGSize { translation }
    }
    public typealias Body = Never
    public var minimumDistance: CGFloat
    public var coordinateSpace: CoordinateSpace
    public init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace = .local) {
        self.minimumDistance = minimumDistance
        self.coordinateSpace = coordinateSpace
    }
}

/// A gesture that calls back as its value changes.
public struct _ChangedGesture<Content: Gesture>: Gesture {
    public typealias Value = Content.Value
    public typealias Body = Never
    let content: Content
    let action: (Content.Value) -> Void
}

extension Gesture where Value: Equatable {
    public func onChanged(_ action: @escaping (Value) -> Void) -> _ChangedGesture<Self> {
        _ChangedGesture(content: self, action: action)
    }
}

// ---- layouts

/// How Ferry lays out a layout's views.
protocol _FerryLayout { func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode }

@frozen public struct HStackLayout: Layout, _FerryLayout {
    public var alignment: VerticalAlignment
    public var spacing: CGFloat?
    @inlinable public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode {
        _HStackLayout(alignment: alignment, spacing: spacing)._resolve(content, cx)
    }
}

@frozen public struct VStackLayout: Layout, _FerryLayout {
    public var alignment: HorizontalAlignment
    public var spacing: CGFloat?
    @inlinable public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode {
        _VStackLayout(alignment: alignment, spacing: spacing)._resolve(content, cx)
    }
}

@frozen public struct ZStackLayout: Layout, _FerryLayout {
    public var alignment: Alignment
    @inlinable public init(alignment: Alignment = .center) { self.alignment = alignment }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode { RNode(.zstack(alignment), children: [content]) }
}

/// Any layout, so that a view can change layouts without changing type.
///
/// One word, a box holding the layout, as Mac apps built against SwiftUI
/// expect: they keep and copy the value themselves (freemac 1.399: CodeEdit).
@frozen public struct AnyLayout: Layout, _FerryLayout {
    @usableFromInline var storage: _AnyLayoutBox
    public init<L: Layout>(_ layout: L) { storage = _AnyLayoutBox(layout) }
    var base: any Layout { storage.base }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode { _resolveAnyLayout(base, content, cx) }
}

/// The layout an AnyLayout holds.
@usableFromInline final class _AnyLayoutBox {
    let base: any Layout
    init(_ base: any Layout) { self.base = base }
}

/// The root that lays a layout's views out.
@frozen public struct _LayoutRoot<L: Layout>: _VariadicView_ViewRoot, _PrimitiveRoot {
    public typealias Body = Never
    @usableFromInline var layout: L
    @inlinable public init(_ layout: L) { self.layout = layout }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode {
        if let l = layout as? _FerryLayout { return l._resolve(content, cx) }
        return _customLayoutNode(layout, content)
    }
}

extension Layout {
    @_alwaysEmitIntoClient
    public func callAsFunction<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        _VariadicView.Tree(_LayoutRoot(self)) { content() }
    }
}

/// The first of its views that fits: Ferry shows the first. An app built
/// for a Mac makes one inline, as a tree of a _SizeFittingRoot (the axes)
/// and its views, so Ferry's has the same two parts in the same order.
@frozen public struct ViewThatFits<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var _tree: _VariadicView.Tree<_SizeFittingRoot, Content>
    @inlinable public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) {
        _tree = .init(_SizeFittingRoot(axes: axes)) { content() }
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = cx.resolve(_tree.content, at: 0)
        let all = n.flattened
        return all.first ?? n
    }
}

/// The root of a ViewThatFits: the axes its views must fit along.
@frozen public struct _SizeFittingRoot: _VariadicView_UnaryViewRoot {
    public typealias Body = Never
    @usableFromInline var axes: Axis.Set
    @inlinable init(axes: Axis.Set) { self.axes = axes }
}

// ---- bindings to a collection's elements

extension Binding: Sequence where Value: MutableCollection {
    public typealias Element = Binding<Value.Element>
    public typealias Iterator = IndexingIterator<Binding<Value>>
    public typealias SubSequence = Slice<Binding<Value>>
}

extension Binding: Collection where Value: MutableCollection {
    public typealias Index = Value.Index
    public typealias Indices = Value.Indices
    public var startIndex: Value.Index { wrappedValue.startIndex }
    public var endIndex: Value.Index { wrappedValue.endIndex }
    public var indices: Value.Indices { wrappedValue.indices }
    public func index(after i: Value.Index) -> Value.Index { wrappedValue.index(after: i) }
    public func formIndex(after i: inout Value.Index) { wrappedValue.formIndex(after: &i) }
    public subscript(position: Value.Index) -> Binding<Value.Element> {
        let base = self
        return Binding<Value.Element>(get: { base.wrappedValue[position] },
                                      set: { base.wrappedValue[position] = $0 })
    }
}

extension Binding: BidirectionalCollection where Value: BidirectionalCollection, Value: MutableCollection {
    public func index(before i: Value.Index) -> Value.Index { wrappedValue.index(before: i) }
    public func formIndex(before i: inout Value.Index) { wrappedValue.formIndex(before: &i) }
}

extension Binding: RandomAccessCollection where Value: MutableCollection, Value: RandomAccessCollection {}

extension Binding: Identifiable where Value: Identifiable {
    public var id: Value.ID { wrappedValue.id }
}

extension MutableCollection {
    /// Moves the elements at the offsets to before the destination offset.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var elements = Array(self)
        let moving = source.map { elements[$0] }
        let before = source.filter { $0 < destination }.count
        for i in source.sorted(by: >) { elements.remove(at: i) }
        elements.insert(contentsOf: moving, at: destination - before)
        var i = startIndex
        for e in elements { self[i] = e; formIndex(after: &i) }
    }
}

extension RangeReplaceableCollection where Self: MutableCollection {
    /// Removes the elements at the offsets.
    public mutating func remove(atOffsets offsets: IndexSet) {
        for o in offsets.sorted(by: >) { remove(at: index(startIndex, offsetBy: o)) }
    }
}

// ---- a variadic child's traits

extension _VariadicView_Children.Element {
    public subscript<Trait: _ViewTraitKey>(key: Trait.Type) -> Trait.Value { Trait.defaultValue }
}

// ---- the older text field, secure field and list initializers

extension TextField {
    public init(text: Binding<String>, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
        self.init(prompt?.string ?? "", text: text, secure: false)
    }
}

extension TextField where Label == Text {
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>,
                onEditingChanged: @escaping (Bool) -> Void, onCommit: @escaping () -> Void) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
    public init<S: StringProtocol>(_ title: S, text: Binding<String>,
                                   onEditingChanged: @escaping (Bool) -> Void, onCommit: @escaping () -> Void) {
        self.init(String(title), text: text, secure: false)
    }
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, axis: Axis) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, axis: Axis) {
        self.init(String(title), text: text, secure: false)
    }
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?, axis: Axis) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
    public init<V>(_ titleKey: LocalizedStringKey, value: Binding<V>, formatter: Formatter,
                   onEditingChanged: @escaping (Bool) -> Void, onCommit: @escaping () -> Void) {
        let text = Binding<String>(get: { formatter.string(for: value.wrappedValue) ?? "" },
                                   set: { s in
                                       var obj: AnyObject?
                                       if formatter.getObjectValue(&obj, for: s, errorDescription: nil),
                                          let v = obj as? V { value.wrappedValue = v }
                                   })
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text, secure: false)
    }
}

/// The text a formatter shows for a value, and a value read back through
/// it: what doesn't read leaves the value as it was.
func formattedText<V>(_ value: Binding<V>, _ formatter: Formatter) -> Binding<String> {
    Binding<String>(get: { formatter.string(for: value.wrappedValue) ?? "" },
                    set: { s in
                        var obj: AnyObject?
                        if formatter.getObjectValue(&obj, for: s, errorDescription: nil),
                           let v = obj as? V { value.wrappedValue = v }
                    })
}

extension TextField {
    public init<V>(value: Binding<V>, formatter: Formatter, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
        self.init(prompt?.string ?? titleOf(label()), text: formattedText(value, formatter), secure: false)
    }
}

extension TextField where Label == Text {
    public init<V>(_ titleKey: LocalizedStringKey, value: Binding<V>, formatter: Formatter) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: formattedText(value, formatter), secure: false)
    }
    public init<V>(_ titleKey: LocalizedStringKey, value: Binding<V>, formatter: Formatter, prompt: Text?) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: formattedText(value, formatter), secure: false)
    }
    @_disfavoredOverload
    public init<S: StringProtocol, V>(_ title: S, value: Binding<V>, formatter: Formatter) {
        self.init(String(title), text: formattedText(value, formatter), secure: false)
    }
    @_disfavoredOverload
    public init<S: StringProtocol, V>(_ title: S, value: Binding<V>, formatter: Formatter, prompt: Text?) {
        self.init(String(title), text: formattedText(value, formatter), secure: false)
    }
}

extension SecureField where Label == Text {
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, onCommit: @escaping () -> Void) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), text: text)
    }
}

extension List {
    /// A list whose rows can be chosen: a click chooses one (freemac 1.286).
    public init(selection: Binding<Set<SelectionValue>>?, @ViewBuilder content: () -> Content) {
        self.content = content()
        if let selection {
            isSelected = { t in selection.wrappedValue.contains { _unwrapped(AnyHashable($0)) == _unwrapped(t) } }
            select = { t in if let v = (t.base as? SelectionValue) ?? (_unwrapped(t).base as? SelectionValue) { selection.wrappedValue = [v] } }
        }
    }
    public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.content = content()
        isSelected = { t in _unwrapped(AnyHashable(selection.wrappedValue)) == _unwrapped(t) }
        select = { t in if let v = (t.base as? SelectionValue) ?? (_unwrapped(t).base as? SelectionValue) { selection.wrappedValue = v } }
    }
    public init(selection: Binding<SelectionValue?>?, @ViewBuilder content: () -> Content) {
        self.content = content()
        if let selection {
            isSelected = { t in selection.wrappedValue.map { _unwrapped(AnyHashable($0)) == _unwrapped(t) } ?? false }
            select = { t in if let v = (t.base as? SelectionValue) ?? (_unwrapped(t).base as? SelectionValue) { selection.wrappedValue = v } }
        }
    }
}

// ---- view controllers inside SwiftUI

/// A view that wraps an AppKit view controller, as NSViewRepresentable
/// wraps a view.
public protocol NSViewControllerRepresentable: View where Body == Never {
    associatedtype NSViewControllerType: NSViewController
    associatedtype Coordinator = Void
    typealias Context = NSViewControllerRepresentableContext<Self>

    func makeNSViewController(context: Context) -> NSViewControllerType
    func updateNSViewController(_ nsViewController: NSViewControllerType, context: Context)
    static func dismantleNSViewController(_ nsViewController: NSViewControllerType, coordinator: Coordinator)
    func sizeThatFits(_ proposal: ProposedViewSize, nsViewController: NSViewControllerType, context: Context) -> CGSize?
    static func _layoutOptions(_ provider: NSViewControllerType) -> _PlatformViewRepresentableLayoutOptions
    func makeCoordinator() -> Coordinator
    func _identifiedViewTree(in nsViewController: NSViewControllerType) -> _IdentifiedViewTree
    static var _invalidatesSizeOnConstraintChanges: Bool { get }
}

public struct NSViewControllerRepresentableContext<Representable: NSViewControllerRepresentable> {
    public let coordinator: Representable.Coordinator
    public var environment: EnvironmentValues
}

extension NSViewControllerRepresentable where Coordinator == Void {
    public func makeCoordinator() {}
}

extension NSViewControllerRepresentable {
    public static func dismantleNSViewController(_ nsViewController: NSViewControllerType, coordinator: Coordinator) {}
    public func sizeThatFits(_ proposal: ProposedViewSize, nsViewController: NSViewControllerType, context: Context) -> CGSize? { nil }
    public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs { _ViewListOutputs() }
    public static func _layoutOptions(_ provider: NSViewControllerType) -> _PlatformViewRepresentableLayoutOptions { [] }
    public func _identifiedViewTree(in nsViewController: NSViewControllerType) -> _IdentifiedViewTree { .empty }
    public static var _invalidatesSizeOnConstraintChanges: Bool { true }
    public var body: Never { fatalError("\(Self.self) is drawn by AppKit; it has no body") }

    /// The node for the controller's view; the controller and coordinator
    /// live in the place's slot.
    /// The node, from a copy of the representable with its @EnvironmentObject,
    /// @Binding and the like filled in for this place, so its coordinator and
    /// views see them (freemac 1.399: CodeEdit's file browser).
    func _hostedNode(_ cx: ResolveContext) -> RNode {
        cx.attached(self)._hostedNodeAttached(cx)
    }

    func _hostedNodeAttached(_ cx: ResolveContext) -> RNode {
        let slot = cx.host.slot(cx.path)
        let box: _CoordinatorBox<Coordinator>
        if let b = slot.values[-2] as? _CoordinatorBox<Coordinator> {
            box = b
        } else {
            box = _CoordinatorBox(makeCoordinator())
            slot.values[-2] = box
        }
        cx.host.visited.insert(cx.path)
        let context = NSViewControllerRepresentableContext<Self>(coordinator: box.value, environment: cx.environment)
        let made: () -> NSViewControllerType
        if let c = slot.values[-14] as? NSViewControllerType {
            made = { c }
        } else {
            made = {
                let c = self.makeNSViewController(context: context)
                slot.values[-14] = c
                return c
            }
        }
        return RNode(.hosted(make: { made().view },
                             update: { _ in
                                 if let c = slot.values[-14] as? NSViewControllerType {
                                     self.updateNSViewController(c, context: context)
                                 }
                             }))
    }
}
