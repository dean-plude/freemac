// SPDX-License-Identifier: GPL-3.0-or-later
//
// How Ferry's SwiftUI draws (freemac 1.227); Ferry's own design.
//
//   1. resolve: the root view's body is run, and its body's body, down to
//      the views Ferry draws itself (Text, Button, the stacks...), which
//      make a tree of RNodes. Each view's place in the tree is its path
//      (the type of each view on the way down and its index among its
//      siblings, or its ForEach identifier), and a Slot kept for each path
//      holds its @State and the like from one pass to the next.
//   2. reconcile: each node that is an AppKit control gets the NSView kept
//      for its path, made the first time, and is brought up to date.
//   3. layout: sizes are worked out in Swift, in the way Apple's
//      documentation describes SwiftUI's: a parent proposes a size, a child
//      chooses its own, and stacks share what is left among the children
//      that can grow. The views then get their frames, in a flipped
//      hosting view.
//
// Any change of state runs all three again, soon after (coalesced).

import AppKit

// ---- the resolved tree -----------------------------------------------------------------

enum Axis2 { case horizontal, vertical }

final class RNode {
    enum Kind {
        case empty, group
        case text(String)
        case button(String, () -> Void)
        case clickArea(String, () -> Void)   // a plain button: its label's views, with this over them
        case toggle(String, Binding<Bool>)
        case switchToggle(String, Binding<Bool>)   // the switch style's switch, beside its label
        case textField(String, Binding<String>, secure: Bool)
        case slider(Binding<Double>, ClosedRange<Double>)
        case stepper(String, () -> Void, () -> Void)
        case picker(String, [String], Int, (Int) -> Void, segmented: Bool)
        case progress(Double?)
        case spacer(CGFloat?)
        case divider
        case color(Color)
        case image(String)
        case stack(Axis2, CGFloat, alignment: Int)    // alignment: -1 leading/top, 0 center, 1 trailing/bottom
        case zstack(Alignment)
        case scroll
        case padding(NSEdgeInsets)
        case frame(width: CGFloat?, height: CGFloat?, minWidth: CGFloat?, maxWidth: CGFloat?,
                   minHeight: CGFloat?, maxHeight: CGFloat?, alignment: Alignment)
        case background(Color)
        case section(String?)
        case menu(String)
        case hosted(make: () -> NSView, update: (NSView) -> Void)   // an NSViewRepresentable's view
        case shape(ShapeSpec)
        case layered(primary: Int, alignment: Alignment)   // an overlay or background: the primary child sets the size
        case geometry((CGSize) -> Void)                    // a GeometryReader, told the size it is given
        case custom(_CustomLayout)                         // an app's own Layout (freemac 1.288)
    }

    var kind: Kind
    var children: [RNode]
    /// A wrapped AppKit view's own sizing: its sizeThatFits, nil for the
    /// usual (freemac 1.305). Set only for an app's NSViewRepresentable.
    var fits: ((Proposal, NSView) -> CGSize?)?
    /// The shape its views are drawn inside, for the rectangle it is placed
    /// in (clipShape, or a mask that is a shape) (freemac 1.305).
    var clip: ((CGRect) -> NSBezierPath)?
    /// How far its views are moved from where they are laid out (offset),
    /// which changes nothing around them (freemac 1.399: CodeEdit's panels).
    var shift = CGSize.zero
    /// Where it was last placed, in its window's content view.
    var placed = CGRect.zero
    /// Told where it is placed each layout: a reader that reads where it is,
    /// a view an anchor is made from, a named coordinate space (1.434).
    var onPlace: ((CGRect) -> Void)?
    var path = ""
    var unmeasured = false   // a GeometryReader not yet given its size (freemac 1.293)
    var font: Font?
    var foreground: Color?
    var textRuns: [_TextRun]?           // a text's stretches that look their own ways (1.418)
    var bezel: Color?                   // a prominent button's fill, its tint (1.419)
    var gesture: _GestureParts?         // a click area's drag or double click (1.420)
    var pin: CGPoint?                   // .position: its content's centre, in the room it is given (1.420)
    var scale: CGSize?                  // scaleEffect: drawn this much larger, about its anchor (1.422)
    var scaleAnchor = CGPoint(x: 0.5, y: 0.5)
    var turn: CGFloat = 0               // rotationEffect: radians, clockwise on screen (1.424)
    var drawing = CGAffineTransform.identity   // the scale and turn its views are drawn with
    var drawnAt = CGRect.zero           // placed, as drawn after any scaleEffect around it (1.422)
    var shadow: NSShadow?               // .shadow: cast by the views inside (1.423)
    var filter: _ViewFilter?            // colour effects and blur: the views inside drawn through it (1.425)
    var enabled = true
    var help: String?
    var tag: AnyHashable?
    var view: NSView?
    var keyEquivalent: String?          // a button's keyboard shortcut (freemac 1.231)
    var keyModifiers: NSEvent.ModifierFlags = []
    var controlSize: ControlSize = .regular
    var wide = false                    // a button or picker that takes the width it's given
    var segment = false   // a button in a ControlGroup: as wide as it is given, narrower too (freemac 1.283)
    var momentary = false               // segments that act when clicked, a ControlGroup's buttons (freemac 1.287)
    var segmentsEnabled: [Bool] = []
    var alpha: CGFloat = 1              // how see-through it is drawn (freemac 1.280)
    var preferences: [ObjectIdentifier: Any] = [:]   // values it passes up to its containers
    var tabLabel: String?               // what a tabItem names its tab (freemac 1.282)
    var lineLimit: Int?                 // a text's most lines, from .lineLimit (freemac 1.283)
    var keepsWidth = false              // in a fixedSize: a text that doesn't wrap
    var idealWidth: CGFloat?            // a frame's ideal width and height, used with no size
    var idealHeight: CGFloat?           // proposed and by fixedSize (freemac 1.399)
    /// The edges whose safe area it ignores (Edge.Set's bits), so an inset
    /// set along one lies over it instead of pushing it aside (freemac 1.399).
    var ignoredEdges: Int8 = 0
    var fixesHeight = false             // under a vertical fixedSize: offered no height, so as tall as it would be
    var keepsHeight = false             // a scroll view in a vertical fixedSize: as tall as its content
    var scrollRange: CGFloat = 0        // a scroll view: how much taller its content is than it (1.413)
    var scrollOffset: CGFloat = 0       // and how far down it is scrolled
    var scrollsAcross = false           // a scroll view that scrolls sideways (1.414)
    var scrollsDown = true              // and one that scrolls up and down
    var scrollRangeX: CGFloat = 0       // how much wider its content is than it
    var scrollOffsetX: CGFloat = 0      // and how far right it is scrolled
    var scrollIDs: [AnyHashable] = []   // its identities, as ScrollViewProxy.scrollTo finds it (1.415)
    var picture: NSImage?               // an image's picture, for a menu item made from it
    var itemPictures: [NSImage?] = []   // a pop-up's items' pictures
    var focus: _FocusLink?              // a text field's tie to a focus state (freemac 1.282)
    var alignKey: AlignmentKey?         // which guide a stack lines its views up on (freemac 1.283)
    var guides: [AlignmentKey: (ViewDimensions) -> CGFloat] = [:]   // where its own guides fall, as alignmentGuide says
    var implicitTag: AnyHashable?       // a ForEach element's identifier, its tag in a picker (1.282)
    var menuIndicator = true            // a pop-up's arrows, gone with .menuIndicator(.hidden) (1.286)
    var borderless = false              // a pop-up drawn as its title alone, as a plain button (1.286)
    var menuLabel: RNode?               // a menu's own label views, drawn with the pull-down clear over them (1.389)
    var hitTesting = true               // takes clicks; .allowsHitTesting(false) lets them through (1.286)
    var layoutValues: [ObjectIdentifier: Any] = [:]   // what .layoutValue gave an app's layout (1.288)
    var layoutPriority: Double = 0
    var rowBackground: RNode?          // .listRowBackground, drawn behind the row by a List (1.398)
    var deleteRow: (() -> Void)?       // a ForEach row's .onDelete, which a List calls on the Delete key (1.435)
    var lineSpacing: CGFloat = 0       // a text's room between lines, from .lineSpacing (1.436)
    var gridRow = false                 // a Grid's row, whose views are its cells (1.288)
    var gridSpan = 1                    // how many of a grid's columns a cell takes
    var gridColumnAlign: Int?           // how a grid cell lines up in its column

    init(_ kind: Kind, children: [RNode] = []) {
        self.kind = kind
        self.children = children
    }

    /// The first words in the node, as a picker's choice shows them.
    /// The first picture in the node and the nodes in it.
    var firstPicture: NSImage? {
        if let picture { return picture }
        for c in children { if let p = c.firstPicture { return p } }
        return nil
    }

    var firstText: String? {
        if case .text(let s) = kind { return s }
        for c in children { if let s = c.firstText { return s } }
        return nil
    }

