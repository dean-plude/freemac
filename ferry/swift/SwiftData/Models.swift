// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftData (freemac 1.282), written for Ferry from the names and shapes
// Apple's documentation gives, for apps built against macOS 14's SDK. Maccy
// keeps its clipboard history this way.
//
// An app's @Model class is turned, when the app is built, into a class that
// keeps its properties in a BackingData and conforms to PersistentModel;
// this file is what that code calls. A model's values live in Ferry's
// backing data (Store.swift), each kept as the value the app set, or as the
// bytes it was saved as until the app reads it.
import Foundation
import Observation

// ---- models --------------------------------------------------------------------

/// A class whose instances SwiftData keeps: what @Model makes of a class.
public protocol PersistentModel: AnyObject, Observable, Hashable, Identifiable {
    /// The model at the top of the class's hierarchy of models.
    associatedtype Root: PersistentModel = Self
    /// Where the model's values are kept.
    var persistentBackingData: any BackingData<Self> { get set }
    /// A model made around values SwiftData already has, as when a fetch
    /// brings back saved ones.
    init(backingData: any BackingData<Self>)
    /// The model's stored properties: their names, key paths and defaults.
    static var schemaMetadata: [Schema.PropertyMetadata] { get }
}

extension PersistentModel {
    /// The backing data that a new model starts with.
    public static func createBackingData<P: PersistentModel>() -> some BackingData<P> {
        _FerryBackingData<P>(for: P.self)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// The model's identity, which stays the same once it has been saved.
    public var id: PersistentIdentifier { persistentBackingData.persistentModelID ?? PersistentIdentifier(_entity: "", _key: "") }
    /// The context the model was inserted into, if any.
    public var modelContext: ModelContext? { _ferryBacking(self)?._context }
    /// Whether the model was deleted from its context.
    public var isDeleted: Bool { _ferryBacking(self)?._deleted ?? false }
    /// Whether the model has changes not yet saved.
    public var hasChanges: Bool { _ferryBacking(self)?._changed ?? false }
    public var persistentModelID: PersistentIdentifier { id }

    public func getValue<Value: Decodable>(forKey key: KeyPath<Self, Value>) -> Value {
        persistentBackingData.getValue(forKey: key)
    }
    public func getValue<Value: PersistentModel>(forKey key: KeyPath<Self, Value?>) -> Value? {
        persistentBackingData.getValue(forKey: key)
    }
    public func getValue<Value, OtherModel>(forKey key: KeyPath<Self, Value>) -> Value
        where Value: RelationshipCollection, OtherModel == Value.PersistentElement {
        persistentBackingData.getValue(forKey: key)
    }
    public func setValue<Value: Encodable>(forKey key: KeyPath<Self, Value>, to newValue: Value) {
        persistentBackingData.setValue(forKey: key, to: newValue)
    }
    public func setValue<Value: PersistentModel>(forKey key: KeyPath<Self, Value?>, to newValue: Value?) {
        persistentBackingData.setValue(forKey: key, to: newValue)
    }
    public func setValue<Value, OtherModel>(forKey key: KeyPath<Self, Value>, to newValue: Value)
        where Value: RelationshipCollection, OtherModel == Value.PersistentElement {
        persistentBackingData.setValue(forKey: key, to: newValue)
    }
}

/// Where a model keeps its values.
public protocol BackingData<Model> {
    associatedtype Model: PersistentModel
    init(for modelType: Model.Type)
    var persistentModelID: PersistentIdentifier? { get }
    var metadata: Any { get }
    func getValue<Value: Decodable>(forKey key: KeyPath<Model, Value>) -> Value
    func getValue<Value: PersistentModel>(forKey key: KeyPath<Model, Value?>) -> Value?
    func getValue<Value, OtherModel>(forKey key: KeyPath<Model, Value>) -> Value
        where Value: RelationshipCollection, OtherModel == Value.PersistentElement
    func setValue<Value: Encodable>(forKey key: KeyPath<Model, Value>, to newValue: Value)
    func setValue<Value: PersistentModel>(forKey key: KeyPath<Model, Value?>, to newValue: Value?)
    func setValue<Value, OtherModel>(forKey key: KeyPath<Model, Value>, to newValue: Value)
        where Value: RelationshipCollection, OtherModel == Value.PersistentElement
}

/// A to-many relationship's value: a collection of models.
public protocol RelationshipCollection {
    associatedtype PersistentElement: PersistentModel
    init(_ferryElements: [PersistentElement])
    var _ferryElements: [PersistentElement] { get }
}

extension Array: RelationshipCollection where Element: PersistentModel {
    public typealias PersistentElement = Element
    public init(_ferryElements elements: [Element]) { self = elements }
    public var _ferryElements: [Element] { self }
}

/// A saved model's identity.
public struct PersistentIdentifier: Hashable, Comparable, Codable, Sendable {
    let _entity: String
    let _key: String
    public var entityName: String { _entity }
    public var storeIdentifier: String? { nil }
    public static func < (a: Self, b: Self) -> Bool { (a._entity, a._key) < (b._entity, b._key) }
}

// ---- schemas -------------------------------------------------------------------

/// The models an app keeps, and how each is laid out.
public final class Schema {
    public let entities: [String]
    let _types: [any PersistentModel.Type]

