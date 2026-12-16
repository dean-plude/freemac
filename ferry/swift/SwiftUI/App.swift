// SPDX-License-Identifier: GPL-3.0-or-later
//
// Apps, scenes and hosting views (freemac 1.227), with the names Apple's
// SwiftUI documentation gives them: an App's body lists its scenes (a
// WindowGroup or Window, Settings, a MenuBarExtra), and its main() runs
// them with NSApplication, each window's content in a hosting view.
//
// For tests and for trying apps, FERRY_SWIFTUI_DUMP=1 prints each window's
// views once they are laid out, and FERRY_SWIFTUI_CLICK="A,B,..." then
// presses the buttons and checkboxes with those titles in turn, printing
// the views again after each, and quits (unless FERRY_SWIFTUI_STAY is set).
// A switch is pressed by its label too; "up:N" and "down:N" step the Nth
// stepper, and "segment:T" picks segment T of a segmented picker.

import AppKit

// ---- hosting views ---------------------------------------------------------------------

/// An AppKit view showing SwiftUI views; what NSHostingView is made of.
public class _HostingViewBase: NSView {
    let core: HostCore

    init(root: @escaping () -> any View) {
        core = HostCore(root: root)
        super.init(frame: NSMakeRect(0, 0, 100, 100))
        core.container = self
        core.onUpdate = { [unowned self] in self.fitWindow() }
    }

    /// A window's content grows to hold what its views now need, up to
    /// the screen's size: past it the window would be out of reach, as
    /// CodeEdit's settings were, taller than the screen with its themes
    /// listed (freemac 1.412).
    func fitWindow() {
        guard let w = window, w.contentView === self else { return }
        var want = core.fittingSize(nil)
        let room = _HostingViewBase.room(for: w, bar: w.frame.height - bounds.height)
        want = NSMakeSize(min(want.width, room.width), min(want.height, room.height))
        let have = bounds.size
        if want.width > have.width || want.height > have.height {
            w.setContentSize(NSMakeSize(max(want.width, have.width), max(want.height, have.height)))
            // and moves up or left, if it must, to stay on the screen
            if let vf = (w.screen ?? NSScreen.main)?.visibleFrame {
                var f = w.frame
                f.origin.y = max(vf.minY, min(f.origin.y, vf.maxY - f.height))
                f.origin.x = max(vf.minX, min(f.origin.x, vf.maxX - f.width))
                if f.origin != w.frame.origin { w.setFrameOrigin(f.origin) }
            }
        }
    }

    /// The most a window's content can be: the screen's room for windows,
    /// less the window's title bar.
    static func room(for w: NSWindow?, bar: CGFloat = 28) -> NSSize {
        guard let screen = w?.screen ?? NSScreen.main else { return NSMakeSize(.infinity, .infinity) }
        let r = screen.visibleFrame
        return NSMakeSize(r.width, max(100, r.height - max(bar, 0)))
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override var isFlipped: Bool { true }

    /// The wheel scrolls the scroll view under it (freemac 1.413); a
    /// notch of a mouse's wheel goes three lines.
    public override func scrollWheel(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 30
        if !core.scroll(at: p, by: e.scrollingDeltaY * k, across: e.scrollingDeltaX * k,
                        wheelOnly: !e.hasPreciseScrollingDeltas) { super.scrollWheel(e) }
    }

    /// Page Up, Page Down, Home and End that the focused view leaves alone
    /// scroll the scroll view it is in (freemac 1.416).
    public override func keyDown(_ e: NSEvent) {
        let keys: [Int: Int] = [NSPageUpFunctionKey: -1, NSPageDownFunctionKey: 1,
                                NSHomeFunctionKey: -2, NSEndFunctionKey: 2]
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty, let u = e.charactersIgnoringModifiers?.unicodeScalars.first,
           e.charactersIgnoringModifiers?.unicodeScalars.count == 1, let step = keys[Int(u.value)],
           let from = window?.firstResponder as? NSView, from !== self,
           core.scrollKey(from: from, step: step) { return }
        super.keyDown(e)
    }

    /// A click reaches a view inside a scroll view only in the part that
    /// shows; elsewhere it goes to what is there (freemac 1.413).
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard !core.shown.isEmpty else { return super.hitTest(point) }
        guard !isHidden else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point
        guard bounds.contains(local) else { return nil }
        for v in subviews.reversed() {
            if let r = core.shown[ObjectIdentifier(v)], !r.contains(local) { continue }
            if let hit = v.hitTest(local) { return hit }
        }
        return self
    }

    public override func resizeSubviews(withOldSize old: NSSize) {
        if core.tree == nil { core.update() } else { core.layout() }
    }

    public override func viewDidMoveToWindow() {
        if core.tree == nil { core.update() } else { core.applyFocus() }
    }

    /// The size the content would like.
    public var idealSize: NSSize {
        if core.tree == nil { core.update() }
        return core.fittingSize(nil)
    }

    /// The most the content can fill: a view of a fixed size fills no more
    /// than that, as a hosting view's maximum size holds it on a Mac
    /// (freemac 1.288, CotEditor's navigation bar in a split view).
    @objc public var _ferryMaximumSize: NSSize {
        if core.tree == nil { core.update() }
        let s = core.fittingSize(CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        return NSSize(width: s.width.isFinite ? s.width : 1e7, height: s.height.isFinite ? s.height : 1e7)
    }

    /// The content's ideal size, as an NSHostingView gives it to Auto
    /// Layout and to code that sizes a popover or window by it.
    public override var intrinsicContentSize: NSSize { idealSize }

    /// Content that can't be taller than it would like holds a pane laid in
    /// a window's content to that height, as a Mac's hosting view does with
    /// its maximum size: the window shrinks to a shorter pane as well as
    /// growing to a taller one (freemac 1.367, Clipy's settings panes).
    public override func contentHuggingPriority(for orientation: NSLayoutConstraint.Orientation) -> NSLayoutConstraint.Priority {
        let base = super.contentHuggingPriority(for: orientation)
        guard orientation == .vertical, core.tree != nil, let w = window, let sup = superview,
              sup === w.contentView else { return base }
        let most = _ferryMaximumSize.height
        guard most < 1e7, abs(most - idealSize.height) < 0.5 else { return base }
        return max(base, NSLayoutConstraint.Priority(rawValue: 750))
    }
}

/// An AppKit view showing a SwiftUI view.
/// Which of its content's sizes a hosting view or controller hands on to
/// AppKit (freemac 1.288, CotEditor).
public struct NSHostingSizingOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static var minSize: NSHostingSizingOptions { NSHostingSizingOptions(rawValue: 1 << 0) }
    public static var intrinsicContentSize: NSHostingSizingOptions { NSHostingSizingOptions(rawValue: 1 << 1) }
    public static var maxSize: NSHostingSizingOptions { NSHostingSizingOptions(rawValue: 1 << 2) }
    public static var preferredContentSize: NSHostingSizingOptions { NSHostingSizingOptions(rawValue: 1 << 3) }
    public static var standardBounds: NSHostingSizingOptions { [.minSize, .intrinsicContentSize, .maxSize] }
}

public class NSHostingView<Content: View>: _HostingViewBase {
    public var rootView: Content { didSet { core.invalidate() } }
    /// Which of the content's sizes the view hands to Auto Layout (freemac 1.288).
    public var sizingOptions: NSHostingSizingOptions = .standardBounds {
        didSet { invalidateIntrinsicContentSize() }
    }
    /// The safe areas the content keeps clear of; Ferry's windows have none.
    public var safeAreaRegions: SafeAreaRegions = .all
    public init(rootView: Content) {
        self.rootView = rootView
        super.init(root: { EmptyView() })
        core.root = { [unowned self] in self.rootView }
    }
    /// For a subclass that is also made from a nib (freemac 1.281); the
    /// coder is not read.
    public init?(coder: NSCoder, rootView: Content) {
        self.rootView = rootView
        super.init(root: { EmptyView() })
        core.root = { [unowned self] in self.rootView }
    }
}