    /// The words in the node and the nodes in it, in order: a label's title.
    var allText: String {
        var words: [String] = []
        func walk(_ n: RNode) {
            if case .text(let s) = n.kind, !s.isEmpty { words.append(s) }
            for c in n.children { walk(c) }
        }
        walk(self)
        return words.joined(separator: " ")
    }

    /// The node, its groups opened: what a stack lays out one by one.
    var flattened: [RNode] {
        switch kind {
        case .group: return children.flatMap { $0.flattened }
        case .empty: return []
        default: return [self]
        }
    }
}

// ---- resolving -------------------------------------------------------------------------

/// A short name for a view's type in a path. A view's place is its path,
/// the types and positions from the root down; with each type's whole name
/// in it, a deep window's paths ran to tens of thousands of characters,
/// and hashing them was most of the work of every pass (Ice's settings,
/// freemac 1.293). Each type gets its own token, the same for the process.
nonisolated(unsafe) private var _typeTokens: [ObjectIdentifier: String] = [:]
private let _typeTokenLock = NSLock()
func _typeToken(_ type: Any.Type) -> String {
    let id = ObjectIdentifier(type)
    _typeTokenLock.lock()
    defer { _typeTokenLock.unlock() }
    if let t = _typeTokens[id] { return t }
    let t = "t" + String(_typeTokens.count, radix: 36)
    _typeTokens[id] = t
    return t
}

/// Where in the tree a view is being resolved, and what it inherits.
final class ResolveContext {
    unowned let host: HostCore
    let path: String
    var environment: EnvironmentValues

    init(host: HostCore, path: String, environment: EnvironmentValues) {
        self.host = host
        self.path = path
        self.environment = environment
    }

    func child(_ component: String) -> ResolveContext {
        ResolveContext(host: host, path: path + "/" + component, environment: environment)
    }

    func resolve(_ view: any View, at index: Int) -> RNode {
        child("\(index)").resolve(view)
    }

    func resolve(_ view: any View, key: AnyHashable) -> RNode {
        let n = child("#\(key.hashValue)").resolve(view)
        n.scrollIDs.append(key)
        return n
    }

    /// The node for a view, here.
    func resolve(_ view: any View) -> RNode {
        let cx = child(_typeToken(type(of: view)))
        let node: RNode
        if let p = view as? _PrimitiveView {
            node = p._resolve(cx)
        } else if let r = view as? any NSViewRepresentable {
            node = r._hostedNode(cx)
        } else if let r = view as? any NSViewControllerRepresentable {
            node = r._hostedNode(cx)
        } else {
            node = cx.resolveBody(of: view)
        }
        if node.path.isEmpty { node.path = cx.path }
        if node.font == nil { node.font = environment.font }
        if node.foreground == nil { node.foreground = environment.foreground }
        if case .text = node.kind, node.lineLimit == nil { node.lineLimit = environment.lineLimit }
        if case .text = node.kind, node.lineSpacing == 0 { node.lineSpacing = environment.lineSpacing }
        if !environment.isEnabled { node.enabled = false }
        return node
    }

    private func resolveBody<V: View>(of view: V) -> RNode {
        let v = attached(view)
        return _observing(host: host) { resolve(v.body) }
    }

    var hostIfAny: HostCore? { host }

    /// The view, its @State and the like pointed at the storage for this
    /// place: each is filled in where its field is, in the view's copy.
    func attached<V>(_ view: V) -> V {
        let slot = host.slot(path)
        host.visited.insert(path)
        return _attachProperties(view, slot: slot, cx: self)
    }
}

/// Where each stored property of a struct is, from the type's own
/// metadata (its field offset vector), as the Swift runtime keeps it; nil
/// for anything else.
func _fieldOffsets(_ type: Any.Type) -> [Int]? {
    let md = unsafeBitCast(type, to: UnsafeRawPointer.self)
    guard md.load(as: Int.self) == 0x200 else { return nil }     // a struct
    let desc = md.load(fromByteOffset: 8, as: UnsafeRawPointer.self)
    let count = Int(desc.load(fromByteOffset: 20, as: UInt32.self))
    let vector = Int(desc.load(fromByteOffset: 24, as: UInt32.self))
    guard count > 0, vector > 0 else { return count == 0 ? [] : nil }
    let base = md + vector * MemoryLayout<Int>.size
    return (0..<count).map { Int(base.load(fromByteOffset: $0 * 4, as: UInt32.self)) }
}

/// A view or an app with its property wrappers attached to a slot's storage.
func _attachProperties<V>(_ value: V, slot: Slot, cx: ResolveContext, keyBase: Int = 0) -> V {
    var copy = value
    let children = Array(Mirror(reflecting: value).children)
    // a property wrapper of the app's own (a DynamicProperty struct) with
    // ours inside it is attached too, as a Mac's SwiftUI does: the
    // Defaults package's @Default keeps a @StateObject that tells its view
    // when the setting changes (freemac 1.389, Pika's toolbar)
    func nested(_ v: Any) -> Bool {
        guard !(v is _AttachableProperty), v is DynamicProperty, keyBase < 1 << 40 else { return false }
        return Mirror(reflecting: v).children.contains { $0.value is _AttachableProperty || nested($0.value) }
    }
    guard children.contains(where: { $0.value is _AttachableProperty || nested($0.value) }) else { return value }
    let offsets = _fieldOffsets(V.self)
    withUnsafeMutableBytes(of: &copy) { raw in
        for (i, child) in children.enumerated() {
            let key = keyBase * 64 + i + 1
            if var p = child.value as? _AttachableProperty {
                p._attach(to: slot, key: key, cx: cx)
                if let offsets, i < offsets.count, let base = raw.baseAddress { p._store(at: base + offsets[i]) }
            } else if let d = child.value as? any DynamicProperty, nested(d),
                      let offsets, i < offsets.count, let base = raw.baseAddress {
                _attachNested(d, at: base + offsets[i], slot: slot, cx: cx, key: key)
            }
        }
    }
    return copy
}

private func _attachNested<P: DynamicProperty>(_ p: P, at where_: UnsafeMutableRawPointer, slot: Slot,
                                               cx: ResolveContext, key: Int) {
    where_.assumingMemoryBound(to: P.self).pointee = _attachProperties(p, slot: slot, cx: cx, keyBase: key)
}

// ---- the hosting core: slots, views and passes ------------------------------------------

final class ActionTarget: NSObject {
    var action: () -> Void = {}
    @objc func fire(_ sender: Any?) { action() }
}

/// A hosting view's state between passes.
/// Light or dark, as a window, or the app when it has none, is drawn.
func _colorScheme(of window: NSWindow?) -> ColorScheme {
    let appearance = window?.effectiveAppearance ?? NSApp?.effectiveAppearance
    guard let appearance else { return .light }
    let match = appearance.bestMatchFromAppearances(withNames: [NSAppearanceNameAqua, NSAppearanceNameDarkAqua])
    return match == NSAppearanceNameDarkAqua ? .dark : .light
}

final class HostCore {
    var root: () -> any View
    var slots: [String: Slot] = [:]
    var visited: Set<String> = []
    var views: [String: NSView] = [:]
    var shownRuns: [String: [_TextRun]] = [:]   // the stretches each text field shows (1.418)
    var shownSpacing: [String: _SpacedText] = [:]   // texts drawn with room between lines (1.436)
    var targets: [String: ActionTarget] = [:]
    var fieldDelegates: [String: _FieldDelegate] = [:]
    var appearHandlers: [() -> Void] = []
    var environment = EnvironmentValues()
    weak var container: NSView?
    var tree: RNode?
    var pending = false
    var updating = false
    var unmeasuredDepth = 0   // resolving inside a GeometryReader not yet given its size
    /// The colour scheme a view asked its window to be drawn in this pass,
    /// and the one last given the window (1.434).
    var preferredScheme: ColorScheme?
    /// The coordinate spaces views are named, by name, where they were
    /// placed; and whether anything has read one (1.434).
    var namedSpaces: [AnyHashable: CGRect] = [:]
    var namedSpacesRead = false
    var appliedScheme: ColorScheme?
    var onInvalidate: (() -> Void)?
    var title: String?
    var onUpdate: (() -> Void)?
    var keyHandlers: [_KeyHandler] = []   // the views' onKeyPress, innermost first (freemac 1.282)
    var keyMonitor: Any?
    /// The views of an app's own roots that it hosts somewhere else, by
    /// place, kept up to date as this host's bodies run again (freemac 1.399).
    var elementSources: [String: _ElementSource] = [:]
    /// How far down each scroll view is scrolled, by its place (freemac 1.413).
    var scrollOffsets: [String: CGFloat] = [:]
    /// The last value each .animation(_:value:) saw, and the animations
    /// asked for by place in this update: nil inside one means no
    /// animation there (freemac 1.426).
    var animationValues: [String: Any] = [:]
    var implicitAnimations: [String: Animation?] = [:]
    /// How each clipped view is cut, for cutting it again on the way.
    var clipRecipes: [ObjectIdentifier: [_Animator.Clip]] = [:]
    /// How the views inside a place come and go, as this update and the
    /// one before set them, and the views on their way out (1.427).
    var transitions: [String: AnyTransition] = [:]
    var lastTransitions: [String: AnyTransition] = [:]
    var leaving: [NSView] = []
    /// The angles rotationEffect turns the views at a place by, whole
    /// turns included, in this update and the one before (1.428).
    var turns: [String: CGFloat] = [:]
    var lastTurns: [String: CGFloat] = [:]
    /// The places matchedGeometryEffect names, in this update and the one
    /// before (1.429).
    struct Match {
        var key: _MatchKey
        var path: String
        var source: Bool
        var properties: MatchedGeometryProperties
        var anchor: UnitPoint
        /// The node it frames, whose place is the frame matched.
        var node: RNode
    }
    var matched: [Match] = []
    var lastMatched: [Match] = []
    /// The part of the window each view inside a scroll view shows in.
    var shown: [ObjectIdentifier: CGRect] = [:]
    static var all: [Weak] = []

