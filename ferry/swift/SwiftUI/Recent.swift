// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI as macOS 14 to 26 declare it (freemac 1.282), for apps built
// with those SDKs: what Maccy, the clipboard manager, reaches for. Written
// for Ferry from the names and shapes Apple's SwiftUI documentation gives.
//   onChange(of:initial:)     the two-value and no-value forms
//   onKeyPress, onExitCommand keys pressed while the window is in front
//   TabView, tabItem          a row of tabs over the chosen tab's views
//   onGeometryChange          what a view is told of its size as it changes
//   ScenePhase, LayoutDirection, the newer drag and drop sessions, the
//   newer task modifiers, UnevenRoundedRectangle, background(_:in:), and
//   the attributes SwiftUI adds to AttributedString.
// What Ferry draws one way only is taken and changes nothing.
import AppKit
import Foundation
import UniformTypeIdentifiers

// ---- onChange(of:initial:)

/// The value a view's onChange last saw.
final class _ChangeBox { var value: Any? }

extension View {
    /// Calls the action with the old and the new value when the value
    /// changes (and, with initial, once when the view appears).
    public func onChange<V: Equatable>(of value: V, initial: Bool = false,
                                       _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
        _wrap { n, cx in
            let slot = cx.host.slot(cx.path)
            cx.host.visited.insert(cx.path)
            let box = (slot.values[-21] as? _ChangeBox) ?? _ChangeBox()
            slot.values[-21] = box
            if let old = box.value as? V {
                if old != value {
                    box.value = value
                    cx.host.appearHandlers.append { action(old, value) }
                }
            } else {
                box.value = value
                if initial { cx.host.appearHandlers.append { action(value, value) } }
            }
            return n
        }
    }

    /// Calls the action when the value changes (and, with initial, once
    /// when the view appears).
    public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        onChange(of: value, initial: initial) { (_: V, _: V) in action() }
    }
}

// ---- keys

/// A key the user pressed, as a view's onKeyPress is told of it.
public struct KeyPress: Sendable {
    /// Whether a key went down, went down again as it was held, or came up.
    public struct Phases: OptionSet, Hashable, Sendable, CustomDebugStringConvertible {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let down = Phases(rawValue: 1 << 0)
        public static let `repeat` = Phases(rawValue: 1 << 1)
        public static let up = Phases(rawValue: 1 << 2)
        public static let all = Phases(rawValue: 7)
        public var debugDescription: String { "KeyPress.Phases(rawValue: \(rawValue))" }
    }
    /// Whether the view dealt with the key, or it should go on to others.
    public enum Result: Sendable {
        case handled, ignored
    }
    public var phase: Phases
    public var key: KeyEquivalent
    public var characters: String
    public var modifiers: EventModifiers
    public init(phase: Phases, key: KeyEquivalent, characters: String, modifiers: EventModifiers) {
        self.phase = phase
        self.key = key
        self.characters = characters
        self.modifiers = modifiers
    }
}

/// A view's handler of keys, as its window is told of them.
struct _KeyHandler {
    let phases: KeyPress.Phases
    let accepts: (KeyPress) -> Bool
    let action: (KeyPress) -> KeyPress.Result
}

extension HostCore {
    /// Gives a key the window was sent to the views' handlers, the innermost
    /// first; true if one of them dealt with it.
    func handleKey(_ event: NSEvent) -> Bool {
        guard !keyHandlers.isEmpty, let chars = event.charactersIgnoringModifiers, let first = chars.first else { return false }
        let phase: KeyPress.Phases = event.type == .keyUp ? .up : (event.isARepeat ? .repeat : .down)
        var mods: EventModifiers = []
        let f = event.modifierFlags
        if f.contains(.shift) { mods.insert(.shift) }
        if f.contains(.control) { mods.insert(.control) }
        if f.contains(.option) { mods.insert(.option) }
        if f.contains(.command) { mods.insert(.command) }
        if f.contains(.capsLock) { mods.insert(.capsLock) }
        let press = KeyPress(phase: phase, key: KeyEquivalent(first), characters: event.characters ?? chars, modifiers: mods)
        for h in keyHandlers where h.phases.contains(phase) && h.accepts(press) {
            if h.action(press) == .handled { return true }
        }
        return false
    }