    public init(_ types: [any PersistentModel.Type], version: Schema.Version = Version(1, 0, 0)) {
        _types = types
        entities = types.map { "\($0)" }
        self.version = version
    }
    public convenience init(_ types: any PersistentModel.Type..., version: Schema.Version = Version(1, 0, 0)) {
        self.init(types, version: version)
    }
    public let version: Version

    /// A schema's version number.
    public struct Version: Hashable, Codable, Sendable, CustomStringConvertible {
        public var major: Int
        public var minor: Int
        public var patch: Int
        public init(_ major: Int, _ minor: Int, _ patch: Int) {
            self.major = major
            self.minor = minor
            self.patch = patch
        }
        public var description: String { "\(major).\(minor).\(patch)" }
    }

    /// One stored property of a model, as @Model lists it.
    public struct PropertyMetadata {
        public var name: String
        public var keypath: AnyKeyPath
        public var defaultValue: Any?
        public var metadata: (any SchemaProperty)?
        public init(name: String, keypath: AnyKeyPath, defaultValue: Any?, metadata: (any SchemaProperty)?) {
            self.name = name
            self.keypath = keypath
            self.defaultValue = defaultValue
            self.metadata = metadata
        }
    }

    /// What @Attribute says of a property.
    public final class Attribute: SchemaProperty {
        public struct Option: Hashable, Sendable {
            let _name: String
            public static var unique: Option { Option(_name: "unique") }
            public static var externalStorage: Option { Option(_name: "externalStorage") }
            public static var allowsCloudEncryption: Option { Option(_name: "allowsCloudEncryption") }
            public static var preserveValueOnDeletion: Option { Option(_name: "preserveValueOnDeletion") }
            public static var ephemeral: Option { Option(_name: "ephemeral") }
            public static var spotlight: Option { Option(_name: "spotlight") }
        }
        public let options: [Option]
        public let originalName: String?
        public let hashModifier: String?
        public init(_ options: Option..., originalName: String? = nil, hashModifier: String? = nil) {
            self.options = options
            self.originalName = originalName
            self.hashModifier = hashModifier
        }
    }

    /// What @Relationship says of a property: what happens to the models it
    /// points to when its own is deleted.
    public final class Relationship: SchemaProperty {
        public enum DeleteRule: Hashable, Codable, Sendable {
            case noAction
            case nullify
            case cascade
            case deny
        }
        public struct Option: Hashable, Sendable {
            let _name: String
            public static var unique: Option { Option(_name: "unique") }
        }
        public let options: [Option]
        public let deleteRule: DeleteRule
        public let minimumModelCount: Int?
        public let maximumModelCount: Int?
        public let originalName: String?
        public let inverseKeyPath: AnyKeyPath?
        public let hashModifier: String?
        public init(_ options: Option..., deleteRule: DeleteRule = .nullify, minimumModelCount: Int? = 0,
                    maximumModelCount: Int? = 0, originalName: String? = nil, inverse: AnyKeyPath? = nil,
                    hashModifier: String? = nil) {
            self.options = options
            self.deleteRule = deleteRule
            self.minimumModelCount = minimumModelCount
            self.maximumModelCount = maximumModelCount
            self.originalName = originalName
            self.inverseKeyPath = inverse
            self.hashModifier = hashModifier
        }
    }
}

/// What a schema says of one property.
public protocol SchemaProperty {}

/// The versions an app's schema has had and how to move between them. Ferry
/// keeps models as they are, so a plan changes nothing.
public protocol SchemaMigrationPlan {}

/// One version of an app's schema.
public protocol VersionedSchema {}
