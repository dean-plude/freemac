// SPDX-License-Identifier: GPL-3.0-or-later
//
// Typefaces by name (freemac 1.419). Font.custom(_:size:) draws in the
// face it names: one the system has, a face it stands in for (Georgia is
// drawn in a serif), or one the app brings in its bundle. A name nothing
// matches falls back to the system font, as on a Mac. bold() and
// italic() still apply to a named face, and Font(CTFont) keeps the face
// as well as the size. The serif design draws in the system's serif.
import AppKit
import CoreText
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

// Ferry's Core Text headers hand back an unmanaged font
let mono = CTFontCreateWithName("DejaVu Sans Mono" as CFString, 13, nil)!.takeRetainedValue()

struct Pane: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
          VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "Serif").font(.custom("DejaVu Serif", size: 18))
            Text(verbatim: "Georgia").font(.custom("Georgia", size: 16))
            Text(verbatim: "Bold serif").font(.custom("DejaVu Serif", size: 14)).bold()
            Text(verbatim: "Courier").font(.custom("Courier", size: 12)).italic()
            Text(verbatim: "Missing").font(.custom("No Such Face", size: 15))
          }
          VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "Relative").font(.custom("Caladea", size: 17, relativeTo: .body))
            Text(verbatim: "Fixed").font(.custom("Carlito", fixedSize: 11))
            Text(verbatim: "From Core Text").font(Font(mono))
            Text(verbatim: "Serif design").font(.system(size: 14, design: .serif))
            Text(verbatim: "Serif title").font(.title).fontDesign(.serif)
            Text(verbatim: "Plain")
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

let system = NSFont.systemFont(ofSize: 13).familyName ?? "?"
for f in all(host).compactMap({ $0 as? NSTextField }) {
    guard let font = f.font else { print("\(f.stringValue): no font"); continue }
    let t = NSFontManager.shared.traits(of: font)
    var s = "\(f.stringValue): \(Int(font.pointSize))"
    let family = font.familyName ?? "?"
    s += family == system ? " system" : " \(family)"
    if t.contains(.boldFontMask) { s += " bold" }
    if t.contains(.italicFontMask) { s += " italic" }
    if font.isFixedPitch { s += " fixed" }
    print(s)
}