/// A view controller whose view shows a SwiftUI view.
public class NSHostingController<Content: View>: NSViewController {
    public var rootView: Content
    /// Which of the content's sizes the controller hands to AppKit: its
    /// ideal size as the preferred content size, when asked (freemac 1.288).
    public var sizingOptions: NSHostingSizingOptions = .standardBounds {
        didSet { if isViewLoaded { _updatePreferredSize() } }
    }
    /// The safe areas the content keeps clear of; Ferry's windows have none.
    public var safeAreaRegions: SafeAreaRegions = .all
    public init(rootView: Content) {
        self.rootView = rootView
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    /// A controller made from a storyboard or nib, showing the view.
    public init?(coder: NSCoder, rootView: Content) {
        self.rootView = rootView
        super.init(coder: coder)
    }
    public override func loadView() {
        let v = _HostingViewBase(root: { [unowned self] in self.rootView })
        v.frameSize = v.idealSize
        view = v
        _updatePreferredSize()
    }
    func _updatePreferredSize() {
        if sizingOptions.contains(.preferredContentSize), let v = view as? _HostingViewBase {
            preferredContentSize = v.idealSize
        }
    }
}

// ---- scenes ----------------------------------------------------------------------------

/// What a scene asks the app to show.
final class SceneSpec {
    enum Kind { case window, settings, menuBarExtra(menu: Bool) }
    var kind: Kind
    var title: String
    var image: String?
    var content: () -> any View
    var size: CGSize?
    var id: String?
    var menus: [(String, () -> any View)] = []
    /// What its commands add to the standard menus (freemac 1.406).
    var groups: [CommandGroupSpec] = []
    /// A WindowGroup's: File > New Window opens another of its windows.
    var isGroup = false
    /// A WindowGroup(for:)'s: the type of value it opens windows for, and
    /// its content for a value (freemac 1.435).
    var valueType: ObjectIdentifier?
    var contentFor: ((AnyHashable?) -> any View)?
    /// A menu bar item's label, when it is views of the app's own.
    var label: (() -> any View)?
    /// A menu bar item's picture, when it is one of the app's own images.
    var picture: NSImage?
    init(_ kind: Kind, title: String, image: String? = nil, content: @escaping () -> any View) {
        self.kind = kind
        self.title = title
        self.image = image
        self.content = content
    }
}

/// Part of an app's user interface: a window, its settings, a menu bar item.
public protocol Scene {
    associatedtype Body: Scene
    @SceneBuilder var body: Body { get }
    static func _makeScene(scene: _GraphValue<Self>, inputs: _SceneInputs) -> _SceneOutputs
}

extension Never: Scene {}

protocol _PrimitiveScene {
    func _specs() -> [SceneSpec]
}

extension Scene where Body == Never {
    public var body: Never { fatalError("\(Self.self) is shown by Ferry; it has no body") }
}

func specs(_ scene: any Scene) -> [SceneSpec] {
    if let p = scene as? _PrimitiveScene { return p._specs() }
    return specsOfBody(scene)
}

private func specsOfBody<S: Scene>(_ scene: S) -> [SceneSpec] { specs(scene.body) }

/// Scenes listed one after another, as a scene builder makes them; as on a
/// Mac it holds the tuple, and its scenes are read out of it.
@frozen public struct _TupleScene<T>: Scene, _PrimitiveScene {
    public typealias Body = Never
    public var value: T
    @inlinable public init(_ value: T) { self.value = value }
    func _specs() -> [SceneSpec] {
        Mirror(reflecting: value).children.compactMap { $0.value as? any Scene }.flatMap { specs($0) }
    }
}

@resultBuilder
public struct SceneBuilder {
    public static func buildBlock<S: Scene>(_ s: S) -> S { s }
    public static func buildBlock<S0: Scene, S1: Scene>(_ s0: S0, _ s1: S1) -> _TupleScene<(S0, S1)> {
        _TupleScene((s0, s1))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene>(_ s0: S0, _ s1: S1, _ s2: S2) -> _TupleScene<(S0, S1, S2)> {
        _TupleScene((s0, s1, s2))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3) -> _TupleScene<(S0, S1, S2, S3)> {
        _TupleScene((s0, s1, s2, s3))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene, S4: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3, _ s4: S4) -> _TupleScene<(S0, S1, S2, S3, S4)> {
        _TupleScene((s0, s1, s2, s3, s4))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene, S4: Scene, S5: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3, _ s4: S4, _ s5: S5) -> _TupleScene<(S0, S1, S2, S3, S4, S5)> {
        _TupleScene((s0, s1, s2, s3, s4, s5))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene, S4: Scene, S5: Scene, S6: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3, _ s4: S4, _ s5: S5, _ s6: S6) -> _TupleScene<(S0, S1, S2, S3, S4, S5, S6)> {
        _TupleScene((s0, s1, s2, s3, s4, s5, s6))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene, S4: Scene, S5: Scene, S6: Scene, S7: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3, _ s4: S4, _ s5: S5, _ s6: S6, _ s7: S7) -> _TupleScene<(S0, S1, S2, S3, S4, S5, S6, S7)> {
        _TupleScene((s0, s1, s2, s3, s4, s5, s6, s7))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene, S4: Scene, S5: Scene, S6: Scene, S7: Scene, S8: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3, _ s4: S4, _ s5: S5, _ s6: S6, _ s7: S7, _ s8: S8) -> _TupleScene<(S0, S1, S2, S3, S4, S5, S6, S7, S8)> {
        _TupleScene((s0, s1, s2, s3, s4, s5, s6, s7, s8))
    }
    public static func buildBlock<S0: Scene, S1: Scene, S2: Scene, S3: Scene, S4: Scene, S5: Scene, S6: Scene, S7: Scene, S8: Scene, S9: Scene>(_ s0: S0, _ s1: S1, _ s2: S2, _ s3: S3, _ s4: S4, _ s5: S5, _ s6: S6, _ s7: S7, _ s8: S8, _ s9: S9) -> _TupleScene<(S0, S1, S2, S3, S4, S5, S6, S7, S8, S9)> {
        _TupleScene((s0, s1, s2, s3, s4, s5, s6, s7, s8, s9))
    }
}

/// A window, of the app's main kind. As on a Mac its content is made once
/// and kept, and its body worked out again as its state changes.
public struct WindowGroup<Content: View>: Scene, _PrimitiveScene {
    public typealias Body = Never
    let title: String
    let id: String?
    let content: Content
    var _valueType: ObjectIdentifier? = nil
    var _contentFor: ((AnyHashable?) -> any View)? = nil
    public init(@ViewBuilder content: () -> Content) { title = ""; id = nil; self.content = content() }
    public init(id: String, @ViewBuilder content: () -> Content) { title = ""; self.id = id; self.content = content() }
    public init(_ title: Text, @ViewBuilder content: () -> Content) { self.title = title.string; id = nil; self.content = content() }
    public init(_ title: Text, id: String, @ViewBuilder content: () -> Content) { self.title = title.string; self.id = id; self.content = content() }
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(Text(titleKey), content: content)
    }
    public init(_ titleKey: LocalizedStringKey, id: String, @ViewBuilder content: () -> Content) {
        self.init(Text(titleKey), id: id, content: content)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) { self.init(Text(title), content: content) }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, id: String, @ViewBuilder content: () -> Content) {
        self.init(Text(title), id: id, content: content)
    }
    func _specs() -> [SceneSpec] {
        let c = content
        let s = SceneSpec(.window, title: title, content: { c })
        s.id = id
        s.isGroup = true
        s.valueType = _valueType
        s.contentFor = _contentFor
        return [s]
    }
}

/// One window, of its own kind, opened by its id.
public struct Window<Content: View>: Scene, _PrimitiveScene {
    public typealias Body = Never
    let title: String
    let id: String
    let content: Content
    public init(_ title: Text, id: String, @ViewBuilder content: () -> Content) {
        self.title = title.string; self.id = id; self.content = content()
    }
    public init(_ titleKey: LocalizedStringKey, id: String, @ViewBuilder content: () -> Content) {
        self.init(Text(titleKey), id: id, content: content)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, id: String, @ViewBuilder content: () -> Content) {
        self.init(Text(title), id: id, content: content)
    }
    func _specs() -> [SceneSpec] {
        let c = content
        let s = SceneSpec(.window, title: title, content: { c })
        s.id = id
        return [s]
    }
}

// Scenes grouped, as a view's views are (freemac 1.280).
extension Group: Scene, _PrimitiveScene where Content: Scene {
    @inlinable public init(@SceneBuilder content: () -> Content) { self.content = content() }
    func _specs() -> [SceneSpec] { specs(content) }
}

/// Something done to a scene: a Mac's SwiftUI writes environment(_:_:) on a
/// scene as one of these around it.
public protocol _SceneModifier {
    associatedtype Body: Scene
    typealias SceneContent = _SceneModifier_Content<Self>
    @SceneBuilder func body(content: SceneContent) -> Body
    static func _makeScene(modifier: _GraphValue<Self>, inputs: _SceneInputs,
                           body: @escaping (_Graph, _SceneInputs) -> _SceneOutputs) -> _SceneOutputs
}

/// The scene a scene modifier is given.
public struct _SceneModifier_Content<Modifier: _SceneModifier>: Scene {
    public typealias Body = Never
}

extension _SceneModifier where Body == Never {
    public func body(content: SceneContent) -> Never { fatalError("\(Self.self) is applied by Ferry") }
}

extension _SceneModifier {
    public static func _makeScene(modifier: _GraphValue<Self>, inputs: _SceneInputs,
                                  body: @escaping (_Graph, _SceneInputs) -> _SceneOutputs) -> _SceneOutputs {
        _SceneOutputs()
    }
}

/// The scene modifiers Ferry carries out: each changes the scene's windows.
protocol _PrimitiveSceneModifier { func _apply(_ spec: SceneSpec) }

