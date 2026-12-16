// SPDX-License-Identifier: GPL-3.0-or-later
//
// More containers and the gestures Ferry takes (freemac 1.227), with the
// names Apple's SwiftUI documentation gives them: GroupBox, the lazy stacks
// and grids (laid out at once, as plain stacks and rows), and the gesture
// modifiers, which Ferry accepts and does not act on yet.

import AppKit

/// Views in a box.
public struct GroupBox<Label: View, Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    var title: String? = nil
    var _label: AnyView? = nil
    let content: Content
    func _resolve(_ cx: ResolveContext) -> RNode {
        // a style of the app's own draws the box (freemac 1.304)
        if let custom = cx.environment[_CustomGroupBoxStyleKey.self] {
            let label = _label ?? title.map { AnyView(Text(verbatim: $0)) } ?? AnyView(EmptyView())
            return cx.child("style").resolve(custom(GroupBoxStyleConfiguration(label: .init(view: label),
                                                                               content: .init(view: AnyView(content)))))
        }
        if let _label {
            let box = RNode(.background(Color(white: 0, opacity: 0.05)), children: [
                RNode(.padding(NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)), children: [cx.resolve(content, at: 0)]),
            ])
            return RNode(.stack(.vertical, 4, alignment: -1), children: [cx.resolve(_label, at: 1), box])
        }
        let box = RNode(.background(Color(white: 0, opacity: 0.05)), children: [
            RNode(.padding(NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)), children: [cx.resolve(content, at: 0)]),
        ])
        guard let title else { return box }
        return RNode(.stack(.vertical, 4, alignment: -1), children: [cx.resolve(Text(title), at: 1), box])
    }
}

extension GroupBox {
    /// A box with a label of any views (freemac 1.304).
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        _label = AnyView(label())
        self.content = content()
    }
    public init(label: Label, @ViewBuilder content: () -> Content) {
        _label = AnyView(label)
        self.content = content()
    }
}

/// A style that draws a group box from its label and content (freemac 1.304).
public protocol GroupBoxStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = GroupBoxStyleConfiguration
}

/// What a group box style is given.
public struct GroupBoxStyleConfiguration {
    public struct Label: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct Content: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public let label: Label
    public let content: Content
}

struct _CustomGroupBoxStyleKey: EnvironmentKey {
    static var defaultValue: ((GroupBoxStyleConfiguration) -> AnyView)? { nil }
}

/// The box Ferry draws.
public struct DefaultGroupBoxStyle: GroupBoxStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        GroupBox(content: { configuration.content }, label: { configuration.label })
    }
}
extension GroupBoxStyle where Self == DefaultGroupBoxStyle {
    @_alwaysEmitIntoClient public static var automatic: DefaultGroupBoxStyle { DefaultGroupBoxStyle() }
}

extension GroupBox where Label == EmptyView {
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
}

extension GroupBox where Label == Text {
    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
}

/// A VStack whose views Apple's SwiftUI makes as they scroll into sight;
/// Ferry makes them all, as a VStack does.
public struct LazyVStack<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let stack: VStack<Content>
    public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
                pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> Content) {
        stack = VStack(alignment: alignment, spacing: spacing, content: content)
    }
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(stack, at: 0) }
}
/// An HStack whose views are made as they scroll into sight.
public typealias LazyHStack = HStack

