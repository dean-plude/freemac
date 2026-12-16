// SPDX-License-Identifier: GPL-3.0-or-later
//
// Where SwiftData keeps models in Ferry (freemac 1.282): a container holds
// one context, the context holds every model inserted into it or saved
// before, and saving writes them all to one file beside the store the app
// named (its name with ".ferry-store" added, so that a store copied from a
// Mac is never written over). Fetches look through the models in memory,
// with Foundation's Predicate and SortDescriptor. Relationships keep their
// other side up to date, and a delete with the cascade rule takes the
// related models with it, as on a Mac.
import Foundation
import Observation

// ---- configuration -------------------------------------------------------------

/// Where and how a container keeps its models.
public struct ModelConfiguration: Hashable, @unchecked Sendable {
    public var name: String
    public var url: URL
    public var isStoredInMemoryOnly: Bool
    public var allowsSave: Bool
    public var cloudKitDatabase: CloudKitDatabase
    public var schema: Schema?
    public var groupContainer: GroupContainer = .automatic

    /// Which app group's folder keeps the store (freemac 1.367: Clipy).
    /// Ferry keeps every store in the app's own folder.
    public struct GroupContainer: Hashable, Sendable {
        let _name: String
        public static var automatic: GroupContainer { GroupContainer(_name: "automatic") }
        public static var none: GroupContainer { GroupContainer(_name: "none") }
        public static func identifier(_ groupName: String) -> GroupContainer { GroupContainer(_name: groupName) }
    }

    /// The iCloud container a configuration syncs with, when it names one.
    public var cloudKitContainerIdentifier: String? {
        switch cloudKitDatabase._name {
        case "automatic", "none": return nil
        default: return cloudKitDatabase._name
        }
    }

    /// Which iCloud database a container syncs with; Ferry syncs with none.
    public struct CloudKitDatabase: Hashable, Sendable {
        let _name: String
        public static var automatic: CloudKitDatabase { CloudKitDatabase(_name: "automatic") }
        public static var none: CloudKitDatabase { CloudKitDatabase(_name: "none") }
        public static func `private`(_ container: String) -> CloudKitDatabase { CloudKitDatabase(_name: container) }
    }

    static func _defaultURL(_ name: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return dir.appendingPathComponent(name + ".store")
    }

    public init(_ name: String? = nil, schema: Schema? = nil, url: URL, allowsSave: Bool = true,
                cloudKitDatabase: CloudKitDatabase = .automatic) {
        self.name = name ?? "default"
        self.schema = schema
        self.url = url
        self.allowsSave = allowsSave
        self.cloudKitDatabase = cloudKitDatabase
        isStoredInMemoryOnly = false
    }
    public init(_ name: String? = nil, schema: Schema? = nil, isStoredInMemoryOnly: Bool = false,
                allowsSave: Bool = true, groupContainer: GroupContainer = .automatic,
                cloudKitDatabase: CloudKitDatabase = .automatic) {
        self.name = name ?? "default"
        self.schema = schema
        url = ModelConfiguration._defaultURL(self.name)
        self.allowsSave = allowsSave
        self.cloudKitDatabase = cloudKitDatabase
        self.isStoredInMemoryOnly = isStoredInMemoryOnly
        self.groupContainer = groupContainer
    }
    @_disfavoredOverload
    public init(_ name: String? = nil, schema: Schema? = nil, isStoredInMemoryOnly: Bool = false,
                allowsSave: Bool = true, cloudKitDatabase: CloudKitDatabase = .automatic) {
        self.name = name ?? "default"
        self.schema = schema
        url = ModelConfiguration._defaultURL(self.name)
        self.allowsSave = allowsSave
        self.cloudKitDatabase = cloudKitDatabase
        self.isStoredInMemoryOnly = isStoredInMemoryOnly
    }
    public init(for forTypes: any PersistentModel.Type..., isStoredInMemoryOnly: Bool = false) {
        self.init(nil, schema: Schema(forTypes), isStoredInMemoryOnly: isStoredInMemoryOnly)
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.url == b.url && a.isStoredInMemoryOnly == b.isStoredInMemoryOnly
    }
    public func hash(into h: inout Hasher) {
        h.combine(name)
        h.combine(url)
    }

