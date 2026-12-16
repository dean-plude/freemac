// SPDX-License-Identifier: GPL-3.0-or-later
//
// List rows deleted with the Delete key (freemac 1.435). A ForEach in a List
// with a selection can take .onDelete; with a row chosen, the Delete key
// calls it with that row's place, as on a Mac. With no row chosen the key
// does nothing. Before, .onDelete was kept and never called.

import SwiftUI

struct Shopping: View {
    @State var items = ["Milk", "Bread", "Eggs", "Apples"]
    @State var chosen: String?
    var body: some View {
        VStack(alignment: .leading) {
            List(selection: $chosen) {
                ForEach(items, id: \.self) { item in
                    Text(item)
                }
                .onDelete { items.remove(atOffsets: $0) }
            }
            .frame(height: 140)
            Text("items: \(items.joined(separator: ", "))")
            Text("chosen: \(chosen ?? "none")")
        }
        .padding()
        .frame(width: 260)
    }
}

@main
struct ListDeleteApp: App {
    var body: some Scene {
        WindowGroup("Shopping") { Shopping() }
    }
}
