// SPDX-License-Identifier: GPL-3.0-or-later
//
// Layout (freemac 1.227), Ferry's own, after the rules Apple's SwiftUI
// documentation gives: a parent proposes a size (or none, asking for the
// child's ideal size), the child picks its size, and the parent places it.
// Stacks give their fixed children what they ask for and share the rest
// among the children that can grow (spacers, colors, text fields across,
// frames with an infinite maximum).

import AppKit

struct Proposal {
    var width: CGFloat?
    var height: CGFloat?
    init(_ w: CGFloat?, _ h: CGFloat?) { width = w; height = h }
    subscript(_ a: Axis2) -> CGFloat? { a == .horizontal ? width : height }
    static func along(_ a: Axis2, _ main: CGFloat?, _ cross: CGFloat?) -> Proposal {
        a == .horizontal ? Proposal(main, cross) : Proposal(cross, main)
    }
}

extension CGSize {
    subscript(_ a: Axis2) -> CGFloat { a == .horizontal ? width : height }
    static func along(_ a: Axis2, _ main: CGFloat, _ cross: CGFloat) -> CGSize {
        a == .horizontal ? CGSize(width: main, height: cross) : CGSize(width: cross, height: main)
    }
}

private extension Axis2 {
    var other: Axis2 { self == .horizontal ? .vertical : .horizontal }
}

private var parentAxes: [ObjectIdentifier: Axis2] = [:]

enum _LayoutEngine {
    /// Where each scroll view is scrolled to, down from its top, by its
    /// place in the tree: the host laying out sets it (freemac 1.413).
    nonisolated(unsafe) static var scrollOffsets: [String: CGFloat] = [:]

    static let defaultSpacing: CGFloat = 8

    static func parentAxis(_ n: RNode) -> Axis2 { parentAxes[ObjectIdentifier(n)] ?? .vertical }

    /// Notes the stack a child is in. A spacer or divider inside a frame,
    /// padding or background of a stack's child is still in that stack, so
    /// Spacer().frame(width: 10) in an HStack grows neither way, as on a Mac
    /// (freemac 1.282, Maccy's rows).
    static func setParentAxis(_ k: RNode, _ axis: Axis2) {
        parentAxes[ObjectIdentifier(k)] = axis
        switch k.kind {
        case .frame, .padding, .background, .layered:
            for c in k.children.flatMap({ $0.flattened }) { setParentAxis(c, axis) }
        default: break
        }
    }

    /// The size an AppKit control asks for.
    static func natural(_ v: NSView?) -> CGSize {
        guard let v else { return .zero }
        var s = v.fittingSize
        if s.width <= 0 || s.height <= 0 {
            let i = v.intrinsicContentSize
            if i.width > 0 && i.height > 0 { s = i }
        }
        if s.width <= 0 || s.height <= 0 {
            (v as? NSControl)?.sizeToFit()
            s = v.frame.size
        }
        return CGSize(width: ceil(max(s.width, 0)), height: ceil(max(s.height, 0)))
    }

    /// Whether a node has a text in it that may wrap, or be cut short when
    /// it is one line (freemac 1.309).
    static func hasText(_ n: RNode) -> Bool {
        if case .text = n.kind { return !n.keepsWidth }
        if case .toggle = n.kind { return !n.keepsWidth }   // a checkbox's caption (freemac 1.417)
        if case .frame(let w, _, _, _, _, _, _) = n.kind, w != nil { return false }
        return n.children.contains { hasText($0) }
    }

    /// A text's size: its lines as they are, or wrapped at the width it is
    /// given when that is less, as on a Mac (freemac 1.283).
    static func textSize(_ n: RNode, _ p: Proposal) -> CGSize {
        guard let f = n.view as? NSTextField,
              f.lineBreakMode == .byWordWrapping || f.lineBreakMode == .byTruncatingTail else { return natural(n.view) }
        f.preferredMaxLayoutWidth = 1e6
        let full = natural(f)
        // one line given less room than it needs is cut short with an
        // ellipsis, as on a Mac (UTM's list of machines, freemac 1.309)
        if n.lineLimit == 1 {
            guard !n.keepsWidth, let w = p.width, w < full.width, w >= 20 else { return full }
            return CGSize(width: floor(w), height: full.height)
        }
        guard n.lineLimit != 1, !n.keepsWidth, let w = p.width, w < full.width, w >= 20 else { return full }
        f.preferredMaxLayoutWidth = w - 4
        let s = natural(f)
        return CGSize(width: min(full.width, s.width), height: s.height)
    }

