// SPDX-License-Identifier: GPL-3.0-or-later
//
// Layout (freemac 1.288, CotEditor): an app's own way of placing views, as
// macOS 13 brought it. The app sizes and places its subviews itself, asking
// each how big it would be for a proposed size; Ferry hands it the subviews
// as LayoutSubviews over its own laid-out nodes, and lays the app's layout
// out as a node of its own (RNode.Kind.custom). Also Grid as a Mac lays it
// out: rows of cells with their columns lined up. Written for Ferry from
// Apple's public documentation of these names.
import AppKit
import Foundation

// ---- the protocol --------------------------------------------------------------

/// A way of placing views, which a view can be laid out with.
public protocol Layout: Animatable {
    static var layoutProperties: LayoutProperties { get }
    associatedtype Cache = Void
    typealias Subviews = LayoutSubviews
    func makeCache(subviews: Self.Subviews) -> Self.Cache
    func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews)
    func spacing(subviews: Self.Subviews, cache: inout Self.Cache) -> ViewSpacing
    func sizeThatFits(proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGSize
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache)
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat?
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat?
    static func _makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
                                body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs
}

extension Layout {
    public static var layoutProperties: LayoutProperties { LayoutProperties() }
    public func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews) {
        cache = makeCache(subviews: subviews)
    }
    public func spacing(subviews: Self.Subviews, cache: inout Self.Cache) -> ViewSpacing {
        var s = ViewSpacing.zero
        for v in subviews { s.formUnion(v.spacing) }
        return s
    }
    public func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                                  subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat? { nil }
    public func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                                  subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat? { nil }
    public static func _makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
                                       body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs { _ViewOutputs() }
}

extension Layout where Self.Cache == () {
    public func makeCache(subviews: Self.Subviews) -> Self.Cache { () }
}

/// What a layout says of itself to the layouts around it.
public struct LayoutProperties: Sendable {
    public init() {}
    /// The axis it stacks its views along, if it does, as a stack does.
    public var stackOrientation: Axis?
}

/// The room a view likes around it, on each side.
public struct ViewSpacing: Sendable {
    var _edges: Edge.Set
    public static var zero: ViewSpacing { ViewSpacing(_edges: []) }
    public init() { _edges = .all }
    init(_edges: Edge.Set) { self._edges = _edges }
    public mutating func formUnion(_ other: ViewSpacing, edges: Edge.Set = .all) {
        _edges.formUnion(other._edges.intersection(edges))
    }
    public func union(_ other: ViewSpacing, edges: Edge.Set = .all) -> ViewSpacing {
        var s = self
        s.formUnion(other, edges: edges)
        return s
    }
    /// The room between this view and the next along an axis: the standard
    /// spacing between two views, none when either asks for none.
    public func distance(to next: ViewSpacing, along axis: Axis) -> CGFloat {
        let mine: Edge.Set = axis == .horizontal ? .trailing : .bottom
        let theirs: Edge.Set = axis == .horizontal ? .leading : .top
        return _edges.contains(mine) && next._edges.contains(theirs) ? _LayoutEngine.defaultSpacing : 0
    }
}

/// A value a view hands up to the layout it is in, by a key of its own.
public protocol LayoutValueKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

extension View {
    /// Gives the view a value its layout can read with subview[key].
    public func layoutValue<K: LayoutValueKey>(key: K.Type, value: K.Value) -> some View {
        _wrap { n, _ in
            n.layoutValues[ObjectIdentifier(key)] = value
            return n
        }
    }
}

// ---- the subviews --------------------------------------------------------------

/// One of the views a layout places.
public struct LayoutSubview: Equatable, @unchecked Sendable {
    let _node: RNode

    public static func == (a: LayoutSubview, b: LayoutSubview) -> Bool { a._node === b._node }