    /// Starts listening to the keys sent to the window this host is in.
    func listenToKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, let window = self.container?.window, event.window === window else { return event }
            return self.handleKey(event) ? nil : event
        }
    }
}

extension View {
    func _onKey(_ phases: KeyPress.Phases, _ accepts: @escaping (KeyPress) -> Bool,
                _ action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
        _wrap { n, cx in
            cx.host.keyHandlers.append(_KeyHandler(phases: phases, accepts: accepts, action: action))
            cx.host.listenToKeys()
            return n
        }
    }

    /// Calls the action with each key pressed in one of the phases.
    public func onKeyPress(phases: KeyPress.Phases = [.down, .repeat], action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
        _onKey(phases, { _ in true }, action)
    }
    /// Calls the action when the key is pressed.
    public func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View {
        _onKey([.down, .repeat], { $0.key == key }) { _ in action() }
    }
    public func onKeyPress(_ key: KeyEquivalent, phases: KeyPress.Phases, action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
        _onKey(phases, { $0.key == key }, action)
    }
    public func onKeyPress(keys: Set<KeyEquivalent>, phases: KeyPress.Phases = [.down, .repeat],
                           action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
        _onKey(phases, { keys.contains($0.key) }, action)
    }
    public func onKeyPress(characters: CharacterSet, phases: KeyPress.Phases = [.down, .repeat],
                           action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
        _onKey(phases, { $0.characters.unicodeScalars.allSatisfy { characters.contains($0) } }, action)
    }
    /// Calls the action when Escape is pressed.
    public func onExitCommand(perform action: (() -> Void)?) -> some View {
        _onKey([.down], { $0.key == .escape }) { _ in
            guard let action else { return .ignored }
            action()
            return .handled
        }
    }
}

// ---- tabs

/// Views shown one at a time, chosen with a row of tabs. Each tab is named
/// by its view's tabItem, and told apart by its tag (or where it is).
public struct TabView<SelectionValue: Hashable, Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let selection: Binding<SelectionValue>?
    let content: Content

    public init(selection: Binding<SelectionValue>?, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    /// Tabs given as Tab values (macOS 15).
    public init<C: TabContent>(@TabContentBuilder<Never> content: () -> C)
        where SelectionValue == Never, Content == TabContentBuilder<Never>.Content<C> {
        self.selection = nil
        self.content = TabContentBuilder<Never>.Content(content())
    }

    func _resolve(_ cx: ResolveContext) -> RNode {
        let nodes = _views(of: content).enumerated().map { cx.resolve($0.element, at: $0.offset + 1) }
        guard !nodes.isEmpty else { return RNode(.empty) }
        let labels = nodes.enumerated().map { $0.element._tabLabel ?? "Tab \($0.offset + 1)" }
        let tags = nodes.enumerated().map { $0.element._firstTag ?? AnyHashable($0.offset) }
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        let kept = (slot.values[-22] as? StateLocation<Int>) ?? {
            let l = StateLocation(0)
            if let host = cx.hostIfAny { l.onChange.append { [weak host] in host?.invalidate() } }
            slot.values[-22] = l
            return l
        }()
        var index = min(kept.value, nodes.count - 1)
        if let selection, let i = tags.firstIndex(of: AnyHashable(selection.wrappedValue)) { index = i }
        let choose: (Int) -> Void = { [selection] i in
            guard i >= 0, i < tags.count else { return }
            if let selection, let v = tags[i].base as? SelectionValue { selection.wrappedValue = v }
            kept.set(i)
        }
        let picker = RNode(.picker("", labels, index, choose, segmented: true))
        picker.path = cx.path + "/tabs"
        return RNode(.stack(.vertical, 8, alignment: 0), children: [picker, nodes[index]])
    }
}

