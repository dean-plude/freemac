// SPDX-License-Identifier: GPL-3.0-or-later
//
// What Clipy, the clipboard manager, asks of Ferry (freemac 1.367): a
// property list in XML written as UTF-16, as its .strings files are; a date
// formatted with its weekday; a TextField showing a number through a
// formatter; a Grid whose long description wraps to the width it is given;
// a ScrollView made as tall as its content by .fixedSize; a Picker whose
// choices are pictures alone; and the symbols its settings toolbar uses.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

// a property list in UTF-16, with a byte-order mark and without one
let xml = """
<?xml version="1.0" encoding="UTF-16"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Clear History</key><string>Clear History</string></dict></plist>
"""
func readPlist(_ data: Data) -> String {
    var format = PropertyListSerialization.PropertyListFormat.binary
    let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format)
    let text = (value as? [String: String])?["Clear History"] ?? "nothing"
    return "\(text), xml \(format == .xml)"
}
print("UTF-16 little-endian with a mark:", readPlist(Data([0xFF, 0xFE]) + xml.data(using: .utf16LittleEndian)!))
print("UTF-16 big-endian with a mark:", readPlist(Data([0xFE, 0xFF]) + xml.data(using: .utf16BigEndian)!))
print("UTF-16 with no mark:", readPlist(xml.data(using: .utf16LittleEndian)!))

// the weekday, as Clipy's Updates pane shows the last check
var parts = DateComponents()
parts.year = 2026; parts.month = 12; parts.day = 7; parts.hour = 12
let monday = Calendar.current.date(from: parts)!
let shown = monday.formatted(.dateTime.year().month().day().weekday().hour().minute())
print("weekday shown:", shown.contains("Mon"), shown.contains("2026"))
print("wide weekday:", monday.formatted(.dateTime.weekday(.wide)))

let long = "Clears all history at the selected interval while the app is running. Snippets are not deleted."

struct Pane: View {
    @State var limit = 30
    @State var icon = 1
    var body: some View {
        VStack(alignment: .leading) {
            TextField("Limit", value: $limit, formatter: NumberFormatter())
            Grid(alignment: .leading) {
                GridRow {
                    Text("Deletion:")
                    Text(long)
                }
            }
            Picker("Icon", selection: $icon) {
                Image(systemName: "doc.on.clipboard").tag(0)
                Image(systemName: "scissors").tag(1)
            }
        }
        .frame(width: 300)
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Pane())
host.frameSize = NSSize(width: 300, height: 300)
host.layoutSubtreeIfNeeded()
let fields = all(host).compactMap { $0 as? NSTextField }
print("formatted value shown:", fields.contains { $0.stringValue == "30" })
let label = fields.first { $0.stringValue == "Deletion:" }.map { $0.convert($0.bounds, to: host) }
let text = fields.first { $0.stringValue == long }.map { $0.convert($0.bounds, to: host) }
if let label, let text {
    print("description wraps:", text.height > label.height * 1.5)
    print("and stays in the grid:", text.maxX <= 300.5)
} else {
    print("description missing")
}
if let pop = all(host).compactMap({ $0 as? NSPopUpButton }).first {
    print("picture choices:", pop.numberOfItems, pop.itemArray.allSatisfy { $0.image != nil && $0.title.isEmpty })
} else {
    print("no pop-up")
}

// a ScrollView kept as tall as its rows by .fixedSize
struct Tall: View {
    var body: some View {
        ScrollView {
            VStack {
                ForEach(0..<30) { Text("Row \($0)") }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
print("fixedSize scroll view is as tall as its rows:", NSHostingView(rootView: Tall()).fittingSize.height > 400)

// the settings toolbar's symbols: drawn, rather than a dashed stand-in
func ink(_ name: String) -> String {
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return "none" }
    let canvas = NSImage(size: NSSize(width: 30, height: 30))
    canvas.lockFocus()
    img.draw(in: NSRect(x: 0, y: 0, width: 30, height: 30))
    canvas.unlockFocus()
    guard let tiff = canvas.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return "no bitmap" }
    func alpha(_ x: Int, _ y: Int) -> Int { Int((rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) * 255) }
    var drawn = 0
    for y in 0..<30 { for x in 0..<30 where alpha(x, y) > 128 { drawn += 1 } }
    let corner = alpha(1, 1) > 25 || alpha(3, 3) > 25 || alpha(1, 28) > 25 || alpha(3, 26) > 25
    return "\(drawn > 20 ? "drawn" : "empty"), corner \(corner ? "inked" : "clear")"
}
for name in ["filemenu.and.selection", "testtube.2", "cup.and.saucer"] {
    print("symbol \(name):", ink(name))
}