    /// The size the view picks for a proposed size.
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
        _LayoutEngine.size(_node, Proposal(proposal))
    }

    /// The view's size, and where its alignment guides fall, for a proposed size.
    public func dimensions(in proposal: ProposedViewSize) -> ViewDimensions {
        let s = sizeThatFits(proposal)
        return ViewDimensions(width: s.width, height: s.height)
    }

    /// Puts the view with its anchor at a point, at the size it picks for
    /// the proposal.
    public func place(at position: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {
        let s = sizeThatFits(proposal)
        _LayoutEngine.place(_node, CGRect(x: position.x - s.width * anchor.x, y: position.y - s.height * anchor.y,
                                          width: s.width, height: s.height))
    }

    /// The room the view likes around it.
    public var spacing: ViewSpacing {
        if case .spacer = _node.kind { return .zero }
        return ViewSpacing()
    }

    /// Which views a stack gives room to first.
    public var priority: Double { _node.layoutPriority }

    /// A value the view gave with layoutValue(key:value:).
    public subscript<K: LayoutValueKey>(key: K.Type) -> K.Value {
        (_node.layoutValues[ObjectIdentifier(key)] as? K.Value) ?? K.defaultValue
    }
}

/// The views a layout places, in order.
public struct LayoutSubviews: Equatable, RandomAccessCollection, @unchecked Sendable {
    public typealias SubSequence = LayoutSubviews
    public typealias Element = LayoutSubview
    public typealias Index = Int
    public typealias Indices = Range<Int>
    let _nodes: [RNode]
    public let startIndex: Int
    public let endIndex: Int
    public var layoutDirection: LayoutDirection { .leftToRight }

    init(_ nodes: [RNode]) {
        _nodes = nodes
        startIndex = 0
        endIndex = nodes.count
    }
    init(_nodes: [RNode], startIndex: Int, endIndex: Int) {
        self._nodes = _nodes
        self.startIndex = startIndex
        self.endIndex = endIndex
    }

    public subscript(index: Int) -> LayoutSubview { LayoutSubview(_node: _nodes[index]) }
    public subscript(bounds: Range<Int>) -> LayoutSubviews {
        LayoutSubviews(_nodes: _nodes, startIndex: bounds.lowerBound, endIndex: bounds.upperBound)
    }
    public subscript<S: Sequence>(indices: S) -> LayoutSubviews where S.Element == Int {
        LayoutSubviews(indices.map { _nodes[$0] })
    }

    public static func == (a: LayoutSubviews, b: LayoutSubviews) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0 == $1 }
    }
}

extension Proposal {
    init(_ p: ProposedViewSize) { self.init(p.width, p.height) }
}

// ---- an app's layout as a node -------------------------------------------------

/// How an app's layout sizes and places the nodes it lays out.
final class _CustomLayout {
    let size: (Proposal, [RNode]) -> CGSize
    let place: (CGRect, [RNode]) -> Void
    init(size: @escaping (Proposal, [RNode]) -> CGSize, place: @escaping (CGRect, [RNode]) -> Void) {
        self.size = size
        self.place = place
    }
}

/// The cache an app's layout keeps between its calls.
final class _LayoutCacheBox<C> {
    var cache: C
    init(_ cache: C) { self.cache = cache }
}

/// A node that an app's layout lays its views out in.
func _customLayoutNode<L: Layout>(_ layout: L, _ content: RNode) -> RNode {
    let kids = content.flattened
    let box = _LayoutCacheBox(layout.makeCache(subviews: LayoutSubviews(kids)))
    let custom = _CustomLayout(
        size: { p, nodes in
            layout.sizeThatFits(proposal: ProposedViewSize(width: p.width, height: p.height),
                                subviews: LayoutSubviews(nodes), cache: &box.cache)
        },
        place: { r, nodes in
            layout.placeSubviews(in: r, proposal: ProposedViewSize(width: r.width, height: r.height),
                                 subviews: LayoutSubviews(nodes), cache: &box.cache)
        })
    return RNode(.custom(custom), children: [content])
}

// ---- Ferry's own layouts as Layouts --------------------------------------------