    /// Whether a node takes more room along an axis when there is more.
    static func flexible(_ n: RNode, _ a: Axis2) -> Bool {
        if n.pin != nil { return true }   // .position takes all the room it's given (1.420)
        switch n.kind {
        case .spacer: return a == parentAxis(n)
        case .color, .scroll, .shape, .geometry: return true
        case .custom(let layout):
            // a layout that takes all the room it is offered along the axis
            let kids = n.children.flatMap { $0.flattened }
            let big: CGFloat = 100_000
            return layout.size(a == .horizontal ? Proposal(big, nil) : Proposal(nil, big), kids)[a] >= big * 0.99
        case .layered(let primary, _):
            return primary < n.children.count && flexible(n.children[primary], a)
        case .hosted:
            // an AppKit view with no size of its own takes the room it's given;
            // an app's own takes what its sizeThatFits says (freemac 1.305)
            if let fits = n.fits, let v = n.view {
                let big: CGFloat = 100_000
                if let s = fits(a == .horizontal ? Proposal(big, nil) : Proposal(nil, big), v) {
                    return s[a] >= big * 0.99
                }
            }
            let i = n.view?.intrinsicContentSize ?? .zero
            return (a == .horizontal ? i.width : i.height) <= 0
        case .textField, .slider, .progress: return a == .horizontal
        case .button: return a == .horizontal && n.wide
        case .picker(_, _, _, _, let segmented): return a == .horizontal && segmented
        case .divider: return a != parentAxis(n)
        case .frame(let w, let h, _, let maxW, _, let maxH, _):
            let fixed = a == .horizontal ? w : h
            let maxV = a == .horizontal ? maxW : maxH
            if fixed != nil { return false }
            if let m = maxV { return m == .infinity }
            return n.children.contains { flexible($0, a) }
        case .stack(let axis, _, _):
            let kids = n.children.flatMap { $0.flattened }
            for k in kids { setParentAxis(k, axis) }
            return kids.contains { flexible($0, a) }
        case .group, .zstack, .padding, .background, .section:
            return n.children.contains { flexible($0, a) }
        default: return false
        }
    }

