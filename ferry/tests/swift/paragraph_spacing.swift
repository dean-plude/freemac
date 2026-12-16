// SPDX-License-Identifier: GPL-3.0-or-later
//
// Room between paragraphs (freemac 1.438). A paragraph style's
// paragraphSpacing puts that much room after each paragraph that another
// follows, and paragraphSpacingBefore that much before each one after the
// first, so text of three paragraphs is taller by two gaps. Lines inside a
// paragraph keep their own spacing. A label with such text grows to hold
// it, and Core Text lays the lines out lower by it. Before, Ferry laid
// paragraphs out as close as lines.
import AppKit
import CoreText

setvbuf(stdout, nil, _IONBF, 0)

let font = NSFont.systemFont(ofSize: 13)
let text = "First paragraph.\nSecond paragraph.\nThird paragraph."
func height(_ s: NSAttributedString) -> CGFloat {
    s.boundingRect(with: NSSize(width: 400, height: 1000), options: .usesLineFragmentOrigin).height
}
func styled(_ f: (NSMutableParagraphStyle) -> Void) -> NSAttributedString {
    let p = NSMutableParagraphStyle(); f(p)
    return NSAttributedString(string: text, attributes: [.font: font, .paragraphStyle: p])!
}

let plain = NSAttributedString(string: text, attributes: [.font: font])!
let a = height(plain)
print("string: three lines:", a > 40)
print("string: paragraphSpacing 12 taller by two gaps:", height(styled { $0.paragraphSpacing = 12 }) - a)
print("string: paragraphSpacingBefore 5 taller by two gaps:", height(styled { $0.paragraphSpacingBefore = 5 }) - a)
print("string: both:", height(styled { $0.paragraphSpacing = 12; $0.paragraphSpacingBefore = 5 }) - a)
let one = NSAttributedString(string: "Only one paragraph that wraps onto more than one line of text here",
                             attributes: [.font: font, .paragraphStyle: { let p = NSMutableParagraphStyle(); p.paragraphSpacing = 12; return p }()])!
let onePlain = NSAttributedString(string: "Only one paragraph that wraps onto more than one line of text here", attributes: [.font: font])!
let w = NSSize(width: 120, height: 1000)
print("string: one wrapped paragraph unchanged:",
      one.boundingRect(with: w, options: .usesLineFragmentOrigin).height - onePlain.boundingRect(with: w, options: .usesLineFragmentOrigin).height)

// a label with such text
let label = NSTextField(wrappingLabelWithString: text)
label.font = font
label.preferredMaxLayoutWidth = 400
let before = label.intrinsicContentSize.height
label.attributedStringValue = styled { $0.paragraphSpacing = 12 }
print("label: taller by two gaps:", label.intrinsicContentSize.height - before)

// Core Text lays the later lines out lower
func origins(_ s: NSAttributedString) -> [CGFloat] {
    let fs = CTFramesetterCreateWithAttributedString(s as CFAttributedString)!.takeRetainedValue()
    let path = CGPathCreateWithRect(CGRect(x: 0, y: 0, width: 400, height: 300), nil)!.takeRetainedValue()
    let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), path, nil)!.takeRetainedValue()
    let n = CFArrayGetCount(CTFrameGetLines(frame)!.takeUnretainedValue())
    var pts = [CGPoint](repeating: .zero, count: n)
    CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &pts)
    return pts.map { $0.y }
}
let o0 = origins(plain), o1 = origins(styled { $0.paragraphSpacing = 12 })
print("core text: first line where it was:", o1[0] == o0[0], "second 12 lower:", o0[1] - o1[1], "third 24 lower:", o0[2] - o1[2])