extension HStackLayout {
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        _LayoutEngine.stackSize(subviews.map(\._node), .horizontal, spacing ?? _LayoutEngine.defaultSpacing,
                                Proposal(proposal)).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _LayoutEngine.placeStack(subviews.map(\._node), .horizontal, spacing ?? _LayoutEngine.defaultSpacing, 0, bounds)
    }
    public static var layoutProperties: LayoutProperties {
        var p = LayoutProperties()
        p.stackOrientation = .horizontal
        return p
    }
}

extension VStackLayout {
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        _LayoutEngine.stackSize(subviews.map(\._node), .vertical, spacing ?? _LayoutEngine.defaultSpacing,
                                Proposal(proposal)).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _LayoutEngine.placeStack(subviews.map(\._node), .vertical, spacing ?? _LayoutEngine.defaultSpacing, 0, bounds)
    }
    public static var layoutProperties: LayoutProperties {
        var p = LayoutProperties()
        p.stackOrientation = .vertical
        return p
    }
}

extension ZStackLayout {
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var s = CGSize.zero
        for v in subviews {
            let c = v.sizeThatFits(proposal)
            s = CGSize(width: max(s.width, c.width), height: max(s.height, c.height))
        }
        return s
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for v in subviews {
            let s = v.sizeThatFits(ProposedViewSize(bounds.size))
            v.place(at: CGPoint(x: bounds.minX + (bounds.width - s.width) * CGFloat(alignment.h + 1) / 2,
                                y: bounds.minY + (bounds.height - s.height) * CGFloat(alignment.v + 1) / 2),
                    proposal: ProposedViewSize(bounds.size))
        }
    }
}

extension AnyLayout {
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        func open<L: Layout>(_ l: L) -> CGSize {
            var c = l.makeCache(subviews: subviews)
            return l.sizeThatFits(proposal: proposal, subviews: subviews, cache: &c)
        }
        return open(base)
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        func open<L: Layout>(_ l: L) {
            var c = l.makeCache(subviews: subviews)
            l.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &c)
        }
        open(base)
    }
}

func _resolveAnyLayout(_ layout: any Layout, _ content: RNode, _ cx: ResolveContext) -> RNode {
    if let l = layout as? _FerryLayout { return l._resolve(content, cx) }
    func open<L: Layout>(_ l: L) -> RNode { _customLayoutNode(l, content) }
    return open(layout)
}

// ---- Grid ----------------------------------------------------------------------

/// Rows of cells, their columns lined up, as Grid lays them out.
@frozen public struct GridLayout: Layout, _FerryLayout {
    public var alignment: Alignment
    public var horizontalSpacing: CGFloat?
    public var verticalSpacing: CGFloat?
    @inlinable public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil) {
        self.alignment = alignment
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        _GridMeasure(self, subviews.map(\._node), width: proposal.width).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _GridMeasure(self, subviews.map(\._node), width: bounds.width).place(in: bounds)
    }
    func _resolve(_ content: RNode, _ cx: ResolveContext) -> RNode {
        let layout = self
        return RNode(.custom(_CustomLayout(size: { p, rows in _GridMeasure(layout, rows, width: p.width).size },
                                           place: { r, rows in _GridMeasure(layout, rows, width: r.width).place(in: r) })),
                     children: [content])
    }
}

/// A grid's rows and columns measured: each column as wide as its widest
/// cell, each row as tall as its tallest.
struct _GridMeasure {
    let layout: GridLayout
    let rows: [[RNode]]          // the cells of each row; a view that isn't a GridRow is a row of one, across
    let spans: [[Int]]
    let isRow: [Bool]
    var widths: [CGFloat] = []
    var heights: [CGFloat] = []
    var hs: CGFloat { layout.horizontalSpacing ?? _LayoutEngine.defaultSpacing }
    var vs: CGFloat { layout.verticalSpacing ?? _LayoutEngine.defaultSpacing }