    static func size(_ n: RNode, _ offered: Proposal) -> CGSize {
        // a view kept at its own height is offered none (freemac 1.367)
        let p = n.fixesHeight ? Proposal(offered.width, nil) : offered
        if n.pin != nil {
            // .position: all the room it is offered, or its content's size where none is (1.420)
            if let w = p.width, let h = p.height { return CGSize(width: w, height: h) }
            let c = childSize(n, Proposal(nil, nil))
            return CGSize(width: p.width ?? c.width, height: p.height ?? c.height)
        }
        switch n.kind {
        case .empty: return .zero
        case .group:
            return stackSize(n.children.flatMap { $0.flattened }, .vertical, defaultSpacing, p).size
        case .button where n.segment:
            let s = natural(n.view)
            return CGSize(width: p.width ?? s.width, height: s.height)
        case .button where n.wide, .picker(_, _, _, _, segmented: true):
            let s = natural(n.view)
            return CGSize(width: max(p.width ?? s.width, s.width), height: s.height)
        case .text:
            return textSize(n, p)
        case .toggle:
            // a checkbox given less room than its caption wraps the caption
            // under itself, as on a Mac (freemac 1.417)
            let s = natural(n.view)
            guard !n.keepsWidth, let w = p.width, w < s.width, w >= 40, let b = n.view as? NSButton else { return s }
            if b.lineBreakMode != .byWordWrapping { b.lineBreakMode = .byWordWrapping }
            return b._ferrySizeWrapped(toWidth: w)
        case .button, .switchToggle, .image, .stepper, .picker:
            return natural(n.view)
        case .clickArea:
            return CGSize(width: p.width ?? 0, height: p.height ?? 0)
        case .hosted:
            if let fits = n.fits, let v = n.view, let s = fits(p, v) { return s }
            let i = n.view?.intrinsicContentSize ?? .zero
            var s = CGSize(width: i.width > 0 ? i.width : p.width ?? 100, height: i.height > 0 ? i.height : p.height ?? 100)
            if n.fits != nil, let v = n.view {
                // as on a Mac, an app's view gives way to a smaller offer
                // unless its compression resistance is above high (an
                // NSImageView of a 1024-point icon in a small card, as Loop
                // has) (freemac 1.305)
                if i.width > 0, let w = p.width, w < i.width,
                   v.contentCompressionResistancePriority(for: .horizontal).rawValue <= 750 { s.width = w }
                if i.height > 0, let h = p.height, h < i.height,
                   v.contentCompressionResistancePriority(for: .vertical).rawValue <= 750 { s.height = h }
            }
            return s
        case .textField:
            return CGSize(width: max(p.width ?? 160, 40), height: max(natural(n.view).height, 22))
        case .slider:
            return CGSize(width: max(p.width ?? 160, 40), height: max(natural(n.view).height, 21))
        case .progress:
            return CGSize(width: max(p.width ?? 160, 40), height: 16)
        case .spacer(let min):
            let m = min ?? defaultSpacing
            return parentAxis(n) == .horizontal ? CGSize(width: max(p.width ?? m, m), height: 0)
                                                : CGSize(width: 0, height: max(p.height ?? m, m))
        case .divider:
            return parentAxis(n) == .vertical ? CGSize(width: p.width ?? 1, height: 1)
                                              : CGSize(width: 1, height: p.height ?? 1)
        case .color, .shape, .geometry:
            return CGSize(width: p.width ?? 10, height: p.height ?? 10)
        case .custom(let layout):
            return layout.size(p, n.children.flatMap { $0.flattened })
        case .layered(let primary, _):
            return primary < n.children.count ? size(n.children[primary], p) : .zero
        case .stack(let axis, let spacing, _):
            return stackSize(n.children.flatMap { $0.flattened }, axis, spacing, p, key: n.alignKey).size
        case .zstack:
            var s = CGSize.zero
            for c in n.children.flatMap({ $0.flattened }) {
                let cs = size(c, p)
                s = CGSize(width: max(s.width, cs.width), height: max(s.height, cs.height))
            }
            return s
        case .scroll:
            // what scrolls sideways is offered no width, and a view that
            // only scrolls sideways is as tall as its content (freemac 1.414)
            let content = stackSize(n.children.flatMap { $0.flattened }, .vertical, 0,
                                    Proposal(n.scrollsAcross ? nil : p.width, n.scrollsDown ? nil : p.height)).size
            let width = p.width ?? (n.scrollsAcross ? min(content.width, 400) : content.width)
            if !n.scrollsDown { return CGSize(width: width, height: content.height) }
            return CGSize(width: width, height: p.height ?? (n.keepsHeight ? content.height : min(content.height, 400)))
        case .padding(let e):
            let inner = Proposal(p.width.map { max(0, $0 - e.left - e.right) }, p.height.map { max(0, $0 - e.top - e.bottom) })
            let c = childSize(n, inner)
            return CGSize(width: c.width + e.left + e.right, height: c.height + e.top + e.bottom)
        case .frame(let w, let h, let minW, let maxW, let minH, let maxH, _):
            func dim(_ fixed: CGFloat?, _ lo: CGFloat?, _ hi: CGFloat?, _ proposed: CGFloat?, _ child: () -> CGFloat) -> CGFloat {
                if let fixed { return fixed }
                var v: CGFloat
                if hi == .infinity, let proposed { v = proposed } else { v = child() }
                if let proposed, hi != nil, hi != .infinity { v = min(max(v, proposed), hi!) }
                if let lo { v = max(v, lo) }
                if let hi, hi != .infinity { v = min(v, hi) }
                return v
            }
            // with no size proposed, a frame's ideal size is its size, within its limits
            func ideal(_ v: CGFloat?, _ lo: CGFloat?, _ hi: CGFloat?) -> CGFloat? {
                guard var v else { return nil }
                if let lo { v = max(v, lo) }
                if let hi, hi != .infinity { v = min(v, hi) }
                return v
            }
            let fw = w ?? (p.width == nil ? ideal(n.idealWidth, minW, maxW) : nil)
            let fh = h ?? (p.height == nil ? ideal(n.idealHeight, minH, maxH) : nil)
            let pw = fw ?? (maxW == .infinity ? p.width : p.width.map { min($0, maxW ?? $0) })
            let ph = fh ?? (maxH == .infinity ? p.height : p.height.map { min($0, maxH ?? $0) })
            var c = childSize(n, Proposal(pw, ph))
            let width = dim(fw, minW, maxW, p.width) { c.width }
            // a child wider than the frame lets it have is laid out at the
            // frame's width, where its text wraps: its height there is the
            // frame's, so a settings pane asked for its size with nothing
            // proposed (Maccy's Advanced pane) is as tall as it is drawn
            if width < c.width - 0.5 { c = childSize(n, Proposal(width, ph)) }
            return CGSize(width: width, height: dim(fh, minH, maxH, p.height) { c.height })
        case .background:
            return childSize(n, p)
        case .section(let header):
            var s = stackSize(n.children.flatMap { $0.flattened }, .vertical, 6, p).size
            if header != nil {
                let h = natural(n.view)
                s = CGSize(width: max(s.width, h.width), height: s.height + h.height + 4)
            }
            return s
        case .menu:
            if let label = n.menuLabel { return size(label, p) }
            return natural(n.view)
        }
    }

