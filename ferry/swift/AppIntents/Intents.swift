// SPDX-License-Identifier: GPL-3.0-or-later
//
// App Intents' intents, results and parameter summaries (freemac 1.282),
// written for Ferry from Apple's App Intents documentation.
import Foundation

// ---- results --------------------------------------------------------------------

/// What an intent gives back when it has run.
public protocol IntentResult: Sendable {}

/// A result that carries a value.
public protocol ReturnsValue<Value>: IntentResult {
    associatedtype Value
}

/// A result: perhaps a value, an intent to open, a dialog and a view. The
/// parts a result doesn't have are Never.
public struct IntentResultContainer<Value, OpensIntent, Dialog, Content>: IntentResult, ReturnsValue, @unchecked Sendable {
    public let value: Value?
    let dialog: IntentDialog?
    init(_value: Value?, dialog: IntentDialog? = nil) {
        value = _value
        self.dialog = dialog
    }
}

extension IntentResult {
    /// A result that gives back a value.
    public static func result<V: _IntentValue>(value: V) -> Self where Self == IntentResultContainer<V, Never, Never, Never> {
        IntentResultContainer(_value: value)
    }

    /// A result with nothing in it.
    public static func result() -> Self where Self == IntentResultContainer<Never, Never, Never, Never> {
        IntentResultContainer(_value: nil)
    }

    /// A result that gives back a value and says something.
    public static func result<V: _IntentValue>(value: V, dialog: IntentDialog) -> Self
        where Self == IntentResultContainer<V, Never, IntentDialog, Never> {
        IntentResultContainer(_value: value, dialog: dialog)
    }

    /// A result that says something.
    public static func result(dialog: IntentDialog) -> Self where Self == IntentResultContainer<Never, Never, IntentDialog, Never> {
        IntentResultContainer(_value: nil, dialog: dialog)
    }
}

// ---- what an intent says of itself -----------------------------------------------

/// What an intent does, in words the system shows.
public struct IntentDescription: Sendable, ExpressibleByStringLiteral {
    public var descriptionText: LocalizedStringResource
    public var categoryName: LocalizedStringResource?
    public var searchKeywords: [LocalizedStringResource]
    public init(_ descriptionText: LocalizedStringResource, categoryName: LocalizedStringResource? = nil,
                searchKeywords: [LocalizedStringResource] = []) {
        self.descriptionText = descriptionText
        self.categoryName = categoryName
        self.searchKeywords = searchKeywords
    }
    public init(stringLiteral value: String) { self.init(LocalizedStringResource(stringLiteral: value)) }
}

/// Where an intent may run: in the background, or with the app in front.
public struct IntentModes: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let background = IntentModes(rawValue: 1)
    public static let foreground = IntentModes(rawValue: 2)
}

/// Whether an intent may run while the device is locked.
public enum IntentAuthenticationPolicy: Sendable {
    case alwaysAllowed
    case requiresAuthentication
    case requiresLocalDeviceAuthentication
}

/// Which processes may run an intent.
public struct IntentExecutionTargets: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let main = IntentExecutionTargets(rawValue: 1)
    public static let widgetKitExtension = IntentExecutionTargets(rawValue: 2)
    public static let appIntentsExtension = IntentExecutionTargets(rawValue: 4)
    public static let all: IntentExecutionTargets = [.main, .widgetKitExtension, .appIntentsExtension]
}

// ---- intents --------------------------------------------------------------------

/// Something an app can do for Shortcuts, Siri and Spotlight.
public protocol AppIntent: PersistentlyIdentifiable, _SupportsAppDependencies {
    associatedtype PerformResult: IntentResult
    associatedtype SummaryContent: ParameterSummary
    static var title: LocalizedStringResource { get }
    static var description: IntentDescription? { get }
    static var openAppWhenRun: Bool { get }
    static var isDiscoverable: Bool { get }
    static var supportedModes: IntentModes { get }
    static var parameterSummary: SummaryContent { get }
    static var authenticationPolicy: IntentAuthenticationPolicy { get }
    static var allowedExecutionTargets: IntentExecutionTargets { get }
    init()
    func perform() async throws -> PerformResult
}