    init(_ layout: GridLayout, _ nodes: [RNode], width: CGFloat? = nil) {
        self.layout = layout
        var rows: [[RNode]] = [], spans: [[Int]] = [], isRow: [Bool] = []
        for n in nodes {
            if n.gridRow {
                let cells = n.children.flatMap { $0.flattened }
                rows.append(cells)
                spans.append(cells.map { max(1, $0.gridSpan) })
                isRow.append(true)
            } else {
                rows.append([n])
                spans.append([0])     // across the whole grid
                isRow.append(false)
            }
        }
        self.rows = rows
        self.spans = spans
        self.isRow = isRow
        let columns = max(1, spans.map { $0.reduce(0, +) }.max() ?? 1)
        var widths = [CGFloat](repeating: 0, count: columns)
        var heights: [CGFloat] = []
        for (r, cells) in rows.enumerated() {
            var h: CGFloat = 0
            var col = 0
            for (i, c) in cells.enumerated() {
                let s = _LayoutEngine.size(c, Proposal(nil, nil))
                h = max(h, s.height)
                if spans[r][i] == 1, col < columns { widths[col] = max(widths[col], s.width) }
                col += max(1, spans[r][i])
            }
            heights.append(h)
        }
        // offered less room than the columns want, the widest columns give
        // way first and their cells wrap to fit (freemac 1.367, for Clipy's
        // settings, whose descriptions sit in a grid of a set width)
        let gaps = (layout.horizontalSpacing ?? _LayoutEngine.defaultSpacing) * CGFloat(max(0, columns - 1))
        if let width, width < 50_000, widths.reduce(0, +) + gaps > width + 0.5 {
            var over = widths.reduce(0, +) + gaps - width
            while over > 0.5 {
                let top = widths.max() ?? 0
                let wide = widths.indices.filter { widths[$0] >= top - 0.5 }
                let next = widths.filter { $0 < top - 0.5 }.max() ?? 0
                let cut = min(over / CGFloat(wide.count), top - next)
                if cut <= 0.5 { break }
                for i in wide { widths[i] -= cut }
                over -= cut * CGFloat(wide.count)
            }
            heights = []
            for (r, cells) in rows.enumerated() {
                var h: CGFloat = 0
                var col = 0
                for (i, c) in cells.enumerated() {
                    let span = spans[r][i]
                    if span == 0 {
                        h = max(h, _LayoutEngine.size(c, Proposal(width, nil)).height)
                    } else {
                        let end = min(columns, col + span)
                        let w = widths[col..<end].reduce(0, +) + hs * CGFloat(max(0, end - col - 1))
                        h = max(h, _LayoutEngine.size(c, Proposal(w, nil)).height)
                    }
                    col += max(1, span)
                }
                heights.append(h)
            }
        }
        self.widths = widths
        self.heights = heights
    }

    var size: CGSize {
        let w = widths.reduce(0, +) + hs * CGFloat(max(0, widths.count - 1))
        var across: CGFloat = 0
        for (r, cells) in rows.enumerated() where !isRow[r] {
            across = max(across, _LayoutEngine.size(cells[0], Proposal(nil, nil)).width)
        }
        let h = heights.reduce(0, +) + vs * CGFloat(max(0, heights.count - 1))
        return CGSize(width: max(w, across), height: h)
    }