extension _EnvironmentKeyWritingModifier: _SceneModifier, _PrimitiveSceneModifier {
    func _apply(_ spec: SceneSpec) {
        let content = spec.content, keyPath = keyPath, value = value
        spec.content = { AnyView(content()).environment(keyPath, value) }
    }
}

extension ModifiedContent: Scene, _PrimitiveScene where Content: Scene, Modifier: _SceneModifier {
    public typealias Body = Never
    func _specs() -> [SceneSpec] {
        let s = specs(content)
        if let m = modifier as? _PrimitiveSceneModifier { s.forEach(m._apply) }
        return s
    }
}

extension Scene {
    @inlinable public func modifier<T: _SceneModifier>(_ modifier: T) -> ModifiedContent<Self, T> {
        ModifiedContent(content: self, modifier: modifier)
    }
    @inlinable public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some Scene {
        modifier(_EnvironmentKeyWritingModifier(keyPath: keyPath, value: value))
    }
    @inlinable public func environmentObject<T: ObservableObject>(_ object: T) -> some Scene {
        environment(T.environmentStore, object)
    }
}

/// The app's settings window, opened from its menu.
public struct Settings<Content: View>: Scene, _PrimitiveScene {
    public typealias Body = Never
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    func _specs() -> [SceneSpec] { let c = content; return [SceneSpec(.settings, title: "Settings", content: { c })] }
}

public enum MenuBarExtraStyleKind { case menu, window }
public protocol MenuBarExtraStyle { var _kind: MenuBarExtraStyleKind { get } }
public struct PullDownMenuBarExtraStyle: MenuBarExtraStyle { public var _kind: MenuBarExtraStyleKind { .menu } }
public struct WindowMenuBarExtraStyle: MenuBarExtraStyle { public var _kind: MenuBarExtraStyleKind { .window } }
extension MenuBarExtraStyle where Self == PullDownMenuBarExtraStyle { public static var menu: Self { .init() } }
extension MenuBarExtraStyle where Self == WindowMenuBarExtraStyle { public static var window: Self { .init() } }
extension MenuBarExtraStyle where Self == PullDownMenuBarExtraStyle { public static var automatic: Self { .init() } }

/// An item in the menu bar, with a menu or a small window of views, and
/// a label: a title, a symbol's name, or views of the app's own. As on a
/// Mac it is generic over both (freemac 1.282).
public struct MenuBarExtra<Label: View, Content: View>: Scene, _PrimitiveScene {
    public typealias Body = Never
    let title: String
    let image: String?
    let isInserted: Binding<Bool>?
    let content: () -> Content
    /// The label's views, when they are the app's own: the item shows them
    /// as a picture, drawn again when they change (freemac 1.301, AeroSpace's
    /// workspaces).
    var label: Label?
    /// The item's picture, when it is one of the app's own (freemac 1.305, Loop).
    var picture: NSImage?
    init(_title title: String, image: String?, isInserted: Binding<Bool>?, content: @escaping () -> Content) {
        self.title = title
        self.image = image
        self.isInserted = isInserted
        self.content = content
    }
    /// An item whose label is the app's views.
    public init(isInserted: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        let c = content(), l = label()
        self.init(_title: _words(of: l), image: nil, isInserted: isInserted, content: { c })
        if !(l is Text) { self.label = l }
    }
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        let c = content(), l = label()
        self.init(_title: _words(of: l), image: nil, isInserted: nil, content: { c })
        if !(l is Text) { self.label = l }
    }
    func _specs() -> [SceneSpec] {
        if let isInserted, !isInserted.wrappedValue { return [] }
        let spec = SceneSpec(.menuBarExtra(menu: true), title: title, image: image, content: content)
        if let label { spec.label = { label } }
        spec.picture = picture
        return [spec]
    }
}

/// The words in a view, as a label shows them.
func _words(of view: any View) -> String {
    if let t = view as? _TitleView { return t._title }
    return _views(of: view).compactMap { ($0 as? _TitleView)?._title }.filter { !$0.isEmpty }.joined(separator: " ")
}

extension MenuBarExtra where Label == Text {
    public init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: title, image: systemImage, isInserted: nil, content: { c })
    }
    public init(_ title: String, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: title, image: nil, isInserted: nil, content: { c })
    }
    public init(_ title: String, systemImage: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: title, image: systemImage, isInserted: isInserted, content: { c })
    }
    public init(_ title: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: title, image: nil, isInserted: isInserted, content: { c })
    }
    /// A title of any string kind (freemac 1.367: Clipy).
    public init<S: StringProtocol>(_ title: S, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: String(title), image: nil, isInserted: isInserted, content: { c })
    }
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: String(title), image: nil, isInserted: nil, content: { c })
    }
}

extension MenuBarExtra where Label == SwiftUI.Label<Text, Image> {
    /// An item whose picture is one of the app's own images, by its name
    /// (freemac 1.305, Loop).
    public init<S: StringProtocol>(_ title: S, image: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: String(title), image: nil, isInserted: isInserted, content: { c })
        picture = _menuBarPicture(image)
    }
    public init<S: StringProtocol>(_ title: S, image: String, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: String(title), image: nil, isInserted: nil, content: { c })
        picture = _menuBarPicture(image)
    }
    public init<S: StringProtocol>(_ title: S, systemImage: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: String(title), image: systemImage, isInserted: isInserted, content: { c })
    }
    public init<S: StringProtocol>(_ title: S, systemImage: String, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: String(title), image: systemImage, isInserted: nil, content: { c })
    }
}

/// One of the app's images, sized for the menu bar: as tall as the bar's
/// text, kept as a template so it takes the bar's colour.
func _menuBarPicture(_ name: String) -> NSImage? {
    guard let found = Bundle.main.image(forResource: NSImage.Name(name)) ?? NSImage(named: NSImage.Name(name)) else { return nil }
    let picture = found.copy() as! NSImage
    let size = picture.size
    if size.height > 0 {
        let h: CGFloat = 18
        picture.size = NSSize(width: size.width * h / size.height, height: h)
    }
    return picture
}

extension MenuBarExtra where Label == Text {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: titleKey.resolved(table: nil, bundle: Bundle.main), image: nil, isInserted: nil, content: { c })
    }
    public init(_ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: titleKey.resolved(table: nil, bundle: Bundle.main), image: systemImage, isInserted: nil, content: { c })
    }
    public init(_ titleKey: LocalizedStringKey, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: titleKey.resolved(table: nil, bundle: Bundle.main), image: nil, isInserted: isInserted, content: { c })
    }
    public init(_ titleKey: LocalizedStringKey, systemImage: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
        let c = content()
        self.init(_title: titleKey.resolved(table: nil, bundle: Bundle.main), image: systemImage, isInserted: isInserted, content: { c })
    }
}

/// A scene with something about it changed.
public struct _ModifiedScene<Base: Scene>: Scene, _PrimitiveScene {
    public typealias Body = Never
    let base: Base
    let change: (SceneSpec) -> Void
    func _specs() -> [SceneSpec] {
        let s = specs(base)
        s.forEach(change)
        return s
    }
}

public struct WindowResizability { public static let automatic = WindowResizability(); public static let contentSize = WindowResizability(); public static let contentMinSize = WindowResizability() }
public protocol WindowStyle {}
public struct DefaultWindowStyle: WindowStyle { public init() {} }
public struct HiddenTitleBarWindowStyle: WindowStyle { public init() {} }
public struct TitleBarWindowStyle: WindowStyle { public init() {} }
extension WindowStyle where Self == DefaultWindowStyle { public static var automatic: Self { .init() } }
extension WindowStyle where Self == HiddenTitleBarWindowStyle { public static var hiddenTitleBar: Self { .init() } }
extension WindowStyle where Self == TitleBarWindowStyle { public static var titleBar: Self { .init() } }

/// How a window's toolbar sits with its title.
public protocol WindowToolbarStyle {}
public struct DefaultWindowToolbarStyle: WindowToolbarStyle { public init() {} }
public struct UnifiedWindowToolbarStyle: WindowToolbarStyle {
    public init() {}
    public init(showsTitle: Bool) {}
}
public struct UnifiedCompactWindowToolbarStyle: WindowToolbarStyle { public init() {} }
public struct ExpandedWindowToolbarStyle: WindowToolbarStyle { public init() {} }
extension WindowToolbarStyle where Self == DefaultWindowToolbarStyle { public static var automatic: Self { .init() } }
extension WindowToolbarStyle where Self == UnifiedWindowToolbarStyle {
    public static var unified: Self { .init() }
    public static func unified(showsTitle: Bool) -> Self { .init(showsTitle: showsTitle) }
}
extension WindowToolbarStyle where Self == UnifiedCompactWindowToolbarStyle { public static var unifiedCompact: Self { .init() } }
extension WindowToolbarStyle where Self == ExpandedWindowToolbarStyle { public static var expanded: Self { .init() } }