    /// The file Ferry keeps this configuration's models in.
    var _storeURL: URL? { isStoredInMemoryOnly ? nil : URL(fileURLWithPath: url.path + ".ferry-store") }
}

// ---- fetches -------------------------------------------------------------------

/// Which models a fetch brings back, in what order and how many.
public struct FetchDescriptor<T: PersistentModel> {
    public var predicate: Predicate<T>?
    public var sortBy: [SortDescriptor<T>]
    public var fetchLimit: Int?
    public var fetchOffset: Int?
    public var includePendingChanges: Bool = true
    public var propertiesToFetch: [PartialKeyPath<T>] = []
    public var relationshipKeyPathsForPrefetching: [PartialKeyPath<T>] = []

    public init(predicate: Predicate<T>? = nil, sortBy: [SortDescriptor<T>] = []) {
        self.predicate = predicate
        self.sortBy = sortBy
    }
}

// ---- containers ----------------------------------------------------------------

/// What SwiftData couldn't do.
public struct SwiftDataError: Error, Hashable, CustomStringConvertible {
    let _what: String
    public var description: String { _what }
    public static var loadIssueModelContainer: SwiftDataError { SwiftDataError(_what: "The store couldn't be loaded") }
}

/// An app's models and the place they are kept.
public class ModelContainer {
    public let schema: Schema
    public let configurations: [ModelConfiguration]
    let _context: ModelContext

    public convenience init(for forTypes: any PersistentModel.Type..., migrationPlan: (any SchemaMigrationPlan.Type)? = nil,
                            configurations: ModelConfiguration...) throws {
        try self.init(for: Schema(forTypes), migrationPlan: migrationPlan, configurations: configurations)
    }
    public convenience init(for givenSchema: Schema, migrationPlan: (any SchemaMigrationPlan.Type)? = nil,
                            configurations: ModelConfiguration...) throws {
        try self.init(for: givenSchema, migrationPlan: migrationPlan, configurations: configurations)
    }
    public init(for givenSchema: Schema, migrationPlan: (any SchemaMigrationPlan.Type)? = nil,
                configurations: [ModelConfiguration]) throws {
        schema = givenSchema
        let configs = configurations.isEmpty ? [ModelConfiguration(nil, schema: givenSchema, isStoredInMemoryOnly: false)] : configurations
        self.configurations = configs
        _context = ModelContext(_unowned: ())
        _context._attach(self)
        try _context._load(schema: givenSchema, from: configs.first?._storeURL)
    }

    /// The context that the app's main thread works in.
    public var mainContext: ModelContext { _context }

    /// Deletes every model the container keeps.
    public func deleteAllData() {
        _context._deleteAll()
    }
}

/// The models an app is working with: what it inserted, fetched and changed.
public class ModelContext: Observable {
    weak var _container: ModelContainer?
    var _models: [PersistentIdentifier: AnyObject] = [:]
    /// The order models were inserted in, which an unsorted fetch keeps.
    var _order: [PersistentIdentifier] = []
    var _types: [String: any PersistentModel.Type] = [:]
    var _storeURL: URL?
    var _allowsSave = true
    var _dirty = false
    var _saveScheduled = false
    public var autosaveEnabled = true
    /// Counts the context's changes, for views that list its models (1.433).
    var _generation = 0
    let _registrar = ObservationRegistrar()
    /// Tells a view whose body is listing models to list them again when
    /// the context changes.
    func _observeChanges() { _registrar.access(self, keyPath: \._generation) }
    public var undoManager: UndoManager?

    init(_unowned: ()) {}

    func _attach(_ container: ModelContainer) { _container = container }

    public var container: ModelContainer {
        guard let c = _container else { fatalError("SwiftData: the context's container is gone") }
        return c
    }

    /// Whether anything has changed since the last save.
    public var hasChanges: Bool { _dirty }

    public func insert<T: PersistentModel>(_ model: T) {
        _register(model)
    }

    public func delete<T: PersistentModel>(_ model: T) {
        _delete(model)
    }