extension TabView where SelectionValue == Int {
    public init(@ViewBuilder content: () -> Content) {
        self.selection = nil
        self.content = content()
    }
}

extension RNode {
    /// The name a tabItem gave the view, here or in a view it holds.
    var _tabLabel: String? {
        if let tabLabel { return tabLabel }
        for c in children { if let l = c._tabLabel { return l } }
        return nil
    }
    /// The tag a view was given, here or in a view it holds.
    var _firstTag: AnyHashable? {
        if let tag { return tag }
        for c in children { if let t = c._firstTag { return t } }
        return nil
    }
}

extension View {
    /// The name the view's tab shows in a TabView.
    public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View {
        let l = label()
        return _wrap { n, cx in
            let words = cx.child("tabItem").resolve(l).allText
            n.tabLabel = words.isEmpty ? nil : words
            return n
        }
    }
}

// ---- geometry

/// Calls an action with a value worked out from a view's size, when the
/// view is first laid out and whenever the value changes after: what
/// onGeometryChange(for:of:action:) makes. As on a Mac it holds the two
/// closures.
@frozen public struct _GeometryActionModifier<Value: Equatable>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @usableFromInline var value: (GeometryProxy) -> Value
    @usableFromInline var action: (Value) -> Void
    public init(value: @escaping (GeometryProxy) -> Value, action: @escaping (Value) -> Void) {
        self.value = value
        self.action = action
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let inner = cx.resolve(content, at: 0)
        let slot = cx.host.slot(cx.path)
        cx.host.visited.insert(cx.path)
        let box = (slot.values[-23] as? _ChangeBox) ?? _ChangeBox()
        slot.values[-23] = box
        let value = value, action = action
        let watcher = RNode(.geometry({ size in
            let v = value(GeometryProxy(size: size))
            if let old = box.value as? Value, old == v { return }
            box.value = v
            DispatchQueue.main.async { action(v) }
        }))
        return RNode(.layered(primary: 0, alignment: .center), children: [inner, watcher])
    }
}

extension View {
    /// Calls the action with a value worked out from the view's size, as it changes.
    public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                               action: @escaping (_ newValue: T) -> Void) -> some View {
        modifier(_GeometryActionModifier(value: transform, action: action))
    }
    public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                               action: @escaping (_ oldValue: T, _ newValue: T) -> Void) -> some View {
        var last: T?
        return modifier(_GeometryActionModifier(value: transform) { v in
            action(last ?? v, v)
            last = v
        })
    }
}

/// Where a frame is measured from, as newer SDKs write it: a type for each.
public protocol CoordinateSpaceProtocol {
    var coordinateSpace: CoordinateSpace { get }
}
public struct LocalCoordinateSpace: CoordinateSpaceProtocol {
    public init() {}
    public var coordinateSpace: CoordinateSpace { .local }
}
public struct GlobalCoordinateSpace: CoordinateSpaceProtocol {
    public init() {}
    public var coordinateSpace: CoordinateSpace { .global }
}
public struct NamedCoordinateSpace: CoordinateSpaceProtocol, Equatable {
    let name: AnyHashable
    public var coordinateSpace: CoordinateSpace { .named(name) }
}
extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace {
    public static var local: LocalCoordinateSpace { LocalCoordinateSpace() }
}
extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace {
    public static var global: GlobalCoordinateSpace { GlobalCoordinateSpace() }
}
extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    public static func named(_ name: some Hashable) -> NamedCoordinateSpace { NamedCoordinateSpace(name: AnyHashable(name)) }
}

extension GeometryProxy {
    public func frame(in coordinateSpace: some CoordinateSpaceProtocol) -> CGRect {
        frame(in: coordinateSpace.coordinateSpace)
    }
}

extension DragGesture {
    public init(minimumDistance: CGFloat = 10, coordinateSpace: some CoordinateSpaceProtocol = .local) {
        self.init(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace.coordinateSpace)
    }
}

// ---- the scene's phase and the layout's direction

