// SPDX-License-Identifier: GPL-3.0-or-later
//
// A SwiftUI app's main menu (freemac 1.406): the app menu, File, Edit,
// View, the app's own menus, Window and Help with their standard items, as
// SwiftUI lays out a Mac app's, and the app's CommandGroups in their
// places there: one instead of the app menu's Settings (CodeEdit's, which
// opens a window of its own with Cmd-comma), one after File's New Window,
// one instead of Help's, and SidebarCommands in View. Until 1.406 Ferry
// made the app menu and the app's own menus only, and dropped the groups.
// Commands in a Group or behind an if are kept, and a scene's window
// carries the scene's id as its identifier (freemac 1.412).
import AppKit
import SwiftUI

nonisolated(unsafe) var guide = true, notes = true

struct NotesCommands: Commands {
    @Environment(\.openWindow) var openWindow
    var body: some Commands {
        // in a group, and behind an if and an if with an else, as CodeEdit
        // puts most of its commands (freemac 1.412: Ferry dropped them)
        Group {
            CommandGroup(replacing: .appSettings) {
                Button("Preferences...") { openWindow(id: "prefs") }
                    .keyboardShortcut(",")
            }
            CommandGroup(after: .newItem) {
                Button("New Note") { print("new note") }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }
        if guide {
            CommandGroup(replacing: .help) {
                Button("Notes Guide") {}
            }
        }
        if notes {
            CommandMenu("Note") {
                Button("Pin") {}
            }
        } else {
            CommandMenu("Other") {}
        }
        SidebarCommands()
    }
}

func keys(_ i: NSMenuItem) -> String {
    let key = i.keyEquivalent
    guard !key.isEmpty else { return "" }
    let m = i.keyEquivalentModifierMask
    var marks = m.contains(.control) ? "\u{2303}" : ""
    if m.contains(.option) { marks += "\u{2325}" }
    if m.contains(.shift) { marks += "\u{21E7}" }
    if m.contains(.command) { marks += "\u{2318}" }
    return " " + marks + key
}

func press(_ key: String, _ modifiers: NSEvent.ModifierFlags) -> Bool {
    let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                             context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                             keyCode: 0)!
    return NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false
}

func check() {
    for top in NSApp.mainMenu?.items ?? [] {
        print("menu \(top.title)")
        for i in top.submenu?.items ?? [] {
            print(i.isSeparatorItem ? "  ---" : "  \(i.title)\(keys(i))")
        }
    }
    let bar = NSApp.mainMenu
    print("the Window menu is the windows menu:", NSApp.windowsMenu != nil && NSApp.windowsMenu === bar?.item(withTitle: "Window")?.submenu)
    print("the Help menu is the help menu:", NSApp.helpMenu != nil && NSApp.helpMenu === bar?.item(withTitle: "Help")?.submenu)
    print("Cmd-comma taken:", press(",", .command))
    print("preferences open:", NSApp.windows.contains { $0.title == "Preferences" && $0.isVisible })
    // found by its scene's id, as CodeEdit finds its settings (freemac 1.412)
    print("the window carries its scene's id:", NSApp.windows.contains { $0.identifier?.rawValue == "prefs" && $0.isVisible })
    print("Shift-Cmd-N taken:", press("n", [.command, .shift]))
    NSApp.terminate(nil)
}

@main
struct Notes: App {
    var body: some Scene {
        WindowGroup("Notes") {
            Text("A note")
                .frame(width: 200, height: 100)
                .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { check() } }
        }
        .commands { NotesCommands() }
        Window("Preferences", id: "prefs") {
            Text("Preferences").frame(width: 200, height: 100)
        }
    }
}