    public func delete<T: PersistentModel>(model: T.Type, where predicate: Predicate<T>? = nil,
                                          includeSubclasses: Bool = true) throws {
        for m in try _matching(model, predicate) { _delete(m) }
    }

    public func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        var found = try _matching(T.self, descriptor.predicate)
        if !descriptor.sortBy.isEmpty { found = found.sorted(using: descriptor.sortBy) }
        if let offset = descriptor.fetchOffset, offset > 0 { found = Array(found.dropFirst(offset)) }
        if let limit = descriptor.fetchLimit, limit >= 0 { found = Array(found.prefix(limit)) }
        return found
    }

    public func fetchCount<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> Int {
        try fetch(descriptor).count
    }

    public func fetchIdentifiers<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [PersistentIdentifier] {
        try fetch(descriptor).map(\.id)
    }

    public func model(for persistentModelID: PersistentIdentifier) -> any PersistentModel {
        guard let m = _models[persistentModelID] as? any PersistentModel else {
            fatalError("SwiftData: no model has the identifier \(persistentModelID._key)")
        }
        return m
    }

    public func registeredModel<T: PersistentModel>(for persistentModelID: PersistentIdentifier) -> T? {
        _models[persistentModelID] as? T
    }

    /// Writes every model to the store.
    public func save() throws {
        _dirty = false
        guard let url = _storeURL, _allowsSave else { return }
        var file = _StoreFile(models: [])
        for id in _order {
            guard let m = _models[id], let b = _anyBacking(m) else { continue }
            file.models.append(b._stored())
            b._changed = false
        }
        let data = try JSONEncoder().encode(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Runs the block, then saves what it changed.
    public func transaction(block: () throws -> Void) throws {
        try block()
        try save()
    }

    /// Ferry applies each change as it is made, so there is nothing to wait for.
    public func processPendingChanges() {}

    /// Forgets the changes since the last save. Ferry keeps them.
    public func rollback() {}

    // ---- inside the context ----

    func _matching<T: PersistentModel>(_ type: T.Type, _ predicate: Predicate<T>?) throws -> [T] {
        var out: [T] = []
        for id in _order {
            guard let m = _models[id] as? T else { continue }
            if let p = predicate, !(try p.evaluate(m)) { continue }
            out.append(m)
        }
        return out
    }

    func _register(_ model: AnyObject) {
        guard let b = _anyBacking(model), !b._deleted else { return }
        let id = b._id
        if _models[id] == nil {
            _models[id] = model
            _order.append(id)
            _types[id._entity] = type(of: model) as? any PersistentModel.Type
        }
        if b._context !== self {
            b._context = self
            b._adopt(model)
            // the models it points to come into the context with it
            for related in b._relatedModels() { _register(related) }
        }
        _changed()
    }

    func _delete(_ model: AnyObject) {
        guard let b = _anyBacking(model), !b._deleted else { return }
        b._deleted = true
        _models[b._id] = nil
        _order.removeAll { $0 == b._id }
        for related in b._cascadeModels() { _delete(related) }
        _changed()
    }

    func _deleteAll() {
        for m in _models.values { _anyBacking(m)?._deleted = true }
        _models = [:]
        _order = []
        _changed()
    }

    func _changed() {
        // views that listed this context's models list them again (1.433)
        _registrar.withMutation(of: self, keyPath: \._generation) { _generation &+= 1 }
        _dirty = true
        guard autosaveEnabled, !_saveScheduled, _storeURL != nil else { return }
        _saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self._saveScheduled = false
            if self._dirty { try? self.save() }
        }
    }

    func _load(schema: Schema, from url: URL?) throws {
        _storeURL = url
        // every model type the schema names, and those its relationships reach
        var pending = schema._types
        while let t = pending.popLast() {
            let name = "\(t)"
            if _types[name] != nil { continue }
            _types[name] = t
            for p in t.schemaMetadata {
                if let r = _modelType(of: type(of: p.keypath).valueType) { pending.append(r) }
            }
        }
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return }
        let data = try Data(contentsOf: url)
        guard let file = try? JSONDecoder().decode(_StoreFile.self, from: data) else {
            throw SwiftDataError.loadIssueModelContainer
        }
        for stored in file.models {
            guard let t = _types[stored.entity] else { continue }
            let model = _makeModel(t, stored)
            let id = PersistentIdentifier(_entity: stored.entity, _key: stored.id)
            _models[id] = model
            _order.append(id)
            _anyBacking(model)?._context = self
            _anyBacking(model)?._adopt(model)
        }
    }
}