/// Whether a scene is in front, behind, or not shown.
public enum ScenePhase: Comparable, Hashable, Sendable {
    case background
    case inactive
    case active
    public static func == (a: ScenePhase, b: ScenePhase) -> Bool { a.order == b.order }
    public static func < (a: ScenePhase, b: ScenePhase) -> Bool { a.order < b.order }
    public func hash(into h: inout Hasher) { h.combine(order) }
    var order: Int {
        switch self {
        case .background: return 0
        case .inactive: return 1
        case .active: return 2
        }
    }
}

/// Which way text and stacks run.
public enum LayoutDirection: Hashable, CaseIterable, Sendable {
    case leftToRight
    case rightToLeft
}

private struct ScenePhaseKey: EnvironmentKey { static let defaultValue = ScenePhase.active }
private struct LayoutDirectionKey: EnvironmentKey { static let defaultValue = LayoutDirection.leftToRight }

extension EnvironmentValues {
    public var scenePhase: ScenePhase {
        get { self[ScenePhaseKey.self] }
        set { self[ScenePhaseKey.self] = newValue }
    }
    public var layoutDirection: LayoutDirection {
        get { self[LayoutDirectionKey.self] }
        set { self[LayoutDirectionKey.self] = newValue }
    }
}

// ---- drag and drop sessions (macOS 26); Ferry tells them nothing

/// What may be done with what a view's drag carries.
public struct DragConfiguration: Sendable {
    public struct OperationsWithinApp: Sendable {
        public var allowCopy: Bool
        public var allowMove: Bool
        public var allowDelete: Bool
        public init(allowCopy: Bool = true, allowMove: Bool = true, allowDelete: Bool = false) {
            self.allowCopy = allowCopy
            self.allowMove = allowMove
            self.allowDelete = allowDelete
        }
    }
    public struct OperationsOutsideApp: Sendable {
        public var allowCopy: Bool
        public var allowMove: Bool
        public var allowDelete: Bool
        public init(allowCopy: Bool = true, allowMove: Bool = false, allowDelete: Bool = false) {
            self.allowCopy = allowCopy
            self.allowMove = allowMove
            self.allowDelete = allowDelete
        }
    }
    public var operationsWithinApp: OperationsWithinApp
    public var operationsOutsideApp: OperationsOutsideApp
    public init(operationsWithinApp: OperationsWithinApp = .init(), operationsOutsideApp: OperationsOutsideApp = .init()) {
        self.operationsWithinApp = operationsWithinApp
        self.operationsOutsideApp = operationsOutsideApp
    }
}

/// A drag that started in a view.
public struct DragSession {
    public enum Phase {
        case initial
        case active
        case ended(DropOperation)
        case dataTransferCompleted
    }
    public var phase: Phase { .initial }
}

/// A drag over a view.
public struct DropSession {
    public enum Phase {
        case entering
        case active
        case exiting
        case ended(DropOperation)
        case dataTransferCompleted
    }
    public var phase: Phase { .entering }
    public var location: CGPoint { .zero }
    public var size: CGSize { .zero }
}

extension View {
    public func dragConfiguration(_ configuration: DragConfiguration) -> some View { self }
    public func onDragSessionUpdated(_ onUpdate: @escaping (DragSession) -> Void) -> some View { self }
    public func onDropSessionUpdated(_ onUpdate: @escaping (DropSession) -> Void) -> some View { self }
    public func onDrag<V: View>(_ data: @escaping () -> NSItemProvider, @ViewBuilder preview: () -> V) -> some View {
        onDrag(data)
    }
}

// ---- tasks as macOS 26 makes them

/// Runs an action while the view is there, as task(name:priority:_:) makes it.
public struct _TaskModifier2: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    let base: _TaskModifier
    @available(macOS 15, *)
    public init(name: String, executorPreference: (any TaskExecutor)?, priority: TaskPriority,
                action: __owned @escaping @isolated(any) () async -> Void) {
        let box = _Unchecked(action)
        base = _TaskModifier(priority: priority, action: { await box.value() })
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode { base._resolve(content, cx) }
}