/// A column of a grid.
public struct GridItem: Hashable, Sendable {
    public enum Size: Hashable, Sendable {
        case fixed(CGFloat)
        case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
        case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
    }
    public var size: Size
    public var spacing: CGFloat?
    public var alignment: Alignment?
    public init(_ size: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {
        self.size = size
        self.spacing = spacing
        self.alignment = alignment
    }
}

/// Which kinds of a lazy stack's or grid's views stay in sight as it
/// scrolls (Ferry's do not pin them yet).
@frozen public struct PinnedScrollableViews: OptionSet {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let sectionHeaders = PinnedScrollableViews(rawValue: 1 << 0)
    public static let sectionFooters = PinnedScrollableViews(rawValue: 1 << 1)
}

/// Views in rows of as many columns as it is given.
public struct LazyVGrid<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let columns: [GridItem]
    let alignment: HorizontalAlignment
    let spacing: CGFloat?
    let content: Content
    public init(columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
                pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> Content) {
        self.columns = columns
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let cells = cx.resolve(content, at: 0).flattened
        let n = max(1, columns.count)
        var rows: [RNode] = []
        var i = 0
        while i < cells.count {
            let row = Array(cells[i ..< min(i + n, cells.count)]).enumerated().map { c, cell -> RNode in
                if case .fixed(let w) = columns[c].size {
                    return RNode(.frame(width: w, height: nil, minWidth: nil, maxWidth: nil, minHeight: nil,
                                        maxHeight: nil, alignment: .leading), children: [cell])
                }
                return RNode(.frame(width: nil, height: nil, minWidth: nil, maxWidth: .infinity, minHeight: nil,
                                    maxHeight: nil, alignment: Alignment(horizontal: alignment, vertical: .center)), children: [cell])
            }
            rows.append(RNode(.stack(.horizontal, columns.first?.spacing ?? _LayoutEngine.defaultSpacing, alignment: 0), children: row))
            i += n
        }
        return RNode(.stack(.vertical, spacing ?? _LayoutEngine.defaultSpacing, alignment: alignment.value), children: rows)
    }
}

// ---- gestures: a tap, or a tap's end, acts as a plain button does (freemac
// 1.279); the others are taken, not yet acted on

public struct _GestureInputs { init() {} }
public struct _GestureOutputs<Value> { init() {} }

/// Something the user does with the pointer over a view, and what it gives.
public protocol Gesture {
    associatedtype Value
    static func _makeGesture(gesture: _GraphValue<Self>, inputs: _GestureInputs) -> _GestureOutputs<Value>
    associatedtype Body: Gesture
    var body: Body { get }
}

extension Gesture {
    public static func _makeGesture(gesture: _GraphValue<Self>, inputs: _GestureInputs) -> _GestureOutputs<Value> {
        _GestureOutputs()
    }
}

extension Gesture where Body == Never {
    public var body: Never { fatalError("\(Self.self) is Ferry's; it has no body") }
}

extension Never: Gesture { public typealias Value = Never }

/// A gesture Ferry acts on: a tap, and what to do once it's done.
protocol _TapGestureAction { var _tapAction: (() -> Void)? { get } }