extension AppIntent {
    public static var description: IntentDescription? { nil }
    public static var openAppWhenRun: Bool { false }
    public static var isDiscoverable: Bool { true }
    public static var supportedModes: IntentModes { openAppWhenRun ? .foreground : .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }
    public static var allowedExecutionTargets: IntentExecutionTargets { .all }

    /// Asks the person to confirm before the intent goes on. Nothing runs
    /// intents under Ferry but the app itself, which has already been
    /// asked, so this goes on at once.
    public func requestConfirmation() async throws {}
}

/// An intent that took the place of a SiriKit custom intent, and keeps its
/// class's name.
public protocol CustomIntentMigratedAppIntent: AppIntent {
    static var intentClassName: String { get }
}

extension CustomIntentMigratedAppIntent {
    public static var persistentIdentifier: String { intentClassName }
}

// ---- parameter summaries ---------------------------------------------------------

/// How an intent reads in a shortcut, with its parameters in the sentence.
public protocol ParameterSummary {
    associatedtype Intent: AppIntent
}

@resultBuilder
public enum ParameterSummaryBuilder<Intent: AppIntent> {
    public static func buildBlock<S: ParameterSummary>(_ summary: S) -> S where S.Intent == Intent { summary }
    public static func buildExpression<S: ParameterSummary>(_ summary: S) -> S where S.Intent == Intent { summary }
}

/// The sentence a summary reads as, with a parameter where each key path is.
public struct ParameterSummaryString<Intent: AppIntent>: ExpressibleByStringInterpolation {
    var parts: [Part]
    enum Part {
        case literal(String)
        case parameter(AnyKeyPath)
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var parts: [Part] = []
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) { parts.append(.literal(literal)) }
        public mutating func appendInterpolation<P: _IntentValue & Sendable, K: KeyPath<Intent, IntentParameter<P>>>(_ keyPath: K) {
            parts.append(.parameter(keyPath))
        }
    }

    public init(stringLiteral value: String) { parts = [.literal(value)] }
    public init(stringInterpolation: StringInterpolation) { parts = stringInterpolation.parts }
}

/// A summary: the sentence, and the parameters that are shown under it.
public struct IntentParameterSummary<Intent: AppIntent>: ParameterSummary {
    let summary: ParameterSummaryString<Intent>?
    let table: String?
    let keyPaths: [PartialKeyPath<Intent>]

    public init(_ summary: ParameterSummaryString<Intent>, table: String? = nil) {
        self.summary = summary
        self.table = table
        keyPaths = []
    }

    public init(@ParameterKeyPathsBuilder _ keyPaths: () -> [PartialKeyPath<Intent>]) {
        summary = nil
        table = nil
        self.keyPaths = keyPaths()
    }

    public init(_ summary: ParameterSummaryString<Intent>, table: String? = nil,
                @ParameterKeyPathsBuilder _ keyPaths: () -> [PartialKeyPath<Intent>]) {
        self.summary = summary
        self.table = table
        self.keyPaths = keyPaths()
    }

    @resultBuilder
    public enum ParameterKeyPathsBuilder {
        public static func buildBlock(_ keyPaths: PartialKeyPath<Intent>...) -> [PartialKeyPath<Intent>] { keyPaths }
        public static func buildExpression<P: _IntentValue & Sendable>(_ keyPath: KeyPath<Intent, IntentParameter<P>>) -> PartialKeyPath<Intent> {
            keyPath
        }
    }
}

/// How a parameter is compared with a value in a summary's When.
public enum EquatableComparisonOperator: Sendable {
    case equalTo
    case notEqualTo
}

/// A summary that reads one way when a parameter has a value, and another
/// way otherwise.
public struct ParameterSummaryWhenCondition<Intent: AppIntent, Then: ParameterSummary, Otherwise: ParameterSummary>: ParameterSummary {
    let then: Then
    let otherwise: Otherwise

    public init<V, P>(_ keyPath: KeyPath<Intent, P>, _ comparisonOperator: EquatableComparisonOperator, _ value: V,
                      _ then: () -> Then, otherwise: () -> Otherwise) where V: Equatable, P: AnyIntentValue, V == P.Value {
        self.then = then()
        self.otherwise = otherwise()
    }
}
