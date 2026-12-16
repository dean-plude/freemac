// SPDX-License-Identifier: GPL-3.0-or-later
//
// State, bindings, observable objects and the environment (freemac 1.227),
// written for Ferry from Apple's SwiftUI documentation.
//
// A view is a value made again each time its parent's body runs, so what a
// @State holds can't live in it. Each property wrapper here holds a small
// object; before a view's body runs, Ferry finds those objects with Mirror
// and points each at the storage kept for that place in the tree (a Slot),
// made the first time with the value the view started with. Changing it
// marks the window's content as needing its bodies run again.

import AppKit
import Observation

/// What a property wrapper in a view needs before its body runs.
public protocol DynamicProperty {
    static func _makeProperty<V>(in buffer: inout _DynamicPropertyBuffer, container: _GraphValue<V>,
                                 fieldOffset: Int, inputs: inout _GraphInputs)
    static var _propertyBehaviors: UInt32 { get }
    mutating func update()
    /// How much room the property's storage takes, if it says (macOS 26).
    static var _propertyStorageSize: Int? { get }
}

extension DynamicProperty {
    public static var _propertyStorageSize: Int? { nil }
}

extension DynamicProperty {
    public mutating func update() {}
}

/// Attached to the storage for its place in the tree; internal to Ferry.
/// A view's property wrappers are laid out as on a Mac (freemac 1.279), so
/// an app built for a Mac makes them itself; Ferry fills in where each
/// keeps its value in the view's own copy before its body runs, as a Mac's
/// SwiftUI does.
protocol _AttachableProperty {
    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext)
}

extension _AttachableProperty {
    /// Writes this property where its field is, in a view's copy.
    func _store(at p: UnsafeMutableRawPointer) { p.assumingMemoryBound(to: Self.self).pointee = self }
}

/// Where something a property wrapper keeps lives, and who to tell when it changes.
final class Slot {
    var values: [Int: AnyObject] = [:]
    var tokens: [Int: AnyObject] = [:]
    var appeared = false
}

open class AnyLocationBase {
    init() {}
}

/// Where a @State's value is, once the view is in place.
open class AnyLocation<Value>: AnyLocationBase, @unchecked Sendable {
    override init() { super.init() }
    func get() -> Value { fatalError("\(Self.self) has no value") }
    func set(_ value: Value) {}
}

/// Somewhere a value lives: a @State's storage, or a binding's.
final class StateLocation<Value>: AnyLocation<Value> {
    var value: Value
    var onChange: [() -> Void] = []
    init(_ value: Value) { self.value = value }
    override func get() -> Value { value }
    override func set(_ v: Value) {
        // Views live on the main thread; a change made elsewhere (in a
        // task's action, say) is made there, as SwiftUI's state may be set
        // from any thread.
        guard Thread.isMainThread else {
            let box = _Unchecked(v)
            DispatchQueue.main.async { self.set(box.value) }
            return
        }
        // Set to what it already is, nothing changes, as SwiftUI does for a
        // value it can compare: Ice sets its state from a preference on
        // every pass, and each set ran the bodies again (freemac 1.293).
        if _sameValue(value, v) { return }
        if _traceInvalidate { fputs("swiftui: state \(Value.self) set: \(String(describing: v).prefix(200))\n", stderr) }
        value = v
        for f in onChange { f() }
    }
}

/// Whether two values are the same: equal, for a type that is Equatable;
/// the same bytes, for plain data such as a tuple of numbers, as SwiftUI
/// compares them (Ice sets a (lower:, upper:) pair to zero many times a
/// second); false for anything else, which can't be compared.
func _sameValue<T>(_ a: T, _ b: T) -> Bool {
    if let e = a as? any Equatable { return _equalTo(e, b) }
    guard _isPOD(T.self) else { return false }
    return withUnsafeBytes(of: a) { x in withUnsafeBytes(of: b) { y in x.elementsEqual(y) } }
}
private func _equalTo<E: Equatable>(_ a: E, _ b: Any) -> Bool {
    guard let b = b as? E else { return false }
    return a == b
}

/// A value handed to the main thread as it is.
struct _Unchecked<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// A value a view owns and changes, kept while the view stays in place.
/// As on a Mac it holds the value it starts with and, once the view is in
/// place, where the value is kept; until then it is read as it started and
/// setting it does nothing.
@frozen @propertyWrapper
public struct State<Value>: DynamicProperty, _AttachableProperty {
    @usableFromInline var _value: Value
    @usableFromInline var _location: AnyLocation<Value>?