/// Runs an action while the view is there, again when the id changes.
public struct _TaskValueModifier2<Value: Equatable>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    let base: _TaskValueModifier<Value>
    @available(macOS 15, *)
    public init(id: Value, name: String, executorPreference: (any TaskExecutor)?, priority: TaskPriority,
                action: __owned @escaping @isolated(any) () async -> Void) {
        let box = _Unchecked(action)
        base = _TaskValueModifier(value: id, priority: priority, action: { await box.value() })
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode { base._resolve(content, cx) }
}

/// A view's tag as macOS 26 writes it.
public struct _TagTraitWritingModifier<V: Hashable>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    let tag: V
    public init(tag: V) { self.tag = tag }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        if n.tag == nil { n.tag = AnyHashable(tag) }
        return n
    }
}

// ---- animations and transactions

/// When an animation's completion is called.
public struct AnimationCompletionCriteria: Hashable, Sendable {
    let _raw: Int
    public static let logicallyComplete = AnimationCompletionCriteria(_raw: 0)
    public static let removed = AnimationCompletionCriteria(_raw: 1)
}

/// Runs the body, as a change made with the animation, then the completion
/// once the change has been drawn to its end. One that repeats for ever
/// never ends, so its completion is not called (freemac 1.437; before, it
/// was called after the first run).
public func withAnimation<Result>(_ animation: Animation? = .default, completionCriteria: AnimationCompletionCriteria = .logicallyComplete,
                                  _ body: () throws -> Result, completion: @escaping () -> Void) rethrows -> Result {
    let r = try withAnimation(animation, body)
    if let animation, animation.box.repeats == 0 { return r }
    // once the change has been drawn to its end (freemac 1.426)
    let wait = animation.map { $0.box.delay + _Animator.length($0) } ?? 0
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { completion() }
    return r
}

/// Runs the body, as a change made with the transaction.
public func withTransaction<Result>(_ transaction: Transaction, _ body: () throws -> Result) rethrows -> Result {
    try body()
}

public func withTransaction<R, V>(_ keyPath: WritableKeyPath<Transaction, V>, _ value: V, _ body: () throws -> R) rethrows -> R {
    try body()
}

// ---- shapes and styles

/// The radius of each corner of a rectangle.
@frozen public struct RectangleCornerRadii: Equatable, Sendable {
    public var topLeading: CGFloat
    public var bottomLeading: CGFloat
    public var bottomTrailing: CGFloat
    public var topTrailing: CGFloat
    @inlinable public init(topLeading: CGFloat = 0, bottomLeading: CGFloat = 0, bottomTrailing: CGFloat = 0, topTrailing: CGFloat = 0) {
        self.topLeading = topLeading
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
        self.topTrailing = topTrailing
    }
    public init(topLeft: CGFloat = 0, topRight: CGFloat = 0, bottomRight: CGFloat = 0, bottomLeft: CGFloat = 0) {
        self.init(topLeading: topLeft, bottomLeading: bottomLeft, bottomTrailing: bottomRight, topTrailing: topRight)
    }
}

