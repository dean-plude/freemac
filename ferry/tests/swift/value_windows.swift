// SPDX-License-Identifier: GPL-3.0-or-later
//
// Windows opened for a value (freemac 1.435). A WindowGroup(for:) opens a
// window for each value the app passes to openWindow(value:), its content
// given a binding to the value; the same value again brings its window to
// the front rather than opening a second, and dismissWindow(value:) closes
// it. A window can change its own value through the binding. Before, apps
// that open notes or documents in windows of their own couldn't start.

import SwiftUI

struct Note: Identifiable, Codable, Hashable {
    let id: Int
    var title: String
}

let notes = [Note(id: 1, title: "Groceries"), Note(id: 2, title: "Trip plans")]

struct ListView: View {
    @Environment(\.openWindow) var openWindow
    @Environment(\.dismissWindow) var dismissWindow
    var body: some View {
        VStack(alignment: .leading) {
            ForEach(notes) { note in
                Button("Open \(note.title)") { openWindow(value: note.id) }
            }
            Button("Close Groceries") { dismissWindow(value: 1) }
        }
        .padding()
        .frame(width: 220)
    }
}

struct NoteView: View {
    @Binding var id: Int?
    var body: some View {
        VStack {
            if let id, let note = notes.first(where: { $0.id == id }) {
                Text("note \(note.id): \(note.title)")
                Button("Next") { self.id = id == 1 ? 2 : 1 }
            } else {
                Text("no note")
            }
        }
        .padding()
        .frame(width: 200)
    }
}

@main
struct NotesApp: App {
    var body: some Scene {
        WindowGroup("Notes") { ListView() }
        WindowGroup("Note", for: Int.self) { $id in NoteView(id: $id) }
    }
}
