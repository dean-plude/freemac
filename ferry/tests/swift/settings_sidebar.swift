// SPDX-License-Identifier: GPL-3.0-or-later
//
// A settings window laid out as CodeEdit's is (freemac 1.412): a sidebar
// whose rows are links to values, which a click makes the list's
// selection, choosing the page; a toolbar item with no height of its own,
// which until 1.412 took half the window from the pages; and a grouped
// form, which scrolls in the room it has rather than asking for all of it.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

enum Page: String, CaseIterable, Hashable { case general = "General", themes = "Themes", terminal = "Terminal" }

final class Model: ObservableObject {
    @Published var page: Page? = .general
}

struct Pages: View {
    @ObservedObject var m: Model
    var body: some View {
        NavigationSplitView {
            List(selection: $m.page) {
                ForEach(Page.allCases, id: \.rawValue) { p in
                    NavigationLink(value: p) { Text(p.rawValue) }
                }
            }
        } detail: {
            Form {
                Text("Page: " + (m.page?.rawValue ?? "none"))
                ForEach(0..<40, id: \.self) { Text("Row \($0)") }
            }
            .formStyle(.grouped)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { Rectangle().frame(width: 10).opacity(0) }
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let model = Model()
let host = NSHostingView(rootView: Pages(m: model))
host.frameSize = NSSize(width: 700, height: 400)
func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded() }
settle()

func field(_ text: String) -> NSTextField? {
    all(host).compactMap { $0 as? NSTextField }.first { $0.stringValue == text }
}
func top(_ v: NSView?) -> CGFloat? {
    guard let v else { return nil }
    let r = v.convert(v.bounds, to: host)
    return host.isFlipped ? r.minY : host.bounds.height - r.maxY
}
let pageTop = top(field("Page: General")) ?? .infinity
print("the page starts near the top:", pageTop < 60)
print("the sidebar starts near the top:", (top(field("General")) ?? .infinity) < 60)
let rows = all(host).compactMap { $0 as? NSButton }.filter { Page.allCases.map(\.rawValue).contains($0.title) }
print("rows to click:", rows.map { $0.title })
rows.first { $0.title == "Themes" }?.performClick(nil)
settle()
print("a click chooses:", model.page?.rawValue ?? "none", field("Page: Themes") != nil)
exit(0)