    func place(in r: CGRect) {
        var y = r.minY
        let total = widths.reduce(0, +) + hs * CGFloat(max(0, widths.count - 1))
        for (ri, cells) in rows.enumerated() {
            let h = heights[ri]
            if !isRow[ri] {
                let c = cells[0]
                let s = _LayoutEngine.size(c, Proposal(max(total, r.width), h))
                _LayoutEngine.place(c, CGRect(x: r.minX, y: y, width: max(s.width, min(r.width, max(total, s.width))),
                                              height: s.height))
            } else {
                var x = r.minX, col = 0
                for (i, c) in cells.enumerated() {
                    let span = spans[ri][i]
                    let end = min(widths.count, col + span)
                    let w = widths[col..<end].reduce(0, +) + hs * CGFloat(max(0, end - col - 1))
                    let s = _LayoutEngine.size(c, Proposal(w, h))
                    let cw = min(s.width, w), ch = min(s.height, h)
                    let ax = c.gridColumnAlign ?? layout.alignment.h
                    let ay = layout.alignment.v
                    _LayoutEngine.place(c, CGRect(x: x + (w - cw) * CGFloat(ax + 1) / 2,
                                                  y: y + (h - ch) * CGFloat(ay + 1) / 2, width: cw, height: ch))
                    x += w + hs
                    col = end
                }
            }
            y += h + vs
        }
    }
}

/// A grid's layout is a root of its own: it lays out the grid's rows.
extension GridLayout: _VariadicView_UnaryViewRoot, _PrimitiveRoot {
    public typealias Body = Never
}

/// Views in rows, each a GridRow, their columns lined up.
@frozen public struct Grid<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    // the layout is the tree's root itself, as an app built for a Mac makes
    // its grid inline (UTM, freemac 1.309)
    @usableFromInline var _tree: _VariadicView.Tree<GridLayout, Content>
    @inlinable public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil,
                           @ViewBuilder content: () -> Content) {
        _tree = .init(GridLayout(alignment: alignment, horizontalSpacing: horizontalSpacing,
                                 verticalSpacing: verticalSpacing)) { content() }
    }
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(_tree, at: 0) }
}

/// A row of a Grid: its views are the row's cells.
@frozen public struct GridRow<Content: View>: View, _PrimitiveView {
    public typealias Body = Never
    @usableFromInline var _alignment: VerticalAlignment?
    @usableFromInline var _content: Content
    @inlinable public init(alignment: VerticalAlignment? = nil, @ViewBuilder content: () -> Content) {
        _alignment = alignment
        _content = content()
    }
    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = RNode(.stack(.horizontal, _LayoutEngine.defaultSpacing, alignment: 0), children: [cx.resolve(_content, at: 0)])
        n.gridRow = true
        return n
    }
}

/// How many of a grid's columns a cell takes.
@frozen public struct _GridCellSizeModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @usableFromInline var count: Int
    @inlinable init(count: Int) { self.count = count }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        n.gridSpan = count
        return n
    }
}

/// Where a cell sits in the room its column and row give it.
@frozen public struct _GridAnchorModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @usableFromInline var anchor: UnitPoint
    @inlinable init(anchor: UnitPoint) { self.anchor = anchor }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        n.gridColumnAlign = anchor.x < 0.25 ? -1 : anchor.x > 0.75 ? 1 : 0
        return n
    }
}

/// How the cells of a cell's column line up across.
@frozen public struct _GridAlignmentModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @usableFromInline var alignment: HorizontalAlignment
    @inlinable init(alignment: HorizontalAlignment) { self.alignment = alignment }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        n.gridColumnAlign = alignment.value
        return n
    }
}

/// The axes along which a cell takes no more room than the others give it.
@frozen public struct _GridUnsizedAxesModifier: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    @usableFromInline var axes: Axis.Set
    @inlinable init(axes: Axis.Set) { self.axes = axes }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode { cx.resolve(content, at: 0) }
}

extension View {
    @inlinable public func gridCellColumns(_ count: Int) -> some View { modifier(_GridCellSizeModifier(count: count)) }
    @inlinable public func gridCellAnchor(_ anchor: UnitPoint) -> some View { modifier(_GridAnchorModifier(anchor: anchor)) }
    @inlinable public func gridColumnAlignment(_ guide: HorizontalAlignment) -> some View {
        modifier(_GridAlignmentModifier(alignment: guide))
    }
    @inlinable public func gridCellUnsizedAxes(_ axes: Axis.Set) -> some View { modifier(_GridUnsizedAxesModifier(axes: axes)) }
}