    private static func childSize(_ n: RNode, _ p: Proposal) -> CGSize {
        let kids = n.children.flatMap { $0.flattened }
        if kids.count == 1 { return size(kids[0], p) }
        return stackSize(kids, .vertical, defaultSpacing, p).size
    }

    /// Each child's size along a stack, and the stack's.
    static func stackSize(_ kids: [RNode], _ axis: Axis2, _ spacing: CGFloat, _ p: Proposal,
                          key: AlignmentKey? = nil) -> (size: CGSize, sizes: [CGSize]) {
        for k in kids { setParentAxis(k, axis) }
        if kids.isEmpty { return (.zero, []) }
        let cross = p[axis.other]
        var sizes = [CGSize](repeating: .zero, count: kids.count)
        var fixed: CGFloat = 0
        var flex: [Int] = []
        for (i, k) in kids.enumerated() {
            if flexible(k, axis) {
                flex.append(i)
            } else {
                sizes[i] = size(k, Proposal.along(axis, p[axis], cross))
                fixed += sizes[i][axis]
            }
        }
        let gaps = spacing * CGFloat(kids.count - 1)
        // a row wider than its room: the widest views with text in them wrap
        // it, as on a Mac, where a stack offers its views what is left
        // (freemac 1.283)
        if axis == .horizontal, let main = p[axis] {
            let flexMin = flex.reduce(CGFloat(0)) { $0 + size(kids[$1], Proposal.along(axis, 0, cross))[axis] }
            var over = fixed + gaps + flexMin - main
            if over > 0.5 {
                let order = kids.indices.filter { !flex.contains($0) && hasText(kids[$0]) }
                    .sorted { sizes[$0].width > sizes[$1].width }
                for i in order where over > 0.5 {
                    let want = sizes[i].width - over
                    guard want >= 20 else { continue }
                    let s = size(kids[i], Proposal.along(axis, want, cross))
                    if s.width < sizes[i].width - 0.5 {
                        fixed -= sizes[i].width - s.width
                        over -= sizes[i].width - s.width
                        sizes[i] = s
                    }
                }
            }
        }
        if let main = p[axis] {
            var left = max(0, main - fixed - gaps)
            var rest = flex.count
            for i in flex {
                let share = left / CGFloat(rest)
                sizes[i] = size(kids[i], Proposal.along(axis, share, cross))
                left -= sizes[i][axis]
                rest -= 1
            }
        } else {
            for i in flex { sizes[i] = size(kids[i], Proposal.along(axis, nil, cross)) }
        }
        let mainTotal = sizes.reduce(0) { $0 + $1[axis] } + gaps
        var crossTotal = sizes.reduce(0) { max($0, $1[axis.other]) }
        if let key, let lined = guideOffsets(kids, sizes, axis, key) {
            // a view that takes the room across ends where the room does
            // once it is moved over (placeStack), so it doesn't widen the stack
            var extent = lined.extent
            if let cross {
                let firm = kids.indices.filter { !flexible(kids[$0], axis.other) }
                extent = max(cross, firm.map { lined.offsets[$0] + sizes[$0][axis.other] }.max() ?? 0)
                extent = min(extent, lined.extent)
            }
            crossTotal = max(crossTotal, extent)
        }
        if let cross, kids.contains(where: { flexible($0, axis.other) }) { crossTotal = max(crossTotal, cross) }
        return (CGSize.along(axis, mainTotal, crossTotal), sizes)
    }

    // ---- alignment guides (freemac 1.283)

