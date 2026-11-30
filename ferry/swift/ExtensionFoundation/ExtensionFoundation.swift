// SPDX-License-Identifier: GPL-3.0-or-later
//
// ExtensionFoundation (freemac 1.280, Ferry 0.103.0): how an app finds the
// app extensions it hosts and starts one in a process of its own. Written
// for Ferry from Apple's public ExtensionFoundation documentation, with the
// names and shapes it gives them.
//
// Ferry runs no app extensions yet, so an app that looks for its own finds
// none, none are waiting for a person to turn on, and starting one fails
// with an error the app can show.

import Foundation

/// One app extension an app can host: its bundle and the point it extends.
public struct AppExtensionIdentity: Hashable, Sendable {
    public let bundleIdentifier: String
    public let extensionPointIdentifier: String
    public let localizedName: String

    /// The extensions of the given extension points, as they come and go.
    public static func matching(appExtensionPointIDs: String...) throws -> Identities {
        Identities(points: appExtensionPointIDs)
    }

    /// The lists of matching extensions: Ferry has one list, and it is empty.
    public struct Identities: AsyncSequence, Sendable {
        public typealias Element = [AppExtensionIdentity]
        let points: [String]

        public struct AsyncIterator: AsyncIteratorProtocol {
            var sent = false
            public mutating func next() async -> [AppExtensionIdentity]? {
                if sent { return nil }
                sent = true
                return []
            }
        }

        public func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
    }

    /// How many of an app's extensions a person has turned off, or not yet on.
    public struct Availability: Sendable {
        public let disabledCount: Int
        public let unapprovedCount: Int
    }

    /// Each change in how many extensions are off or waiting: here, none.
    public static var availabilityUpdates: AsyncStream<Availability> {
        AsyncStream { continuation in
            continuation.yield(Availability(disabledCount: 0, unapprovedCount: 0))
            continuation.finish()
        }
    }
}

/// An app extension running in its own process.
public struct AppExtensionProcess: Sendable {
    /// Which extension to start, and what to do if its process stops.
    public struct Configuration: Sendable {
        public let appExtension: AppExtensionIdentity
        public let onInterruption: @Sendable () -> Void

        public init(appExtensionIdentity: AppExtensionIdentity, onInterruption: @escaping () -> Void) {
            appExtension = appExtensionIdentity
            nonisolated(unsafe) let f = onInterruption
            self.onInterruption = { f() }
        }
    }

    let configuration: Configuration

    /// Starts the extension: in Ferry, this fails.
    public init(configuration: Configuration) async throws {
        self.configuration = configuration
        throw NSError(domain: NSCocoaErrorDomain, code: 3328,
                      userInfo: [NSLocalizedDescriptionKey: "App extensions don't run in Ferry yet."])
    }

    /// A connection to the extension's process.
    public func makeXPCConnection() throws -> NSXPCConnection {
        throw NSError(domain: NSCocoaErrorDomain, code: 3328,
                      userInfo: [NSLocalizedDescriptionKey: "App extensions don't run in Ferry yet."])
    }

    /// Stops the extension's process.
    public func invalidate() {}
}