/// What Ferry reads from a gesture (freemac 1.420): how many clicks make
/// its tap, that it is a drag and how far the mouse must move to start it,
/// or a press held for a while (1.421); and what to do as its value
/// changes, when it ends and once it is over. Each is told the value the
/// mouse gave (a drag's, a held press's true, a tap's nothing or where it
/// was), and takes only a value of its own gesture's kind.
struct _GestureParts {
    var tapCounts: [Int] = []   // each tap's number of clicks
    var tapCount: Int { tapCounts.max() ?? 1 }
    var taps = false
    var drag = false
    var minimumDistance: CGFloat = 10
    var global = false
    var press = false
    var pressDuration: Double = 0.5
    var pressDistance: CGFloat = 10
    /// a drag that starts only once the press before it is held (1.421)
    var dragAfterPress = false
    var changed: [(Any) -> Void] = []
    var ended: [(Any) -> Void] = []
    var resets: [() -> Void] = []
    /// a tap's action: what its gesture does when it ends
    var tap: (() -> Void)? {
        guard taps, !ended.isEmpty else { return nil }
        let ended = ended, resets = resets
        return { for f in ended { f(_TapRaw(clicks: 1, location: .zero)) }; for r in resets { r() } }
    }
    /// whether there is anything for a view's own area to do
    var acts: Bool { (taps && !ended.isEmpty) || drag || press }
    /// whether the area must follow the mouse itself
    var follows: Bool { drag || press || tapCount > 1 || spatial }
    /// whether a click of this many clicks makes one of its taps
    func tapMatches(_ clicks: Int) -> Bool { tapCounts.contains { clicks >= $0 && clicks % $0 == 0 } }
    var spatial = false   // a tap that is told where it was
    mutating func merge(_ o: _GestureParts) {
        if o.taps { taps = true; tapCounts += o.tapCounts }
        if o.drag { drag = true; minimumDistance = o.minimumDistance; global = o.global }
        if o.press { press = true; pressDuration = o.pressDuration; pressDistance = o.pressDistance }
        spatial = spatial || o.spatial
        dragAfterPress = dragAfterPress || o.dragAfterPress
        changed += o.changed; ended += o.ended; resets += o.resets
    }
}
protocol _GestureReading { func _read(into parts: inout _GestureParts) }
/// What a tap gives its gestures: how many clicks, and where (1.421).
struct _TapRaw { let clicks: Int; let location: CGPoint }
func _gestureParts<G: Gesture>(_ g: G) -> _GestureParts {
    var p = _GestureParts()
    (g as? _GestureReading)?._read(into: &p)
    return p
}
/// A gesture made of others, that turns a value one of them gave into its own (1.421).
protocol _GestureLifting { func _lift(_ raw: Any) -> Any? }
func _liftGesture<G: Gesture>(_ g: G, _ raw: Any) -> G.Value? {
    if let l = g as? _GestureLifting { return l._lift(raw) as? G.Value }
    return raw as? G.Value
}
extension TapGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) { parts.taps = true; parts.tapCounts.append(max(1, count)) }
    func _lift(_ raw: Any) -> Any? {
        guard let t = raw as? _TapRaw, t.clicks >= max(1, count), t.clicks % max(1, count) == 0 else { return nil }
        return ()
    }
}
extension DragGesture: _GestureReading {
    func _read(into parts: inout _GestureParts) {
        parts.drag = true
        parts.minimumDistance = minimumDistance
        if case .global = coordinateSpace { parts.global = true }
    }
}
extension LongPressGesture: _GestureReading {
    func _read(into parts: inout _GestureParts) {
        parts.press = true
        parts.pressDuration = max(0, minimumDuration)
        parts.pressDistance = maximumDistance
    }
}
extension _EndedGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        (content as? _GestureReading)?._read(into: &parts)
        let action = action, content = content
        parts.ended.append { raw in if let v = _liftGesture(content, raw) { action(v) } }
    }
    func _lift(_ raw: Any) -> Any? { _liftGesture(content, raw) }
}
extension _ChangedGesture: _GestureReading, _GestureLifting {
    func _read(into parts: inout _GestureParts) {
        (content as? _GestureReading)?._read(into: &parts)
        let action = action, content = content
        parts.changed.append { raw in if let v = _liftGesture(content, raw) { action(v) } }
    }
    func _lift(_ raw: Any) -> Any? { _liftGesture(content, raw) }
}

public struct TapGesture: Gesture {
    public typealias Value = Void
    public typealias Body = Never
    public var count: Int
    public init(count: Int = 1) { self.count = count }
}

public struct LongPressGesture: Gesture {
    public typealias Value = Bool
    public typealias Body = Never
    public var minimumDuration: Double
    public var maximumDistance: CGFloat
    public init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {
        self.minimumDuration = minimumDuration
        self.maximumDistance = maximumDistance
    }
}

/// A gesture, and what to do when it ends.
public struct _EndedGesture<Content: Gesture>: Gesture, _TapGestureAction {
    public typealias Value = Content.Value
    public typealias Body = Never
    let content: Content
    let action: (Content.Value) -> Void
    var _tapAction: (() -> Void)? {
        guard content is TapGesture else { return nil }
        let action = action
        return { action(() as! Content.Value) }
    }
}

extension Gesture {
    public func onEnded(_ action: @escaping (Value) -> Void) -> _EndedGesture<Self> {
        _EndedGesture(content: self, action: action)
    }
}

/// Which gestures a view's own gesture leaves its views to act on.
@frozen public struct GestureMask: OptionSet {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let none = GestureMask([])
    public static let gesture = GestureMask(rawValue: 1)
    public static let subviews = GestureMask(rawValue: 2)
    public static let all = GestureMask(rawValue: 3)
}