func _makeModel<M: PersistentModel>(_ type: M.Type, _ stored: _StoredModel) -> AnyObject {
    M(backingData: _FerryBackingData<M>(stored))
}

/// The model type a property's value holds, for a relationship (T? or [T]).
func _modelType(of type: Any.Type) -> (any PersistentModel.Type)? {
    if let m = type as? any PersistentModel.Type { return m }
    if let o = type as? _FerryOptionalType.Type { return _modelType(of: o._wrappedType) }
    if let a = type as? _FerryArrayType.Type { return _modelType(of: a._elementType) }
    return nil
}

protocol _FerryOptionalType { static var _wrappedType: Any.Type { get } }
extension Optional: _FerryOptionalType { static var _wrappedType: Any.Type { Wrapped.self } }
protocol _FerryArrayType { static var _elementType: Any.Type { get } }
extension Array: _FerryArrayType { static var _elementType: Any.Type { Element.self } }

// ---- the store file ------------------------------------------------------------

struct _StoreFile: Codable {
    var models: [_StoredModel]
}

/// One model as saved: each value as the JSON of a one-element array, and
/// each relationship as the identifiers of the models it points to.
struct _StoredModel: Codable {
    var entity: String
    var id: String
    var values: [String: Data] = [:]
    var toOne: [String: String] = [:]
    var toMany: [String: [String]] = [:]
}

// ---- backing data --------------------------------------------------------------

/// What every Ferry backing data can do, whatever its model's type.
protocol _AnyBacking: AnyObject {
    var _id: PersistentIdentifier { get }
    var _context: ModelContext? { get set }
    var _deleted: Bool { get set }
    var _changed: Bool { get set }
    func _stored() -> _StoredModel
    func _relatedModels() -> [AnyObject]
    func _cascadeModels() -> [AnyObject]
    /// Sets, without telling the other side, one end of a relationship.
    func _linkInverse(_ name: String, to model: AnyObject, adding: Bool)
    /// Learns which model it belongs to, as the model goes into a context.
    func _adopt(_ model: AnyObject)
}

func _ferryBacking<M: PersistentModel>(_ model: M) -> _AnyBacking? {
    model.persistentBackingData as? _AnyBacking
}

func _anyBacking(_ object: AnyObject) -> _AnyBacking? {
    guard let m = object as? any PersistentModel else { return nil }
    return _ferryBacking(m)
}

/// A value as the app set it: itself, how to save it, and the models it is.
struct _Kept {
    var value: Any
    var encode: (() throws -> Data)?
    var models: [AnyObject]?
}

/// What Ferry knows of a model type's properties.
struct _ModelLayout {
    var names: [AnyKeyPath: String] = [:]
    var properties: [String: Schema.PropertyMetadata] = [:]
}

private var _layouts: [ObjectIdentifier: _ModelLayout] = [:]
private let _layoutsLock = NSLock()

func _layout<M: PersistentModel>(_ type: M.Type) -> _ModelLayout {
    _layoutsLock.lock()
    defer { _layoutsLock.unlock() }
    if let l = _layouts[ObjectIdentifier(type)] { return l }
    var l = _ModelLayout()
    for p in M.schemaMetadata {
        l.names[p.keypath] = p.name
        l.properties[p.name] = p
    }
    _layouts[ObjectIdentifier(type)] = l
    return l
}

final class _FerryBackingData<M: PersistentModel>: BackingData, _AnyBacking {
    typealias Model = M

    let _id: PersistentIdentifier
    weak var _context: ModelContext?
    var _deleted = false
    var _changed = true
    var kept: [String: _Kept] = [:]
    var saved: _StoredModel
    /// The model this backing data belongs to, once it is in a context.
    weak var selfModel: AnyObject?

