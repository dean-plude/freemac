// SPDX-License-Identifier: GPL-3.0-or-later
//
// What CodeEdit asks of Swift's Mac overlays and AppKit (freemac 1.280):
// Task.sleep(for:), whose deadline is on the continuous clock; NSLock's
// withLock; DispatchData and a queue as a Combine scheduler (CodeEdit's own
// DispatchIO and process sources are the Mac's classes, which a program
// built here doesn't see); a text storage whose delegate sets
// attributes while it is told of an edit; and a view that nothing outside
// it holds keeping the width its constraints were given.
import AppKit
import Combine
import Dispatch
import Foundation

// Task.sleep(for:): the deadline is continuous-clock time, which a timer
// read as wall time would never reach
let slept = DispatchSemaphore(value: 0)
let before = ContinuousClock.now
Task {
    try await Task.sleep(for: .milliseconds(50))
    slept.signal()
}
let woke = slept.wait(timeout: .now() + 5) == .success
let elapsed = ContinuousClock.now - before
print("Task.sleep(for:) wakes: \(woke), after 50 ms or more: \(elapsed >= .milliseconds(50))")

let clockSlept = DispatchSemaphore(value: 0)
Task {
    try await ContinuousClock().sleep(until: .now + .milliseconds(20))
    clockSlept.signal()
}
print("ContinuousClock.sleep(until:) wakes: \(clockSlept.wait(timeout: .now() + 5) == .success)")

let lock = NSLock()
var counter = 0
let sum = lock.withLock { () -> Int in counter += 2; return counter + 1 }
print("NSLock.withLock: \(sum)")

// DispatchData
var data = DispatchData.empty
"hello ".utf8CString.dropLast().withUnsafeBytes { data.append($0) }
Array("world".utf8).withUnsafeBufferPointer { data.append(DispatchData(bytes: UnsafeRawBufferPointer($0))) }
print("DispatchData: \(data.count) bytes, \"\(String(decoding: data, as: UTF8.self))\", from 6: \"\(String(decoding: data.subdata(in: 6..<11), as: UTF8.self))\"")

// a dispatch queue as a Combine scheduler
let scheduled = DispatchSemaphore(value: 0)
var values: [Int] = []
let cancellable = [1, 2, 3].publisher
    .receive(on: DispatchQueue(label: "highlight"))
    .sink(receiveCompletion: { _ in scheduled.signal() }, receiveValue: { values.append($0) })
_ = scheduled.wait(timeout: .now() + 5)
print("received on a queue: \(values)")
cancellable.cancel()

// A text storage's delegate colours what was typed while it is told of the
// edit, as CodeEdit's highlighter does: those changes join the edit being
// processed, and the delegate is told once
final class Highlighter: NSObject, NSTextStorageDelegate {
    var told = 0
    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range: NSRange, changeInLength delta: Int) {
        told += 1
        guard told < 10 else { return }
        storage.addAttribute(.foregroundColor, value: NSColor.systemBlue, range: NSRange(location: 0, length: storage.length))
    }
}
let storage: NSTextStorage = NSTextStorage(string: "func")
let highlighter = Highlighter()
storage.delegate = highlighter
storage.replaceCharacters(in: NSRange(location: 4, length: 0), with: " greet")
let coloured = storage.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor
let typed: String = storage.string
print("text storage: \"\(typed)\", delegate told \(highlighter.told) time(s), coloured \(coloured == NSColor.systemBlue)")

// A view whose constraints tie it only to its own subviews keeps the width
// it was given, beside a sibling that wants a share of a wider parent at a
// low priority (CodeEdit's minimap beside its editor)
let parent = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
let editor = NSView(frame: NSRect(x: 0, y: 0, width: 750, height: 600))
let minimap = NSView()
minimap.translatesAutoresizingMaskIntoConstraints = false
parent.addSubview(editor)
editor.addSubview(minimap)
let share = minimap.widthAnchor.constraint(equalTo: editor.widthAnchor, multiplier: 0.17)
share.priority = .defaultLow
NSLayoutConstraint.activate([
    minimap.topAnchor.constraint(equalTo: editor.topAnchor),
    minimap.bottomAnchor.constraint(equalTo: editor.bottomAnchor),
    minimap.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
    share,
])
parent.layoutSubtreeIfNeeded()
print("editor keeps its width: \(Int(editor.frame.width)), minimap \(Int(minimap.frame.width)) at \(Int(minimap.frame.minX))")