/// A rectangle whose corners are each rounded by a radius of their own.
@frozen public struct UnevenRoundedRectangle: Shape {
    public var cornerRadii: RectangleCornerRadii
    public var style: RoundedCornerStyle
    @inlinable public init(cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle = .continuous) {
        self.cornerRadii = cornerRadii
        self.style = style
    }
    @inlinable public init(topLeadingRadius: CGFloat = 0, bottomLeadingRadius: CGFloat = 0, bottomTrailingRadius: CGFloat = 0,
                           topTrailingRadius: CGFloat = 0, style: RoundedCornerStyle = .continuous) {
        self.init(cornerRadii: RectangleCornerRadii(topLeading: topLeadingRadius, bottomLeading: bottomLeadingRadius,
                                                    bottomTrailing: bottomTrailingRadius, topTrailing: topTrailingRadius),
                  style: style)
    }
    public func path(in r: CGRect) -> Path {
        let limit = min(r.width, r.height) / 2
        let tl = min(cornerRadii.topLeading, limit), tr = min(cornerRadii.topTrailing, limit)
        let br = min(cornerRadii.bottomTrailing, limit), bl = min(cornerRadii.bottomLeading, limit)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + tr), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        p.addQuadCurve(to: CGPoint(x: r.maxX - br, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - bl), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        p.addQuadCurve(to: CGPoint(x: r.minX + tl, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

extension UnevenRoundedRectangle: InsettableShape {
    public func inset(by amount: CGFloat) -> some InsettableShape { _Inset(base: self, amount: amount) }
    @usableFromInline struct _Inset: InsettableShape {
        var base: UnevenRoundedRectangle
        var amount: CGFloat
        @usableFromInline func path(in rect: CGRect) -> Path {
            var b = base
            b.cornerRadii = RectangleCornerRadii(topLeading: max(b.cornerRadii.topLeading - amount, 0),
                                                 bottomLeading: max(b.cornerRadii.bottomLeading - amount, 0),
                                                 bottomTrailing: max(b.cornerRadii.bottomTrailing - amount, 0),
                                                 topTrailing: max(b.cornerRadii.topTrailing - amount, 0))
            return b.path(in: rect.insetBy(dx: amount, dy: amount))
        }
        @usableFromInline func inset(by more: CGFloat) -> Self { var c = self; c.amount += more; return c }
    }
}

/// A view filled with a style in a shape, behind it: what background(_:in:fillStyle:) makes.
@frozen public struct _BackgroundShapeModifier<Style: ShapeStyle, Bounds: Shape>: ViewModifier {
    public var style: Style
    public var shape: Bounds
    public var fillStyle: FillStyle
    @inlinable public init(style: Style, shape: Bounds, fillStyle: FillStyle) {
        self.style = style
        self.shape = shape
        self.fillStyle = fillStyle
    }
    public func body(content: Content) -> some View {
        content.background(shape.fill(style, style: fillStyle))
    }
}

/// The same, for a shape that can be inset.
@frozen public struct _InsettableBackgroundShapeModifier<Style: ShapeStyle, Bounds: InsettableShape>: ViewModifier {
    public var style: Style
    public var shape: Bounds
    public var fillStyle: FillStyle
    @inlinable public init(style: Style, shape: Bounds, fillStyle: FillStyle) {
        self.style = style
        self.shape = shape
        self.fillStyle = fillStyle
    }
    public func body(content: Content) -> some View {
        content.background(shape.fill(style, style: fillStyle))
    }
}

extension View {
    public func background<S: ShapeStyle, T: Shape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
        modifier(_BackgroundShapeModifier(style: style, shape: shape, fillStyle: fillStyle))
    }
    @inlinable public func background<S: ShapeStyle, T: InsettableShape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
        modifier(_InsettableBackgroundShapeModifier(style: style, shape: shape, fillStyle: fillStyle))
    }
    public func background<T: Shape>(in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
        modifier(_BackgroundShapeModifier(style: BackgroundStyle(), shape: shape, fillStyle: fillStyle))
    }
}

/// The fill of a control's or a shape's background, as macOS 14's .fill.
public struct FillShapeStyle: ShapeStyle {
    public init() {}
}
extension FillShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { Color(nsColor: NSColor.labelColor.withAlphaComponent(0.08)) }
}
extension ShapeStyle where Self == FillShapeStyle {
    public static var fill: FillShapeStyle { FillShapeStyle() }
}

/// A style drawn at one of the lesser levels: someStyle.secondary.
@frozen public struct HierarchicalShapeStyleModifier<Base: ShapeStyle>: ShapeStyle {
    @usableFromInline var base: Base
    @usableFromInline var level: Int
    @inlinable init(base: Base, level: Int) {
        self.base = base
        self.level = level
    }
}
extension HierarchicalShapeStyleModifier: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? {
        guard let c = SwiftUI._color(of: base, env) else { return nil }
        let alpha: [Double] = [1, 0.5, 0.25, 0.1, 0.05]
        return c.opacity(alpha[max(0, min(level, alpha.count - 1))])
    }
}
extension ShapeStyle {
    @inlinable public var secondary: HierarchicalShapeStyleModifier<Self> { HierarchicalShapeStyleModifier(base: self, level: 1) }
    @inlinable public var tertiary: HierarchicalShapeStyleModifier<Self> { HierarchicalShapeStyleModifier(base: self, level: 2) }
    @inlinable public var quaternary: HierarchicalShapeStyleModifier<Self> { HierarchicalShapeStyleModifier(base: self, level: 3) }
    @inlinable public var quinary: HierarchicalShapeStyleModifier<Self> { HierarchicalShapeStyleModifier(base: self, level: 4) }
}

