// SPDX-License-Identifier: GPL-3.0-or-later
//
// ScrollViewReader's proxy moves a scroll view to a view by its identity
// (freemac 1.414): a ForEach element's id or one given with .id. With an
// anchor the view lines up with that point of the scroll view; without
// one, the scroll view moves only as far as it must for it to show. Chat
// and log windows use it to show their newest line, and lists to show
// what was chosen.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Line: Identifiable { let id: Int }

final class Box { var proxy: ScrollViewProxy? }
let box = Box()

struct Log: View {
    let lines = (0..<50).map(Line.init)
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(lines) { l in
                        Text("Line \(l.id)").frame(width: 200, height: 20)
                    }
                    Text("The end").frame(height: 20).id("end")
                }
            }
            .frame(width: 200, height: 100)
            .onAppear { box.proxy = proxy }
        }
    }
}

func all(_ v: NSView) -> [NSView] { v.subviews + v.subviews.flatMap(all) }
let host = NSHostingView(rootView: Log())
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [],
                      backing: .buffered, defer: false)
window.contentView = host
host.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded() }
settle()

func top(_ s: String) -> CGFloat {
    guard let v = all(host).first(where: { ($0 as? NSTextField)?.stringValue == s }) else { return .nan }
    return v.convert(v.bounds, to: host).minY
}
print("a proxy was handed over:", box.proxy != nil)
print("Line 0 at the top:", top("Line 0"))
box.proxy?.scrollTo(49)
settle()
print("to Line 49, no anchor: it shows at the bottom:", top("Line 49"))
box.proxy?.scrollTo(10, anchor: .top)
settle()
print("to Line 10 at the top:", top("Line 10"))
box.proxy?.scrollTo(30, anchor: .center)
settle()
print("to Line 30 in the middle:", top("Line 30"))
box.proxy?.scrollTo(31)
settle()
print("to Line 31, already showing: nothing moves:", top("Line 30"))
box.proxy?.scrollTo("end", anchor: .bottom)
settle()
print("to the end by its .id:", top("The end"))
box.proxy?.scrollTo(0, anchor: .top)
settle()
print("back to the top:", top("Line 0"))
box.proxy?.scrollTo(999)
settle()
print("an id that isn't there moves nothing:", top("Line 0"))
exit(0)
