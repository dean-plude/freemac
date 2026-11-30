// SPDX-License-Identifier: GPL-3.0-or-later
//
// StoreKit's SwiftUI views and modifiers (freemac 1.288, CotEditor's tip
// jar): a product's view, its styles, and the tasks that load products or a
// subscription's status as a view appears. Ferry has no App Store, so the
// tasks report no products and no subscriptions, and a product's view
// shows its placeholder icon. Written for Ferry from Apple's public
// documentation of these names.

import SwiftUI
import StoreKit

/// What a task loading something the user is entitled to has come to.
public enum EntitlementTaskState<Value: Sendable>: Sendable {
    case loading
    case failure(any Error)
    case success(Value)

    /// The value once loaded, or nil.
    public var value: Value? {
        if case .success(let v) = self { return v }
        return nil
    }
}

extension Product {
    /// What loading one product has come to.
    public enum TaskState: Sendable {
        case loading
        case unavailable
        case failure(any Error)
        case success(Product)

        public var product: Product? {
            if case .success(let p) = self { return p }
            return nil
        }
    }

    /// What loading several products has come to: those found, and the
    /// identifiers of those that weren't.
    public enum CollectionTaskState: Sendable {
        case loading
        case failure(any Error)
        case success([Product], [String])

        public var products: [Product]? {
            if case .success(let p, _) = self { return p }
            return nil
        }
        public var unavailableProductIDs: [String]? {
            if case .success(_, let ids) = self { return ids }
            return nil
        }
    }
}

/// The icon shown while a product loads.
public struct AutomaticProductPlaceholderIcon: View {
    public init() {}
    public var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.2))
    }
}

/// What a product view style draws from.
public struct ProductViewStyleConfiguration {
    /// The product's icon, as the view was given it.
    public struct Icon: View {
        let _view: AnyView
        public var body: some View { _view }
    }
    let _icon: AnyView
    let _id: String
    public var icon: Icon { Icon(_view: _icon) }
    /// How loading the product has gone: it isn't found here.
    public var state: Product.TaskState { .unavailable }
    public var product: Product? { nil }
}

/// A way of drawing a product view.
public protocol ProductViewStyle {
    associatedtype Body: View
    typealias Configuration = ProductViewStyleConfiguration
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
}

/// The style a product view takes when none is set.
public struct AutomaticProductViewStyle: ProductViewStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon.frame(width: 40, height: 40)
            Text("Not available").foregroundStyle(.secondary)
        }
    }
}

extension ProductViewStyle where Self == AutomaticProductViewStyle {
    public static var automatic: AutomaticProductViewStyle { AutomaticProductViewStyle() }
}

struct _ProductViewStyleKey: EnvironmentKey {
    static let defaultValue: ((ProductViewStyleConfiguration) -> AnyView)? = nil
}
extension EnvironmentValues {
    var _productViewStyle: ((ProductViewStyleConfiguration) -> AnyView)? {
        get { self[_ProductViewStyleKey.self] }
        set { self[_ProductViewStyleKey.self] = newValue }
    }
}

/// A view of one product: its icon, name, description and a button to buy
/// it. With no store here, it shows that the product isn't available.
public struct ProductView<Icon: View, PlaceholderIcon: View>: View {
    let _configuration: ProductViewStyleConfiguration
    let _fromStyle: Bool
    @Environment(\._productViewStyle) var _style

    public var body: some View {
        if !_fromStyle, let style = _style {
            style(_configuration)
        } else {
            AutomaticProductViewStyle().makeBody(configuration: _configuration)
        }
    }
}

extension ProductView {
    public init(id: String, prefersPromotionalIcon: Bool = false, @ViewBuilder icon: () -> Icon)
        where PlaceholderIcon == AutomaticProductPlaceholderIcon {
        _configuration = ProductViewStyleConfiguration(_icon: AnyView(icon()), _id: id)
        _fromStyle = false
    }
    public init(_ configuration: ProductViewStyleConfiguration)
        where Icon == ProductViewStyleConfiguration.Icon, PlaceholderIcon == ProductViewStyleConfiguration.Icon {
        _configuration = configuration
        _fromStyle = true
    }
}

extension ProductView where Icon == AutomaticProductPlaceholderIcon, PlaceholderIcon == AutomaticProductPlaceholderIcon {
    public init(id: String, prefersPromotionalIcon: Bool = false) {
        _configuration = ProductViewStyleConfiguration(_icon: AnyView(AutomaticProductPlaceholderIcon()), _id: id)
        _fromStyle = false
    }
}

extension View {
    /// Draws the product views inside in a style.
    public func productViewStyle<S: ProductViewStyle>(_ style: S) -> some View {
        environment(\._productViewStyle, { AnyView(style.makeBody(configuration: $0)) })
    }

    /// A thin border around a product's icon.
    public func productIconBorder() -> some View {
        overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
    }

    /// Loads products as the view appears: with no store here, none are
    /// found and every identifier is reported unavailable.
    public func storeProductsTask<C: Collection & Equatable & Sendable>(
        for ids: C, priority: TaskPriority = .medium,
        action: @escaping (Product.CollectionTaskState) async -> Void
    ) -> some View where C.Element == String {
        task(id: ids, priority: priority) {
            await action(.loading)
            await action(.success([], Array(ids)))
        }
    }

    /// Loads the statuses of a subscription group as the view appears: with
    /// no store here, there are none.
    public func subscriptionStatusTask(
        for groupID: String, priority: TaskPriority = .medium,
        action: @escaping (EntitlementTaskState<[Product.SubscriptionInfo.Status]>) async -> Void
    ) -> some View {
        task(id: groupID, priority: priority) {
            await action(.loading)
            await action(.success([]))
        }
    }
}
