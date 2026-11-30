// SPDX-License-Identifier: GPL-3.0-or-later
//
// Dropping onto views (freemac 1.280, Ferry 0.103.0): a view that takes
// dropped items of some types, with an action or a delegate told how a
// drag goes, as Apple's SwiftUI documentation describes. Ferry keeps the
// view as it is; its windows don't take drops onto SwiftUI views yet.
// Written for Ferry.

import AppKit
import UniformTypeIdentifiers

/// What a drop would do.
public enum DropOperation: Sendable {
    case cancel, forbidden, copy, move, delete
}

/// What a view would do with a drop over it.
public struct DropProposal: Sendable {
    public let operation: DropOperation
    public init(operation: DropOperation) { self.operation = operation }
}

/// Where a drag is over a view, and what it carries.
public struct DropInfo {
    public let location: CGPoint
    let _providers: [NSItemProvider]

    init(location: CGPoint, providers: [NSItemProvider]) {
        self.location = location
        _providers = providers
    }

    public func hasItemsConforming(to contentTypes: [UTType]) -> Bool {
        !itemProviders(for: contentTypes).isEmpty
    }
    public func itemProviders(for contentTypes: [UTType]) -> [NSItemProvider] {
        _providers.filter { p in
            contentTypes.contains { t in p.registeredTypeIdentifiers.contains { UTType($0)?.conforms(to: t) ?? false } }
        }
    }
}

/// What a view is told as a drag goes over it and is dropped.
public protocol DropDelegate {
    func validateDrop(info: DropInfo) -> Bool
    func performDrop(info: DropInfo) -> Bool
    func dropEntered(info: DropInfo)
    func dropUpdated(info: DropInfo) -> DropProposal?
    func dropExited(info: DropInfo)
}

extension DropDelegate {
    public func validateDrop(info: DropInfo) -> Bool { true }
    public func dropEntered(info: DropInfo) {}
    public func dropUpdated(info: DropInfo) -> DropProposal? { nil }
    public func dropExited(info: DropInfo) {}
}

extension View {
    public func onDrop(of supportedContentTypes: [UTType], isTargeted: Binding<Bool>?,
                       perform action: @escaping ([NSItemProvider]) -> Bool) -> some View {
        _wrap { n, _ in n }
    }
    public func onDrop(of supportedContentTypes: [UTType], isTargeted: Binding<Bool>?,
                       perform action: @escaping ([NSItemProvider], CGPoint) -> Bool) -> some View {
        _wrap { n, _ in n }
    }
    public func onDrop(of supportedContentTypes: [UTType], delegate: DropDelegate) -> some View {
        _wrap { n, _ in n }
    }
    public func onDrag(_ data: @escaping () -> NSItemProvider) -> some View { _wrap { n, _ in n } }
}