extension Color {
    /// A colour's components, in the linear sRGB space.
    @frozen public struct Resolved: Hashable, Sendable {
        public var linearRed: Float
        public var linearGreen: Float
        public var linearBlue: Float
        public var opacity: Float
        public init(colorSpace: RGBColorSpace = .sRGB, red: Float, green: Float, blue: Float, opacity: Float = 1) {
            func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : Float(pow(Double((v + 0.055) / 1.055), 2.4)) }
            linearRed = linear(red)
            linearGreen = linear(green)
            linearBlue = linear(blue)
            self.opacity = opacity
        }
    }
}

/// How a drawing group's colours are worked out.
public enum ColorRenderingMode: Hashable, Sendable {
    case nonLinear, linear, extendedLinear
}

/// Where a view's content margins go.
public struct ContentMarginPlacement: Sendable {
    let _raw: Int
    public static var automatic: ContentMarginPlacement { ContentMarginPlacement(_raw: 0) }
    public static var scrollContent: ContentMarginPlacement { ContentMarginPlacement(_raw: 1) }
    public static var scrollIndicators: ContentMarginPlacement { ContentMarginPlacement(_raw: 2) }
}

extension View {
    public func drawingGroup(opaque: Bool = false, colorMode: ColorRenderingMode = .nonLinear) -> some View { self }
    public func contentMargins(_ edges: Edge.Set = .all, _ length: CGFloat?, for placement: ContentMarginPlacement = .automatic) -> some View { self }
    public func contentMargins(_ length: CGFloat, for placement: ContentMarginPlacement = .automatic) -> some View { self }
    public func dialogSuppressionToggle(isSuppressed: Binding<Bool>) -> some View { self }
    public func fileDialogDefaultDirectory(_ defaultDirectory: URL?) -> some View { self }
}

// ---- choosing a file

/// What a view keeps of the open panel it shows.
final class _ImporterBox { var showing = false }

extension View {
    /// An open panel, shown while isPresented is true; the action is given
    /// the file chosen.
    public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                             onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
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
                        panel.allowsMultipleSelection = false
                        let answer = panel.runModal()
                        box.showing = false
                        isPresented.wrappedValue = false
                        if answer == .OK, let url = panel.url { onCompletion(.success(url)) }
                    }
                }
            }
            return n
        }
    }
}

// ---- text

extension Text {
    /// How a date is put into words.
    public struct DateStyle: Sendable {
        let _raw: Int
        public static let time = DateStyle(_raw: 0)
        public static let date = DateStyle(_raw: 1)
        public static let relative = DateStyle(_raw: 2)
        public static let offset = DateStyle(_raw: 3)
        public static let timer = DateStyle(_raw: 4)
    }