    final class Weak { weak var core: HostCore?; init(_ c: HostCore) { core = c } }

    init(root: @escaping () -> any View) {
        self.root = root
        HostCore.all.append(Weak(self))
    }

    deinit { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } }

    func slot(_ path: String) -> Slot {
        if let s = slots[path] { return s }
        let s = Slot()
        slots[path] = s
        return s
    }

    /// State changed: run the bodies again, soon (once for many changes).
    func invalidate() {
        if _traceInvalidate {
            fputs("swiftui: invalidate \(ObjectIdentifier(self)) pending \(pending)\n", stderr)
            // FERRY_SWIFTUI_INVALIDATE=2: and from where (freemac 1.293)
            if _traceInvalidateCallers, !pending {
                for line in Thread.callStackSymbols.prefix(14) { fputs("swiftui:   \(line)\n", stderr) }
            }
        }
        if pending { return }
        pending = true
        Scheduler.shared.later { [weak self] in
            guard let self, self.pending else { return }
            self.update()
        }
        onInvalidate?()
    }

    /// Run the bodies, bring the views up to date and lay them out.
    func update() {
        pending = false
        guard let container, !updating else { return }
        updating = true
        defer { updating = false }
        visited = []
        keyHandlers = []
        // how each view looks before the change, for the ones an animation
        // moves from there (1.426)
        let requested = _Animator.requested
        let watching = requested != nil || !animationValues.isEmpty || _Animator.shared.running
        var before: [String: (NSView, _Animator.Look)] = [:]
        if watching { for (p, v) in views { before[p] = (v, _Animator.look(v)) } }
        implicitAnimations = [:]
        let first = self.tree == nil
        lastTransitions = transitions
        transitions = [:]
        lastTurns = turns
        turns = [:]
        lastMatched = matched
        matched = []
        // light or dark as the window it is in is drawn, unless the host's
        // own environment says; a view's preferredColorScheme asks for one
        // for its whole window (1.434)
        var env = environment
        if !env._setsColorScheme { env.colorScheme = _colorScheme(of: container.window) }
        preferredScheme = nil
        let cx = ResolveContext(host: self, path: "", environment: env)
        let tree = cx.resolve(root())
        self.tree = tree
        if let window = container.window, preferredScheme != appliedScheme {
            appliedScheme = preferredScheme
            window.appearance = appliedScheme.map {
                NSAppearance(named: $0 == .dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua)
            } ?? nil
            if env.colorScheme != _colorScheme(of: window), !env._setsColorScheme { invalidate() }
        }
        var used = Set<String>()
        var order: [NSView] = []
        reconcile(tree, used: &used, order: &order)
        let shownBefore = container.subviews ?? []
        var goes: [(String, NSView)] = []
        for (path, v) in views where !used.contains(path) {
            // a view an animated change takes away goes as its transition
            // says before it is gone (1.427)
            if !first, v.superview === container, !v.isHidden, v.alphaValue > 0 { goes.append((path, v)) }
            else { v.removeFromSuperview() }
            views[path] = nil
            targets[path] = nil
            fieldDelegates[path] = nil
            shownRuns[path] = nil
        }
        // state kept only for the views still there
        slots = slots.filter { visited.contains($0.key) }
        // the views in the order of the tree, a background before what's on it
        leave(goes, requested, shownBefore, &order)
        let current: [NSView] = container.subviews ?? []
        if current.count != order.count || zip(current, order).contains(where: { $0 !== $1 }) {
            container.subviews = order
        }
        layout()
        animate(from: before, requested, first: first)
        onUpdate?()
        applyFocus()
        let handlers = appearHandlers
        appearHandlers = []
        for h in handlers { h() }
    }

    /// The wheel over a scroll view that has more than it shows scrolls it:
    /// the innermost one there that can still go that way, as on a Mac
    /// (freemac 1.413). dy is in points, up the screen to go toward the top;
    /// dx likewise, toward the left. A mouse's wheel, which only turns up
    /// and down, scrolls a view that only goes sideways when nothing under
    /// the pointer goes up and down (freemac 1.414).
    func scroll(at p: CGPoint, by dy: CGFloat, across dx: CGFloat = 0, wheelOnly: Bool = false) -> Bool {
        guard let tree, dy != 0 || dx != 0 else { return false }
        var under: [RNode] = []
        func walk(_ n: RNode, _ visible: CGRect?) {
            var inner = visible
            if case .scroll = n.kind, n.scrollRange > 0 || n.scrollRangeX > 0 {
                let r = visible?.intersection(n.placed) ?? n.placed
                if r.contains(p) { under.append(n) }
                inner = r
            }
            for c in n.children { walk(c, inner) }
        }
        walk(tree, nil)
        func moved(_ n: RNode, _ dx: CGFloat, _ dy: CGFloat) -> Bool {
            let toY = min(max(0, n.scrollOffset - dy), n.scrollRange)
            let toX = min(max(0, n.scrollOffsetX - dx), n.scrollRangeX)
            if abs(toY - n.scrollOffset) < 0.5 && abs(toX - n.scrollOffsetX) < 0.5 { return false }
            scrollOffsets[n.path] = toY
            scrollOffsets[n.path + "#x"] = toX
            layout()
            container?.needsDisplay = true
            return true
        }
        for n in under.reversed() where moved(n, dx, dy) { return true }
        if wheelOnly && dx == 0 {
            for n in under.reversed() where n.scrollRange == 0 && moved(n, dy, 0) { return true }
        }
        return false
    }

    /// Page Up, Page Down, Home and End from a view inside a scroll view
    /// move the innermost one around it that has more than it shows, as a
    /// Mac's scroll view takes the keys the views in it leave alone
    /// (freemac 1.416). step is -1 or 1 for a page, -2 or 2 for an end.
    func scrollKey(from v: NSView, step: Int) -> Bool {
        guard let tree else { return false }
        var found: RNode?
        func walk(_ n: RNode, _ around: RNode?) -> Bool {
            var inner = around
            if case .scroll = n.kind, n.scrollRange > 0 { inner = n }
            if let nv = n.view, nv === v || v.isDescendant(of: nv) { found = inner; return true }
            for c in n.children where walk(c, inner) { return true }
            return false
        }
        _ = walk(tree, nil)
        guard let n = found else { return false }
        let page = max(n.placed.height - 10, n.placed.height / 2)
        let to: CGFloat
        switch step {
        case -1: to = n.scrollOffset - page
        case 1: to = n.scrollOffset + page
        case -2: to = 0
        default: to = n.scrollRange
        }
        let y = min(max(0, to), n.scrollRange)
        guard abs(y - n.scrollOffset) >= 0.5 else { return true }
        scrollOffsets[n.path] = y
        layout()
        container?.needsDisplay = true
        return true
    }

    /// Where a ScrollViewProxy asked to go, by a view's identity, for the
    /// next layout (freemac 1.415).
    var pendingScroll: (AnyHashable, UnitPoint?)?

    func scrollTo(_ id: AnyHashable, anchor: UnitPoint?) {
        pendingScroll = (id, anchor)
        Scheduler.shared.later { [weak self] in
            guard let self, self.pendingScroll != nil else { return }
            self.layout()
            self.container?.needsDisplay = true
        }
    }

    /// Moves the innermost scroll view around the view with this identity
    /// so that it shows: with an anchor, that point of it lines up with the
    /// same point of the scroll view; without one, it moves only as far as
    /// it must. Returns whether anything moved.
    private func _scrollTarget(_ tree: RNode, _ id: AnyHashable, _ anchor: UnitPoint?) -> Bool {
        func extent(_ n: RNode) -> CGRect {
            if case .group = n.kind {
                return n.children.map(extent).filter { !$0.isNull }.reduce(CGRect.null) { $0.union($1) }
            }
            return n.placed
        }
        func find(_ n: RNode, _ scroll: RNode?) -> (RNode, RNode)? {
            if let scroll, n.scrollIDs.contains(id) { return (n, scroll) }
            var inner = scroll
            if case .scroll = n.kind { inner = n }
            for c in n.children { if let f = find(c, inner) { return f } }
            return nil
        }
        guard let (n, s) = find(tree, nil) else { return false }
        let r = extent(n), vp = s.placed
        guard !r.isNull else { return false }
        func to(_ off: CGFloat, _ lo: CGFloat, _ hi: CGFloat, _ vlo: CGFloat, _ vhi: CGFloat,
                _ a: CGFloat?, _ range: CGFloat) -> CGFloat {
            var v = off
            if let a { v = off + (lo - vlo) - a * ((vhi - vlo) - (hi - lo)) }
            else if lo < vlo { v = off + (lo - vlo) }
            else if hi > vhi { v = off + min(hi - vhi, lo - vlo) }
            return min(max(0, v.rounded()), range)
        }
        let y = to(s.scrollOffset, r.minY, r.maxY, vp.minY, vp.maxY, anchor?.y, s.scrollRange)
        let x = to(s.scrollOffsetX, r.minX, r.maxX, vp.minX, vp.maxX, anchor?.x, s.scrollRangeX)
        if y == s.scrollOffset && x == s.scrollOffsetX { return false }
        scrollOffsets[s.path] = y
        scrollOffsets[s.path + "#x"] = x
        return true
    }

    /// The animation for the view at a place: the one set nearest round it
    /// by .animation or a transaction, or else withAnimation's.
    private func animation(at path: String, _ requested: Animation?) -> Animation? {
        var best: (Int, Animation?)? = nil
        for (p, a) in implicitAnimations where path == p || path.hasPrefix(p + "/") || p.isEmpty {
            if best == nil || p.count > best!.0 { best = (p.count, a) }
        }
        return best.map { $0.1 } ?? requested
    }

    /// The transition for the views at a place, and the place it was set
    /// at: the one nearest round it, or else a fade.
    private func transition(at path: String, _ map: [String: AnyTransition]) -> (String, AnyTransition) {
        var best: (String, AnyTransition)? = nil
        for (p, t) in map where path == p || path.hasPrefix(p + "/") || p.isEmpty {
            if best == nil || p.count > best!.0.count { best = (p, t) }
        }
        return best ?? ("", .opacity)
    }

    /// How views look at the far end of their transition: faded, scaled
    /// about a point of the views together, moved, or past an edge of the
    /// window.
    private func gone(_ views: [NSView], _ parts: [_TransitionPart]) -> [_Animator.Look] {
        let looks = views.map(_Animator.look)
        guard let container, !parts.isEmpty else { return looks }
        let all = looks.reduce(CGRect.null) { $0.union($1.frame) }
        let b = container.bounds, flipped = container.isFlipped
        return looks.map { l0 in
            var l = l0
            for part in parts {
                switch part {
                case .opacity:
                    l.alpha = 0
                case .scale(let k, let anchor):
                    let k = max(k, 0.01)
                    let ax = all.minX + anchor.x * all.width
                    let ay = flipped ? all.minY + anchor.y * all.height : all.maxY - anchor.y * all.height
                    l.frame = CGRect(x: ax + (l.frame.minX - ax) * k, y: ay + (l.frame.minY - ay) * k,
                                     width: l.frame.width * k, height: l.frame.height * k)
                case .offset(let d):
                    l.frame = l.frame.offsetBy(dx: d.width, dy: flipped ? d.height : -d.height)
                case .move(let edge):
                    var dx: CGFloat = 0, dy: CGFloat = 0
                    switch edge {
                    case .leading: dx = b.minX - all.maxX
                    case .trailing: dx = b.maxX - all.minX
                    case .top: dy = flipped ? b.minY - all.maxY : b.maxY - all.minY
                    case .bottom: dy = flipped ? b.maxY - all.minY : b.minY - all.maxY
                    }
                    l.frame = l.frame.offsetBy(dx: dx, dy: dy)
                }
            }
            return l
        }
    }

    /// Views whose place, size, turn or opacity changed are drawn going
    /// from how they looked to how they look now, and new ones come in as
    /// their transition says.
    private func animate(from before: [String: (NSView, _Animator.Look)], _ requested: Animation?, first: Bool) {
        var coming: [String: (AnyTransition, Animation, [NSView])] = [:]
        var moving: [String: (Match, CGRect, Animation, [NSView])] = [:]
        for (p, v) in views {
            if let (was, old0) = before[p], was === v {
                let spun = turned(p, turns) - turned(p, lastTurns)
                guard let a = animation(at: p, requested) else {
                    // turned back by whole turns at once: a spinner stops
                    if abs(spun) >= 1 { _Animator.shared.stop(v) }
                    continue
                }
                // already on its way there: left going as it was
                if abs(spun) < 1, _Animator.shared.heading(v) { continue }
                let now = _Animator.look(v)
                // a turn by whole turns looks the same at both ends, but
                // goes round on the way
                var old = old0
                if abs(spun) >= 1, abs((now.turn - old.turn) + spun) >= 1 { old.turn = now.turn + spun }
                if old != now { _Animator.shared.run(v, from: old, to: now, a, clipRecipes[ObjectIdentifier(v)]) }
            } else if !first, before[p] == nil, !v.isHidden {
                // the same view as one that was somewhere else comes from there
                if let m = innermost(p, matched),
                   let was = lastMatched.first(where: { $0.key == m.key && $0.path != m.path }),
                   !views.keys.contains(where: { under($0, was.path) }),
                   before.keys.contains(where: { under($0, was.path) }) {
                    if let a = animation(at: p, requested) { moving[m.path, default: (m, was.node.placed, a, [])].3.append(v) }
                    continue
                }
                let (tp, t) = transition(at: p, transitions)
                guard let a = t.box.animation ?? animation(at: p, requested) else { continue }
                coming[tp, default: (t, a, [])].2.append(v)
            }
        }
        for (_, (t, a, vs)) in coming {
            for (v, from) in zip(vs, gone(vs, t.box.insertion)) {
                _Animator.shared.run(v, from: from, to: _Animator.look(v), a, clipRecipes[ObjectIdentifier(v)])
            }
        }
        for (_, (m, was, a, vs)) in moving {
            let now = m.node.placed
            for v in vs {
                let to = _Animator.look(v)
                var from = to
                // drawn at each size on the way, as a Mac lays it out again
                if now.width > 0, now.height > 0, was.width > 0, was.height > 0 {
                    from.frame = matchedFrame(v.frame, now, was, m)
                    if to.size == to.frame.size { from.size = from.frame.size }
                }
                _Animator.shared.run(v, from: from, to: to, a, clipRecipes[ObjectIdentifier(v)])
            }
        }
    }

    /// Whether a place is the one given or inside it.
    private func under(_ p: String, _ place: String) -> Bool {
        p == place || place.isEmpty || p.hasPrefix(place + "/")
    }

    /// The innermost matchedGeometryEffect round a place.
    private func innermost(_ p: String, _ list: [Match]) -> Match? {
        var best: Match? = nil
        for m in list where under(p, m.path) {
            if best == nil || m.path.count > best!.path.count { best = m }
        }
        return best
    }

    /// Where a view of a group in one rect goes when the group takes
    /// another: moved, sized or both, as the effect's properties say.
    private func matchedFrame(_ f: CGRect, _ from: CGRect, _ to: CGRect, _ m: Match) -> CGRect {
        let flipped = container?.isFlipped ?? true
        func point(_ r: CGRect) -> CGPoint {
            CGPoint(x: r.minX + m.anchor.x * r.width,
                    y: flipped ? r.minY + m.anchor.y * r.height : r.maxY - m.anchor.y * r.height)
        }
        let size = m.properties.contains(.size), place = m.properties.contains(.position)
        let sx = size && from.width > 0 ? to.width / from.width : 1
        let sy = size && from.height > 0 ? to.height / from.height : 1
        let a = point(from), b = place ? point(to) : a
        return CGRect(x: b.x + (f.minX - a.x) * sx, y: b.y + (f.minY - a.y) * sy,
                      width: f.width * sx, height: f.height * sy)
    }

    /// Views whose matchedGeometryEffect is not the source take the
    /// frame of the views that are.
    private func followSources() {
        let sources = matched.filter { $0.source }
        for m in matched where !m.source {
            guard let s = sources.first(where: { $0.key == m.key && !under(m.path, $0.path) && !under($0.path, m.path) })
            else { continue }
            let mine = views.filter { under($0.key, m.path) && !$0.value.isHidden }.map(\.value)
            let from = m.node.placed, to = s.node.placed
            guard from.width > 0, from.height > 0, to.width > 0, to.height > 0 else { continue }
            for v in mine { v.frame = matchedFrame(v.frame, from, to, m) }
        }
    }

    /// How far the rotationEffects round a place turn it, in degrees.
    private func turned(_ path: String, _ map: [String: CGFloat]) -> CGFloat {
        var sum: CGFloat = 0
        for (p, d) in map where path == p || path.hasPrefix(p + "/") || p.isEmpty { sum += d }
        return sum
    }

    /// Views an animated change took away stay, out of reach of the mouse,
    /// while their transition takes them out, and then go.
    private func leave(_ goes: [(String, NSView)], _ requested: Animation?, _ shownBefore: [NSView],
                       _ order: inout [NSView]) {
        var going: [String: (AnyTransition, Animation, [NSView])] = [:]
        for (p, v) in goes {
            // a view whose match is now somewhere else goes there instead
            if let m = innermost(p, lastMatched), matched.contains(where: { $0.key == m.key && $0.path != m.path }) {
                v.removeFromSuperview()
                continue
            }
            let (tp, t) = transition(at: p, lastTransitions)
            guard let a = t.box.animation ?? animation(at: p, requested), !t.box.removal.isEmpty else {
                v.removeFromSuperview()
                continue
            }
            going[tp, default: (t, a, [])].2.append(v)
        }
        for (_, (t, a, vs)) in going {
            for (v, to) in zip(vs, gone(vs, t.box.removal)) {
                _setPassesClicks(v, true)
                leaving.append(v)
                _Animator.shared.run(v, from: _Animator.look(v), to: to, a, nil) { [weak self, weak v] in
                    guard let v else { return }
                    v.removeFromSuperview()
                    self?.leaving.removeAll { $0 === v }
                }
            }
        }
        // those still on their way out keep their places among the others
        leaving.removeAll { $0.superview !== container }
        guard !leaving.isEmpty else { return }
        let stay = Set(order.map(ObjectIdentifier.init)), out = Set(leaving.map(ObjectIdentifier.init))
        var after: [ObjectIdentifier?: [NSView]] = [:]
        var anchor: ObjectIdentifier? = nil
        for v in shownBefore {
            let id = ObjectIdentifier(v)
            if out.contains(id) { after[anchor, default: []].append(v) } else if stay.contains(id) { anchor = id }
        }
        var all = after[nil] ?? []
        for v in order { all.append(v); all += after[ObjectIdentifier(v)] ?? [] }
        order = all
    }

    /// The size the content would like, given a proposal (nil: its ideal size).
    func fittingSize(_ proposal: CGSize?) -> CGSize {
        if tree == nil, container != nil { update() }
        guard let tree else { return .zero }
        return _LayoutEngine.size(tree, Proposal(proposal?.width, proposal?.height))
    }

    func layout() {
        guard let container, let tree else { return }
        _Animator.shared.settle(Array(views.values))
        let bounds = container.bounds
        let size = _LayoutEngine.size(tree, Proposal(bounds.width, bounds.height))
        let origin = CGPoint(x: max(0, (bounds.width - size.width) / 2), y: max(0, (bounds.height - size.height) / 2))
        _LayoutEngine.scrollOffsets = scrollOffsets
        _LayoutEngine.place(tree, CGRect(origin: origin, size: size))
        if let (id, anchor) = pendingScroll {
            pendingScroll = nil
            if _scrollTarget(tree, id, anchor) {
                _LayoutEngine.scrollOffsets = scrollOffsets
                _LayoutEngine.place(tree, CGRect(origin: origin, size: size))
            }
        }
        _LayoutEngine.scrollOffsets = [:]
        var shown: [ObjectIdentifier: CGRect] = [:]
        _clipRecipes = [:]
        _applyClips(tree, [], nil, &shown)
        clipRecipes = _clipRecipes
        _clipRecipes = [:]
        _clipFollowing = [:]
        var under: [CGRect] = []
        _applyShadows(tree, nil, &under)
        var filtered: [ObjectIdentifier: NSView] = [:]
        _applyFilters(tree, nil, &filtered)
        _settleFilters(filtered)
        self.shown = shown
        if matched.contains(where: { !$0.source }) { followSources() }
        _Animator.shared.redraw(Array(views.values), clipRecipes)
        if _traceDump { _dumpTree(tree, 0) }
    }

    // ---- views for nodes

    private func view<V: NSView>(_ path: String, _ make: () -> V) -> V {
        if let v = views[path] as? V { return v }
        views[path]?.removeFromSuperview()
        let v = make()
        views[path] = v
        shownRuns[path] = nil
        return v
    }

    private func target(_ path: String, _ action: @escaping () -> Void) -> ActionTarget {
        let t = targets[path] ?? ActionTarget()
        t.action = action
        targets[path] = t
        return t
    }

    private func reconcile(_ n: RNode, used: inout Set<String>, order: inout [NSView]) {
        let p = n.path
        var made: NSView?
        // a menu with a label of its own: the label's views first, under it
        if case .menu = n.kind, let label = n.menuLabel { reconcile(label, used: &used, order: &order) }
        switch n.kind {
        case .text(let s):
            let f = view(p) { NSTextField(labelWithString: s) }
            if f.stringValue != s { f.stringValue = s }
            f.font = n.font?.nsFont ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            f.textColor = n.foreground?.nsColor ?? NSColor.labelColor
            // stretches in their own fonts, colours and lines (freemac 1.418)
            if let runs = n.textRuns {
                if shownRuns[p] != runs {
                    shownRuns[p] = runs
                    f.attributedStringValue = _attributed(runs)
                }
            } else if shownRuns.removeValue(forKey: p) != nil {
                f.stringValue = s
            }
            // room between its lines, as .lineSpacing asks (freemac 1.436)
            if n.lineSpacing > 0 || shownSpacing[p] != nil {
                let spaced = n.lineSpacing > 0 ? n.lineSpacing : nil
                let key = _SpacedText(string: s, runs: n.textRuns, spacing: spaced ?? 0,
                                      font: f.font, color: f.textColor)
                if shownSpacing[p] != key {
                    let plain = n.textRuns.map { _attributed($0, font: f.font, color: f.textColor) }
                        ?? NSAttributedString(string: s, attributes: [.font: f.font as Any, .foregroundColor: f.textColor as Any])
                    let text = NSMutableAttributedString()
                    text.append(plain)
                    if let spaced, text.length > 0 {
                        let style = NSMutableParagraphStyle()
                        style.lineSpacing = spaced
                        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
                    }
                    f.attributedStringValue = text
                    shownSpacing[p] = spaced == nil ? nil : key
                }
            }
            // a text wraps to the width it is given, as on a Mac (freemac 1.283)
            let lines = n.lineLimit ?? 0
            // one line ends in an ellipsis when it is cut short (freemac 1.309)
            let mode: NSLineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
            if f.lineBreakMode != mode { f.lineBreakMode = mode }
            if f.maximumNumberOfLines != lines { f.maximumNumberOfLines = lines }
            made = f
        case .button(let title, let action):
            let b = view(p) { NSButton(title: title, target: nil, action: nil) }
            // a button whose label is only a symbol shows the symbol
            // (freemac 1.398); its title stays for finding it by name
            if let picture = n.picture {
                if b.image !== picture {
                    picture.isTemplate = true
                    b.image = picture
                    b.imagePosition = .imageOnly
                }
                if b.title != title { b.title = title }
            } else if b.title != title { b.title = title }
            let t = target(p, action)
            b.target = t
            b.action = #selector(ActionTarget.fire(_:))
            if let font = n.font { b.font = font.nsFont }
            let key = n.keyEquivalent ?? ""
            if b.keyEquivalent != key { b.keyEquivalent = key }
            if b.keyEquivalentModifierMask != n.keyModifiers { b.keyEquivalentModifierMask = n.keyModifiers }
            let size: NSControl.ControlSize = n.controlSize == .large ? .large : n.controlSize == .small ? .small
                : n.controlSize == .mini ? .mini : .regular
            if b.controlSize != size { b.controlSize = size }
            let bezel = n.bezel?.nsColor
            if b.bezelColor != bezel { b.bezelColor = bezel }
            made = b
        case .clickArea(let title, let action):
            // over a plain button's label: takes its clicks, and draws nothing
            let b: _ClickArea
            if let parts = n.gesture {
                // one that follows the mouse: a drag, or a tap of several clicks (1.420)
                let g = view(p + "@gesture") { _GestureArea(title: title, target: nil, action: nil) }
                g.parts = parts
                b = g
            } else {
                b = view(p + "@click") { _ClickArea(title: title, target: nil, action: nil) }
            }
            b.isTransparent = true
            if b.title != title { b.title = title }
            b.target = target(p, action)
            b.action = #selector(ActionTarget.fire(_:))
            let key = n.keyEquivalent ?? ""
            if b.keyEquivalent != key { b.keyEquivalent = key }
            if b.keyEquivalentModifierMask != n.keyModifiers { b.keyEquivalentModifierMask = n.keyModifiers }
            made = b
        case .toggle(let title, let binding):
            let b = view(p) { NSButton(checkboxWithTitle: title, target: nil, action: nil) }
            if b.title != title { b.title = title; shownRuns[p] = nil }
            // its label's own look (freemac 1.418): every stretch in the
            // checkbox's font and colour unless it has its own
            if let runs = n.textRuns {
                if shownRuns[p] != runs {
                    shownRuns[p] = runs
                    b.attributedTitle = _attributed(runs, font: b.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                                                    color: NSColor.controlTextColor)
                }
            } else if shownRuns.removeValue(forKey: p) != nil {
                b.title = title
            }
            b.state = binding.wrappedValue ? .on : .off
            let t = target(p) { [weak b] in binding.wrappedValue = b?.state == NSControl.StateValue.on }
            b.target = t
            b.action = #selector(ActionTarget.fire(_:))
            made = b
        case .switchToggle(let title, let binding):
            let b = view(p + "@switch") { NSSwitch(frame: .zero) }
            b.state = binding.wrappedValue ? .on : .off
            let t = target(p) { [weak b] in binding.wrappedValue = b?.state == NSControl.StateValue.on }
            b.target = t
            b.action = #selector(ActionTarget.fire(_:))
            b.toolTip = title.isEmpty ? nil : title
            made = b
        case .textField(let placeholder, let binding, let secure):
            let f = view(p) { secure ? NSSecureTextField(frame: .zero) : NSTextField(frame: .zero) }
            f.placeholderString = placeholder
            if f.stringValue != binding.wrappedValue { f.stringValue = binding.wrappedValue }
            let t = target(p) { [weak f] in binding.wrappedValue = f?.stringValue ?? "" }
            f.target = t
            f.action = #selector(ActionTarget.fire(_:))
            // as each key is typed, as a SwiftUI text field does, and its focus
            let d = fieldDelegates[p] ?? _FieldDelegate()
            fieldDelegates[p] = d
            d.changed = { [weak f] in
                let s = f?.stringValue ?? ""
                if binding.wrappedValue != s { binding.wrappedValue = s }
            }
            d.focus = n.focus
            if f.delegate !== d { f.delegate = d }
            made = f
        case .slider(let binding, let range):
            let s = view(p) { NSSlider(frame: .zero) }
            s.minValue = range.lowerBound
            s.maxValue = range.upperBound
            s.doubleValue = binding.wrappedValue
            let t = target(p) { [weak s] in binding.wrappedValue = s?.doubleValue ?? 0 }
            s.target = t
            s.action = #selector(ActionTarget.fire(_:))
            made = s
        case .stepper(let title, let up, let down):
            // a Mac's stepper, its arrows up and down (freemac 1.231). It
            // rests at 1 between 0 and 2, so each press says which way.
            let b = view(p + "@stepper") { NSStepper(frame: .zero) }
            b.minValue = 0
            b.maxValue = 2
            b.increment = 1
            b.valueWraps = false
            b.doubleValue = 1
            let t = target(p) { [weak b] in
                guard let b else { return }
                if b.doubleValue > 1 { up() } else if b.doubleValue < 1 { down() }
                b.doubleValue = 1
            }
            b.target = t
            b.action = #selector(ActionTarget.fire(_:))
            b.toolTip = title.isEmpty ? nil : title
            made = b
        case .picker(_, let items, let selected, let choose, true):
            // the segmented style: one segment for each choice
            let b = view(p + "@segments") { NSSegmentedControl(frame: .zero) }
            if b.segmentCount != items.count { b.segmentCount = items.count }
            for (i, t) in items.enumerated() where b.label(forSegment: i) != t { b.setLabel(t, forSegment: i) }
            let mode: NSSegmentedControl.SwitchTracking = n.momentary ? .momentary : .selectOne
            if b.trackingMode != mode { b.trackingMode = mode }
            for (i, on) in n.segmentsEnabled.enumerated() where i < items.count && b.isEnabled(forSegment: i) != on {
                b.setEnabled(on, forSegment: i)
            }
            // as a Mac's SwiftUI draws it, its segments share the width it's given
            if b.segmentDistribution != .fillEqually { b.segmentDistribution = .fillEqually }
            if selected >= 0 && selected < items.count { b.selectedSegment = selected }
            let t = target(p) { [weak b] in choose(b?.selectedSegment ?? -1) }
            b.target = t
            b.action = #selector(ActionTarget.fire(_:))
            made = b
        case .menu(let title):
            // a Menu among views: a pull-down button, its views its items (freemac 1.286)
            let b = view(p + "@menu") { NSPopUpButton(frame: .zero, pullsDown: true) }
            let menu = NSMenu(title: title)
            let head = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            menu.addItem(head)   // a pull-down's first item is its title
            var k = 0
            for c in n.children {
                _fillMenu(menu, from: c) { action in
                    k += 1
                    used.insert(p + "@menu/\(k)")
                    return self.target(p + "@menu/\(k)", action)
                }
            }
            // the same items keep the menu that is there, as a new one closes
            // it while it is open (Pika's ⋯ menu, its swatch redrawn on hover);
            // the items' targets are the same, and call the new actions
            if _menuShape(b.menu) != _menuShape(menu) { b.menu = menu }
            (b.cell as? NSPopUpButtonCell)?.arrowPosition = n.menuIndicator ? .arrowAtCenter : .noArrow
            if b.isBordered == n.borderless { b.isBordered = !n.borderless }
            // over its own label's views it draws nothing (Pika's ⋯ button)
            if b.isTransparent != (n.menuLabel != nil) { b.isTransparent = n.menuLabel != nil }
            made = b
        case .picker(_, let items, let selected, let choose, false):
            let b = view(p) { NSPopUpButton(frame: .zero, pullsDown: false) }
            // a choice shown as a picture has the picture and no words
            // (freemac 1.367, for Clipy's menu bar icon choice)
            let pics = n.itemPictures
            let shown = items.indices.map { i in i < pics.count && pics[i] != nil ? "" : items[i] }
            let titles = (b.itemTitles as [Any]? ?? []).compactMap { $0 as? String }
            if titles != shown {
                b.removeAllItems()
                b.addItems(withTitles: items)
                for i in items.indices where i < pics.count {
                    guard let pic = pics[i], let item = b.item(at: i) else { continue }
                    item.image = pic
                    item.title = ""
                }
            }
            if selected >= 0 && selected < items.count { b.selectItem(at: selected) }
            (b.cell as? NSPopUpButtonCell)?.arrowPosition = n.menuIndicator ? .arrowAtCenter : .noArrow
            if b.isBordered == n.borderless { b.isBordered = !n.borderless }
            let t = target(p) { [weak b] in choose(b?.indexOfSelectedItem ?? -1) }
            b.target = t
            b.action = #selector(ActionTarget.fire(_:))
            made = b
        case .progress(let value):
            let v = view(p) { NSProgressIndicator(frame: .zero) }
            v.isIndeterminate = value == nil
            if let value { v.minValue = 0; v.maxValue = 1; v.doubleValue = value }
            made = v
        case .divider:
            let b = view(p) { NSBox(frame: .zero) }
            b.boxType = .separator
            made = b
        case .color(let c), .background(let c):
            let v = view(p + "@color") { ColorView(frame: .zero) }
            v.color = c.nsColor
            made = v
        case .image(let name):
            // a symbol, drawn as AppKit draws it (NSImage(systemSymbolName:)),
            // at its text's size and in its colour; before 1.317 it was a
            // character standing for it, which most fonts don't have, so
            // many showed as boxes
            let font = n.font?.nsFont ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let color = n.foreground?.nsColor ?? NSColor.labelColor
            if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
                let v = view(p + "@symbol") { NSImageView(frame: .zero) }
                let config = NSImageSymbolConfiguration(pointSize: font.pointSize, weight: NSFont.Weight(rawValue: 0))
                v.image = symbol.withSymbolConfiguration(config)
                v.contentTintColor = color
                v.imageScaling = .scaleNone
                made = v
            } else {
                let f = view(p) { NSTextField(labelWithString: name) }
                f.stringValue = Image.glyph(name)
                f.font = font
                f.textColor = color
                made = f
            }
        case .shape(let spec):
            let v = view(p + "@shape") { ShapeView(frame: .zero) }
            v.spec = spec
            v.defaultColor = n.foreground?.nsColor ?? NSColor.labelColor
            made = v
        case .hosted(let make, let update):
            let v = view(p + "@hosted") { make() }
            update(v)
            made = v
        case .section(let header?):
            let f = view(p + "@header") { NSTextField(labelWithString: header) }
            f.stringValue = header
            f.font = n.font?.nsFont ?? NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            f.textColor = n.font == nil ? NSColor.secondaryLabelColor : NSColor.labelColor
            made = f
        default:
            break
        }
        if let v = made {
            n.view = v
            used.insert(views.first(where: { $0.value === v })?.key ?? p)
            if let c = v as? NSControl { c.isEnabled = n.enabled }
            if let h = n.help { v.toolTip = h }
            if v.alphaValue != n.alpha { v.alphaValue = n.alpha }
            _setPassesClicks(v, !n.hitTesting)
            order.append(v)
        }
        if case .menu = n.kind { return }   // its views are its items, not views
        for c in n.children { reconcile(c, used: &used, order: &order) }
    }
}

