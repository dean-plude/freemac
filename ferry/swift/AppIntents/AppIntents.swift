// SPDX-License-Identifier: GPL-3.0-or-later
//
// App Intents (freemac 1.282), written for Ferry from the names and shapes
// in Apple's App Intents documentation, for apps built against macOS 13's
// SDK and later. Maccy offers its clipboard history to Shortcuts this way.
//
// On a Mac the system reads an app's intents from a file the build makes
// and runs them for Shortcuts, Siri and Spotlight. Ferry has none of those,
// so nothing runs an intent: what is here is what an app's own code calls
// and what its intents are declared with, so that the app starts and its
// intents are there, as types, to be run once something asks for them.
import Foundation

// ---- identity -------------------------------------------------------------------

/// A type with a name that stays the same from one build of the app to the
/// next, which the system knows it by.
public protocol PersistentlyIdentifiable {
    static var persistentIdentifier: String { get }
}

extension PersistentlyIdentifiable {
    public static var persistentIdentifier: String { String(describing: Self.self) }
}

/// A type whose dependencies the app hands in (@Dependency).
public protocol _SupportsAppDependencies {}

// ---- values an intent takes and gives -------------------------------------------

/// How a value an intent takes is asked for when it is missing.
public protocol ResolverSpecification {}

/// The specification of a value with nothing to ask.
public struct EmptyResolverSpecification<Value>: ResolverSpecification {
    public init() {}
}

/// A value an intent can take as a parameter or give as its result.
public protocol _IntentValue {
    /// The value without what wraps it: String for String and String?.
    associatedtype ValueType: _IntentValue
    associatedtype Specification: ResolverSpecification
    /// The value as a parameter's default is given.
    associatedtype UnwrappedType: _IntentValue
    static var defaultResolverSpecification: Specification { get }
}

extension String: _IntentValue {
    public typealias ValueType = String
    public typealias UnwrappedType = String
    public static var defaultResolverSpecification: EmptyResolverSpecification<String> { .init() }
}

extension Bool: _IntentValue {
    public typealias ValueType = Bool
    public typealias UnwrappedType = Bool
    public static var defaultResolverSpecification: EmptyResolverSpecification<Bool> { .init() }
}

extension Int: _IntentValue {
    public typealias ValueType = Int
    public typealias UnwrappedType = Int
    public static var defaultResolverSpecification: EmptyResolverSpecification<Int> { .init() }
}

extension Double: _IntentValue {
    public typealias ValueType = Double
    public typealias UnwrappedType = Double
    public static var defaultResolverSpecification: EmptyResolverSpecification<Double> { .init() }
}

extension Date: _IntentValue {
    public typealias ValueType = Date
    public typealias UnwrappedType = Date
    public static var defaultResolverSpecification: EmptyResolverSpecification<Date> { .init() }
}

extension URL: _IntentValue {
    public typealias ValueType = URL
    public typealias UnwrappedType = URL
    public static var defaultResolverSpecification: EmptyResolverSpecification<URL> { .init() }
}

extension Optional: _IntentValue where Wrapped: _IntentValue {
    public typealias ValueType = Wrapped.ValueType
    public typealias UnwrappedType = Wrapped
    public static var defaultResolverSpecification: EmptyResolverSpecification<Wrapped?> { .init() }
}

/// A value of an intent's that can be read from outside it, such as a
/// parameter, which a parameter summary can test.
public protocol AnyIntentValue {
    associatedtype Value
}

/// The value with nothing set yet: the default, which for an optional value
/// may be nil.
func _missingValue<Value, Default>(_ fallback: Default?, _ what: String) -> Value {
    if let d = fallback, let v = d as Any as? Value { return v }
    if let none = Optional<Default>.none as Any as? Value { return none }
    fatalError("\(what) has no value and no default")
}

/// A parameter of an intent: what it is called, its default and the value
/// it was run with.
@propertyWrapper
public final class IntentParameter<Value>: AnyIntentValue, @unchecked Sendable where Value: _IntentValue, Value: Sendable {
    /// How an Int parameter is shown when the system asks for it.
    public enum IntControlStyle {
        case field
        case slider
        case stepper
    }

    let title: LocalizedStringResource
    let parameterDescription: LocalizedStringResource?
    let defaultValue: Value.UnwrappedType?
    var _value: Value?