    /// Where, across a stack, each of its views starts when they are lined
    /// up on a guide, and how wide across they are together; nil when the
    /// stack's own alignment does it (none of the views sets that guide, and
    /// it is one of SwiftUI's own).
    static func guideOffsets(_ kids: [RNode], _ sizes: [CGSize], _ axis: Axis2, _ key: AlignmentKey) -> (offsets: [CGFloat], extent: CGFloat)? {
        // a stack lines up across itself: a VStack on an across guide, an HStack on a down one
        guard key.isHorizontal == (axis == .vertical), !kids.isEmpty else { return nil }
        // found without sizing anything, as most stacks have no guides in them
        let has: [Bool]
        if key.isBaseline {
            has = kids.map { _ in true }
        } else {
            if key.customType == nil && !guidesSeen { return nil }
            has = kids.map { hasGuide($0, key) }
            if key.customType == nil && !has.contains(true) { return nil }
        }
        let explicit = kids.indices.map { has[$0] ? explicitGuide(kids[$0], key, sizes[$0]) : nil }
        let g = kids.indices.map { i in
            explicit[i] ?? key.defaultValue(ViewDimensions(width: sizes[i].width, height: sizes[i].height))
        }
        let before = g.max() ?? 0
        let after = kids.indices.map { sizes[$0][axis.other] - g[$0] }.max() ?? 0
        return (g.map { before - $0 }, before + after)
    }

    /// Whether any view has set a guide of its own yet: until one has,
    /// stacks line up as their alignment says without looking for any.
    nonisolated(unsafe) static var guidesSeen = false

    /// Whether a view or one inside it sets this guide.
    static func hasGuide(_ n: RNode, _ key: AlignmentKey) -> Bool {
        if !n.guides.isEmpty && n.guides[key] != nil { return true }
        return n.children.contains { hasGuide($0, key) }
    }

    /// Where a guide that a view or one inside it sets falls in the view,
    /// at this size; nil if none sets it.
    static func explicitGuide(_ n: RNode, _ key: AlignmentKey, _ s: CGSize) -> CGFloat? {
        if let g = n.guides[key] { return g(ViewDimensions(width: s.width, height: s.height)) }
        let kids = n.children.flatMap { $0.flattened }
        if key.isBaseline {
            if kids.isEmpty || n.view != nil && !isContainer(n) { return textBaseline(n, s, last: key.isLastBaseline) }
        } else {
            guard hasGuide(n, key) else { return nil }
        }
        let across = key.isHorizontal
        switch n.kind {
        case .padding(let e):
            guard kids.count == 1 else { return nil }
            let inner = CGSize(width: max(0, s.width - e.left - e.right), height: max(0, s.height - e.top - e.bottom))
            return explicitGuide(kids[0], key, inner).map { $0 + (across ? e.left : e.top) }
        case .frame(_, _, _, _, _, _, let alignment):
            guard kids.count == 1 else { return nil }
            let c = size(kids[0], Proposal(s.width, s.height))
            let w = min(c.width, s.width), h = min(c.height, s.height)
            let off = across ? (s.width - w) * CGFloat(alignment.h + 1) / 2 : (s.height - h) * CGFloat(alignment.v + 1) / 2
            return explicitGuide(kids[0], key, CGSize(width: w, height: h)).map { $0 + off }
        case .background:
            return kids.count == 1 ? explicitGuide(kids[0], key, s) : nil
        case .layered(let primary, _):
            return primary < n.children.count ? explicitGuide(n.children[primary], key, s) : nil
        case .stack(let axis, let spacing, let alignment):
            let (total, sizes) = stackSize(kids, axis, spacing, Proposal(s.width, s.height), key: n.alignKey)
            if (axis == .horizontal) == across {
                // along the stack: each view after the ones before it
                var starts: [CGFloat] = []
                var pos = max(0, (s[axis] - total[axis]) / 2)
                for i in kids.indices { starts.append(pos); pos += sizes[i][axis] + spacing }
                // a last baseline is the last view's that has one
                let order = key.isLastBaseline ? Array(kids.indices.reversed()) : Array(kids.indices)
                for i in order {
                    if let g = explicitGuide(kids[i], key, sizes[i]) { return starts[i] + g }
                }
                return nil
            }
            // across the stack: where its own alignment puts each view
            let offsets = crossOffsets(kids, sizes, axis, alignment, n.alignKey, max(total[axis.other], s[axis.other]))
            for (i, k) in kids.enumerated() {
                if let g = explicitGuide(k, key, sizes[i]) { return offsets[i] + g }
            }
            return nil
        default:
            return nil
        }
    }