/// What a menu shows: its items' words, keys, marks and submenus, so a
/// menu made again the same can be left as it is (freemac 1.389).
func _menuShape(_ m: NSMenu?) -> String {
    guard let m else { return "" }
    return m.items.map { i in
        i.isSeparatorItem ? "-" : "\(i.title)|\(i.keyEquivalent)|\(i.keyEquivalentModifierMask.rawValue)|\(i.isEnabled)|\(i.state.rawValue)|\(i.image == nil)[\(_menuShape(i.submenu))]"
    }.joined(separator: "\n")
}

/// Has the view, but not the views in it, let clicks through to what is
/// under it, as .allowsHitTesting(false) asks (freemac 1.286).
func _setPassesClicks(_ v: NSView, _ on: Bool) {
    let sel = Selector(("_ferrySetPassesClicks:"))
    if on || v.responds(to: sel) { _ = v.perform(sel, with: NSNumber(value: on)) }
}

/// What a text field tells of typing and focus.
final class _FieldDelegate: NSObject, NSTextFieldDelegate {
    var changed: (() -> Void)?
    var focus: _FocusLink?
    func controlTextDidChange(_ obj: Notification) { changed?() }
    func controlTextDidBeginEditing(_ obj: Notification) { focus?.set(true) }
    func controlTextDidEndEditing(_ obj: Notification) {
        changed?()
        focus?.set(false)
    }
}

