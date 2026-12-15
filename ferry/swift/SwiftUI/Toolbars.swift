// SPDX-License-Identifier: GPL-3.0-or-later
//
// Toolbars as Ferry shows them (freemac 1.309, UTM): the items a view's
// toolbar modifier lists, in a row of their own. In a sheet, as on a Mac,
// they go along the bottom, the confirming button last; in a window the
// confirming, cancelling and destructive ones go along the bottom and the
// rest along the top, the navigation items first and the others at the
// trailing end.

import Foundation

/// One item of a toolbar: where it goes and what it shows.
struct _ToolbarEntry {
    let placement: Int
    let view: AnyView
}

/// The toolbar contents Ferry lists items from directly.
protocol _ToolbarPrimitive {
    func _entries(_ into: inout [_ToolbarEntry])
}

func _toolbarEntries<T: ToolbarContent>(_ t: T, _ into: inout [_ToolbarEntry]) {
    if let p = t as? _ToolbarPrimitive { p._entries(&into); return }
    if T.Body.self == Never.self { return }
    _toolbarEntries(t.body, &into)
}

func _toolbarEntries(any v: Any, _ into: inout [_ToolbarEntry]) {
    if let t = v as? any ToolbarContent { _toolbarEntries(t, &into) }
}

extension ToolbarItem: _ToolbarPrimitive {
    func _entries(_ into: inout [_ToolbarEntry]) { into.append(_ToolbarEntry(placement: placement._raw, view: AnyView(content))) }
}

extension ToolbarItemGroup: _ToolbarPrimitive {
    func _entries(_ into: inout [_ToolbarEntry]) { into.append(_ToolbarEntry(placement: placement._raw, view: AnyView(content))) }
}

extension TupleToolbarContent: _ToolbarPrimitive {
    func _entries(_ into: inout [_ToolbarEntry]) {
        for child in Mirror(reflecting: value).children { _toolbarEntries(any: child.value, &into) }
    }
}

extension _ConditionalContent: _ToolbarPrimitive where TrueContent: ToolbarContent, FalseContent: ToolbarContent {
    func _entries(_ into: inout [_ToolbarEntry]) {
        switch storage {
        case .trueContent(let t): _toolbarEntries(t, &into)
        case .falseContent(let f): _toolbarEntries(f, &into)
        }
    }
}

extension Optional: _ToolbarPrimitive where Wrapped: ToolbarContent {
    func _entries(_ into: inout [_ToolbarEntry]) {
        if let self { _toolbarEntries(self, &into) }
    }
}

extension LimitedAvailabilityToolbarContent: _ToolbarPrimitive {
    func _entries(_ into: inout [_ToolbarEntry]) { _toolbarEntries(any: _content, &into) }
}

private struct _InSheetKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Whether the view is in a sheet, whose toolbar goes along its bottom.
    var _inSheet: Bool {
        get { self[_InSheetKey.self] }
        set { self[_InSheetKey.self] = newValue }
    }
}

/// A view with its toolbar's items in rows above and below it.
struct _ToolbarFrame<Content: View>: View {
    let content: Content
    let entries: [_ToolbarEntry]
    @Environment(\._inSheet) var inSheet

    static func isBottom(_ p: Int) -> Bool { p == 4 || p == 5 || p == 6 }

    var body: some View {
        let bottom = inSheet ? entries : entries.filter { Self.isBottom($0.placement) }
        let top = inSheet ? [] : entries.filter { !Self.isBottom($0.placement) }
        // in order along a row: navigation, principal, the rest, then
        // cancelling, destructive and confirming
        func rank(_ p: Int) -> Int {
            switch p {
            case 2: return 0
            case 1: return 1
            case 5: return 4
            case 6: return 5
            case 4: return 6
            default: return 3
            }
        }
        let topLead = top.filter { $0.placement == 2 }, topRest = top.filter { $0.placement != 2 }
        let bottomLead = bottom.filter { $0.placement == 2 }
        let bottomRest = bottom.filter { $0.placement != 2 }.enumerated()
            .sorted { (rank($0.element.placement), $0.offset) < (rank($1.element.placement), $1.offset) }.map(\.element)
        return VStack(spacing: 0) {
            if !top.isEmpty {
                HStack(spacing: 8) {
                    ForEach(0..<topLead.count, id: \.self) { topLead[$0].view }
                    Spacer()
                    ForEach(0..<topRest.count, id: \.self) { topRest[$0].view }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                // a toolbar is as tall as its items are, as a window's
                // toolbar is: an item with no height of its own, as the
                // spacer CodeEdit's settings put in theirs, would otherwise
                // take half the window from the content (freemac 1.412)
                .fixedSize(horizontal: false, vertical: true)
            }
            content
            if !bottom.isEmpty {
                HStack(spacing: 8) {
                    ForEach(0..<bottomLead.count, id: \.self) { bottomLead[$0].view }
                    Spacer()
                    ForEach(0..<bottomRest.count, id: \.self) { bottomRest[$0].view }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