extension Scene {
    public func menuBarExtraStyle<S: MenuBarExtraStyle>(_ style: S) -> some Scene {
        _ModifiedScene(base: self) { s in
            if case .menuBarExtra = s.kind { s.kind = .menuBarExtra(menu: style._kind == .menu) }
        }
    }
    public func defaultSize(width: CGFloat, height: CGFloat) -> some Scene {
        _ModifiedScene(base: self) { $0.size = CGSize(width: width, height: height) }
    }
    public func defaultSize(_ size: CGSize) -> some Scene { defaultSize(width: size.width, height: size.height) }
    public func windowResizability(_ resizability: WindowResizability) -> some Scene { _ModifiedScene(base: self) { _ in } }
    public func windowStyle<S: WindowStyle>(_ style: S) -> some Scene { _ModifiedScene(base: self) { _ in } }
    public func windowToolbarStyle<S: WindowToolbarStyle>(_ style: S) -> some Scene { _ModifiedScene(base: self) { _ in } }
    public func commands<C: Commands>(@CommandsBuilder content: () -> C) -> some Scene {
        var found = FoundCommands()
        findCommands(content(), into: &found)
        let menus = found.menus, groups = found.groups
        return _ModifiedScene(base: self) { $0.menus += menus; $0.groups += groups }
    }
}

// ---- commands: the app's menus -------------------------------------------------------------

/// Menus and menu items a scene adds, described by a body as views are.
public protocol Commands {
    associatedtype Body: Commands
    @CommandsBuilder var body: Body { get }
    static func _makeCommands(content: _GraphValue<Self>, inputs: _CommandsInputs) -> _CommandsOutputs
    func _resolve(into resolved: inout _ResolvedCommands)
}

extension Never: Commands {}

extension Commands where Body == Never {
    public var body: Never { fatalError("\(Self.self) is made by Ferry; it has no body") }
}

public struct _TupleCommands: Commands { public typealias Body = Never; let items: [any Commands] }

/// Commands listed one after another, as a commands builder makes them;
/// as on a Mac it holds the tuple.
public struct TupleCommandContent<T>: Commands {
    public typealias Body = Never
    let value: T
    public init(_ value: T) { self.value = value }
    var items: [any Commands] {
        if let c = value as? any Commands { return [c] }
        return Mirror(reflecting: value).children.compactMap { $0.value as? any Commands }
    }
}
public struct EmptyCommands: Commands { public typealias Body = Never; public init() {} }

/// Commands grouped, an if without an else, and an if with one, as a
/// commands builder makes them (freemac 1.412): CodeEdit puts nearly all of
/// its menus' commands in a group, and its Source Control menu behind an if,
/// and Ferry had dropped them, Settings… with them.
extension Group: Commands where Content: Commands {
    @inlinable public init(@CommandsBuilder content: () -> Content) { self.content = content() }
}
extension Optional: Commands where Wrapped: Commands { public typealias Body = Never }
extension _ConditionalContent: Commands where TrueContent: Commands, FalseContent: Commands { public typealias Body = Never }

@resultBuilder
public struct CommandsBuilder {
    public static func buildBlock() -> EmptyCommands { EmptyCommands() }
    public static func buildBlock<C: Commands>(_ c: C) -> C { c }
    public static func buildBlock<C0: Commands, C1: Commands>(_ c0: C0, _ c1: C1) -> TupleCommandContent<(C0, C1)> {
        TupleCommandContent((c0, c1))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands>(_ c0: C0, _ c1: C1, _ c2: C2) -> TupleCommandContent<(C0, C1, C2)> {
        TupleCommandContent((c0, c1, c2))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3) -> TupleCommandContent<(C0, C1, C2, C3)> {
        TupleCommandContent((c0, c1, c2, c3))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4) -> TupleCommandContent<(C0, C1, C2, C3, C4)> {
        TupleCommandContent((c0, c1, c2, c3, c4))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5) -> TupleCommandContent<(C0, C1, C2, C3, C4, C5)> {
        TupleCommandContent((c0, c1, c2, c3, c4, c5))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6) -> TupleCommandContent<(C0, C1, C2, C3, C4, C5, C6)> {
        TupleCommandContent((c0, c1, c2, c3, c4, c5, c6))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands, C7: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7) -> TupleCommandContent<(C0, C1, C2, C3, C4, C5, C6, C7)> {
        TupleCommandContent((c0, c1, c2, c3, c4, c5, c6, c7))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands, C7: Commands, C8: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8) -> TupleCommandContent<(C0, C1, C2, C3, C4, C5, C6, C7, C8)> {
        TupleCommandContent((c0, c1, c2, c3, c4, c5, c6, c7, c8))
    }
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands, C7: Commands, C8: Commands, C9: Commands>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9) -> TupleCommandContent<(C0, C1, C2, C3, C4, C5, C6, C7, C8, C9)> {
        TupleCommandContent((c0, c1, c2, c3, c4, c5, c6, c7, c8, c9))
    }
    public static func buildIf<C: Commands>(_ c: C?) -> C? { c }
    public static func buildOptional<C: Commands>(_ c: C?) -> C? { c }
    public static func buildEither<T: Commands, F: Commands>(first: T) -> _ConditionalContent<T, F> { _ConditionalContent(_storage: .trueContent(first)) }
    public static func buildEither<T: Commands, F: Commands>(second: F) -> _ConditionalContent<T, F> { _ConditionalContent(_storage: .falseContent(second)) }
}

/// A menu of the app's own, in the menu bar.
public struct CommandMenu<Content: View>: Commands {
    public typealias Body = Never
    let name: String
    let content: Content
    public init(_ name: Text, @ViewBuilder content: () -> Content) {
        self.name = name.string
        self.content = content()
    }
    public init(_ nameKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(Text(nameKey), content: content)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ name: S, @ViewBuilder content: () -> Content) { self.init(Text(name), content: content) }
}

/// Where in the standard menus a group of commands goes.
public struct CommandGroupPlacement {
    let name: String
    public static let appInfo = CommandGroupPlacement(name: "appInfo")
    public static let appSettings = CommandGroupPlacement(name: "appSettings")
    public static let systemServices = CommandGroupPlacement(name: "systemServices")
    public static let appVisibility = CommandGroupPlacement(name: "appVisibility")
    public static let appTermination = CommandGroupPlacement(name: "appTermination")
    public static let newItem = CommandGroupPlacement(name: "newItem")
    public static let saveItem = CommandGroupPlacement(name: "saveItem")
    public static let importExport = CommandGroupPlacement(name: "importExport")
    public static let printItem = CommandGroupPlacement(name: "printItem")
    public static let undoRedo = CommandGroupPlacement(name: "undoRedo")
    public static let pasteboard = CommandGroupPlacement(name: "pasteboard")
    public static let textEditing = CommandGroupPlacement(name: "textEditing")
    public static let textFormatting = CommandGroupPlacement(name: "textFormatting")
    public static let toolbar = CommandGroupPlacement(name: "toolbar")
    public static let sidebar = CommandGroupPlacement(name: "sidebar")
    public static let windowSize = CommandGroupPlacement(name: "windowSize")
    public static let windowList = CommandGroupPlacement(name: "windowList")
    public static let singleWindowList = CommandGroupPlacement(name: "singleWindowList")
    public static let windowArrangement = CommandGroupPlacement(name: "windowArrangement")
    public static let help = CommandGroupPlacement(name: "help")
}

/// Items added to one of the standard menus, in its place there: before
/// the items that are there by default, after them, or instead of them
/// (freemac 1.406; until then Ferry took them and showed none, so that
/// CodeEdit's Settings… could not be opened).
public struct CommandGroup<Content: View>: Commands {
    public typealias Body = Never
    let placement: CommandGroupPlacement
    let mode: CommandGroupSpec.Mode
    let content: Content
    public init(replacing group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
        placement = group; mode = .replacing; content = addition()
    }
    public init(after group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
        placement = group; mode = .after; content = addition()
    }
    public init(before group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
        placement = group; mode = .before; content = addition()
    }
}

/// The sidebar's command, Show Sidebar, in the View menu.
public struct SidebarCommands: Commands { public typealias Body = Never; public init() {} }
/// The toolbar's commands, Show Toolbar and Customize Toolbar…, in the View menu.
public struct ToolbarCommands: Commands { public typealias Body = Never; public init() {} }
/// The standard Edit menu's text commands (UTM); a Ferry window's Edit menu
/// already has them.
public struct TextEditingCommands: Commands { public typealias Body = Never; public init() {} }
/// The standard Format menu's text commands; Ferry shows its own.
public struct TextFormattingCommands: Commands { public typealias Body = Never; public init() {} }

/// An item of the standard menus, as AppKit sends it: its action goes to
/// the first responder that takes it.
struct StandardItem {
    let title: String
    let action: Selector
    var key = ""
    var modifiers: NSEvent.ModifierFlags = .command
    /// nil: the first responder that takes the action
    var target: AnyObject? = nil
}

/// What a CommandGroup adds, and where.
struct CommandGroupSpec {
    enum Mode { case replacing, before, after }
    let placement: String
    let mode: Mode
    let views: (() -> any View)?
    var items: [StandardItem] = []
}

/// The menus and groups of a scene's commands.
struct FoundCommands {
    var menus: [(String, () -> any View)] = []
    var groups: [CommandGroupSpec] = []
}