extension HostCore {
    /// Moves AppKit's focus to the text field a focus state says has it.
    func applyFocus() {
        guard let tree, let window = container?.window else { return }
        func wanted(_ n: RNode) -> NSView? {
            if let f = n.focus, f.isOn(), let v = n.view { return v }
            for c in n.children { if let v = wanted(c) { return v } }
            return nil
        }
        guard let v = wanted(tree), v.window === window else { return }
        let r = window.firstResponder
        if r === v || ((r as? NSTextView)?.delegate as AnyObject?) === v { return }
        window.makeFirstResponder(v)
    }
}

/// The clickable area of a tap gesture or a plain button, over the views it
/// was put on. As on a Mac, a control inside those views (a text field, a
/// button, another view's tap) takes its own clicks: only the clicks that
/// reach no such control are the area's (freemac 1.282, Maccy's popup,
/// whose whole content has a tap gesture over its search field and rows).
class _ClickArea: NSButton {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        guard let siblings = superview?.subviews, let mine = siblings.firstIndex(where: { $0 === self }) else { return hit }
        // what the click would reach under this area: in a scroll view's rows too
        for v in siblings[..<mine].reversed() where !v.isHidden && v.frame.contains(point) && frame.union(v.frame) == frame {
            if let under = v.hitTest(point), _ClickArea.takesItsOwnClicks(under) { return nil }
        }
        return hit
    }

    static func takesItsOwnClicks(_ v: NSView) -> Bool {
        if let t = v as? NSTextView { return t.isEditable || t.isSelectable }
        if let f = v as? NSTextField { return f.isEnabled && (f.isEditable || f.isSelectable) }
        if v is _ClickArea { return (v as! NSControl).isEnabled }
        // a picture takes its clicks only when one can be dropped on it (1.420)
        if let i = v as? NSImageView { return i.isEditable }
        if let b = v as? NSButton { return b.isEnabled && !b.isTransparent }
        if let c = v as? NSControl { return c.isEnabled }
        return false
    }
}

