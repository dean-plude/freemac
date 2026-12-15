// SPDX-License-Identifier: GPL-3.0-or-later
//
// Tints (freemac 1.419). A prominent button is filled with the accent
// colour, or with what tint() or accentColor() set around it, and its
// words are white over a dark fill. A bordered button keeps its usual
// look.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Pane: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button("Save") {}.buttonStyle(.borderedProminent)
            Button("Delete") {}.buttonStyle(.borderedProminent).tint(.red)
            Button("Go") {}.buttonStyle(.borderedProminent).accentColor(.green)
            HStack { Button("Inner") {}.buttonStyle(.borderedProminent) }.tint(.orange)
            Button("Plain") {}.tint(.red)
        }
        .padding(12)
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Pane())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
window.setContentSize(host.fittingSize)
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

func name(_ c: NSColor?) -> String {
    guard let c else { return "none" }
    if c == NSColor.controlAccentColor { return "accent" }
    for (n, k) in [("red", NSColor.systemRed), ("green", NSColor.systemGreen), ("orange", NSColor.systemOrange),
                   ("purple", NSColor.systemPurple)] where c == k { return n }
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    c.getRed(&r, green: &g, blue: &b, alpha: &a)
    return String(format: "%.2f %.2f %.2f", r, g, b)
}
for v in all(host) {
    if let b = v as? NSButton { print("button \(b.title): \(name(b.bezelColor))") }
}
