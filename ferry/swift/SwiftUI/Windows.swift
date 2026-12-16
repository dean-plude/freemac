// SPDX-License-Identifier: GPL-3.0-or-later
// Windows opened for a value (freemac 1.435): a WindowGroup(for:) shows
// one window for each value the app opens with openWindow(value:), its
// content given a binding to that value. Opening the same value again
// brings its window to the front, and dismissWindow(value:) closes it, as
// on a Mac. Apps open a document, a note or a photo in a window of its own
// this way.

import Foundation

/// A window's content for the value it was opened for.
public struct PresentedWindowContent<Data: Decodable & Encodable & Hashable, Content: View>: View {
    @State var _value: Data?
    let _make: (Binding<Data?>) -> Content
    init(value: Data?, make: @escaping (Binding<Data?>) -> Content) {
        __value = State(initialValue: value)
        _make = make
    }
    public var body: some View {
        let state = $_value
        return _make(Binding(get: { state.wrappedValue }, set: { new in
            let old = state.wrappedValue
            state.wrappedValue = new
            // the window is now the one for its new value
            if old != new { _valueWindowMoved(old.map { AnyHashable($0) }, new.map { AnyHashable($0) }) }
        }))
    }
}

/// Tells the app a window opened for one value now shows another; App.swift
/// sets it once the scenes are known.
nonisolated(unsafe) var _valueWindowMoved: (AnyHashable?, AnyHashable?) -> Void = { _, _ in }

extension WindowGroup {
    init<D: Decodable & Encodable & Hashable, C: View>(_title title: String, id: String?, for type: D.Type,
                                                      make: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.title = title
        self.id = id
        self.content = PresentedWindowContent(value: nil, make: make)
        _valueType = ObjectIdentifier(D.self)
        _contentFor = { value in PresentedWindowContent(value: value?.base as? D, make: make) }
    }

    public init<D: Decodable & Encodable & Hashable, C: View>(for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: "", id: nil, for: type, make: content)
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(id: String, for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: "", id: id, for: type, make: content)
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(_ title: Text, id: String, for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: title.string, id: id, for: type, make: content)
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: Text(titleKey).string, id: nil, for: type, make: content)
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, id: String, for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: Text(titleKey).string, id: id, for: type, make: content)
    }
    @_disfavoredOverload
    public init<S: StringProtocol, D: Decodable & Encodable & Hashable, C: View>(_ title: S, for type: D.Type,
                                                                                @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: String(title), id: nil, for: type, make: content)
    }
    @_disfavoredOverload
    public init<S: StringProtocol, D: Decodable & Encodable & Hashable, C: View>(_ title: S, id: String, for type: D.Type,
                                                                                @ViewBuilder content: @escaping (Binding<D?>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: String(title), id: id, for: type, make: content)
    }

    // with a value for a window opened without one, as File > New Window does

    init<D: Decodable & Encodable & Hashable, C: View>(_title title: String, id: String?, for type: D.Type,
                                                      defaultValue: @escaping () -> D,
                                                      content: @escaping (Binding<D>) -> C)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: title, id: id, for: type) { (b: Binding<D?>) -> C in
            content(Binding(get: { b.wrappedValue ?? defaultValue() }, set: { b.wrappedValue = $0 }))
        }
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D>) -> C,
                                                             defaultValue: @escaping () -> D)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: "", id: nil, for: type, defaultValue: defaultValue, content: content)
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(id: String, for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D>) -> C,
                                                             defaultValue: @escaping () -> D)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: "", id: id, for: type, defaultValue: defaultValue, content: content)
    }
    public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, for type: D.Type,
                                                             @ViewBuilder content: @escaping (Binding<D>) -> C,
                                                             defaultValue: @escaping () -> D)
        where Content == PresentedWindowContent<D, C> {
        self.init(_title: Text(titleKey).string, id: nil, for: type, defaultValue: defaultValue, content: content)
    }
}