    init(_title title: LocalizedStringResource, description: LocalizedStringResource?, default defaultValue: Value.UnwrappedType?) {
        self.title = title
        parameterDescription = description
        self.defaultValue = defaultValue
    }

    public var wrappedValue: Value {
        get { _value ?? _missingValue(defaultValue, "The parameter \(String(localized: title))") }
        set { _value = newValue }
    }

    public var projectedValue: IntentParameter<Value> { self }
}

extension IntentParameter where Value.ValueType == Bool {
    public convenience init(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                            default: _const Value.UnwrappedType? = nil, displayName: Bool.IntentDisplayName? = nil,
                            requestValueDialog: IntentDialog? = nil,
                            inputConnectionBehavior: _const InputConnectionBehavior = .default) {
        self.init(_title: title, description: description, default: `default`)
    }
}

extension IntentParameter where Value.ValueType == Int {
    public convenience init(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                            default: _const Value.UnwrappedType? = nil,
                            controlStyle: _const IntControlStyle = .field,
                            inclusiveRange: _const (lowerBound: Int, upperBound: Int)? = nil,
                            requestValueDialog: IntentDialog? = nil,
                            inputConnectionBehavior: _const InputConnectionBehavior = .default) {
        self.init(_title: title, description: description, default: `default`)
    }
}

extension Bool {
    /// What a Bool parameter's two values are called when it is shown.
    public struct IntentDisplayName: Sendable {
        public let `true`: LocalizedStringResource
        public let `false`: LocalizedStringResource
        public init(true trueName: LocalizedStringResource, false falseName: LocalizedStringResource) {
            self.true = trueName
            self.false = falseName
        }
    }
}

/// Whether an intent's parameter takes the result of the intent before it
/// in a shortcut.
public enum InputConnectionBehavior: Sendable {
    case `default`
    case connectToPreviousIntentResult
    case never
}

/// What the system says when it asks for a value or gives a result.
public struct IntentDialog: Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    let text: LocalizedStringResource
    public init(_ text: LocalizedStringResource) { self.text = text }
    public init(stringLiteral value: String) { text = LocalizedStringResource(stringLiteral: value) }
    public var description: String { String(localized: text) }
}

// ---- entities -------------------------------------------------------------------

/// What a type is called where the system shows it.
public struct TypeDisplayRepresentation: Sendable, ExpressibleByStringLiteral {
    public var name: LocalizedStringResource
    public var numericFormat: LocalizedStringResource?
    public init(name: LocalizedStringResource, numericFormat: LocalizedStringResource? = nil) {
        self.name = name
        self.numericFormat = numericFormat
    }
    public init(stringLiteral value: String) { self.init(name: LocalizedStringResource(stringLiteral: value)) }
}

/// What one value is shown as: a title, and perhaps a subtitle and a picture.
public struct DisplayRepresentation: Sendable, ExpressibleByStringLiteral {
    /// A picture shown with a value.
    public struct Image: Sendable {
        let systemName: String?
        let url: URL?
        let data: Data?
        public init(systemName: String, isTemplate: Bool = false) {
            self.systemName = systemName
            url = nil
            data = nil
        }
        public init(url: URL, isTemplate: Bool = false) {
            systemName = nil
            self.url = url
            data = nil
        }
        public init(data: Data, isTemplate: Bool = false) {
            systemName = nil
            url = nil
            self.data = data
        }
    }

    public var title: LocalizedStringResource
    public var subtitle: LocalizedStringResource?
    public var image: Image?
    public init(title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil, image: Image? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.image = image
    }
    public init(stringLiteral value: String) { self.init(title: LocalizedStringResource(stringLiteral: value)) }
}

public protocol TypeDisplayRepresentable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { get }
}

public protocol InstanceDisplayRepresentable: CustomLocalizedStringResourceConvertible {
    var displayRepresentation: DisplayRepresentation { get }
}

extension InstanceDisplayRepresentable {
    public var localizedStringResource: LocalizedStringResource { displayRepresentation.title }
}

public protocol DisplayRepresentable: TypeDisplayRepresentable, InstanceDisplayRepresentable {}

/// A value an app defines that intents take and give.
public protocol AppValue: _IntentValue, PersistentlyIdentifiable, TypeDisplayRepresentable {}