    public init(wrappedValue value: Value) { _value = value; _location = nil }
    @_alwaysEmitIntoClient public init(initialValue value: Value) { _value = value; _location = nil }

    var location: StateLocation<Value>? { _location.map { unsafeDowncast($0, to: StateLocation<Value>.self) } }

    public var wrappedValue: Value {
        get { location?.value ?? _value }
        nonmutating set { location?.set(newValue) }
    }

    public var projectedValue: Binding<Value> {
        guard let loc = location else { return .constant(_value) }
        return Binding(_location: loc)
    }

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        if let kept = slot.values[key] as? StateLocation<Value> {
            _location = kept
        } else {
            let loc = StateLocation(_value)
            slot.values[key] = loc
            if let host = cx.hostIfAny { loc.onChange.append { [weak host] in host?.invalidate() } }
            _location = loc
        }
    }
}

extension State where Value: ExpressibleByNilLiteral {
    public init() { self.init(wrappedValue: nil) }
}

/// What goes with a change, such as the animation to show it with. As on
/// a Mac it is a list of values kept in one reference (freemac 1.279).
@frozen public struct Transaction {
    @usableFromInline var plist: PropertyList
    @inlinable public init() { plist = PropertyList() }
}

/// Values kept by key, as a transaction's are.
@usableFromInline @frozen struct PropertyList {
    @usableFromInline var elements: AnyObject?
    @inlinable init() { elements = nil }
    /// Its values, by name (Ferry's own way of keeping them).
    var values: [String: Any] {
        get { (elements as? _PropertyListValues)?.values ?? [:] }
        set { elements = _PropertyListValues(newValue) }
    }
}

final class _PropertyListValues {
    let values: [String: Any]
    init(_ values: [String: Any]) { self.values = values }
}

/// Reads and writes a value that lives somewhere else. As on a Mac it holds
/// where the value is, with the value as it was when the binding was made
/// (freemac 1.279).
@frozen @propertyWrapper @dynamicMemberLookup
public struct Binding<Value> {
    public var transaction: Transaction
    @usableFromInline var location: AnyLocation<Value>
    @usableFromInline var _value: Value

    init(_location location: AnyLocation<Value>) {
        transaction = Transaction()
        self.location = location
        _value = location.get()
    }

    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
        self.init(_location: FunctionalLocation(get, set))
    }
    public init(get: @escaping () -> Value, set: @escaping (Value, Transaction) -> Void) {
        self.init(_location: FunctionalLocation(get, { set($0, Transaction()) }))
    }

    public static func constant(_ value: Value) -> Binding<Value> {
        Binding(_location: ConstantLocation(value))
    }

    public var wrappedValue: Value {
        get { location.get() }
        nonmutating set { location.set(newValue) }
    }

    public var projectedValue: Binding<Value> { self }

    public init(projectedValue: Binding<Value>) { self = projectedValue }

    public subscript<T>(dynamicMember keyPath: WritableKeyPath<Value, T>) -> Binding<T> {
        Binding<T>(_location: ProjectedLocation(location, keyPath))
    }

    public func transaction(_ transaction: Transaction) -> Binding<Value> {
        var b = self
        b.transaction = transaction
        return b
    }
}

/// A binding's value got and set by closures.
final class FunctionalLocation<Value>: AnyLocation<Value> {
    let getter: () -> Value
    let setter: (Value) -> Void
    init(_ get: @escaping () -> Value, _ set: @escaping (Value) -> Void) { getter = get; setter = set }
    override func get() -> Value { getter() }
    override func set(_ v: Value) { setter(v) }
}

/// A value that never changes.
final class ConstantLocation<Value>: AnyLocation<Value> {
    let value: Value
    init(_ value: Value) { self.value = value }
    override func get() -> Value { value }
    override func set(_ v: Value) {}
}

/// Part of another location's value.
final class ProjectedLocation<Base, Value>: AnyLocation<Value> {
    let base: AnyLocation<Base>
    let keyPath: WritableKeyPath<Base, Value>
    init(_ base: AnyLocation<Base>, _ keyPath: WritableKeyPath<Base, Value>) { self.base = base; self.keyPath = keyPath }
    override func get() -> Value { base.get()[keyPath: keyPath] }
    override func set(_ v: Value) { var b = base.get(); b[keyPath: keyPath] = v; base.set(b) }
}

// ---- observable objects ------------------------------------------------------------
//
// ObservableObject, @Published and their publisher are Combine's
// (swift/Combine, freemac 1.230), as on a Mac; views follow an object by
// subscribing to its objectWillChange.