    init(for modelType: M.Type) {
        let entity = "\(M.self)"
        let key = UUID().uuidString
        _id = PersistentIdentifier(_entity: entity, _key: key)
        saved = _StoredModel(entity: entity, id: key)
    }

    init(_ stored: _StoredModel) {
        _id = PersistentIdentifier(_entity: stored.entity, _key: stored.id)
        saved = stored
        _changed = false
    }

    var persistentModelID: PersistentIdentifier? { _id }
    var metadata: Any { _id }

    private func name(_ key: AnyKeyPath) -> String {
        _layout(M.self).names[key] ?? "\(key)"
    }

    private func touched() {
        _changed = true
        _context?._changed()
    }

    /// A saved model's identifier, as the model it stands for, if its
    /// context still has it.
    private func resolve(_ key: String, _ entityHint: String?) -> AnyObject? {
        guard let ctx = _context else { return nil }
        if let e = entityHint, let m = ctx._models[PersistentIdentifier(_entity: e, _key: key)] { return m }
        return ctx._models.first { $0.key._key == key }?.value
    }

    private func live(_ objects: [AnyObject]) -> [AnyObject] {
        objects.filter { !(_anyBacking($0)?._deleted ?? false) }
    }

    // ---- attributes ----

    func getValue<Value: Decodable>(forKey key: KeyPath<M, Value>) -> Value {
        let n = name(key)
        if let k = kept[n], let v = k.value as? Value { return v }
        if let data = saved.values[n], let v = try? JSONDecoder().decode([Value].self, from: data).first {
            kept[n] = _Kept(value: v, encode: nil, models: nil)
            return v
        }
        if let d = _layout(M.self).properties[n]?.defaultValue as? Value { return d }
        if let none = try? JSONDecoder().decode([Value].self, from: Data("[null]".utf8)).first { return none }
        fatalError("SwiftData: \(M.self).\(n) has no value")
    }

    func setValue<Value: Encodable>(forKey key: KeyPath<M, Value>, to newValue: Value) {
        let n = name(key)
        kept[n] = _Kept(value: newValue, encode: { try JSONEncoder().encode([newValue]) }, models: nil)
        touched()
    }

    // ---- to-one relationships ----

    func getValue<Value: PersistentModel>(forKey key: KeyPath<M, Value?>) -> Value? {
        let n = name(key)
        if let k = kept[n] {
            guard let m = k.models?.first, !(_anyBacking(m)?._deleted ?? false) else { return nil }
            return m as? Value
        }
        if let id = saved.toOne[n], let m = resolve(id, "\(Value.self)") { return m as? Value }
        return nil
    }

    func setValue<Value: PersistentModel>(forKey key: KeyPath<M, Value?>, to newValue: Value?) {
        let n = name(key)
        let old = currentModels(n)
        let models: [AnyObject] = newValue.map { [$0] } ?? []
        kept[n] = _Kept(value: newValue as Any, encode: nil, models: models)
        relink(n, old: old, new: models, target: Value.self)
        touched()
    }

    // ---- to-many relationships ----

    func getValue<Value, OtherModel>(forKey key: KeyPath<M, Value>) -> Value
        where Value: RelationshipCollection, OtherModel == Value.PersistentElement {
        let n = name(key)
        if let k = kept[n] {
            return Value(_ferryElements: live(k.models ?? []).compactMap { $0 as? Value.PersistentElement })
        }
        let hint = "\(Value.PersistentElement.self)"
        let found = (saved.toMany[n] ?? []).compactMap { resolve($0, hint) as? Value.PersistentElement }
        return Value(_ferryElements: found)
    }

    func setValue<Value, OtherModel>(forKey key: KeyPath<M, Value>, to newValue: Value)
        where Value: RelationshipCollection, OtherModel == Value.PersistentElement {
        let n = name(key)
        let old = currentModels(n)
        let models: [AnyObject] = newValue._ferryElements.map { $0 }
        kept[n] = _Kept(value: newValue, encode: nil, models: models)
        relink(n, old: old, new: models, target: Value.PersistentElement.self)
        touched()
    }