/// A view a tap on runs an action: the view's own nodes, with a clickable
/// area over them, as a plain button has.
struct _TapView<Content: View>: View, _PrimitiveView {
    typealias Body = Never
    let content: Content
    let parts: _GestureParts
    init(content: Content, action: @escaping () -> Void, count: Int = 1) {
        self.content = content
        var p = _GestureParts()
        p.taps = true
        let c = max(1, count)
        p.tapCounts = [c]
        p.ended = [{ raw in if let t = raw as? _TapRaw, t.clicks >= c, t.clicks % c == 0 { action() } }]
        parts = p
    }
    init(content: Content, parts: _GestureParts) { self.content = content; self.parts = parts }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        // a gesture Ferry doesn't act on leaves the views' clicks to them
        guard parts.acts else { return n }
        let area = RNode(.clickArea(n.allText, parts.tap ?? {}))
        area.path = cx.path + "/tap"
        area.enabled = cx.environment.isEnabled
        // a double click's tap, or a drag: an area that follows the mouse (1.420)
        if parts.follows { area.gesture = parts }
        return RNode(.layered(primary: 0, alignment: .center), children: [n, area])
    }
}

extension View {
    public func gesture<T: Gesture>(_ gesture: T, including mask: GestureMask = .all) -> some View {
        _TapView(content: self, parts: _gestureParts(gesture))
    }
    /// A gesture that works alongside the views' own (freemac 1.420; before,
    /// it did nothing)
    public func simultaneousGesture<T: Gesture>(_ gesture: T, including mask: GestureMask = .all) -> some View {
        _TapView(content: self, parts: _gestureParts(gesture))
    }
    public func highPriorityGesture<T: Gesture>(_ gesture: T, including mask: GestureMask = .all) -> some View {
        _TapView(content: self, parts: _gestureParts(gesture))
    }
    /// A tap of this many clicks: a double click's action waits for the
    /// second click (freemac 1.420)
    public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
        _TapView(content: self, action: action, count: count)
    }
    @inlinable public func onHover(perform action: @escaping (Bool) -> Void) -> some View {
        modifier(_HoverRegionModifier(callback: action))
    }
}

/// Calls back when the pointer comes over a view, or leaves it (freemac
/// 1.389).
@frozen public struct _HoverRegionModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public let callback: (Bool) -> Void
    @inlinable public init(callback: @escaping (Bool) -> Void) { self.callback = callback }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let callback = self.callback
        // only the crossings, as on a Mac
        return _hoverNode(cx.resolve(content, at: 0), cx) { at, crossed in
            if crossed { callback(at != nil) }
        }
    }
}

/// A view laid over another that tells where the pointer is over it: a
/// point as it comes in or moves, nil as it leaves, and whether it has just
/// come in or gone out (freemac 1.389). It takes
/// no clicks; Ferry's tracking areas go by where they are, not by which
/// view is on top, so the views under it keep theirs.
final class _HoverView: NSView {
    var onPointer: ((CGPoint?, Bool) -> Void)?
    private var area: NSTrackingArea?
    private var inside = false
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
        super.updateTrackingAreas()
        // moved out from under the pointer, as a row is when its list
        // scrolls: the new area starts outside, so it is left now, as
        // the old area would have been (freemac 1.413)
        if inside, let w = window, !bounds.contains(convert(w.mouseLocationOutsideOfEventStream, from: nil)) {
            inside = false
            onPointer?(nil, true)
        }
    }
    private func tell(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let crossed = !inside
        inside = true
        onPointer?(CGPoint(x: p.x, y: p.y), crossed)
    }
    override func mouseEntered(_ e: NSEvent) { tell(e) }
    override func mouseMoved(_ e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { tell(e) } }
    override func mouseExited(_ e: NSEvent) {
        guard inside else { return }
        inside = false
        onPointer?(nil, true)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // a view taken away while the pointer is over it is left
        if window == nil, inside { inside = false; onPointer?(nil, true) }
    }
}

/// The view's nodes with a hover view over them, told where the pointer is.
func _hoverNode(_ n: RNode, _ cx: ResolveContext, _ tell: @escaping (CGPoint?, Bool) -> Void) -> RNode {
    let area = RNode(.hosted(make: { _HoverView(frame: .zero) },
                             update: { v in (v as? _HoverView)?.onPointer = tell }))
    area.path = cx.path + "/hover"
    return RNode(.layered(primary: 0, alignment: .center), children: [n, area])
}

