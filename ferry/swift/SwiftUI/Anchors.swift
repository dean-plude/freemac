// SPDX-License-Identifier: GPL-3.0-or-later
// Anchors and the preferences that carry them (freemac 1.434): a view
// passes up where it is, as an anchor, and a view around it draws over or
// under itself from that value, turned into its own coordinates by a
// GeometryReader. Apps draw a selection's highlight, a callout's arrow or
// an underline that follows the chosen tab this way.

import AppKit

/// A key's value as a node's views pass it up, put together with the key's
/// reduce; whether any passed one; and, when asked, the values taken off
/// the views, for a modifier that passes up its own in their place.
func _collectPreference<K: PreferenceKey>(_ key: K.Type, in n: RNode, removing: Bool = false) -> (K.Value, Bool) {
    var value = K.defaultValue
    var first = true
    let id = ObjectIdentifier(K.self)
    _eachNode(n) { node in
        guard let v = node.preferences[id] as? K.Value else { return }
        if first { value = v; first = false } else { K.reduce(value: &value) { v } }
        if removing { node.preferences[id] = nil }
    }
    return (value, !first)
}

/// Passes up an anchor made from where the view is.
@frozen public struct _AnchorWritingModifier<A, Key: PreferenceKey>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var anchor: Anchor<A>.Source
    public var transform: (Anchor<A>) -> Key.Value
    @inlinable public init(anchor: Anchor<A>.Source, transform: @escaping (Anchor<A>) -> Key.Value) {
        self.anchor = anchor; self.transform = transform
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let frame = _anchorFrame(cx, n)
        n.preferences[ObjectIdentifier(Key.self)] = transform(Anchor(_box: anchor.box.made(at: frame)))
        return n
    }
}

/// Changes what the view passes up for a key with an anchor made from where it is.
@frozen public struct _AnchorTransformModifier<A, Key: PreferenceKey>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var anchor: Anchor<A>.Source
    public var transform: (inout Key.Value, Anchor<A>) -> Void
    @inlinable public init(anchor: Anchor<A>.Source, transform: @escaping (inout Key.Value, Anchor<A>) -> Void) {
        self.anchor = anchor; self.transform = transform
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let frame = _anchorFrame(cx, n)
        var (value, _) = _collectPreference(Key.self, in: n, removing: true)
        transform(&value, Anchor(_box: anchor.box.made(at: frame)))
        n.preferences[ObjectIdentifier(Key.self)] = value
        return n
    }
}

/// The frame an anchor made here reads, kept from one pass to the next and
/// told where the view is each layout.
private func _anchorFrame(_ cx: ResolveContext, _ n: RNode) -> _AnchorFrame {
    let slot = cx.host.slot(cx.path)
    cx.host.visited.insert(cx.path)
    let frame = (slot.values[-11] as? _AnchorFrame) ?? _AnchorFrame()
    slot.values[-11] = frame
    _whenPlaced(n) { [weak host = cx.host] r in
        if r != frame.rect {
            frame.rect = r
            if frame.read { host?.invalidate() }
        }
    }
    return frame
}

/// Changes the value the view passes up for a key.
@frozen public struct _PreferenceTransformModifier<Key: PreferenceKey>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var transform: (inout Key.Value) -> Void
    @inlinable public init(transform: @escaping (inout Key.Value) -> Void) { self.transform = transform }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        var (value, _) = _collectPreference(Key.self, in: n, removing: true)
        transform(&value)
        n.preferences[ObjectIdentifier(Key.self)] = value
        return n
    }
}

/// A view drawn over or under this one, made from what this one passes up.
@frozen public struct _PreferenceLayerModifier<Key: PreferenceKey, Layer: View>: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var alignment: Alignment
    public var behind: Bool
    public var transform: (Key.Value) -> Layer
    @inlinable public init(alignment: Alignment, behind: Bool, transform: @escaping (Key.Value) -> Layer) {
        self.alignment = alignment; self.behind = behind; self.transform = transform
    }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let (value, _) = _collectPreference(Key.self, in: n)
        let layer = _layer(cx.child(behind ? "background" : "overlay").resolve(transform(value)), alignment)
        return behind ? RNode(.layered(primary: 1, alignment: alignment), children: [layer, n])
                      : RNode(.layered(primary: 0, alignment: alignment), children: [n, layer])
    }
}

extension View {
    public func anchorPreference<A, K: PreferenceKey>(key: K.Type = K.self, value: Anchor<A>.Source,
                                                      transform: @escaping (Anchor<A>) -> K.Value) -> some View {
        modifier(_AnchorWritingModifier<A, K>(anchor: value, transform: transform))
    }
    public func transformAnchorPreference<A, K: PreferenceKey>(key: K.Type = K.self, value: Anchor<A>.Source,
                                                               transform: @escaping (inout K.Value, Anchor<A>) -> Void) -> some View {
        modifier(_AnchorTransformModifier<A, K>(anchor: value, transform: transform))
    }
    public func transformPreference<K: PreferenceKey>(_ key: K.Type = K.self,
                                                      _ callback: @escaping (inout K.Value) -> Void) -> some View {
        modifier(_PreferenceTransformModifier<K>(transform: callback))
    }
    public func overlayPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type = K.self,
                                                                  @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View {
        modifier(_PreferenceLayerModifier<K, V>(alignment: .center, behind: false, transform: transform))
    }
    public func overlayPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type, alignment: Alignment,
                                                                  @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View {
        modifier(_PreferenceLayerModifier<K, V>(alignment: alignment, behind: false, transform: transform))
    }
    public func backgroundPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type = K.self,
                                                                     @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View {
        modifier(_PreferenceLayerModifier<K, V>(alignment: .center, behind: true, transform: transform))
    }
    public func backgroundPreferenceValue<K: PreferenceKey, V: View>(_ key: K.Type, alignment: Alignment,
                                                                     @ViewBuilder _ transform: @escaping (K.Value) -> V) -> some View {
        modifier(_PreferenceLayerModifier<K, V>(alignment: alignment, behind: true, transform: transform))
    }
    /// Names a coordinate space for frames measured from this view (macOS 14's spelling).
    public func coordinateSpace(_ name: NamedCoordinateSpace) -> some View {
        modifier(_CoordinateSpaceModifier(name: name.name))
    }
}