    /// A date in words, in the style given.
    public init(_ date: Date, style: DateStyle) {
        let words: String
        switch style._raw {
        case 0:
            let f = DateFormatter()
            f.dateStyle = NSDateFormatterStyle(rawValue: 0)!
            f.timeStyle = NSDateFormatterStyle(rawValue: 1)!
            words = f.string(from: date)
        case 1:
            let f = DateFormatter()
            f.dateStyle = NSDateFormatterStyle(rawValue: 3)!
            f.timeStyle = NSDateFormatterStyle(rawValue: 0)!
            words = f.string(from: date)
        default:
            let seconds = Int(abs(date.timeIntervalSinceNow))
            let h = seconds / 3600, m = (seconds / 60) % 60, s = seconds % 60
            if style._raw == 4 {
                words = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
            } else if h > 0 {
                words = "\(h) hr, \(m) min"
            } else if m > 0 {
                words = "\(m) min, \(s) sec"
            } else {
                words = "\(s) sec"
            }
        }
        self.init(storage: .verbatim(words), modifiers: [])
    }

    /// The text in a style's colour.
    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> Text {
        adding(.color(_color(of: style, EnvironmentValues())))
    }

}

// ---- the attributes SwiftUI adds to AttributedString

extension AttributeScopes {
    /// SwiftUI's attributes: a run's font, colour and underline.
    public struct SwiftUIAttributes: AttributeScope {
        public enum FontAttribute: AttributedStringKey {
            public typealias Value = Font
            public static let name = "SwiftUI.Font"
        }
        public enum ForegroundColorAttribute: AttributedStringKey {
            public typealias Value = Color
            public static let name = "SwiftUI.ForegroundColor"
        }
        public enum BackgroundColorAttribute: AttributedStringKey {
            public typealias Value = Color
            public static let name = "SwiftUI.BackgroundColor"
        }
        public enum UnderlineStyleAttribute: AttributedStringKey {
            public typealias Value = Text.LineStyle
            public static let name = "SwiftUI.UnderlineStyle"
        }
        public enum StrikethroughStyleAttribute: AttributedStringKey {
            public typealias Value = Text.LineStyle
            public static let name = "SwiftUI.StrikethroughStyle"
        }
        public let font: FontAttribute
        public let foregroundColor: ForegroundColorAttribute
        public let backgroundColor: BackgroundColorAttribute
        public let underlineStyle: UnderlineStyleAttribute
        public let strikethroughStyle: StrikethroughStyleAttribute
        public let foundation: AttributeScopes.FoundationAttributes
    }
    public var swiftUI: SwiftUIAttributes.Type { SwiftUIAttributes.self }
}

extension AttributeDynamicLookup {
    public subscript<T: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeScopes.SwiftUIAttributes, T>) -> T {
        fatalError("an attribute key is a type, not a value")
    }
}

// ---- odds and ends

/// A view made of a collection's elements, which can be changed in place.
public protocol DynamicViewContent: View {
    associatedtype Data: Collection
    var data: Data { get }
}

extension ForEach: DynamicViewContent where Content: View {}

extension ForEach where ID == Data.Element.ID, Data.Element: Identifiable {
    public static func create(_ data: Data, content: @escaping (Data.Element) -> Content) -> ForEach<Data, ID, Content> {
        ForEach(_data: data, id: { $0.id }, content: content)
    }
}

extension ForEach {
    // A Mac's SwiftUI declares this in an extension in another module than
    // ForEach's own, so its name says so
    @_silgen_name("$s7SwiftUI7ForEachVAAE6create_2id7contentACyxq_q0_Gx_s7KeyPathCy7ElementQzq_Gq0_AKctFZ")
    public static func create(_ data: Data, id: KeyPath<Data.Element, ID>, content: @escaping (Data.Element) -> Content) -> ForEach<Data, ID, Content> {
        ForEach(_data: data, id: { $0[keyPath: id] }, content: content)
    }
}

extension Stepper where Label == Text {
    public init<V: Strideable>(_ titleKey: LocalizedStringKey, value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
                               onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        self.init(titleKey.resolved(table: nil, bundle: Bundle.main), value: value, in: bounds, step: step)
    }
}

extension View {
    public func accessibilityAction(named nameKey: Text, _ handler: @escaping () -> Void) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityAction(named nameKey: LocalizedStringKey, _ handler: @escaping () -> Void) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func accessibilityAction(named nameKey: Text, _ handler: @escaping () -> Void) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
}
