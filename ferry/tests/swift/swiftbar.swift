// SPDX-License-Identifier: GPL-3.0-or-later
//
// What SwiftBar, the menu bar app that runs your scripts, asks of Ferry
// (freemac 1.398): a timer publisher made directly with its tolerance and
// options, as SwiftBar makes each plugin's refresh timer; symbols named
// without a dot, such as curlybraces and flowchart, which SwiftBar's menu
// force-unwraps; and relative dates for "Updated 5 seconds ago"; and its
// Shortcut Plugins pane: a table whose columns are titled with strings and
// sort by a key path, a confirmation dialog titled with a string, and
// colorMultiply.
import AppKit
import Combine
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

let publisher = Timer.TimerPublisher(interval: 0.05, tolerance: 0.01, runLoop: .main, mode: .common, options: nil)
print("timer publisher:", publisher.interval, publisher.tolerance ?? -1, publisher.mode == .common)
var ticks = 0
let sub = publisher.autoconnect().sink { _ in ticks += 1 }
let end = Date().addingTimeInterval(5)
while ticks < 3 && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
print("ticks reached 3:", ticks >= 3)
sub.cancel()

for name in ["curlybraces", "flowchart", "terminal", "play", "pause", "gearshape"] {
    print(name, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
}

let f = RelativeDateTimeFormatter()
f.unitsStyle = .full
let now = Date()
print("Updated " + f.localizedString(for: now.addingTimeInterval(-5), relativeTo: now).capitalized)
f.dateTimeStyle = .named
print(f.localizedString(for: now.addingTimeInterval(-86400), relativeTo: now))

struct Shortcut: Identifiable { let id: Int; let name: String; let every: String }
struct ShortcutsPane: View {
    @State var rows = [Shortcut(id: 1, name: "Weather", every: "5m"), Shortcut(id: 2, name: "Battery", every: "1m")]
    @State var sorting = [KeyPathComparator(\Shortcut.name)]
    @State var asking = false
    let deleteTitle: String = "Delete"
    var body: some View {
        VStack {
            Table(rows, sortOrder: $sorting) {
                TableColumn(String("Name"), value: \.name) { Text($0.name) }
                TableColumn(String("Refresh")) { Text($0.every) }
            }
            Button(deleteTitle, role: .destructive) { asking = true }
                .confirmationDialog(deleteTitle + " the shortcut?", isPresented: $asking) {
                    Button(deleteTitle, role: .destructive) {}
                }
            Circle().colorMultiply(.green).frame(width: 10, height: 10)
        }.frame(width: 400, height: 200)
    }
}
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: ShortcutsPane())
host.frameSize = NSSize(width: 400, height: 200)
host.layoutSubtreeIfNeeded()
let texts = all(host).compactMap { $0 as? NSTextField }.map { $0.stringValue }
print("shortcut table:", texts.filter { ["Name \u{25B4}", "Name", "Refresh", "Weather", "Battery", "5m"].contains($0) })
print("delete button:", all(host).compactMap { $0 as? NSButton }.contains { $0.title == "Delete" })
