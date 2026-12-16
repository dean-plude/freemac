// SPDX-License-Identifier: GPL-3.0-or-later
//
// Room between lines (freemac 1.436). SwiftUI's .lineSpacing puts that
// much room between a wrapped text's lines, so the text is taller by it
// once for each line after the first; a label's own paragraph style does
// the same in AppKit, and so does an attributed string measured or drawn
// with one (its lineSpacing, or a lineHeightMultiple). Before, Ferry's
// texts kept the font's own spacing whatever the app asked.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

let words = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen"
final class Model: ObservableObject { @Published var room: CGFloat = 8 }
let model = Model()

struct Panel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(words).frame(width: 120, alignment: .leading)
            Text(words).lineSpacing(m.room).frame(width: 120, alignment: .leading)
            VStack { Text(words).frame(width: 120, alignment: .leading) }.lineSpacing(4)
        }
    }
}

let host = NSHostingView(rootView: Panel(m: model))
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 600), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.layoutSubtreeIfNeeded()
func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
func heights() -> [CGFloat] {
    all(host).compactMap { $0 as? NSTextField }.map { $0.frame.height }
}
func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded() }

var h = heights()
print("swiftui: plain wraps onto several lines:", h[0] > 40)
print("swiftui: lineSpacing(8) taller by 8 a gap:", h[1] - h[0])
print("swiftui: lineSpacing(4) from its stack:", h[2] - h[0])
model.room = 0
settle(); h = heights()
print("swiftui: back to none:", h[1] - h[0])

// AppKit: a label given a paragraph style with room between its lines
let font = NSFont.systemFont(ofSize: 13)
let style = NSMutableParagraphStyle()
style.lineSpacing = 10
let label = NSTextField(wrappingLabelWithString: words)
label.font = font
label.preferredMaxLayoutWidth = 116
let plainHeight = label.intrinsicContentSize.height
label.attributedStringValue = NSAttributedString(string: words, attributes: [.font: font, .paragraphStyle: style])!
print("appkit: label taller by 10 a gap:", label.intrinsicContentSize.height - plainHeight)

// and an attributed string measured with one
let plain = NSAttributedString(string: words, attributes: [.font: font])!
let spaced = NSAttributedString(string: words, attributes: [.font: font, .paragraphStyle: style])!
let a = plain.boundingRect(with: NSSize(width: 120, height: 1000), options: .usesLineFragmentOrigin).height
let b = spaced.boundingRect(with: NSSize(width: 120, height: 1000), options: .usesLineFragmentOrigin).height
print("string: taller by 10 a gap:", b - a)
let double = NSMutableParagraphStyle()
double.lineHeightMultiple = 2
let c = NSAttributedString(string: words, attributes: [.font: font, .paragraphStyle: double])!
    .boundingRect(with: NSSize(width: 120, height: 1000), options: .usesLineFragmentOrigin).height
print("string: a line height multiple of 2 is about twice as tall:", c > a * 1.6 && c < a * 2.4)