/// A click area with a gesture of its own (freemac 1.420): a drag gets the
/// mouse once it has moved far enough, and is told where it is as it moves
/// and when it is let go, measured from the view's top left (or the
/// window's, for the global space); a tap waits for its number of clicks.
/// A click that is neither still reaches what is under it.
final class _GestureArea: _ClickArea {
    var parts = _GestureParts()
    /// Where the gesture's own view starts, from this area's top left: the
    /// whole room of a view placed with .position, the area only over the
    /// view itself, so a drag is measured as the app's view sees it.
    var spaceOffset = CGPoint.zero
    private var start: NSPoint?
    private var dragging = false
    private var held: Timer?        // a press waiting for its time (1.421)
    private var pressing = false    // a press under way, not yet let go or moved away
    private var pressDone = false   // a press held for its whole time

    private func place(_ e: NSEvent) -> CGPoint {
        if parts.global, let content = window?.contentView {
            let p = content.convert(e.locationInWindow, from: nil)
            return CGPoint(x: p.x, y: content.isFlipped ? p.y : content.bounds.height - p.y)
        }
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x + spaceOffset.x, y: (isFlipped ? p.y : bounds.height - p.y) + spaceOffset.y)
    }
    private func value(_ e: NSEvent) -> DragGesture.Value {
        let here = place(e)
        return DragGesture.Value(time: Date(), location: here, startLocation: start ?? here)
    }
    private func changed(_ v: Any) { for f in parts.changed { f(v) } }
    private func ended(_ v: Any) { for f in parts.ended { f(v) } }
    private func reset() { for r in parts.resets { r() } }
    /// whether a drag may start: after a press only once it is held
    private var dragMay: Bool { parts.drag && (!parts.dragAfterPress || pressDone) }

    override func mouseDown(_ e: NSEvent) {
        guard isEnabled else { return }
        start = place(e)
        dragging = false; pressDone = false; pressing = false
        held?.invalidate(); held = nil
        // a press held for a while: told it has started, and once it is
        // held for its time, that it is done (1.421)
        if parts.press {
            pressing = true
            changed(true)
            let t = Timer(timeInterval: parts.pressDuration, repeats: false) { [weak self] _ in self?.pressHeld() }
            RunLoop.main.add(t, forMode: .common)
            held = t
        }
        // a drag that needs no distance starts with the press, as on a Mac
        if dragMay && parts.minimumDistance <= 0 {
            dragging = true
            changed(value(e))
        }
    }
    private func pressHeld() {
        held = nil
        guard pressing, start != nil else { return }
        pressDone = true
        // before a drag, the press goes on as the drag's start; else it is over
        if parts.dragAfterPress { changed(true); return }
        pressing = false
        ended(true)
        reset()
    }
    override func mouseDragged(_ e: NSEvent) {
        guard let start else { return }
        let here = place(e)
        // a press moved too far before its time is no press
        if pressing && !pressDone && hypot(here.x - start.x, here.y - start.y) > parts.pressDistance {
            held?.invalidate(); held = nil
            pressing = false
            if !parts.drag { reset() }
        }
        guard dragMay else { return }
        if !dragging {
            guard hypot(here.x - start.x, here.y - start.y) >= parts.minimumDistance else { return }
            dragging = true
        }
        changed(value(e))
    }
    override func mouseUp(_ e: NSEvent) {
        defer { start = nil; dragging = false; pressing = false; pressDone = false }
        held?.invalidate(); held = nil
        guard start != nil else { return }
        if dragging {
            ended(value(e))
            reset()
        } else if pressDone {
            // held and let go: over already, unless a drag was to follow
            if parts.dragAfterPress { reset() }
        } else if parts.press && pressing {
            // let go too soon: the press is over
            reset()
        } else if parts.taps, !parts.ended.isEmpty, parts.tapMatches(e.clickCount) {
            ended(_TapRaw(clicks: e.clickCount, location: place(e)))
            reset()
        } else if parts.press == false && !parts.drag {
            reset()
        }
    }
}