    /// The models a relationship points to now.
    private func currentModels(_ n: String) -> [AnyObject] {
        if let k = kept[n] { return live(k.models ?? []) }
        if let id = saved.toOne[n] { return resolve(id, nil).map { [$0] } ?? [] }
        return (saved.toMany[n] ?? []).compactMap { resolve($0, nil) }
    }

    /// Brings new related models into the context and points their side of
    /// the relationship back at this model.
    private func relink<T: PersistentModel>(_ n: String, old: [AnyObject], new: [AnyObject], target: T.Type) {
        if let ctx = _context { for m in new { ctx._register(m) } }
        // a model not yet in a context links its relationships when it is
        // inserted (_adopt)
        guard let me = selfModel, let inverse = inverseName(n, target) else { return }
        for m in old where !new.contains(where: { $0 === m }) {
            _anyBacking(m)?._linkInverse(inverse, to: me, adding: false)
        }
        for m in new where !old.contains(where: { $0 === m }) {
            _anyBacking(m)?._linkInverse(inverse, to: me, adding: true)
        }
    }

    func _adopt(_ model: AnyObject) {
        guard selfModel == nil else { return }
        selfModel = model
        for p in _layout(M.self).properties.values {
            guard let k = kept[p.name], let models = k.models, !models.isEmpty,
                  let t = _modelType(of: type(of: p.keypath).valueType) else { continue }
            relinkOpened(p.name, models, t)
        }
    }

    private func relinkOpened<T: PersistentModel>(_ n: String, _ models: [AnyObject], _ t: T.Type) {
        relink(n, old: [], new: models, target: t)
    }

    /// The property of T that is the other side of this model's relationship
    /// n: the one either side's @Relationship(inverse:) names, or else T's one
    /// property that holds this model's type.
    private func inverseName<T: PersistentModel>(_ n: String, _ target: T.Type) -> String? {
        let mine = _layout(M.self), theirs = _layout(T.self)
        if let r = mine.properties[n]?.metadata as? Schema.Relationship, let kp = r.inverseKeyPath,
           let name = theirs.names[kp] {
            return name
        }
        for p in theirs.properties.values {
            if let kp = (p.metadata as? Schema.Relationship)?.inverseKeyPath, mine.names[kp] == n { return p.name }
        }
        let candidates = theirs.properties.values.filter { p in
            let vt = type(of: p.keypath).valueType
            return vt == Optional<M>.self || vt == [M].self
        }
        guard candidates.count == 1, let p = candidates.first else { return nil }
        if M.self == T.self && p.name == n { return nil }
        return p.name
    }

    func _linkInverse(_ n: String, to model: AnyObject, adding: Bool) {
        let isMany = (_layout(M.self).properties[n]).map { type(of: $0.keypath).valueType is _FerryArrayType.Type } ?? false
        var models = currentModels(n)
        if isMany {
            if adding { if !models.contains(where: { $0 === model }) { models.append(model) } }
            else { models.removeAll { $0 === model } }
        } else {
            models = adding ? [model] : models.filter { $0 !== model }
        }
        // the value the property's getter casts to: T? for one, [T] for many
        kept[n] = _Kept(value: models, encode: nil, models: models)
        touched()
    }

    // ---- what the context asks ----

    func _relatedModels() -> [AnyObject] {
        kept.values.flatMap { $0.models ?? [] }
    }

    func _cascadeModels() -> [AnyObject] {
        var out: [AnyObject] = []
        for p in _layout(M.self).properties.values {
            guard let r = p.metadata as? Schema.Relationship, r.deleteRule == .cascade else { continue }
            out += currentModels(p.name)
        }
        return out
    }

    func _stored() -> _StoredModel {
        var s = saved
        for (n, k) in kept {
            if let encode = k.encode {
                if let data = try? encode() { s.values[n] = data }
                continue
            }
            guard let models = k.models else { continue }
            let ids = live(models).compactMap { _anyBacking($0)?._id._key }
            let isMany = (_layout(M.self).properties[n]).map { type(of: $0.keypath).valueType is _FerryArrayType.Type }
                ?? false
            if isMany {
                s.toMany[n] = ids
                s.toOne[n] = nil
            } else {
                s.toOne[n] = ids.first
                s.toMany[n] = nil
            }
        }
        return s
    }
}
