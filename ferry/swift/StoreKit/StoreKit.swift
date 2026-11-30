// SPDX-License-Identifier: GPL-3.0-or-later
//
// StoreKit (freemac 1.288, CotEditor's tip jar): the products an app sells
// through the App Store, buying them and the transactions that follow.
// Ferry has no App Store, so no product is ever found: asking for products
// gives none, buying one fails as unsupported, syncing finds nothing, and a
// subscription has no status. An app that sells nothing it needs to run
// carries on without its store. Written for Ferry from Apple's public
// documentation of these names.

import Foundation

/// Why a store call failed.
public enum StoreKitError: Error, LocalizedError, Sendable {
    case unknown
    case userCancelled
    case networkError(URLError)
    case systemError(any Error)
    case notAvailableInStorefront
    case notEntitled
    case unsupported

    public var errorDescription: String? {
        switch self {
        case .unknown: return "Something went wrong with the store."
        case .userCancelled: return "The purchase was cancelled."
        case .networkError: return "The store couldn't be reached."
        case .systemError(let e): return e.localizedDescription
        case .notAvailableInStorefront: return "This item isn't available in your store."
        case .notEntitled: return "You aren't entitled to this item."
        case .unsupported: return "This computer has no App Store, so nothing can be bought here."
        }
    }
}

/// Something signed by the App Store, which was or wasn't verified.
public enum VerificationResult<SignedType: Sendable>: Sendable {
    case unverified(SignedType, VerificationResult<SignedType>.VerificationError)
    case verified(SignedType)

    /// Why a signed value couldn't be verified.
    public enum VerificationError: Error, LocalizedError, Sendable {
        case revokedCertificate
        case invalidCertificateChain
        case invalidDeviceVerification
        case invalidEncoding
        case invalidSignature
        case missingRequiredProperties
    }

    /// The signed value, without checking it.
    public var unsafePayloadValue: SignedType {
        switch self {
        case .unverified(let v, _), .verified(let v): return v
        }
    }
    /// The signed value, if it was verified.
    public var payloadValue: SignedType {
        get throws {
            switch self {
            case .verified(let v): return v
            case .unverified(_, let e): throw e
            }
        }
    }
}

/// A purchase the App Store made.
public struct Transaction: Identifiable, Equatable, Hashable, Sendable {
    public let id: UInt64
    public let originalID: UInt64
    public let productID: String
    public let purchaseDate: Date
    public let purchasedQuantity: Int
    public let revocationDate: Date?

    /// Tells the store the app has given what was bought.
    public func finish() async {}

    /// The transactions that come in while the app runs: none here.
    public static var updates: AsyncStream<VerificationResult<Transaction>> { AsyncStream { $0.finish() } }
    /// What the user is entitled to now: nothing here.
    public static var currentEntitlements: AsyncStream<VerificationResult<Transaction>> { AsyncStream { $0.finish() } }
    /// Every transaction: none here.
    public static var all: AsyncStream<VerificationResult<Transaction>> { AsyncStream { $0.finish() } }
    /// The newest transaction for a product: none here.
    public static func latest(for productID: String) async -> VerificationResult<Transaction>? { nil }
}

/// The App Store itself.
public enum AppStore {
    /// Brings the app's transactions up to date with the store: there is
    /// no store here to ask.
    public static func sync() async throws {
        throw StoreKitError.unsupported
    }
    /// Whether this user may buy things: no.
    public static var canMakePayments: Bool { false }
}

/// Something an app sells through the App Store.
public struct Product: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let description: String
    public let price: Decimal
    public let displayPrice: String
    let _currencyCode: String

    /// How the price is written: in the product's currency.
    public var priceFormatStyle: Decimal.FormatStyle.Currency {
        Decimal.FormatStyle.Currency(code: _currencyCode)
    }

    /// Asks the store for products by their identifiers: there is no store
    /// here, so none are found.
    public static func products<C: Collection>(for identifiers: C) async throws -> [Product]
        where C.Element == String {
        []
    }

    /// A choice made when buying, such as how many.
    public struct PurchaseOption: Hashable, Sendable {
        let _name: String
        let _value: String
        public static func quantity(_ quantity: Int) -> PurchaseOption {
            PurchaseOption(_name: "quantity", _value: String(quantity))
        }
        public static func appAccountToken(_ token: UUID) -> PurchaseOption {
            PurchaseOption(_name: "appAccountToken", _value: token.uuidString)
        }
        public static func simulatesAskToBuyInSandbox(_ value: Bool) -> PurchaseOption {
            PurchaseOption(_name: "simulatesAskToBuyInSandbox", _value: String(value))
        }
    }

    /// How a purchase came out.
    public enum PurchaseResult: Sendable {
        case success(VerificationResult<Transaction>)
        case userCancelled
        case pending
    }

    /// Buys the product: there is no store here to buy it from.
    public func purchase(options: Set<PurchaseOption> = []) async throws -> PurchaseResult {
        throw StoreKitError.unsupported
    }

    /// What a subscription product offers and where the user stands with it.
    public struct SubscriptionInfo: Equatable, Hashable, Sendable {
        public let subscriptionGroupID: String

        /// Where a subscription stands.
        public struct RenewalState: RawRepresentable, Equatable, Hashable, Sendable {
            public let rawValue: Int
            public init(rawValue: Int) { self.rawValue = rawValue }
            public static var subscribed: RenewalState { RenewalState(rawValue: 1) }
            public static var expired: RenewalState { RenewalState(rawValue: 2) }
            public static var inBillingRetryPeriod: RenewalState { RenewalState(rawValue: 3) }
            public static var inGracePeriod: RenewalState { RenewalState(rawValue: 4) }
            public static var revoked: RenewalState { RenewalState(rawValue: 5) }
        }

        /// A subscription's state now.
        public struct Status: Equatable, Hashable, Sendable {
            public let state: RenewalState
        }

        /// The statuses of the subscriptions in a group: none here.
        public static func status(for groupID: String) async throws -> [Status] { [] }
    }

    public var subscription: SubscriptionInfo? { nil }
}