    /// Whether a node holds other nodes' views rather than being one thing.
    static func isContainer(_ n: RNode) -> Bool {
        switch n.kind {
        case .stack, .zstack, .scroll, .padding, .frame, .background, .layered, .group, .section, .geometry: return true
        default: return false
        }
    }

    /// Where the first (or last) line of a view's text sits, down from its
    /// top: the middle of a line, and the lower part of the letters below it,
    /// nil for a view with no text in it.
    static func textBaseline(_ n: RNode, _ s: CGSize, last: Bool) -> CGFloat? {
        switch n.kind {
        case .spacer, .divider, .color, .shape, .empty, .geometry: return nil
        default: break
        }
        let font = (n.view as? NSControl)?.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let line = ceil(font.ascender - font.descender + font.leading)
        let lineBox = min(s.height, max(line, 1))
        // a label's lines start at its top; a control's one line is in its middle
        var isText = false
        if case .text = n.kind { isText = true }
        let middle = !isText ? s.height / 2 : last ? s.height - lineBox / 2 : lineBox / 2
        return middle + (font.capHeight > 0 ? font.capHeight : font.pointSize * 0.7) / 2
    }

    /// Where, across a stack this wide, each of its views starts.
    static func crossOffsets(_ kids: [RNode], _ sizes: [CGSize], _ axis: Axis2, _ alignment: Int,
                             _ key: AlignmentKey?, _ crossExtent: CGFloat) -> [CGFloat] {
        if let key, let lined = guideOffsets(kids, sizes, axis, key) {
            let start = max(0, crossExtent - lined.extent) / 2
            return lined.offsets.map { start + $0 }
        }
        return sizes.map { (crossExtent - $0[axis.other]) * CGFloat(alignment + 1) / 2 }
    }

    // ---- placing

    /// Where the views of a view placed with .position were put, once
    /// placed: through the single wrappers around it (1.420).
    static func pinnedRect(_ n: RNode) -> CGRect? {
        if n.pin != nil {
            let kids = n.children.flatMap { $0.flattened }
            guard let first = kids.first else { return nil }
            return kids.dropFirst().reduce(first.placed) { $0.union($1.placed) }
        }
        return n.children.count == 1 ? pinnedRect(n.children[0]) : nil
    }