func findCommands(_ c: any Commands, into found: inout FoundCommands) {
    if let t = c as? _TupleCommands { for i in t.items { findCommands(i, into: &found) }; return }
    if let t = c as? _TupleCommandItems { for i in t._items { findCommands(i, into: &found) }; return }
    if let g = c as? _GroupedCommands { if let inner = g._inner { findCommands(inner, into: &found) }; return }
    if let m = c as? _CommandMenuItem { found.menus.append(m._menu); return }
    if let g = c as? _CommandGroupItem { found.groups.append(g._group); return }
    if c is SidebarCommands {
        found.groups.append(CommandGroupSpec(placement: "sidebar", mode: .replacing, views: nil, items: [
            StandardItem(title: "Show Sidebar", action: Selector(("toggleSidebar:")), key: "s", modifiers: [.command, .control])]))
        return
    }
    if c is ToolbarCommands {
        found.groups.append(CommandGroupSpec(placement: "toolbar", mode: .replacing, views: nil, items: [
            StandardItem(title: "Show Toolbar", action: Selector(("toggleToolbarShown:")), key: "t", modifiers: [.command, .option]),
            StandardItem(title: "Customize Toolbar\u{2026}", action: Selector(("runToolbarCustomizationPalette:")))]))
        return
    }
    findBodyCommands(c, into: &found)
}

/// An app's own Commands type: what its body makes.
private func findBodyCommands<C: Commands>(_ c: C, into found: inout FoundCommands) {
    if C.Body.self != Never.self { findCommands(c.body, into: &found) }
}

protocol _CommandMenuItem { var _menu: (String, () -> any View) { get } }
extension CommandMenu: _CommandMenuItem {
    var _menu: (String, () -> any View) { let c = content; return (name, { c }) }
}
protocol _CommandGroupItem { var _group: CommandGroupSpec { get } }
extension CommandGroup: _CommandGroupItem {
    var _group: CommandGroupSpec { let c = content; return CommandGroupSpec(placement: placement.name, mode: mode, views: { c }) }
}
protocol _GroupedCommands { var _inner: (any Commands)? { get } }
extension Group: _GroupedCommands where Content: Commands { var _inner: (any Commands)? { content } }
extension Optional: _GroupedCommands where Wrapped: Commands { var _inner: (any Commands)? { self } }
extension _ConditionalContent: _GroupedCommands where TrueContent: Commands, FalseContent: Commands {
    var _inner: (any Commands)? {
        switch storage {
        case .trueContent(let t): return t
        case .falseContent(let f): return f
        }
    }
}
protocol _TupleCommandItems { var _items: [any Commands] { get } }
extension TupleCommandContent: _TupleCommandItems { var _items: [any Commands] { items } }

/// A menu of buttons, shown from a pull-down.
public struct Menu<Label: View, Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    let title: String
    let content: Content
    let primaryAction: (() -> Void)?
    var label: (any View)?
    init(_title title: String, content: Content, primaryAction: (() -> Void)?) {
        self.title = title
        self.content = content
        self.primaryAction = primaryAction
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        var title = self.title
        var labelNode: RNode?
        if let label {
            // a label with no words (Pika's ⋯ image) is drawn as its own
            // views, the pull-down over them and clear, as on a Mac
            // (freemac 1.389); a label with words keeps the pop-up look
            let words = titleOf(label, in: cx)
            if words.isEmpty || cx.environment[_ButtonStyleKey.self] == "plain" {
                labelNode = cx.child("label").resolve(label)
            }
            if title.isEmpty { title = words }
        }
        let n = RNode(.menu(title), children: [cx.resolve(content, at: 0)])
        n.menuIndicator = cx.environment.menuIndicatorVisibility != .hidden
        n.borderless = cx.environment[_MenuStyleKey.self] == "borderless"
        n.menuLabel = labelNode
        return n
    }

    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(_title: titleOf(label()), content: content(), primaryAction: nil)
        self.label = label()
    }
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label, primaryAction: @escaping () -> Void) {
        self.init(_title: titleOf(label()), content: content(), primaryAction: primaryAction)
        self.label = label()
    }
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) where Label == Text {
        self.init(_title: titleKey.resolved(table: nil, bundle: Bundle.main), content: content(), primaryAction: nil)
    }
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content,
                primaryAction: @escaping () -> Void) where Label == Text {
        self.init(_title: titleKey.resolved(table: nil, bundle: Bundle.main), content: content(), primaryAction: primaryAction)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) where Label == Text {
        self.init(_title: String(title), content: content(), primaryAction: nil)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content,
                                   primaryAction: @escaping () -> Void) where Label == Text {
        self.init(_title: String(title), content: content(), primaryAction: primaryAction)
    }
}

// ---- menus made from views ---------------------------------------------------------------

/// Fills an AppKit menu from views: buttons become items, toggles items
/// with a check mark, dividers separators, words items that can't be
/// chosen, and a Menu a submenu. The menu is filled again each time it is
/// about to open, and when state its views read changes.
final class MenuBuilder: NSObject, NSMenuDelegate {
    let core: HostCore
    var targets: [ActionTarget] = []
    init(_ content: @escaping () -> any View) { core = HostCore(root: content) }

    func attach(_ menu: NSMenu) {
        menu.delegate = self
        fill(menu)
        core.onInvalidate = { [weak self, weak menu] in Scheduler.shared.later { if let menu { self?.fill(menu) } } }
    }

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        targets = []
        core.visited = []
        let tree = ResolveContext(host: core, path: "", environment: core.environment).resolve(core.root())
        add(tree, to: menu)
    }

    private func add(_ n: RNode, to menu: NSMenu) {
        _fillMenu(menu, from: n) { action in
            let t = ActionTarget()
            t.action = action
            self.targets.append(t)
            return t
        }
    }

    private func item(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
        let t = ActionTarget()
        t.action = action
        targets.append(t)
        let i = NSMenuItem(title: title, action: #selector(ActionTarget.fire(_:)), keyEquivalent: "")
        i.target = t
        return i
    }
}

/// One of the standard menus (freemac 1.406): its sections, each a run of
/// places with their standard items, and the app's CommandGroups put in
/// them. A separator comes between sections that have items. As
/// MenuBuilder's menus, it is filled again as it is about to open, and when
/// state a group's views read changes.
final class StandardMenu: NSObject, NSMenuDelegate {
    struct Place {
        let name: String
        let items: [StandardItem]
        init(_ name: String, _ items: [StandardItem]) { self.name = name; self.items = items }
    }
    let sections: [[Place]]
    let groups: [CommandGroupSpec]
    var cores: [Int: HostCore] = [:]
    var targets: [ActionTarget] = []

    init(_ sections: [[Place]], groups: [CommandGroupSpec]) {
        let names = Set(sections.flatMap { $0.map { $0.name } }.filter { !$0.isEmpty })
        self.sections = sections
        self.groups = groups.filter { names.contains($0.placement) }
    }

    var hasGroups: Bool { !groups.isEmpty }

    func attach(_ menu: NSMenu) {
        menu.delegate = self
        for (i, g) in groups.enumerated() {
            guard let views = g.views else { continue }
            let core = HostCore(root: views)
            core.onInvalidate = { [weak self, weak menu] in Scheduler.shared.later { if let menu { self?.fill(menu) } } }
            cores[i] = core
        }
        fill(menu)
    }

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        targets = []
        var any = false
        for section in sections {
            var items: [NSMenuItem] = []
            for place in section {
                let here = groups.enumerated().filter { $0.element.placement == place.name && !place.name.isEmpty }
                for (i, g) in here where g.mode == .before { items += made(i, g) }
                if here.contains(where: { $0.element.mode == .replacing }) {
                    for (i, g) in here where g.mode == .replacing { items += made(i, g) }
                } else {
                    items += place.items.map(native)
                }
                for (i, g) in here where g.mode == .after { items += made(i, g) }
            }
            while items.first?.isSeparatorItem == true { items.removeFirst() }
            while items.last?.isSeparatorItem == true { items.removeLast() }
            if items.isEmpty { continue }
            if any { menu.addItem(NSMenuItem.separator()) }
            any = true
            for i in items { menu.addItem(i) }
        }
    }

    private func native(_ s: StandardItem) -> NSMenuItem {
        let i = NSMenuItem(title: s.title, action: s.action, keyEquivalent: s.key)
        i.keyEquivalentModifierMask = s.modifiers
        i.target = s.target
        return i
    }

    /// A group's items: its standard ones, or its views as menu items.
    private func made(_ index: Int, _ g: CommandGroupSpec) -> [NSMenuItem] {
        guard let core = cores[index] else { return g.items.map(native) }
        core.visited = []
        let tree = ResolveContext(host: core, path: "", environment: core.environment).resolve(core.root())
        let scratch = NSMenu(title: "")
        _fillMenu(scratch, from: tree) { action in
            let t = ActionTarget()
            t.action = action
            self.targets.append(t)
            return t
        }
        let items = scratch.itemArray
        scratch.removeAllItems()
        return items
    }
}

