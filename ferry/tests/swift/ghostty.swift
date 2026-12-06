// SPDX-License-Identifier: GPL-3.0-or-later
//
// What Ghostty, the terminal, asks of Ferry (freemac 1.368): gradients drawn
// out from a centre, as circles and as a sweep; Combine's scan, timeout,
// values and the full handleEvents; a scroll view's document cursor; a view
// that lays out its own subviews being laid out when its size changes and
// when it joins a window; no occlusion notice for a window already closed;
// and a font copied with a heavier weight asked for by its descriptor.
import AppKit
import Combine
import CoreText
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)
_ = NSApplication.shared

// ---- gradients from a centre

func pixels(_ view: some View) -> NSBitmapImageRep? {
    let r = ImageRenderer(content: view.frame(width: 100, height: 100))
    return r.cgImage.map { NSBitmapImageRep(cgImage: $0) }
}
func red(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Int {
    Int((rep.colorAt(x: x, y: y)?.redComponent ?? -1) * 255)
}
if let rep = pixels(RadialGradient(colors: [.red, .blue], center: .center, startRadius: 0, endRadius: 50)) {
    print("radial: red at the centre \(red(rep, 50, 50) > 200), not at a corner \(red(rep, 2, 2) < 60)")
} else {
    print("radial: nothing drawn")
}
if let rep = pixels(AngularGradient(colors: [.red, .blue], center: .center)) {
    // a whole turn from the right, clockwise in a flipped view: red first, blue last
    let start = red(rep, 95, 52), half = red(rep, 5, 50)
    print("angular: red where it starts \(start > 200), blended halfway \(half > 60 && half < 200)")
} else {
    print("angular: nothing drawn")
}

// ---- Combine

var seen: [Int] = []
var bag = Set<AnyCancellable>()
[1, 2, 3, 4].publisher.scan(0, +).sink { seen.append($0) }.store(in: &bag)
print("scan:", seen)

var events: [String] = []
[5, 6].publisher
    .handleEvents(receiveSubscription: { _ in events.append("subscribed") },
                  receiveOutput: { events.append("got \($0)") },
                  receiveCompletion: { _ in events.append("finished") },
                  receiveCancel: { events.append("cancelled") },
                  receiveRequest: { events.append("asked for \($0 == .unlimited ? "all" : "some")") })
    .sink { _ in }.store(in: &bag)
print("handleEvents:", events.joined(separator: ", "))

let quiet = PassthroughSubject<Int, Never>()
var timedOut = false
quiet.timeout(.milliseconds(50), scheduler: DispatchQueue.main)
    .sink(receiveCompletion: { _ in timedOut = true }, receiveValue: { _ in })
    .store(in: &bag)
let deadline = Date().addingTimeInterval(2)
while !timedOut && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
print("timeout ends a quiet publisher:", timedOut)

let done = DispatchSemaphore(value: 0)
var total = 0
Task.detached {
    for await v in [10, 20, 30].publisher.values { total += v }
    done.signal()
}
print("values as an async sequence:", done.wait(timeout: .now() + 5) == .success ? total : -1)

// ---- a scroll view's document cursor is its clip view's
let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
scroll.documentCursor = NSCursor.iBeam
print("document cursor kept:", scroll.documentCursor == NSCursor.iBeam && scroll.contentView.documentCursor == NSCursor.iBeam)

// ---- a view that lays itself out
final class Lays: NSView {
    var count = 0
    let inner = NSView()
    override init(frame: NSRect) { super.init(frame: frame); addSubview(inner) }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        count += 1
        inner.frame = bounds.insetBy(dx: 10, dy: 10)
    }
}
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
let lays = Lays(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
window.contentView?.addSubview(lays)
window.displayIfNeeded()
print("laid out on joining a window:", lays.count >= 1, lays.inner.frame.size == NSSize(width: 280, height: 180))
let before = lays.count
lays.frameSize = NSSize(width: 200, height: 100)
window.displayIfNeeded()
print("laid out again at its new size:", lays.count > before, lays.inner.frame.size == NSSize(width: 180, height: 80))

// ---- no occlusion notice after the window has closed
final class Watcher: NSObject, NSWindowDelegate {
    var closed = false, toldAfter = false
    func windowWillClose(_ n: Notification) { closed = true }
    func windowDidChangeOcclusionState(_ n: Notification) { if closed { toldAfter = true } }
}
let watcher = Watcher()
let shown = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
shown.isReleasedWhenClosed = false
shown.delegate = watcher
shown.orderFront(nil)
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
shown.close()
RunLoop.main.run(until: Date().addingTimeInterval(0.2))
print("closed window told of occlusion afterwards:", watcher.toldAfter)

// ---- a heavier copy of a font, by its descriptor's weight axis
// (Ferry's CoreText header hands back unmanaged references to Swift)
let regular = CTFontCreateWithName("monospace" as CFString, 13, nil)!.takeRetainedValue()
let wght = NSNumber(value: 0x7767_6874)
let plain = CTFontCopyFontDescriptor(regular)!.takeRetainedValue()
let heavier = CTFontDescriptorCreateCopyWithVariation(plain, wght, 700)!.takeRetainedValue()
let bold = CTFontCreateCopyWithAttributes(regular, 0, nil, heavier)!.takeRetainedValue()
func isBold(_ f: CTFont) -> Bool { CTFontGetSymbolicTraits(f).rawValue & kCTFontTraitBold.rawValue != 0 }
print("weight axis makes it bold:", isBold(bold), "regular stays regular:", !isBold(regular))