extension Text {
    public enum TruncationMode: Hashable, Sendable { case head, middle, tail }
}

// ---- focus

/// Which view has the keyboard focus. Setting it to a text field's value
/// moves AppKit's focus there, and clicking into a text field sets it, as
/// on a Mac (freemac 1.282, Maccy's search field). Laid out as
/// a Mac's is (freemac 1.280): the value, where it is kept once the view
/// is in place, and the value it goes back to, as an app copies it.
@frozen @propertyWrapper
public struct FocusState<Value: Hashable>: DynamicProperty, _AttachableProperty {
    @usableFromInline var value: Value
    @usableFromInline var location: AnyLocation<Value>?
    @usableFromInline var resetValue: Value

    public init() where Value == Bool {
        value = false
        location = nil
        resetValue = false
    }
    public init<T: Hashable>() where Value == T? {
        value = nil
        location = nil
        resetValue = nil
    }

    var _kept: _FocusLocation<Value> {
        if let l = location { return unsafeDowncast(l, to: _FocusLocation<Value>.self) }
        return _FocusLocation(value)
    }

    public var wrappedValue: Value {
        get { location?.get() ?? value }
        nonmutating set { location?.set(newValue) }
    }
    public var projectedValue: Binding { Binding(location: _kept) }

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        if let kept = slot.values[key] as? _FocusLocation<Value> {
            location = kept
        } else {
            let loc = _FocusLocation(value)
            slot.values[key] = loc
            location = loc
        }
        (location as? _FocusLocation<Value>)?.host = cx.hostIfAny
    }

    /// The focus state, passed to the views that may take focus.
    /// Laid out as a Mac's: it wraps a SwiftUI binding, which apps copy
    /// field by field (freemac 1.280).
    @frozen public struct Binding {
        @usableFromInline let binding: SwiftUI.Binding<Value>
        init(location: _FocusLocation<Value>) { binding = SwiftUI.Binding(_location: location) }
        public var wrappedValue: Value {
            get { binding.location.get() }
            nonmutating set { binding.location.set(newValue) }
        }
        public var projectedValue: FocusState<Value>.Binding { self }
    }
}

/// Where a focus state's value is kept.
final class _FocusLocation<Value: Hashable>: AnyLocation<Value> {
    var value: Value
    weak var host: HostCore?
    init(_ value: Value) { self.value = value }
    override func get() -> Value { value }
    override func set(_ v: Value) {
        guard v != value else { return }
        value = v
        host?.invalidate()
    }
}

/// A text field's tie to a focus state: whether the state says the field
/// has the focus, and what to tell it when the field takes or loses it.
final class _FocusLink {
    let isOn: () -> Bool
    let set: (Bool) -> Void
    init(isOn: @escaping () -> Bool, set: @escaping (Bool) -> Void) {
        self.isOn = isOn
        self.set = set
    }
}

extension RNode {
    /// Ties the first text field in the node to a focus state.
    func _tieFocus(_ link: _FocusLink) -> Bool {
        if case .textField = kind {
            focus = link
            return true
        }
        for c in children where c._tieFocus(link) { return true }
        return false
    }
}

extension View {
    public func focused(_ condition: FocusState<Bool>.Binding) -> some View {
        _wrap { n, _ in
            _ = n._tieFocus(_FocusLink(isOn: { condition.wrappedValue }, set: { condition.wrappedValue = $0 }))
            return n
        }
    }
    public func focused<V: Hashable>(_ binding: FocusState<V>.Binding, equals value: V) -> some View {
        _wrap { n, _ in
            _ = n._tieFocus(_FocusLink(isOn: { binding.wrappedValue == value }, set: { on in
                if on {
                    binding.wrappedValue = value
                } else if binding.wrappedValue == value, let none = Optional<Any>.none as Any as? V {
                    binding.wrappedValue = none
                }
            }))
            return n
        }
    }
}