/// Adds a menu's items for views: buttons become items, toggles items
/// with a check mark, a picker its choices with the chosen one checked
/// (as an inline picker in a Mac's menu shows), dividers separators,
/// words items that can't be chosen, and a Menu a submenu. `target`
/// gives each item's action an object to call it on.
func _fillMenu(_ menu: NSMenu, from n: RNode, target: (@escaping () -> Void) -> ActionTarget) {
    func item(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(ActionTarget.fire(_:)), keyEquivalent: "")
        i.target = target(action)
        return i
    }
    switch n.kind {
    case .button(let title, let action), .clickArea(let title, let action):
        let i = item(title.isEmpty ? n.allText : title, action)
        if let key = n.keyEquivalent {   // a keyboard shortcut shows in the menu (freemac 1.231)
            i.keyEquivalent = key
            i.keyEquivalentModifierMask = n.keyModifiers
        }
        i.isEnabled = n.enabled
        menu.addItem(i)
    case .toggle(let title, let binding):
        let i = item(title) { binding.wrappedValue.toggle() }
        i.state = binding.wrappedValue ? .on : .off
        menu.addItem(i)
    case .picker(_, let titles, let selected, let choose, _):
        // a picker in a menu: its choices, the chosen one checked (freemac 1.286)
        for (k, t) in titles.enumerated() {
            let i = item(t) { choose(k) }
            i.state = k == selected ? .on : .off
            menu.addItem(i)
        }
    case .divider:
        menu.addItem(NSMenuItem.separator())
    case .text(let s):
        let i = NSMenuItem(title: s, action: nil, keyEquivalent: "")
        i.isEnabled = false
        menu.addItem(i)
    case .layered where n.children.contains(where: { if case .clickArea = $0.kind { true } else { false } }):
        // a plain-style button is its label with a click area over it; in a
        // menu it is one item, not its words and then the item (Pika's ⋯
        // menu, whose buttons take the plain style from the menu's own label)
        for c in n.children { if case .clickArea = c.kind { _fillMenu(menu, from: c, target: target) } }
    case .menu(let title):
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        for c in n.children { _fillMenu(sub, from: c, target: target) }
        i.submenu = sub
        menu.addItem(i)
    default:
        for c in n.children { _fillMenu(menu, from: c, target: target) }
    }
}

// ---- apps ------------------------------------------------------------------------------

/// An app made of scenes.
public protocol App {
    associatedtype Body: Scene
    @SceneBuilder var body: Body { get }
    init()
}

extension App {
    /// Runs the app: what @main calls.
    public static func main() {
        // the app's own @StateObject and the like are made once and kept
        let core = HostCore(root: { EmptyView() })
        let app = _attachProperties(Self(), slot: core.slot("app"),
                                    cx: ResolveContext(host: core, path: "app", environment: EnvironmentValues()))
        appPropertiesCore = core
        core.onInvalidate = { for f in appStateFollowers { f() } }
        // FERRY_SWIFTUI_TYPES=1: the app's scene type, as Ferry reads it
        if getenv("FERRY_SWIFTUI_TYPES") != nil {
            fputs("ferry: the app's scenes: \(String(reflecting: Body.self))\n", stderr)
        }
        let scenes = specs(app.body)
        // A menu bar item's views are made with the app's body, once, as on
        // a Mac; its menu is filled again from a body run afresh, so that
        // what the menu says follows the app's state (freemac 1.282)
        for (i, s) in scenes.enumerated() {
            guard case .menuBarExtra = s.kind else { continue }
            let made = s.content, title = s.title
            s.content = {
                let now = specs(app.body)
                if i < now.count, case .menuBarExtra = now[i].kind, now[i].title == title { return now[i].content() }
                return made()
            }
            // and its label too, from the app's state as it is now
            if let first = s.label {
                s.label = {
                    let now = specs(app.body)
                    if i < now.count, case .menuBarExtra = now[i].kind, let l = now[i].label { return l() }
                    return first()
                }
            }
        }
        // the app's name as its bundle gives it, as the app menu shows it
        // ("CodeEdit", not the type's "CodeEditApp"), or the type's when it
        // has no bundle (freemac 1.412)
        let info = Bundle.main.infoDictionary ?? [:]
        let bundled = [info["CFBundleName"], info["CFBundleDisplayName"]]
            .compactMap { $0 as? String }.first { !$0.isEmpty }
        AppRunner.run(scenes, name: bundled ?? String(describing: Self.self))
    }
}

/// Where the app's own properties are kept, for as long as it runs.
var appPropertiesCore: HostCore?

/// The app's own NSApplicationDelegate, made once, for
/// @NSApplicationDelegateAdaptor.
var adaptedDelegate: NSObject?

/// Gives a SwiftUI app an NSApplicationDelegate of its own, which hears
/// what the application tells its delegate.
@propertyWrapper
public struct NSApplicationDelegateAdaptor<DelegateType: NSObject & NSApplicationDelegate> {
    public init(_ type: DelegateType.Type = DelegateType.self) {
        if adaptedDelegate == nil { adaptedDelegate = DelegateType() }
    }
    public var wrappedValue: DelegateType { adaptedDelegate as! DelegateType }
}

extension NSApplicationDelegateAdaptor where DelegateType: ObservableObject {
    public init(_ type: DelegateType.Type = DelegateType.self) {
        if adaptedDelegate == nil { adaptedDelegate = DelegateType() }
    }
    public var projectedValue: ObservedObject<DelegateType>.Wrapper { ObservedObject(wrappedValue: wrappedValue).projectedValue }
}

final class AppRunner: NSObject, NSApplicationDelegate {
    static var current: AppRunner?

    // what the app's own delegate answers, it answers
    override func responds(to sel: Selector) -> Bool {
        if super.responds(to: sel) { return true }
        return adaptedDelegate?.responds(to: sel) ?? false
    }
    override func forwardingTarget(for sel: Selector) -> Any? {
        if let d = adaptedDelegate, d.responds(to: sel) { return d }
        return super.forwardingTarget(for: sel)
    }
    let scenes: [SceneSpec]
    let name: String
    var windows: [NSWindow] = []
    var settingsWindow: NSWindow?
    var statusItems: [(NSStatusItem, MenuBuilder?)] = []
    var labels: [StatusLabel] = []
    var menuBuilders: [MenuBuilder] = []
    var standardMenus: [StandardMenu] = []
    var targets: [ActionTarget] = []
    var extraWindows: [NSWindow] = []
    var windowsByID: [String: NSWindow] = [:]
    var windowsByValue: [AnyHashable: NSWindow] = [:]

    init(_ scenes: [SceneSpec], name: String) {
        self.scenes = scenes
        self.name = name
    }

