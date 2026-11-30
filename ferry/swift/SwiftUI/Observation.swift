// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftUI with Observation (freemac 1.282), as macOS 14 declares it and
// Maccy uses it, written for Ferry from Apple's SwiftUI documentation:
//   - a view's body is run inside withObservationTracking, so when an
//     @Observable object's property that the body read changes, the
//     window's views are brought up to date, as on a Mac;
//   - @Bindable, which makes bindings to an observable object's properties;
//   - Environment(Model.self) and .environment(model), which hand an
//     observable object down to the views inside;
//   - LazyState, the storage newer SDKs give a @State whose first value is
//     made only once the view is in place.
import AppKit
import Observation

// ---- following what a body reads

/// A host, held weakly, that a change seen on another thread is sent to.
final class _ObservedHost: @unchecked Sendable {
    weak var host: HostCore?
    init(_ host: HostCore?) { self.host = host }
    func changed() {
        if Thread.isMainThread { host?.invalidate(); return }
        DispatchQueue.main.async { self.host?.invalidate() }
    }
}

/// A body, with what it reads of observable objects followed: when any of
/// it changes, the host runs its bodies again.
func _observingBody<V: View>(_ view: V, host: HostCore?) -> V.Body {
    _observing(host: host) { view.body }
}

/// Runs work with what it reads of observable objects followed, as
/// _observingBody does. A body's views are resolved inside it too, so what
/// a ForEach's rows or a layout's children read is followed, as on a Mac
/// (freemac 1.288: CotEditor's status bar counts are read in a ForEach).
func _observing<T>(host: HostCore?, _ work: () -> T) -> T {
    if #available(macOS 14, *) {
        let watcher = _ObservedHost(host)
        return withObservationTracking { work() } onChange: { watcher.changed() }
    }
    return work()
}

// ---- @Bindable

/// Makes bindings to the properties of an observable object: $model.name.
/// Not frozen, as on a Mac: an app keeps one wherever SwiftUI says, and
/// gets one back through memory, not in a register. macOS 14's, as on a
/// Mac: so a view's memberwise init takes the object itself.
@available(macOS 14, *)
@propertyWrapper @dynamicMemberLookup
public struct Bindable<Value> {
    public var wrappedValue: Value
    public var projectedValue: Bindable<Value> { self }
    init(_ferry value: Value) { wrappedValue = value }
    // As on a Mac: there for any value, so a view's memberwise init takes
    // the object itself, but only an Observable object's (below) can be used
    @available(*, unavailable, message: "The wrapped value must be an object that conforms to Observable")
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    @available(*, unavailable, message: "The wrapped value must be an object that conforms to Observable")
    public init(projectedValue: Bindable<Value>) { self = projectedValue }
}

@available(macOS 14, *)
extension Bindable where Value: AnyObject, Value: Observable {
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public init(_ wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public init(projectedValue: Bindable<Value>) { self = projectedValue }
}

@available(macOS 14, *)
extension Bindable where Value: AnyObject {
    public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>) -> Binding<Subject> {
        let object = wrappedValue
        return Binding(get: { object[keyPath: keyPath] }, set: { object[keyPath: keyPath] = $0 })
    }
}

@available(macOS 14, *)
extension Bindable: Identifiable where Value: Identifiable {
    public var id: Value.ID { wrappedValue.id }
}

@available(macOS 14, *)
extension Bindable: @unchecked Sendable where Value: Sendable {}

// ---- observable objects in the environment

@available(macOS 14, *)
extension Environment {
    /// Reads the observable object of this type, or nil if there is none.
    public init<T: AnyObject & Observable>(_ objectType: T.Type) where Value == T? {
        content = .keyPath(\EnvironmentValues.[_objectOfType: ObjectIdentifier(objectType)])
    }
}

extension EnvironmentValues {
    subscript<O>(_observable id: ObjectIdentifier) -> O {
        guard let o = objects[id] as? O else {
            fatalError("No Observable object of type \(O.self) found; a view around this one should give it with .environment")
        }
        return o
    }
}

extension View {
    /// Hands an observable object down to the views inside, which read it
    /// with @Environment(Model.self).
    @available(macOS 14, *)
    public func environment<T: AnyObject & Observable>(_ object: T?) -> some View {
        _environment { $0.objects[ObjectIdentifier(T.self)] = object.map { $0 as AnyObject } }
    }
}

extension Scene {
    /// Hands an observable object down to the scene's views.
    @available(macOS 14, *)
    public func environment<T: AnyObject & Observable>(_ object: T?) -> some Scene {
        _ModifiedScene(base: self) { s in
            let content = s.content
            s.content = { _AnyContent(view: content()).environment(object) }
        }
    }
}

// ---- LazyState

/// A value a view owns, whose first value is made once the view is in
/// place: what a @State is kept as by newer SDKs. As on a Mac it holds how
/// to make the value (or the value an app put there) and, once the view is
/// in place, where the value is kept.
@frozen @propertyWrapper
public struct LazyState<Value>: DynamicProperty, _AttachableProperty {
    @usableFromInline enum Storage {
        case thunk(() -> Value)
        case value(Value)
    }
    @usableFromInline var storage: Storage
    @usableFromInline var _location: AnyObject?

    public init(wrappedValue thunk: @escaping @autoclosure () -> Value) {
        storage = .thunk(thunk)
        _location = nil
    }

    var location: StateLocation<Value>? { _location as? StateLocation<Value> }

    var initialValue: Value {
        switch storage {
        case .value(let v): return v
        case .thunk(let make): return make()
        }
    }

    public var wrappedValue: Value {
        get { location?.value ?? initialValue }
        nonmutating set { location?.set(newValue) }
    }

    public var projectedValue: Binding<Value> {
        guard let loc = location else { return .constant(initialValue) }
        return Binding(_location: loc)
    }

    mutating func _attach(to slot: Slot, key: Int, cx: ResolveContext) {
        if let kept = slot.values[key] as? StateLocation<Value> {
            _location = kept
        } else {
            let loc = StateLocation(initialValue)
            slot.values[key] = loc
            if let host = cx.hostIfAny { loc.onChange.append { [weak host] in host?.invalidate() } }
            _location = loc
        }
    }
}