/// A view filled with one color.
final class ColorView: NSView {
    var color: NSColor = NSColor.clear { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        color.set()
        NSRectFill(bounds)
    }
    /// A clear colour takes no clicks, as on a Mac (freemac 1.389).
    override func hitTest(_ point: NSPoint) -> NSView? {
        color.alphaComponent <= 0 ? nil : super.hitTest(point)
    }
}

/// Whether a view, or a field editor working for it, has the keyboard's
/// focus.
func _holdsFocus(_ v: NSView) -> Bool {
    guard let first = v.window?.firstResponder as? NSView else { return false }
    if first === v || first.isDescendant(of: v) { return true }
    if let t = first as? NSTextView, let d = t.delegate as? NSView, d === v { return true }
    return false
}

/// Gives each view the shapes it is to be drawn inside: every clipShape
/// and mask above it (freemac 1.305), and every scroll view it is in that
/// has more than it shows (freemac 1.413). A view wholly outside what a
/// scroll view shows is hidden; the others note the part of the window
/// they show in, so a click outside it reaches what is there instead.
/// The views given a shadow by .shadow, so one taken out of it loses it (1.423).
nonisolated(unsafe) var _shadowedViews = Set<ObjectIdentifier>()

/// Gives each view inside a .shadow its shadow, unless it lies on an
/// earlier view inside the same one (text on a card), and takes it from a
/// view no longer inside one (freemac 1.423).
nonisolated(unsafe) var _filteredViews = Set<ObjectIdentifier>()

/// Gives each view inside a colour effect or blur its filter, nested ones
/// one after another (1.425).
func _applyFilters(_ n: RNode, _ group: _ViewFilter?, _ filtered: inout [ObjectIdentifier: NSView]) {
    var group = group
    if let f = n.filter { group = group.map { $0.after(f) } ?? f }
    if let v = n.view {
        if let group {
            let d = group.data
            if v._ferryFilter != d { v._ferryFilter = d }
            _filteredViews.insert(ObjectIdentifier(v))
            filtered[ObjectIdentifier(v)] = v
        } else if _filteredViews.remove(ObjectIdentifier(v)) != nil {
            v._ferryFilter = nil
        }
    }
    for k in n.children { _applyFilters(k, group, &filtered) }
}

/// A view inside another filtered view is drawn through that one's filter
/// already, so it has none of its own.
func _settleFilters(_ filtered: [ObjectIdentifier: NSView]) {
    for (_, v) in filtered {
        var up = v.superview
        while let s = up {
            if filtered[ObjectIdentifier(s)] != nil, s._ferryFilter == v._ferryFilter {
                v._ferryFilter = nil
                break
            }
            up = s.superview
        }
    }
}