    static func run(_ scenes: [SceneSpec], name: String) {
        let app = NSApplication.shared
        let runner = AppRunner(scenes, name: name)
        current = runner
        app.delegate = runner
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        if ProcessInfo.processInfo.environment["FERRY_SWIFTUI_SCENES"] != nil {
            // what Ferry made of the app's scenes (freemac 1.412)
            fputs("swiftui: app \"\(name)\", \(scenes.count) scenes\n", stderr)
            for s in scenes {
                fputs("swiftui: scene \(s.kind) \"\(s.title)\" id \(s.id ?? "-") groups \(s.groups.count) menus \(s.menus.count)\n", stderr)
                for g in s.groups { fputs("swiftui:   group \(g.mode) \(g.placement) views \(g.views != nil) items \(g.items.count)\n", stderr) }
            }
        }
        buildMainMenu()
        for s in scenes {
            switch s.kind {
            case .window:
                if windows.isEmpty {
                    let w = window(for: s)
                    windows.append(w)
                    if let id = s.id { windowsByID[id] = w }
                }
            case .menuBarExtra(let menu):
                addStatusItem(s, menu: menu)
            case .settings:
                break
            }
        }
        for w in windows { w.makeKeyAndOrderFront(nil) }
        _openWindowHandler = { [unowned self] id, value in
            if let value { self.openWindow(value: value, id: id) } else { self.openWindow(id: id) }
        }
        _dismissWindowHandler = { [unowned self] id in
            if let id { self.windowsByID[id]?.close() } else { NSApp.keyWindow?.close() }
        }
        _valueWindowMoved = { [unowned self] old, new in
            guard let old, let w = self.windowsByValue[old] else { return }
            self.windowsByValue[old] = nil
            if let new { self.windowsByValue[new] = w }
        }
        _dismissValueWindowHandler = { [unowned self] value in
            self.windowsByValue[value]?.close()
            self.windowsByValue[value] = nil
        }
        if let d = adaptedDelegate as? NSApplicationDelegate {
            d.applicationDidFinishLaunching?(n)
        }
        let env = ProcessInfo.processInfo.environment ?? [:]
        if env["FERRY_SWIFTUI_DUMP"] != nil || env["FERRY_SWIFTUI_CLICK"] != nil {
            let clicks = (env["FERRY_SWIFTUI_CLICK"] ?? "").split(separator: ",").map(String.init)
            Scheduler.shared.later { self.drive(clicks) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if let d = adaptedDelegate as? NSApplicationDelegate,
           let answer = d.applicationShouldTerminateAfterLastWindowClosed?(sender) {
            return answer
        }
        // as SwiftUI's: an app with windows of its own only, once they are closed
        return statusItems.isEmpty && adaptedDelegate == nil
            && scenes.contains { if case .window = $0.kind { return true }; return false }
    }

    /// Opens the window of the scene with this id, or brings it to the front.
    func openWindow(id: String?) {
        if let id, let w = windowsByID[id] { w.makeKeyAndOrderFront(nil); return }
        guard let s = scenes.first(where: { $0.id == id }) else {
            fputs("ferry: openWindow(id: \(id ?? "?")): no window with that id\n", stderr)
            return
        }
        let w = window(for: s)
        if let id { windowsByID[id] = w }
        extraWindows.append(w)
        w.makeKeyAndOrderFront(nil)
    }

    /// Opens a window for a value, from the WindowGroup that presents its
    /// type; one already open for the same value comes to the front, as on
    /// a Mac (freemac 1.435).
    func openWindow(value: AnyHashable, id: String?) {
        if let w = windowsByValue[value], w.isVisible { w.makeKeyAndOrderFront(nil); return }
        let type = ObjectIdentifier(Swift.type(of: value.base))
        guard let s = scenes.first(where: { $0.valueType == type && (id == nil || $0.id == id) }),
              let make = s.contentFor else {
            fputs("ferry: openWindow(value:): no window group for \(Swift.type(of: value.base))\n", stderr)
            return
        }
        let one = SceneSpec(.window, title: s.title, content: { make(value) })
        one.id = s.id
        one.size = s.size
        let w = window(for: one)
        windowsByValue[value] = w
        extraWindows.append(w)
        w.makeKeyAndOrderFront(nil)
    }

    func window(for s: SceneSpec) -> NSWindow {
        let host = _HostingViewBase(root: s.content)
        var size = s.size ?? host.idealSize
        let room = _HostingViewBase.room(for: nil)
        size = NSMakeSize(min(size.width, room.width), min(size.height, room.height))
        let w = NSWindow(contentRect: NSMakeRect(0, 0, max(size.width, 120), max(size.height, 40)),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        // A scene's window carries the scene's id, as SwiftUI's do: CodeEdit
        // opens its settings and then looks for the window by this name
        // among NSApp's windows, stopping when none has it (freemac 1.412).
        if let id = s.id { w.identifier = NSUserInterfaceItemIdentifier(rawValue: id) }
        w.contentView = host
        w.title = host.core.title ?? (s.title.isEmpty ? name : s.title)
        w.center()
        host.core.onInvalidate = { [weak w, weak host] in
            Scheduler.shared.later { if let t = host?.core.title, let w, w.title != t { w.title = t } }
        }
        return w
    }

    /// The main menu, laid out as SwiftUI lays out a Mac app's (freemac
    /// 1.406): the app menu, File, Edit, Format when the app adds to it,
    /// View, the app's own menus, Window and Help, each with its standard
    /// items, and what the app's CommandGroups put in their places, before
    /// them, after them or instead of them. Until 1.406 there were the app
    /// menu and the app's own menus only, and the groups were dropped.
    func buildMainMenu() {
        let groups = scenes.flatMap { $0.groups }
        func item(_ title: String, _ action: String, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = .command) -> StandardItem {
            StandardItem(title: title, action: Selector((action)), key: key, modifiers: modifiers)
        }
        typealias Place = StandardMenu.Place
        let main = NSMenu(title: "")
        func add(_ title: String, _ sections: [[Place]], always: Bool = true) -> NSMenu? {
            let menu = NSMenu(title: title)
            let filler = StandardMenu(sections, groups: groups)
            if !always && !filler.hasGroups { return nil }
            standardMenus.append(filler)
            filler.attach(menu)
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = menu
            main.addItem(top)
            return menu
        }

        var settingsItems: [StandardItem] = []
        if let settings = scenes.first(where: { if case .settings = $0.kind { return true }; return false }) {
            let t = ActionTarget()
            t.action = { [unowned self] in self.openSettings(settings) }
            targets.append(t)
            settingsItems = [StandardItem(title: "Settings\u{2026}", action: #selector(ActionTarget.fire(_:)), key: ",", target: t)]
        }
        var newItems: [StandardItem] = []
        if let group = scenes.first(where: { $0.isGroup }) {
            let t = ActionTarget()
            t.action = { [unowned self] in
                let w = self.window(for: group)
                self.extraWindows.append(w)
                w.makeKeyAndOrderFront(nil)
            }
            targets.append(t)
            newItems = [StandardItem(title: "New Window", action: #selector(ActionTarget.fire(_:)), key: "n", target: t)]
        }

        _ = add(name, [
            [Place("appInfo", [item("About \(name)", "orderFrontStandardAboutPanel:")])],
            [Place("appSettings", settingsItems)],
            [Place("systemServices", [])],
            [Place("appVisibility", [item("Hide \(name)", "hide:", "h"),
                                     item("Hide Others", "hideOtherApplications:", "h", [.command, .option]),
                                     item("Show All", "unhideAllApplications:")])],
            [Place("appTermination", [item("Quit \(name)", "terminate:", "q")])],
        ])
        _ = add("File", [
            [Place("newItem", newItems)],
            // saving documents and closing windows: Close is the app's to replace
            [Place("saveItem", [item("Close", "performClose:", "w")])],
            [Place("importExport", [])],
            [Place("printItem", [])],
        ])
        _ = add("Edit", [
            [Place("undoRedo", [item("Undo", "undo:", "z"), item("Redo", "redo:", "Z")])],
            [Place("pasteboard", [item("Cut", "cut:", "x"), item("Copy", "copy:", "c"), item("Paste", "paste:", "v"),
                                  item("Delete", "delete:"), item("Select All", "selectAll:", "a")])],
            [Place("textEditing", [])],
        ])
        _ = add("Format", [[Place("textFormatting", [])]], always: false)
        _ = add("View", [
            [Place("toolbar", [])],
            [Place("sidebar", [])],
            [Place("", [item("Enter Full Screen", "toggleFullScreen:", "f", [.command, .control])])],
        ])
        for s in scenes {
            for (title, content) in s.menus {
                let b = MenuBuilder(content)
                menuBuilders.append(b)
                let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                let menu = NSMenu(title: title)
                b.attach(menu)
                top.submenu = menu
                main.addItem(top)
            }
        }
        let windowMenu = add("Window", [
            [Place("windowSize", [item("Minimize", "performMiniaturize:", "m"), item("Zoom", "performZoom:")])],
            [Place("windowArrangement", [item("Bring All to Front", "arrangeInFront:")])],
            [Place("singleWindowList", []), Place("windowList", [])],
        ])
        let helpMenu = add("Help", [[Place("help", [item("\(name) Help", "showHelp:", "?")])]])
        NSApplication.shared.mainMenu = main
        NSApplication.shared.windowsMenu = windowMenu
        NSApplication.shared.helpMenu = helpMenu
    }

    func openSettings(_ s: SceneSpec) {
        if settingsWindow == nil {
            let w = window(for: s)
            w.title = host(w)?.core.title ?? "Settings"
            settingsWindow = w
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func addStatusItem(_ s: SceneSpec, menu: Bool) {
        let item = NSStatusBar.system.statusItem(withLength: NSVariableStatusItemLength)
        let glyph = s.image.map { Image.glyph($0) } ?? ""
        if let picture = s.picture {
            item.button?.image = picture
        } else if let name = s.image, let symbol = NSImage(systemSymbolName: name, accessibilityDescription: s.title) {
            // its symbol, as AppKit draws it (freemac 1.317)
            item.button?.image = symbol
        } else {
            item.button?.title = glyph.isEmpty ? s.title : glyph
        }
        item.button?.toolTip = s.title
        if let label = s.label { labels.append(StatusLabel(item, label)) }
        if menu {
            let b = MenuBuilder(s.content)
            let m = NSMenu(title: s.title)
            b.attach(m)
            item.menu = m
            statusItems.append((item, b))
        } else {
            let t = ActionTarget()
            t.action = { [unowned self] in
                if let w = self.extraWindows.first(where: { $0.title == s.title }) {
                    if w.isVisible { w.orderOut(nil) } else { w.makeKeyAndOrderFront(nil) }
                } else {
                    let w = self.window(for: s)
                    w.title = s.title
                    self.extraWindows.append(w)
                    w.makeKeyAndOrderFront(nil)
                }
            }
            targets.append(t)
            item.button?.target = t
            item.button?.action = #selector(ActionTarget.fire(_:))
            statusItems.append((item, nil))
        }
    }

    func host(_ w: NSWindow) -> _HostingViewBase? { w.contentView as? _HostingViewBase }

    // ---- the test driver

    func drive(_ clicks: [String], waited: Int = 0) {
        // views' tasks first, and the passes they cause, for up to two seconds
        let busy = _ViewWork.running > 0
            || (windows + extraWindows).contains { host($0)?.core.pending == true }
        if busy && waited < 200 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { self.drive(clicks, waited: waited + 1) }
            return
        }
        dump()
        guard let first = clicks.first else {
            let env = ProcessInfo.processInfo.environment ?? [:]
            if env["FERRY_SWIFTUI_CLICK"] != nil && env["FERRY_SWIFTUI_STAY"] == nil {
                NSApplication.shared.terminate(nil)
            }
            return
        }
        let rest = Array(clicks.dropFirst())
        if let b = findButton(first) {
            print("click \(first)")
            b.performClick(nil)
        } else if let c = findControl(first) {
            print("click \(first)")
            press(c, first)
        } else if first.hasPrefix("menu:"), click(menuItem: String(first.dropFirst(5))) {
            print("click \(first)")
        } else if first.hasPrefix("key:") {
            let name = String(first.dropFirst(4))
            print("press \(name)" + (press(key: name) ? "" : ": nothing took it"))
        } else {
            print("click \(first): no such button")
        }
        // after the pass the click causes
        Scheduler.shared.later { Scheduler.shared.later { self.drive(rest) } }
    }

    /// A key ("delete", "return", "escape" or a character) pressed in the
    /// frontmost window that handles it, as the views' key handlers see it.
    func press(key name: String) -> Bool {
        let named: [String: String] = ["delete": "\u{7F}", "return": "\r", "escape": "\u{1b}", "space": " "]
        let c = named[name] ?? name
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                       context: nil, characters: c, charactersIgnoringModifiers: c,
                                       isARepeat: false, keyCode: 0) else { return false }
        for w in drivenWindows.reversed() {
            if let core = host(w)?.core, core.handleKey(e) { return true }
        }
        return false
    }

    func allViews(_ v: NSView) -> [NSView] { [v] + (v is NSBox ? [] : v.subviews.flatMap { allViews($0) }) }

    /// The app's windows and the sheets on them, as the test driver sees them.
    var drivenWindows: [NSWindow] {
        var ws = windows + extraWindows + (settingsWindow.map { [$0] } ?? [])
        // and windows the app made itself, with SwiftUI in them (Loop's)
        // (sheets come with their window, below)
        for w in NSApp.windows where w.sheetParent == nil && w.isVisible && !ws.contains(where: { $0 === w }) {
            ws.append(w)
        }
        var all: [NSWindow] = []
        for w in ws.flatMap({ w in [w] + ((w.sheets as [NSWindow]?) ?? []) }) where !all.contains(where: { $0 === w }) {
            all.append(w)
        }
        return all
    }

    func findButton(_ title: String) -> NSButton? {
        for w in drivenWindows.reversed() {
            guard let c = w.contentView else { continue }
            for v in allViews(c) { if let b = v as? NSButton, b.title == title { return b } }
        }
        return nil
    }

    /// A switch by its label, the Nth stepper ("up:N", "down:N") or the
    /// segmented control with segment T ("segment:T").
    func findControl(_ name: String) -> NSControl? {
        var steppers: [NSStepper] = []
        for w in drivenWindows.reversed() {
            guard let c = w.contentView else { continue }
            for v in allViews(c) {
                if let sw = v as? NSSwitch, sw.toolTip == name { return sw }
                if let st = v as? NSStepper { steppers.append(st) }
                if let seg = v as? NSSegmentedControl, name.hasPrefix("segment:"),
                   (0..<seg.segmentCount).contains(where: { seg.label(forSegment: $0) == String(name.dropFirst(8)) }) {
                    return seg
                }
            }
        }
        for prefix in ["up:", "down:"] where name.hasPrefix(prefix) {
            if let n = Int(name.dropFirst(prefix.count)), n >= 1, n <= steppers.count { return steppers[n - 1] }
        }
        return nil
    }

    func press(_ c: NSControl, _ name: String) {
        if let sw = c as? NSSwitch {
            sw.performClick(nil)
        } else if let st = c as? NSStepper {
            st.doubleValue = name.hasPrefix("up:") ? st.doubleValue + 1 : st.doubleValue - 1
            _ = st.sendAction(st.action, to: st.target)
        } else if let seg = c as? NSSegmentedControl {
            let label = String(name.dropFirst(8))
            if let i = (0..<seg.segmentCount).first(where: { seg.label(forSegment: $0) == label }) {
                seg.selectedSegment = i
                _ = seg.sendAction(seg.action, to: seg.target)
            }
        }
    }

    func click(menuItem title: String) -> Bool {
        func search(_ m: NSMenu?) -> NSMenuItem? {
            guard let m else { return nil }
            for i in m.itemArray {
                if i.title == title { return i }
                if let f = search(i.submenu) { return f }
            }
            return nil
        }
        let menus = [NSApplication.shared.mainMenu] + statusItems.map { $0.0.menu }
        for m in menus {
            if let i = search(m), let t = i.target as? ActionTarget { t.fire(i); return true }
        }
        return false
    }

    func dump() {
        for w in drivenWindows where w.isVisible {
            print((w.sheetParent != nil ? "sheet" : "window") + " \"\(w.title)\" \(Int(w.contentView?.frame.width ?? 0))x\(Int(w.contentView?.frame.height ?? 0))")
            guard let c = w.contentView else { continue }
            for v in allViews(c) where v !== c { print("  " + describe(v)) }
        }
        for (item, builder) in statusItems {
            if let builder, let m = item.menu { builder.menuNeedsUpdate(m) }   // as when it opens
            print("status item \"\(item.button?.title ?? "")\"" + (item.button?.image != nil ? " with a picture" : ""))
            func show(_ m: NSMenu, _ indent: String) {
                for i in m.itemArray {
                    if i.isSeparatorItem { print(indent + "---"); continue }
                    print(indent + "item \"\(i.title)\"" + (i.state == .on ? " (checked)" : "") + (i.isEnabled ? "" : " (disabled)"))
                    if let s = i.submenu { show(s, indent + "  ") }
                }
            }
            if let m = item.menu { show(m, "  ") }
        }
    }

    func describe(_ v: NSView) -> String {
        let f = v.frame
        let at = "at \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))"
        var s: String
        if let b = v as? NSButton {
            s = (b.isTransparent ? "plain button \"" : "button \"") + b.title + "\""
            if b.keyEquivalent == "\r" { s += " (default)" }
            if b.state == .on { s += " (on)" }
        } else if let t = v as? NSTextField {
            s = (t.isEditable ? "field \"" : "text \"") + t.stringValue + "\""
        } else if let i = v as? NSImageView, let name = i.image?.accessibilityDescription, !name.isEmpty {
            s = "symbol \"\(name)\""
        } else if let sl = v as? NSSlider {
            s = "slider \(sl.doubleValue)"
        } else if let sw = v as? NSSwitch {
            s = "switch \"\(sw.toolTip ?? "")\"" + (sw.state == .on ? " (on)" : "")
        } else if v is NSStepper {
            s = "stepper"
        } else if let seg = v as? NSSegmentedControl {
            s = "segmented " + (0..<seg.segmentCount).map {
                "\"\(seg.label(forSegment: $0) ?? "")\"" + ($0 == seg.selectedSegment ? "*" : "")
            }.joined(separator: " ")
        } else {
            s = String(describing: type(of: v))
        }
        if let c = v as? NSControl, !c.isEnabled { s += " (disabled)" }
        return s + " " + at
    }
}

/// A menu bar item whose label is views of the app's own: the views are kept
/// in a hosting view of their own, and drawn into the item's picture each
/// time they change, or the app's state does (freemac 1.301).
final class StatusLabel {
    let item: NSStatusItem
    let host: _HostingViewBase
    var drawn: Data?

    init(_ item: NSStatusItem, _ label: @escaping () -> any View) {
        self.item = item
        host = _HostingViewBase(root: label)
        host.core.onUpdate = { [weak self] in self?.draw() }
        // the label is made from the app's state: when that changes, again
        appStateFollowers.append { [weak self] in self?.host.core.invalidate() }
        host.core.update()
    }

    func draw() {
        var size = host.core.fittingSize(nil)
        size = CGSize(width: ceil(min(size.width, 1000)), height: ceil(min(size.height, 22)))
        guard size.width >= 1, size.height >= 1 else { return }
        if host.frame.size != size {
            host.frame = NSRect(origin: .zero, size: size)
            host.core.layout()
        }
        let k: CGFloat = 2
        let made: NSBitmapImageRep? = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * k),
                                         pixelsHigh: Int(size.height * k), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: "NSDeviceRGBColorSpace",
                                         bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep = made else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        // the same picture as last time is not sent to the menu bar again
        let bytes = rep.tiffRepresentation
        if let bytes, bytes == drawn { return }
        drawn = bytes
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        item.button?.image = image
        item.button?.title = ""
    }
}

/// Who is told when the app's own state changes: what it shows in the menu
/// bar is made from it.
var appStateFollowers: [() -> Void] = []
