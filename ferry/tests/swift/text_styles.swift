// SPDX-License-Identifier: GPL-3.0-or-later
//
// Styled text (freemac 1.418). A text's own words may use Markdown's
// inline marks, as on a Mac: **bold**, *italic*, `code`, ~~struck~~ and
// [links](...), while the values put into it are taken as they are and an
// underscore inside a word stays a letter. Two texts joined with + each
// keep their own look; italic(), underline(), strikethrough(), kerning()
// and baselineOffset() change how text is drawn, on a text or on the
// views around it; bold() keeps the font the environment gives.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Pane: View {
    let name = "**not bold**"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
          VStack(alignment: .leading, spacing: 6) {
            Text("Press **Return** to *start*")
            Text("Run `make` or ~~skip~~ it, see [the notes](https://example.com)")
            Text("Hello \(name), file_name_here")
            Text("Plain ") + Text("bold").bold() + Text(" and red").foregroundColor(.red)
          }
          VStack(alignment: .leading, spacing: 6) {
            Text("Underlined").underline()
            Text("Done item").strikethrough(color: .gray)
            Text("Slanted").italic()
            Text("Spaced").kerning(2)
            Text("Raised").baselineOffset(4)
            VStack { Text("From around") }.italic().underline()
            Text("Big and bold").bold().font(.title)
            Text(verbatim: "**verbatim**")
          }
        }
        .padding(12)
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Pane())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
window.setContentSize(host.fittingSize)
host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()

let fields = all(host).compactMap { $0 as? NSTextField }
func describe(_ f: NSFont?) -> String {
    guard let f else { return "-" }
    let t = NSFontManager.shared.traits(of: f)
    var s = "\(Int(f.pointSize))"
    if t.contains(.boldFontMask) { s += " bold" }
    if t.contains(.italicFontMask) { s += " italic" }
    if f.isFixedPitch { s += " fixed" }
    return s
}
func show(_ f: NSTextField) {
    print("\"\(f.stringValue)\" font \(describe(f.font))")
    guard let a = f.objectValue as? NSAttributedString else { return }
    var at = 0
    while at < a.length {
        var r = NSRange(location: 0, length: 0)
        let attrs: [NSAttributedString.Key: Any] = a.attributes(at: at, effectiveRange: &r) ?? [:]
        at = r.location + max(r.length, 1)
        var parts: [String] = []
        if let font = attrs[.font] as? NSFont { parts.append("font " + describe(font)) }
        if attrs[.foregroundColor] != nil { parts.append("colour") }
        if attrs[.underlineStyle] != nil { parts.append("underline") }
        if attrs[.strikethroughStyle] != nil { parts.append("strikethrough") }
        if let k = attrs[.kern] as? NSNumber { parts.append("kern \(k.intValue)") }
        if let b = attrs[NSAttributedString.Key("NSBaselineOffset")] as? NSNumber { parts.append("raised \(b.intValue)") }
        let piece = (a.string as NSString).substring(with: r) ?? ""
        print("  \"\(piece)\": " + (parts.isEmpty ? "plain" : parts.joined(separator: ", ")))
    }
}
for f in fields.sorted(by: { $0.convert($0.bounds, to: host).minY < $1.convert($1.bounds, to: host).minY }) { show(f) }
let wide = fields.first { $0.stringValue == "Spaced" }?.intrinsicContentSize.width ?? 0
let plainWidth = NSTextField(labelWithString: "Spaced").intrinsicContentSize.width
print("kerning widens it:", wide > plainWidth + 8)
exit(0)