@frozen @propertyWrapper
public struct ObservedObject<ObjectType: ObservableObject>: DynamicProperty, _AttachableProperty {
    /// Lets a view make bindings to its object's properties: $model.name.
    @dynamicMemberLookup @frozen public struct Wrapper {
        let root: ObjectType
        init(root: ObjectType) { self.root = root }
        public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, Subject>) -> Binding<Subject> {
            let o = root
            return Binding(get: { o[keyPath: keyPath] }, set: { o[keyPath: keyPath] = $0 })
        }
    }

    @usableFromInline var _seed = 0
    public var wrappedValue: ObjectType
    public init(wrappedValue: ObjectType) { self.wrappedValue = wrappedValue }
    @_alwaysEmitIntoClient public init(initialValue: ObjectType) { self.init(wrappedValue: initialValue) }

    public var projectedValue: Wrapper { Wrapper(root: wrappedValue) }

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        follow(wrappedValue, slot: slot, key: key, cx: cx)
    }
}

func follow(_ object: any ObservableObject, slot: Slot, key: Int, cx: ResolveContext) {
    if let kept = slot.tokens[key] as? (AnyObject, AnyCancellable), kept.0 === object { return }
    guard let host = cx.hostIfAny else { return }
    let token = willChange(object) { [weak host] in host?.invalidate() }
    slot.tokens[key] = (object, token) as AnyObject
    slot.values[-key - 1] = token
}

private func willChange<O: ObservableObject>(_ o: O, _ f: @escaping () -> Void) -> AnyCancellable {
    o.objectWillChange.sink { _ in f() }
}

final class ObjectBox<O> {
    let object: O
    init(_ object: O) { self.object = object }
}

/// An observable object a view makes once and keeps. As on a Mac it holds
/// how to make the object until the view is in place, and the object after.
@frozen @propertyWrapper
public struct StateObject<ObjectType: ObservableObject>: DynamicProperty, _AttachableProperty {
    @usableFromInline @frozen enum Storage {
        case initially(() -> ObjectType)
        case object(ObservedObject<ObjectType>)
    }
    @usableFromInline var storage: Storage

    @inlinable public init(wrappedValue thunk: @autoclosure @escaping () -> ObjectType) { storage = .initially(thunk) }

    public var wrappedValue: ObjectType {
        switch storage {
        case .initially(let thunk): return thunk()
        case .object(let o): return o.wrappedValue
        }
    }

    public var projectedValue: ObservedObject<ObjectType>.Wrapper { ObservedObject(wrappedValue: wrappedValue).projectedValue }

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        let object: ObjectType
        if let kept = slot.values[key] as? ObjectBox<ObjectType> {
            object = kept.object
        } else {
            object = wrappedValue
            slot.values[key] = ObjectBox(object)
        }
        storage = .object(ObservedObject(wrappedValue: object))
        follow(object, slot: slot, key: key, cx: cx)
    }
}

// ---- the environment ----------------------------------------------------------------

/// A value views inherit from the views around them.
public protocol EnvironmentKey {
    associatedtype Value
    static var defaultValue: Value { get }
    /// Whether two values are the same, so views that read it need not change.
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool
}

/// The values a view inherits.
public struct EnvironmentValues {
    var values: [ObjectIdentifier: Any] = [:]
    var objects: [ObjectIdentifier: AnyObject] = [:]
    public init() {}

    public subscript<K: EnvironmentKey>(key: K.Type) -> K.Value {
        get { values[ObjectIdentifier(key)] as? K.Value ?? K.defaultValue }
        set { values[ObjectIdentifier(key)] = newValue }
    }
}

public enum ColorScheme: Hashable, Sendable { case light, dark }

private struct ColorSchemeKey: EnvironmentKey { static let defaultValue = ColorScheme.light }
private struct IsEnabledKey: EnvironmentKey { static let defaultValue = true }
private struct FontKey: EnvironmentKey { static let defaultValue: Font? = nil }
private struct ForegroundKey: EnvironmentKey { static let defaultValue: Color? = nil }
private struct DismissKey: EnvironmentKey { static let defaultValue = DismissAction(close: {}) }

