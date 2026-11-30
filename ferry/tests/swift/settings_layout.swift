// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI laid out as a settings pane is (freemac 1.283), as Maccy's
// settings do it: a VStack lined up on a guide of the app's own, whose
// labels set it at their trailing edge, so the colons line up; rows whose
// label and content line up on the first line of text; and a long text
// that wraps to the width the row has left, unless .lineLimit(1) or
// .fixedSize() keeps it on its line; a frame narrower than the text in it
// is as tall as the text wraps to; and add and remove buttons in a
// ControlGroup, symbols for their labels, sharing the width they're given,
// joined as one control whose segments act as the buttons (freemac 1.287);
// and a GeometryProxy kept past its body reads the size as it is now, as
// Maccy's popup reads it after a pause to fit its window (freemac 1.284).
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

extension HorizontalAlignment {
    private enum LabelEdge: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.leading] }
    }
    static let label = HorizontalAlignment(LabelEdge.self)
}

struct Row<C: View>: View {
    let title: String
    let content: C
    init(_ title: String, @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).alignmentGuide(.label) { $0[.trailing] }
            content
            Spacer(minLength: 0)
        }
    }
}

nonisolated(unsafe) var added = 0, removed = 0
let long = "Select with this key pressed to copy the item, clear its formatting, and paste it."

struct Pane: View {
    var body: some View {
        VStack(alignment: .label) {
            Row("Open:") { Text("Shift-Cmd-C") }
            Row("Search:") { Text("Exact") }
            Row("Behavior:") {
                VStack(alignment: .leading) {
                    Text("Paste at once")
                    Text("Keep the window open")
                    Text(long).foregroundColor(.gray)
                }
            }
            Row("One line:") { Text(long).lineLimit(1) }
            Row("Fixed:") { Text("Kept whole").fixedSize() }
            HStack {
                ControlGroup {
                    Button("", systemImage: "plus") { added += 1 }
                    Button("", systemImage: "minus") { removed += 1 }
                }
                .frame(width: 50)
                Toggle("Except listed", isOn: .constant(false))
            }
        }
        .frame(width: 330)
        .padding(20)
    }
}

struct Narrow: View {
    var body: some View {
        VStack(alignment: .leading) {
            Text(long + " " + long)
            Toggle("Last", isOn: .constant(false))
        }
        .frame(minWidth: 150, maxWidth: 200)
    }
}

nonisolated(unsafe) var keptProxy: GeometryProxy?
struct Measured: View {
    var body: some View {
        GeometryReader { g in
            let _ = { if keptProxy == nil { keptProxy = g } }()
            Color.clear
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Pane())
host.frameSize = NSSize(width: 370, height: 400)
host.layoutSubtreeIfNeeded()
var frames: [String: NSRect] = [:]
for t in all(host).compactMap({ $0 as? NSTextField }) {
    frames[t.stringValue] = t.convert(t.bounds, to: host)
}
func f(_ s: String) -> NSRect { frames[s] ?? .zero }

let labels = ["Open:", "Search:", "Behavior:", "One line:", "Fixed:"]
print("labels end together:", Set(labels.map { f($0).maxX }).count == 1)
print("content starts together:", Set(["Shift-Cmd-C", "Exact", "Paste at once"].map { f($0).minX }).count == 1)
print("label on the first line:", f("Behavior:").minY == f("Paste at once").minY)
let wrapped = all(host).compactMap { $0 as? NSTextField }.filter { $0.stringValue == long }
    .map { $0.convert($0.bounds, to: host) }.sorted { $0.minY < $1.minY }
print("long text wraps:", wrapped.count == 2 && wrapped[0].height > f("Exact").height * 1.5)
print("and stays in the pane:", wrapped.count == 2 && wrapped[0].maxX <= 350.5)
print("lineLimit(1) keeps one line:", wrapped.count == 2 && wrapped[1].height == f("Exact").height)
print("fixedSize keeps its width:", f("Kept whole").width >= f("Exact").width)
let buttons = all(host).compactMap { $0 as? NSButton }
let group = all(host).compactMap { $0 as? NSSegmentedControl }.first
print("symbol buttons, joined:", group.map { g in (0..<g.segmentCount).map { g.label(forSegment: $0) ?? "" } } == ["+", "\u{2212}"])
if let group {
    let a = group.convert(group.bounds, to: host)
    print("they share the group's width:", a.width == 50)
    print("and stay clear of the toggle:", buttons.first { $0.title == "Except listed" }.map { a.maxX <= $0.convert($0.bounds, to: host).minX - 6 } == true)
    group.selectedSegment = 1
    group.sendAction(group.action, to: group.target)
    print("a segment acts as its button:", added == 0 && removed == 1)
}
let narrow = NSHostingView(rootView: Narrow())
let fit = narrow.fittingSize
narrow.frameSize = fit
narrow.layoutSubtreeIfNeeded()
let last = all(narrow).compactMap { $0 as? NSButton }.first { $0.title == "Last" }
print("a narrow frame is as tall as its text wraps to:", fit.width == 200 && last.map { $0.frame.minY >= 0 && $0.convert($0.bounds, to: narrow).maxY <= fit.height + 0.5 } == true)
let measured = NSHostingView(rootView: Measured())
measured.frameSize = NSSize(width: 100, height: 50)
measured.layoutSubtreeIfNeeded()
measured.frameSize = NSSize(width: 100, height: 80)
measured.layoutSubtreeIfNeeded()
print("a kept proxy reads the size now:", keptProxy?.size.height == 80)