/// An entity's identifier, which the system keeps as a string.
public protocol EntityIdentifierConvertible {
    var entityIdentifierString: String { get }
    static func entityIdentifier(for entityIdentifierString: String) -> Self?
}

extension UUID: EntityIdentifierConvertible {
    public var entityIdentifierString: String { uuidString }
    public static func entityIdentifier(for entityIdentifierString: String) -> UUID? { UUID(uuidString: entityIdentifierString) }
}

extension String: EntityIdentifierConvertible {
    public var entityIdentifierString: String { self }
    public static func entityIdentifier(for entityIdentifierString: String) -> String? { entityIdentifierString }
}

extension Int: EntityIdentifierConvertible {
    public var entityIdentifierString: String { String(self) }
    public static func entityIdentifier(for entityIdentifierString: String) -> Int? { Int(entityIdentifierString) }
}

/// How the system finds an app's entities.
public protocol EntityQuery: Sendable {
    associatedtype Entity
}

/// Something of the app's that intents act on: a note, or a clipboard item.
public protocol AppEntity: AppValue, DisplayRepresentable, Identifiable where ID: EntityIdentifierConvertible {
    associatedtype DefaultQuery: EntityQuery
    static var defaultQuery: DefaultQuery { get }
}

extension AppEntity {
    public static var defaultResolverSpecification: EmptyResolverSpecification<Self> { .init() }
}

/// An entity made only to carry values, which the system never looks up.
public protocol TransientAppEntity: AppEntity {
    init()
}

/// The query of an entity that is never looked up: it finds nothing.
public struct _TransientAppEntityQuery<Entity: TransientAppEntity>: EntityQuery {
    public init() {}
}

extension TransientAppEntity {
    public static var defaultQuery: _TransientAppEntityQuery<Self> { .init() }
    public var id: UUID { UUID() }
}

/// A property of an entity, with what it is called where the system shows it.
@propertyWrapper
public final class EntityProperty<Value>: @unchecked Sendable where Value: _IntentValue {
    let title: LocalizedStringResource
    var _value: Value?

    init(_title title: LocalizedStringResource) { self.title = title }

    public var wrappedValue: Value {
        get { _value ?? _missingValue(Optional<Value.UnwrappedType>.none, "The property \(String(localized: title))") }
        set { _value = newValue }
    }
}

extension EntityProperty where Value.ValueType == URL {
    public convenience init(title: LocalizedStringResource) { self.init(_title: title) }
}

extension EntityProperty where Value.ValueType == String {
    public convenience init(title: LocalizedStringResource) { self.init(_title: title) }
}

// ---- dependencies (@Dependency) ----------------------------------------------------

/// Where an app hands its intents the objects they need, once, at start.
/// UTM adds its data this way from its App's init.
public final class AppDependencyManager: @unchecked Sendable {
    public static let shared = AppDependencyManager()
    private let lock = NSLock()
    private var made: [AnyHashable: () -> Any] = [:]
    private var kept: [AnyHashable: Any] = [:]

    public init() {}

    public final func add<D: Sendable>(key: AnyHashable? = nil, dependency: @autoclosure @escaping () -> D) {
        let k = key ?? AnyHashable(ObjectIdentifier(D.self))
        lock.lock()
        made[k] = dependency
        kept[k] = nil
        lock.unlock()
    }

    /// What was added for this key, made now if it hasn't been yet.
    func _value<D>(_: D.Type, key: AnyHashable?) -> D {
        let k = key ?? AnyHashable(ObjectIdentifier(D.self))
        lock.lock()
        if let v = kept[k] as? D {
            lock.unlock()
            return v
        }
        let make = made[k]
        lock.unlock()
        guard let make else { fatalError("AppIntents: no dependency was added for \(D.self)") }
        let v = make()
        guard let d = v as? D else { fatalError("AppIntents: the dependency for \(D.self) is a \(type(of: v))") }
        lock.lock()
        kept[k] = d
        lock.unlock()
        return d
    }
}

/// An intent's property that the app's dependency fills (@Dependency).
@propertyWrapper
public final class AppDependency<Value>: @unchecked Sendable {
    private let key: AnyHashable?
    private let manager: AppDependencyManager

    public init(key: AnyHashable? = nil, manager: AppDependencyManager = .shared) {
        self.key = key
        self.manager = manager
    }

    public var wrappedValue: Value { manager._value(Value.self, key: key) }
}

public typealias Dependency = AppDependency
