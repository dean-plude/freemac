// SPDX-License-Identifier: GPL-3.0-or-later
//
// Foundation names an app uninstaller written in SwiftUI calls (Pearcleaner,
// freemac 1.304): an attributed string made from a localized resource or
// from an NSAttributedString, walking an NSEnumerator with for-in, and an
// undo action named by a localized resource. Written from Apple's public
// Foundation documentation; nothing here is Apple's.

extension AttributedString {
    /// The resource's text in the user's language, with no attributes.
    public init(localized resource: LocalizedStringResource) {
        self.init(String(localized: resource))
    }

    /// An NSAttributedString's characters; Ferry keeps its own attributes
    /// apart, so its fonts and colours are not carried over.
    public init(_ nsStr: NSAttributedString) {
        self.init(nsStr.string)
    }
}

extension NSEnumerator: Sequence {
    public func makeIterator() -> NSFastEnumerationIterator { NSFastEnumerationIterator(self) }
}

extension NSUndoManager {
    /// Names the undo action from a resource, as setActionName does from a string.
    public func _setActionNameLocalizedStringResource(_ actionName: LocalizedStringResource?) {
        setActionName(actionName.map { String(localized: $0) } ?? "")
    }
}
