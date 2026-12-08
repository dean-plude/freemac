// SPDX-License-Identifier: GPL-3.0-or-later
//
// What CodeEdit's window asks of SwiftUI (freemac 1.399): a bar set on top
// of its content with safeAreaInset, which takes its own height and leaves
// the content the rest, unless the content ignores the safe area there and
// runs on under the bar, as CodeEdit's editor does under its tab bar; a
// leading inset beside its content; rows made by ForEach keeping their
// state by their ids when a row before them goes away; a view given a new
// .id starting afresh, as CodeEdit's editor does for each file; and
// onReceive following the publisher it is handed now, as its status bar
// follows the cursor of the tab shown.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

nonisolated(unsafe) var sizes: [String: CGRect] = [:]
struct Probe: View {
    let name: String
    var body: some View {
        GeometryReader { g in
            let _ = { sizes[name] = g.frame(in: .global) }()
            Color.clear
        }
    }
}

struct Window: View {
    var body: some View {
        VStack(spacing: 0) {
            Probe(name: "under")
                .safeAreaInset(edge: .top, spacing: 0) {
                    Text("Tabs").frame(maxWidth: .infinity).frame(height: 30)
                }
            Probe(name: "editor")
                .ignoresSafeArea(.container, edges: .top)
                .safeAreaInset(edge: .top, spacing: 0) {
                    Text("Jump bar").frame(maxWidth: .infinity).frame(height: 30)
                }
            Probe(name: "beside")
                .safeAreaInset(edge: .leading, spacing: 10) {
                    Text("Gutter").frame(width: 40)
                }
        }
    }
}

let host = NSHostingView(rootView: Window())
host.frameSize = NSSize(width: 200, height: 300)
host.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
func r(_ n: String) -> String {
    let f = sizes[n] ?? .zero
    return "\(Int(f.width))x\(Int(f.height))"
}
print("content under a top bar:", r("under"))
print("content ignoring the top runs under its bar:", r("editor"))
print("content beside a leading inset:", r("beside"))

// ForEach rows keep their state by id
struct Counted: View {
    let name: String
    @State var count = 0
    var body: some View {
        Button("\(name) \(count)") { count += 1 }
    }
}
final class Model: ObservableObject {
    @Published var names = ["a", "b", "c"]
}
let model = Model()
struct Rows: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack { ForEach(m.names, id: \.self) { Counted(name: $0) } }
    }
}
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func titles(_ v: NSView) -> String {
    all(v).compactMap { ($0 as? NSButton)?.title }.sorted().joined(separator: ", ")
}
let rows = NSHostingView(rootView: Rows(m: model))
rows.frameSize = NSSize(width: 120, height: 150)
rows.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
print("rows at first:", titles(rows))
for _ in 0..<2 {
    all(rows).compactMap { $0 as? NSButton }.first { $0.title.hasPrefix("c") }?.performClick(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    rows.layoutSubtreeIfNeeded()
}
print("rows:", titles(rows))
model.names.removeFirst()
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
rows.layoutSubtreeIfNeeded()
print("rows after the first goes:", titles(rows))

// a new .id is a new view, with state of its own
final class Shown: ObservableObject {
    @Published var file = "one"
    @Published var source: Model2 = Model2("one")
}
final class Model2: ObservableObject {
    @Published var cursor: String
    init(_ c: String) { cursor = c }
}
let shown = Shown()
struct Editor: View {
    let file: String
    @State var edits = 0
    var body: some View { Button("\(file) \(edits)") { edits += 1 } }
}
struct Status: View {
    let source: Model2
    @State var seen = "-"
    var body: some View {
        Text("at \(seen)").onReceive(source.$cursor) { seen = $0 }
    }
}
struct Area: View {
    @ObservedObject var s: Shown
    var body: some View {
        VStack {
            Editor(file: s.file).id(s.file)
            Status(source: s.source)
        }
    }
}
let area = NSHostingView(rootView: Area(s: shown))
area.frameSize = NSSize(width: 160, height: 120)
area.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
all(area).compactMap { $0 as? NSButton }.first?.performClick(nil)
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
area.layoutSubtreeIfNeeded()
func texts(_ v: NSView) -> String {
    (all(v).compactMap { ($0 as? NSButton)?.title } + all(v).compactMap { ($0 as? NSTextField)?.stringValue }).joined(separator: ", ")
}
print("first file, edited:", texts(area))
let second = Model2("two")
shown.file = "two"
shown.source = second
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
area.layoutSubtreeIfNeeded()
print("second file:", texts(area))
second.cursor = "two, line 5"
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
area.layoutSubtreeIfNeeded()
print("its cursor followed:", texts(area))