    static func place(_ n: RNode, _ r: CGRect) {
        let r = n.shift == .zero ? r : r.offsetBy(dx: n.shift.width, dy: n.shift.height)
        n.placed = r
        n.onPlace?(r)
        n.drawing = drawing
        n.drawnAt = drawing.isIdentity ? r : r.applying(drawing)
        if n.scale != nil || n.turn != 0 {
            // its views laid out as they are, and drawn scaled or turned
            // about the anchor: their frames moved, grown and turned, their
            // bounds kept (scale 1.422, rotation 1.424)
            let p = CGPoint(x: r.minX + n.scaleAnchor.x * r.width, y: r.minY + n.scaleAnchor.y * r.height)
            var local = CGAffineTransform(translationX: -p.x, y: -p.y)
            if let s = n.scale { local = local.concatenating(CGAffineTransform(scaleX: s.width, y: s.height)) }
            if n.turn != 0 { local = local.concatenating(CGAffineTransform(rotationAngle: n.turn)) }
            local = local.concatenating(CGAffineTransform(translationX: p.x, y: p.y))
            let outer = drawing
            drawing = local.concatenating(outer)
            defer { drawing = outer }
            placeChildren(n, r)
            return
        }
        if let pin = n.pin {
            // each view inside at its own size, its centre at the point (1.420)
            for c in n.children.flatMap({ $0.flattened }) {
                let s = size(c, Proposal(r.width, r.height))
                place(c, CGRect(x: r.minX + pin.x - s.width / 2, y: r.minY + pin.y - s.height / 2,
                                width: s.width, height: s.height))
            }
            return
        }
        switch n.kind {
        case .empty: return
        case .menu:
            set(n.view, r)   // its pull-down button; its views are its items
            if let label = n.menuLabel { place(label, r) }
        case .group:
            placeStack(n.children.flatMap { $0.flattened }, .vertical, defaultSpacing, 0, r)
        case .stack(let axis, let spacing, let alignment):
            placeStack(n.children.flatMap { $0.flattened }, axis, spacing, alignment, r, key: n.alignKey)
        case .zstack(let alignment):
            for c in n.children.flatMap({ $0.flattened }) {
                let s = size(c, Proposal(r.width, r.height))
                place(c, CGRect(x: r.minX + (r.width - s.width) * CGFloat(alignment.h + 1) / 2,
                                y: r.minY + (r.height - s.height) * CGFloat(alignment.v + 1) / 2,
                                width: s.width, height: s.height))
            }
        case .scroll:
            // its content at its full height, moved up by as far as it is
            // scrolled; what falls outside it is clipped (freemac 1.413)
            // and likewise moved left in one that scrolls sideways (1.414)
            let kids = n.children.flatMap { $0.flattened }
            let content = stackSize(kids, .vertical, 0,
                                    Proposal(n.scrollsAcross ? nil : r.width, n.scrollsDown ? nil : r.height)).size
            let width = n.scrollsAcross ? max(r.width, content.width) : r.width
            let height = n.scrollsDown ? content.height : r.height
            n.scrollRange = n.scrollsDown ? max(0, (height - r.height).rounded()) : 0
            n.scrollOffset = min(max(0, scrollOffsets[n.path] ?? 0), n.scrollRange)
            n.scrollRangeX = n.scrollsAcross ? max(0, (width - r.width).rounded()) : 0
            n.scrollOffsetX = min(max(0, scrollOffsets[n.path + "#x"] ?? 0), n.scrollRangeX)
            placeStack(kids, .vertical, 0, -1,
                       CGRect(x: r.minX - n.scrollOffsetX, y: r.minY - n.scrollOffset, width: width, height: height))
        case .padding(let e):
            placeChildren(n, CGRect(x: r.minX + e.left, y: r.minY + e.top,
                                    width: max(0, r.width - e.left - e.right), height: max(0, r.height - e.top - e.bottom)))
        case .frame(_, _, _, _, _, _, let alignment):
            let kids = n.children.flatMap { $0.flattened }
            let s = kids.count == 1 ? size(kids[0], Proposal(r.width, r.height))
                                    : stackSize(kids, .vertical, defaultSpacing, Proposal(r.width, r.height)).size
            // a child taller than the frame keeps its height and spills
            // past the frame on the side its alignment leaves open, as on a
            // Mac, so text isn't squeezed and a size measured behind it is
            // the one it asked for (Pika's readouts, freemac 1.389)
            let w = min(s.width, r.width), h = flexible(kids.count == 1 ? kids[0] : n, .vertical) ? min(s.height, r.height) : s.height
            let x = r.minX + (r.width - w) * CGFloat(alignment.h + 1) / 2
            let y = r.minY + (r.height - h) * CGFloat(alignment.v + 1) / 2
            placeChildren(n, CGRect(x: x, y: y, width: w, height: h))
        case .background:
            set(n.view, r)
            placeChildren(n, r)
        case .layered(let primary, let alignment):
            // over a view placed with .position, a gesture's area lies over
            // the view itself, not the room around it, and measures from
            // the room's top left as the app's view does (1.420)
            for (i, c) in n.children.enumerated() {
                if i == primary { place(c, r); continue }
                if case .clickArea = c.kind, primary < n.children.count, let inner = pinnedRect(n.children[primary]) {
                    place(c, inner)
                    (c.view as? _GestureArea)?.spaceOffset = CGPoint(x: inner.minX - r.minX, y: inner.minY - r.minY)
                    continue
                }
                (c.view as? _GestureArea)?.spaceOffset = .zero
                let s = size(c, Proposal(r.width, r.height))
                place(c, CGRect(x: r.minX + (r.width - s.width) * CGFloat(alignment.h + 1) / 2,
                                y: r.minY + (r.height - s.height) * CGFloat(alignment.v + 1) / 2,
                                width: s.width, height: s.height))
            }
        case .custom(let layout):
            layout.place(r, n.children.flatMap { $0.flattened })
        case .geometry(let told):
            told(r.size)
            for c in n.children.flatMap({ $0.flattened }) {
                let s = size(c, Proposal(r.width, r.height))
                place(c, CGRect(origin: r.origin, size: s))
            }
        case .section(let header):
            var top = r.minY
            if header != nil {
                let h = natural(n.view)
                set(n.view, CGRect(x: r.minX, y: top, width: h.width, height: h.height))
                top += h.height + 4
            }
            placeStack(n.children.flatMap { $0.flattened }, .vertical, 6, -1,
                       CGRect(x: r.minX, y: top, width: r.width, height: max(0, r.maxY - top)))
        default:
            set(n.view, r)
        }
    }

