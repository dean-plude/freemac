// SPDX-License-Identifier: GPL-3.0-or-later
//
// Focused values (freemac 1.280, Ferry 0.103.0): what the view with the
// focus offers its window's commands and other views, as Apple's SwiftUI
// documentation describes: a view sets a value with focusedValue(_:_:),
// and @FocusedValue, @FocusedBinding and @FocusedObject read it. Ferry
// keeps the values the views last set, for the app as a whole, and reads
// them when they are asked for. Written for Ferry.

import AppKit
import Combine

/// A key a focused value is kept under, and the type of the value.
public protocol FocusedValueKey {
    associatedtype Value
}

/// The values the focused views offer, by key.
public struct FocusedValues {
    var _values: [ObjectIdentifier: Any] = [:]
    init() {}

    public subscript<Key: FocusedValueKey>(key: Key.Type) -> Key.Value? {
        get { _values[ObjectIdentifier(key)] as? Key.Value }
        set { _values[ObjectIdentifier(key)] = newValue }
    }

    /// An observable object offered by its type.
    subscript<O: ObservableObject>(_object id: _ObjectTypeID<O>) -> O? {
        get { _values[ObjectIdentifier(O.self)] as? O }
        set { _values[ObjectIdentifier(O.self)] = newValue }
    }

    /// The values last set, for the whole app.
    nonisolated(unsafe) static var current = FocusedValues()
}

/// An observable object's type, as a key path's index.
struct _ObjectTypeID<O: ObservableObject>: Hashable {}

extension ObservableObject {
    /// Where a focused object of this type is kept among the focused values.
    public static var focusedValueKey: WritableKeyPath<FocusedValues, Self?> {
        \FocusedValues.[_object: _ObjectTypeID<Self>()]
    }
}

/// The focused views' value for a key path, if one offers it.
@propertyWrapper
public struct FocusedValue<Value>: DynamicProperty {
    let keyPath: KeyPath<FocusedValues, Value?>
    public init(_ keyPath: KeyPath<FocusedValues, Value?>) { self.keyPath = keyPath }
    public var wrappedValue: Value? { FocusedValues.current[keyPath: keyPath] }

    /// Where the value comes from, for apps built to read it themselves
    /// (freemac 1.368: Ghostty's views read `content` and take the value
    /// from its second case). Ferry hands back the value as it stands now.
    @usableFromInline enum Content {
        case keyPath(KeyPath<FocusedValues, Value?>)
        case value(Value?)
    }
    @usableFromInline var content: Content { .value(wrappedValue) }
}

/// A binding a focused view offers, read and written through.
@propertyWrapper
public struct FocusedBinding<Value>: DynamicProperty {
    let keyPath: KeyPath<FocusedValues, Binding<Value>?>
    public init(_ keyPath: KeyPath<FocusedValues, Binding<Value>?>) { self.keyPath = keyPath }
    public var wrappedValue: Value? {
        get { FocusedValues.current[keyPath: keyPath]?.wrappedValue }
        nonmutating set {
            if let v = newValue { FocusedValues.current[keyPath: keyPath]?.wrappedValue = v }
        }
    }
    public var projectedValue: Binding<Value?> {
        let kp = keyPath
        return Binding<Value?>(get: { FocusedValues.current[keyPath: kp]?.wrappedValue },
                               set: { if let v = $0 { FocusedValues.current[keyPath: kp]?.wrappedValue = v } })
    }
}

/// An observable object a focused view offers. Its two stored words are
/// laid out as Mac apps built against SwiftUI expect, since they keep the
/// property in their own structures and copy it themselves (freemac 1.399:
/// CodeEdit's commands retain the first word as an object when copied).
@frozen @propertyWrapper
public struct FocusedObject<ObjectType: ObservableObject>: DynamicProperty {
    @dynamicMemberLookup public struct Wrapper {
        let root: ObjectType
        public subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, T>) -> Binding<T> {
            let o = root
            return Binding(get: { o[keyPath: keyPath] }, set: { o[keyPath: keyPath] = $0 })
        }
    }
    @usableFromInline var _object: ObjectType?
    @usableFromInline var _seed: Int
    public init() { _object = nil; _seed = 0 }
    public var wrappedValue: ObjectType? { FocusedValues.current[keyPath: ObjectType.focusedValueKey] }
    public var projectedValue: Wrapper? { wrappedValue.map { Wrapper(root: $0) } }
}

extension View {
    /// Offers a value to the focused-value readers while this view is shown.
    public func focusedValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value) -> some View {
        _wrap { n, _ in
            FocusedValues.current[keyPath: keyPath] = value
            return n
        }
    }
    public func focusedSceneValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value) -> some View {
        focusedValue(keyPath, value)
    }
    public func focusedObject<O: ObservableObject>(_ object: O) -> some View {
        focusedValue(O.focusedValueKey, object)
    }
    public func focusedSceneObject<O: ObservableObject>(_ object: O) -> some View {
        focusedValue(O.focusedValueKey, object)
    }

    /// Whether the view can take the keyboard focus; Ferry leaves AppKit's
    /// controls to decide.
    public func focusable(_ isFocusable: Bool = true) -> some View { _wrap { n, _ in n } }
    public func focusable(_ isFocusable: Bool = true, onFocusChange: @escaping (Bool) -> Void) -> some View {
        _wrap { n, _ in n }
    }
}
