// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI and Foundation as macOS 12 to 14 declare them, as CodeEdit's
// settings and its git and shell readers use them (freemac 1.281): a Table
// of rows under its column titles, a Stepper showing its value through a
// format, StrokeShapeView, a Transition made into an AnyTransition, and
// FileHandle.bytes.lines reading a pipe.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

struct Shortcut: Identifiable {
    let id: Int
    let name: String
    let keys: String
}

struct Settings: View {
    let shortcuts = [Shortcut(id: 1, name: "Open Quickly", keys: "⇧⌘O"), Shortcut(id: 2, name: "Find", keys: "⌘F")]
    @State var selection: Set<Int> = []
    @State var size = 12.0
    var body: some View {
        VStack {
            Table(shortcuts, selection: $selection) {
                TableColumn("Command") { Text($0.name) }
                TableColumn("Keys") { Text($0.keys) }
            }
            Stepper("Font size", value: $size, in: 8...40, step: 1,
                    format: .number)
            StrokeShapeView(shape: Circle(), style: Color.blue, strokeStyle: StrokeStyle(lineWidth: 2),
                            isAntialiased: true, background: EmptyView())
                .frame(width: 20, height: 20)
                .transition(AnyTransition(OpacityTransition()))
        }
    }
}

func texts(_ v: NSView) -> [String] {
    var out: [String] = []
    for s in v.subviews {
        if let t = s as? NSTextField { out.append(t.stringValue) }
        out += texts(s)
    }
    return out
}

let host = NSHostingView(rootView: Settings())
host.frameSize = NSSize(width: 400, height: 300)
host.layoutSubtreeIfNeeded()
print("texts: \(texts(host))")

let pipe = Pipe()
pipe.fileHandleForWriting.write("one\r\ntwo\nthree".data(using: .utf8)!)
pipe.fileHandleForWriting.closeFile()
let read = DispatchSemaphore(value: 0)
nonisolated(unsafe) var lines: [String] = []
Task {
    for try await line in pipe.fileHandleForReading.bytes.lines { lines.append(line) }
    read.signal()
}
_ = read.wait(timeout: .now() + 5)
print("lines: \(lines)")