extension EnvironmentValues {
    public var colorScheme: ColorScheme {
        get { self[ColorSchemeKey.self] }
        set { self[ColorSchemeKey.self] = newValue }
    }
    /// Whether something has set the colour scheme, rather than it being
    /// left to the window it is shown in (1.434).
    var _setsColorScheme: Bool { values[ObjectIdentifier(ColorSchemeKey.self)] != nil }
    public var isEnabled: Bool {
        get { self[IsEnabledKey.self] }
        set { self[IsEnabledKey.self] = newValue }
    }
    public var font: Font? {
        get { self[FontKey.self] }
        set { self[FontKey.self] = newValue }
    }
    var foreground: Color? {
        get { self[ForegroundKey.self] }
        set { self[ForegroundKey.self] = newValue }
    }
    public var dismiss: DismissAction {
        get { self[DismissKey.self] }
        set { self[DismissKey.self] = newValue }
    }
}

/// Closes the window a view is in.
public struct DismissAction {
    let close: () -> Void
    public func callAsFunction() { close() }
}

/// Reads a value from the environment. As on a Mac it holds the value's
/// key path until the view is in place, and the value after.
@frozen @propertyWrapper
public struct Environment<Value>: DynamicProperty, _AttachableProperty {
    @usableFromInline @frozen enum Content {
        case keyPath(KeyPath<EnvironmentValues, Value>)
        case value(Value)
    }
    @usableFromInline var content: Content

    @inlinable public init(_ keyPath: KeyPath<EnvironmentValues, Value>) { content = .keyPath(keyPath) }
    /// Reads the observable object of this type that a view around this
    /// one put in the environment; there must be one (freemac 1.282).
    @available(macOS 14, *)
    public init(_ objectType: Value.Type) where Value: AnyObject, Value: Observable {
        content = .keyPath(\EnvironmentValues.[_observable: ObjectIdentifier(objectType)])
    }

    @inlinable public var wrappedValue: Value {
        switch content {
        case .value(let value): return value
        case .keyPath(let keyPath): return EnvironmentValues()[keyPath: keyPath]
        }
    }

    @usableFromInline func error() -> Never { fatalError("Reading Environment<\(Value.self)> outside of a view's body") }

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        if case .keyPath(let k) = content { content = .value(cx.environment[keyPath: k]) }
    }
}

/// An observable object put in the environment by a view around this one.
@frozen @propertyWrapper
public struct EnvironmentObject<ObjectType: ObservableObject>: DynamicProperty, _AttachableProperty {
    /// Lets a view make bindings to its object's properties.
    @dynamicMemberLookup @frozen public struct Wrapper {
        let root: ObjectType
        public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, Subject>) -> Binding<Subject> {
            let o = root
            return Binding(get: { o[keyPath: keyPath] }, set: { o[keyPath: keyPath] = $0 })
        }
    }

    @inlinable public var wrappedValue: ObjectType {
        guard let store = _store else { error() }
        return store
    }
    @usableFromInline var _store: ObjectType?
    @usableFromInline var _seed: Int = 0

    public var projectedValue: Wrapper {
        guard let store = _store else { error() }
        return Wrapper(root: store)
    }

    @usableFromInline func error() -> Never {
        fatalError("No ObservableObject of type \(ObjectType.self) found; a view around this one should give it with .environmentObject")
    }

    public init() {}

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        _store = cx.environment.objects[ObjectIdentifier(ObjectType.self)] as? ObjectType
        if let o = _store { follow(o, slot: slot, key: key, cx: cx) }
    }
}

extension ObservableObject {
    /// Where the environment keeps an object of this type.
    public static var environmentStore: WritableKeyPath<EnvironmentValues, Self?> {
        \EnvironmentValues.[_objectOfType: ObjectIdentifier(Self.self)]
    }
}

extension EnvironmentValues {
    subscript<O>(_objectOfType id: ObjectIdentifier) -> O? {
        get { objects[id] as? O }
        set { objects[id] = newValue.map { $0 as AnyObject } }
    }
}

/// A value saved in the user's defaults, under a key. As on a Mac it is
/// just where the value is (freemac 1.279): the defaults themselves, read
/// each time, so every view and object using the key sees the same value.
@frozen @propertyWrapper
public struct AppStorage<Value>: DynamicProperty, _AttachableProperty {
    @usableFromInline var location: AnyLocation<Value>

    init(_ value: Value, _ key: String, _ store: NSUserDefaults?, read: @escaping (Any?) -> Value?, save: @escaping (Value) -> Any?) {
        location = AppStorageLocation(value, key, store ?? .standard, read: read, save: save)
    }
    var storage: AppStorageLocation<Value> { unsafeDowncast(location, to: AppStorageLocation<Value>.self) }

    public var wrappedValue: Value {
        get { storage.value }
        nonmutating set { storage.set(newValue) }
    }