    private static func placeChildren(_ n: RNode, _ r: CGRect) {
        let kids = n.children.flatMap { $0.flattened }
        if kids.count == 1 { place(kids[0], r) } else { placeStack(kids, .vertical, defaultSpacing, 0, r) }
    }

    /// How views are drawn inside a scaleEffect or rotationEffect (1.422, 1.424).
    static var drawing = CGAffineTransform.identity
    /// The views drawn scaled or turned, which go back to their own size
    /// and the right way up once they aren't.
    static var scaledViews = Set<ObjectIdentifier>()

    private static func set(_ v: NSView?, _ r: CGRect) {
        guard let v else { return }
        let size = CGSize(width: r.width.rounded(), height: r.height.rounded())
        let t = drawing
        if !t.isIdentity && !(t.a == 1 && t.d == 1 && t.b == 0 && t.c == 0) {
            // its centre where the transform takes it, its size scaled, and
            // turned about its centre as far as the transform turns
            let c = CGPoint(x: r.midX, y: r.midY).applying(t)
            let sx = (t.a * t.a + t.b * t.b).squareRoot(), sy = (t.c * t.c + t.d * t.d).squareRoot()
            let w = (r.width * sx).rounded(), h = (r.height * sy).rounded()
            let f = CGRect(x: (c.x - w / 2).rounded(), y: (c.y - h / 2).rounded(), width: w, height: h)
            if v.frame != f { v.frame = f }
            if v.bounds.size != size { v.bounds = CGRect(origin: .zero, size: size) }
            var turn = -atan2(t.b, t.a) * 180 / .pi
            if abs(turn) < 0.01 { turn = 0 }
            if v.frameCenterRotation != turn { v.frameCenterRotation = turn }
            scaledViews.insert(ObjectIdentifier(v))
            return
        }
        let f = CGRect(x: (r.minX + t.tx).rounded(), y: (r.minY + t.ty).rounded(), width: size.width, height: size.height)
        if v.frame != f { v.frame = f }
        if scaledViews.remove(ObjectIdentifier(v)) != nil {
            if v.bounds.size != f.size { v.bounds = CGRect(origin: .zero, size: f.size) }
            if v.frameCenterRotation != 0 { v.frameCenterRotation = 0 }
        }
    }

    static func placeStack(_ kids: [RNode], _ axis: Axis2, _ spacing: CGFloat, _ alignment: Int, _ r: CGRect,
                                   key: AlignmentKey? = nil) {
        let (total, sizes) = stackSize(kids, axis, spacing, Proposal(r.width, r.height), key: key)
        let crossExtent = max(total[axis.other], r.size[axis.other])
        var pos: CGFloat = axis == .horizontal ? r.minX : r.minY
        // a stack smaller than its room along its axis sits in the middle
        pos += max(0, (r.size[axis] - total[axis]) / 2)
        var placed = kids.indices.map { i in
            flexible(kids[i], axis.other) ? CGSize.along(axis, sizes[i][axis], crossExtent) : sizes[i]
        }
        let offsets = crossOffsets(kids, placed, axis, alignment, key, crossExtent)
        // a view that takes the room across, moved over to line up on a
        // guide, ends where the stack's room does, as Settings' rows do
        // (freemac 1.283)
        let room = r.size[axis.other]
        if let key, room > 0 {
            for i in kids.indices where flexible(kids[i], axis.other) && offsets[i] + placed[i][axis.other] > room + 0.5 {
                let narrower = CGSize.along(axis, placed[i][axis], max(0, room - offsets[i]))
                // only where its guide stays put: a label that grows with
                // its row (an HStack with a Spacer in it, as SwiftBar's
                // plugin details have) would move its guide and squeeze its
                // text, so its row runs on past the room, as on a Mac
                // (freemac 1.398)
                let before = explicitGuide(kids[i], key, placed[i])
                let after = explicitGuide(kids[i], key, narrower)
                if let before, let after, abs(before - after) > 0.5 { continue }
                placed[i] = narrower
            }
        }
        for (i, k) in kids.enumerated() {
            let s = placed[i]
            let crossStart = (axis == .horizontal ? r.minY : r.minX) + offsets[i]
            let rect = axis == .horizontal ? CGRect(x: pos, y: crossStart, width: s.width, height: s.height)
                                           : CGRect(x: crossStart, y: pos, width: s.width, height: s.height)
            place(k, rect)
            pos += s[axis] + spacing
        }
    }
}