func _applyShadows(_ n: RNode, _ group: NSShadow?, _ under: inout [CGRect]) {
    var group = group
    var mine: [CGRect] = []
    if let s = n.shadow { group = s }
    if let v = n.view {
        let r = n.drawnAt
        let onAnother = group != nil && (n.shadow == nil ? under : mine).contains { $0.contains(r) && $0 != r }
        if let group, !onAnother, r.width > 0, r.height > 0 {
            if !(v.shadow?.isEqual(group) ?? false) { v.shadow = group }
            _shadowedViews.insert(ObjectIdentifier(v))
        } else if _shadowedViews.remove(ObjectIdentifier(v)) != nil {
            v.shadow = nil
        }
        if group != nil { under.append(r) }
    }
    if n.shadow != nil {
        for k in n.children { _applyShadows(k, group, &mine) }
    } else {
        for k in n.children { _applyShadows(k, group, &under) }
    }
}

/// The clips of the views _applyClips last cut, by view.
nonisolated(unsafe) var _clipRecipes: [ObjectIdentifier: [_Animator.Clip]] = [:]
nonisolated(unsafe) var _clipFollowing: [ObjectIdentifier: NSView?] = [:]

/// The view that fills a clip's rect, such as the colour behind a
/// rounded card, whose place the clip keeps to while it moves.
func _clipFollows(_ c: RNode) -> NSView? {
    if let f = _clipFollowing[ObjectIdentifier(c)] { return f }
    let r = c.drawnAt
    func same(_ v: NSView) -> Bool {
        abs(v.frame.minX - r.minX) < 1 && abs(v.frame.minY - r.minY) < 1
            && abs(v.frame.width - r.width) < 1 && abs(v.frame.height - r.height) < 1
    }
    func find(_ n: RNode, _ depth: Int) -> NSView? {
        if let v = n.view { return same(v) ? v : nil }
        if depth > 6 { return nil }
        for k in n.children { if let v = find(k, depth + 1) { return v } }
        return nil
    }
    let v = find(c, 0)
    _clipFollowing[ObjectIdentifier(c)] = .some(v)
    return v
}

func _applyClips(_ n: RNode, _ outer: [RNode], _ visible: CGRect?, _ shown: inout [ObjectIdentifier: CGRect]) {
    var scrolls = false
    if case .scroll = n.kind { scrolls = n.scrollRange > 0 || n.scrollRangeX > 0 }
    let cs = n.clip != nil || scrolls ? outer + [n] : outer
    if let v = n.view {
        if cs.isEmpty {
            if v._ferryClipPaths != nil { v._ferryClipPaths = nil }
        } else {
            // in the view's own units, which a scaleEffect makes larger
            // or smaller than the window's (1.422)
            let kx = v.frame.width > 0 && v.bounds.width > 0 ? v.bounds.width / v.frame.width : 1
            let ky = v.frame.height > 0 && v.bounds.height > 0 ? v.bounds.height / v.frame.height : 1
            v._ferryClipPaths = cs.compactMap { c in
                // a clip inside the same scale or turn as the view: in the
                // view's own units as laid out (1.424)
                if c.drawing == n.drawing, !n.drawing.isIdentity {
                    return c.clip?(c.placed.offsetBy(dx: -n.placed.minX, dy: -n.placed.minY))
                        ?? NSBezierPath(rect: c.placed.offsetBy(dx: -n.placed.minX, dy: -n.placed.minY))
                }
                let d = c.drawnAt
                let r = CGRect(x: (d.minX - v.frame.minX) * kx, y: (d.minY - v.frame.minY) * ky,
                               width: d.width * kx, height: d.height * ky)
                return c.clip?(r) ?? NSBezierPath(rect: r)
            }
            // how to cut it again while an animation moves it (1.426)
            if n.drawing.isIdentity {
                _clipRecipes[ObjectIdentifier(v)] = cs.map { c in
                    _Animator.Clip(shape: c.clip, rect: c.drawnAt, follow: _clipFollows(c))
                }
            }
        }
        // the view with the keyboard's focus stays, clipped to nothing,
        // as on a Mac: hiding it would take the focus away, and keys such
        // as Page Down would stop after the first (freemac 1.416)
        let out = (visible.map { !$0.intersects(v.frame) } ?? false) && !_holdsFocus(v)
        if v.isHidden != out { v.isHidden = out }
        if let visible { shown[ObjectIdentifier(v)] = visible }
    }
    let inner = scrolls ? (visible?.intersection(n.drawnAt) ?? n.drawnAt) : visible
    for k in n.children { _applyClips(k, cs, inner, &shown) }
}

/// Runs things soon, on the main thread, after the event being handled.
final class Scheduler: NSObject {
    static let shared = Scheduler()
    private var queue: [() -> Void] = []
    func later(_ f: @escaping () -> Void) {
        queue.append(f)
        if queue.count == 1 {
            perform(#selector(drain), with: nil, afterDelay: 0)
        }
    }
    private(set) var draining = false
    @objc private func drain() {
        if _traceInvalidate { fputs("swiftui: drain \(queue.count)\n", stderr) }
        let q = queue
        queue = []
        let was = draining
        draining = true
        for f in q { f() }
        draining = was
    }
    /// Runs what is queued now rather than at the end of the turn, unless
    /// it is already running (freemac 1.437). The run that was asked for
    /// still comes, and finds nothing left or only what came after.
    func drainNow() {
        guard !draining, !queue.isEmpty else { return }
        drain()
    }
}

// FERRY_SWIFTUI_INVALIDATE=1: each time state changes and the bodies are run again
nonisolated(unsafe) let _traceInvalidate = getenv("FERRY_SWIFTUI_INVALIDATE") != nil
nonisolated(unsafe) let _traceInvalidateCallers = getenv("FERRY_SWIFTUI_INVALIDATE").map { String(cString: $0) == "2" } ?? false
// FERRY_SWIFTUI_DUMP=1: each hosting view's resolved tree and where its
// views landed, for finding where an app's layout went (freemac 1.280)
nonisolated(unsafe) let _traceDump = getenv("FERRY_SWIFTUI_DUMP") != nil
func _dumpTree(_ n: RNode, _ d: Int) {
    let k = String(describing: n.kind).prefix(260).replacingOccurrences(of: "\n", with: " ")
    let f = n.view.map { v -> String in
        let r = v.superview != nil ? v.convert(v.bounds, to: nil) : v.frame
        return "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height))"
    } ?? "-"
    var a = n.alpha < 1 ? " alpha \(n.alpha)" : ""
    if let k = n.alignKey, k.customType != nil { a += " aligns on \(k.name)" }
    if n.keepsWidth { a += " keeps its width" }
    if case .hosted = n.kind, let v = n.view { a += " \(type(of: v))" }
    if let l = n.lineLimit { a += " lines \(l)" }
    for g in n.guides.keys { a += " guide \(g.name)" }
    if n.clip != nil { a += " clips" }
    if let v = n.view, v._ferryClipPaths != nil { a += " clipped \(v._ferryClipPaths!.count)" }
    fputs(String(repeating: "  ", count: d) + "\(k) [\(f)]\(a)\n", stderr)
    for c in n.children { _dumpTree(c, d + 1) }
}

/// A text's stretches as AppKit draws them: the field's font and colour
/// unless a stretch has its own (freemac 1.418).
func _attributed(_ runs: [_TextRun], font: NSFont? = nil, color: NSColor? = nil) -> NSAttributedString {
    let out = NSMutableAttributedString()
    for r in runs {
        var a: [NSAttributedString.Key: Any] = [:]
        if let f = r.font { a[.font] = f.nsFont } else if let font { a[.font] = font }
        if let c = r.look.color { a[.foregroundColor] = c.nsColor }
        else if r.look.link { a[.foregroundColor] = NSColor.linkColor }
        else if let color { a[.foregroundColor] = color }
        if r.look.underline {
            a[.underlineStyle] = NSUnderlineStyle.single.rawValue
            if let c = r.look.underlineColor { a[.underlineColor] = c.nsColor }
        }
        if r.look.strikethrough {
            a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            if let c = r.look.strikethroughColor { a[.strikethroughColor] = c.nsColor }
        }
        if r.look.kerning != 0 { a[.kern] = r.look.kerning }
        if r.look.baseline != 0 { a[NSAttributedString.Key("NSBaselineOffset")] = r.look.baseline }
        out.append(NSAttributedString(string: r.string, attributes: a))
    }
    return out
}

/// A text as last drawn with room between its lines (freemac 1.436).
struct _SpacedText: Equatable {
    let string: String
    let runs: [_TextRun]?
    let spacing: CGFloat
    let font: NSFont?
    let color: NSColor?
    static func == (a: _SpacedText, b: _SpacedText) -> Bool {
        a.string == b.string && a.runs == b.runs && a.spacing == b.spacing && a.font == b.font && a.color == b.color
    }
}
