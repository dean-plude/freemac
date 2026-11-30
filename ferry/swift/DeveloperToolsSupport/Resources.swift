// SPDX-License-Identifier: GPL-3.0-or-later
//
// DeveloperToolsSupport (freemac 1.286): the names Xcode 15 gives an
// app's images and colours in its asset catalog, so that the app writes
// Image(.iceCube) rather than Image("IceCube"). Xcode writes a static
// property for each one, made with these initialisers; SwiftUI and AppKit
// turn them into an image or a colour (Image(_:), Color(_:),
// NSImage(resource:)). Written for Ferry from Apple's documentation of
// ImageResource and ColorResource; as on a Mac they hold the name and the
// bundle it is found in.
import Foundation

/// An image in an app's asset catalog: its name and the bundle it is in.
public struct ImageResource: Hashable, @unchecked Sendable {
    public let name: String
    public let bundle: Bundle
    public init(name: String, bundle: Bundle) {
        self.name = name
        self.bundle = bundle
    }
    public static func == (a: ImageResource, b: ImageResource) -> Bool { a.name == b.name && a.bundle === b.bundle }
    public func hash(into h: inout Hasher) {
        h.combine(name)
        h.combine(ObjectIdentifier(bundle))
    }
}

/// A colour in an app's asset catalog: its name and the bundle it is in.
public struct ColorResource: Hashable, @unchecked Sendable {
    public let name: String
    public let bundle: Bundle
    public init(name: String, bundle: Bundle) {
        self.name = name
        self.bundle = bundle
    }
    public static func == (a: ColorResource, b: ColorResource) -> Bool { a.name == b.name && a.bundle === b.bundle }
    public func hash(into h: inout Hasher) {
        h.combine(name)
        h.combine(ObjectIdentifier(bundle))
    }
}