    public var projectedValue: Binding<Value> {
        Binding(_location: storage)
    }

    /// In an observable object, setting the value also says that the
    /// object is about to change, so views reading it update.
    public static subscript<Owner: AnyObject>(
        _enclosingInstance object: Owner,
        wrapped wrappedKeyPath: ReferenceWritableKeyPath<Owner, Value>,
        storage storageKeyPath: ReferenceWritableKeyPath<Owner, AppStorage<Value>>
    ) -> Value {
        get { object[keyPath: storageKeyPath].wrappedValue }
        set {
            _sendObjectWillChange(object)
            object[keyPath: storageKeyPath].wrappedValue = newValue
        }
    }

    /// (Nothing to keep: the value is in the defaults.)
    mutating func _attach(to slot: Slot, key k: Int, cx: ResolveContext) {}
}

/// A key in the user's defaults, as an AppStorage reads and writes it.
final class AppStorageLocation<Value>: AnyLocation<Value> {
    let initial: Value
    let key: String
    let store: NSUserDefaults
    let read: (Any?) -> Value?
    let save: (Value) -> Any?
    init(_ initial: Value, _ key: String, _ store: NSUserDefaults, read: @escaping (Any?) -> Value?, save: @escaping (Value) -> Any?) {
        self.initial = initial
        self.key = key
        self.store = store
        self.read = read
        self.save = save
    }
    var value: Value { read(store.object(forKey: key)) ?? initial }
    override func get() -> Value { value }
    override func set(_ v: Value) {
        guard Thread.isMainThread else {
            let box = _Unchecked(v)
            DispatchQueue.main.async { self.set(box.value) }
            return
        }
        if let o = save(v) { store.set(o as AnyObject, forKey: key) } else { store.removeObject(forKey: key) }
        _appStorageChanged(key)
    }
}

/// Every window's views are worked out again when a key is set: on a Mac a
/// view sees the change whether it reads the key itself or through an
/// object or a binding (freemac 1.279).
func _appStorageChanged(_ key: String) {
    for w in HostCore.all { w.core?.invalidate() }
}

extension AppStorage {
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value == Bool {
        self.init(wrappedValue, key, store, read: { $0 as? Bool }, save: { $0 })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value == Int {
        self.init(wrappedValue, key, store, read: { ($0 as? Int) ?? ($0 as? NSNumber)?.integerValue }, save: { $0 })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value == Double {
        self.init(wrappedValue, key, store, read: { ($0 as? Double) ?? ($0 as? NSNumber)?.doubleValue }, save: { $0 })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value == String {
        self.init(wrappedValue, key, store, read: { $0 as? String }, save: { $0 })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value == URL {
        self.init(wrappedValue, key, store, read: { ($0 as? String).flatMap { URL(string: $0) } }, save: { $0.absoluteString })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value == Data {
        self.init(wrappedValue, key, store, read: { $0 as? Data }, save: { $0 })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == Int {
        self.init(wrappedValue, key, store, read: { ($0 as? Int).flatMap { Value(rawValue: $0) } }, save: { $0.rawValue })
    }
    public init(wrappedValue: Value, _ key: String, store: NSUserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == String {
        self.init(wrappedValue, key, store, read: { ($0 as? String).flatMap { Value(rawValue: $0) } }, save: { $0.rawValue })
    }
}

extension AppStorage where Value: ExpressibleByNilLiteral {
    public init(_ key: String, store: NSUserDefaults? = nil) where Value == Bool? {
        self.init(nil, key, store, read: { $0 as? Bool }, save: { $0 })
    }
    public init(_ key: String, store: NSUserDefaults? = nil) where Value == Int? {
        self.init(nil, key, store, read: { $0 as? Int }, save: { $0 })
    }
    public init(_ key: String, store: NSUserDefaults? = nil) where Value == Double? {
        self.init(nil, key, store, read: { $0 as? Double }, save: { $0 })
    }
    public init(_ key: String, store: NSUserDefaults? = nil) where Value == String? {
        self.init(nil, key, store, read: { $0 as? String }, save: { $0 })
    }
    public init(_ key: String, store: NSUserDefaults? = nil) where Value == Data? {
        self.init(nil, key, store, read: { $0 as? Data }, save: { $0 })
    }
    public init(_ key: String, store: NSUserDefaults? = nil) where Value == URL? {
        self.init(nil, key, store, read: { ($0 as? String).flatMap { URL(string: $0) } }, save: { $0?.absoluteString })
    }
}
