// SPDX-License-Identifier: GPL-3.0-or-later
//
// What an app built against a Mac's SwiftUI expects to find in it (freemac
// 1.279), so that the app's own download runs on Ferry's SwiftUI and not
// only an app built from its source for Ferry.
//
// An app's view types conform to SwiftUI's View, and the compiler fills in
// the parts of that conformance the app doesn't write (how a view makes its
// part of SwiftUI's graph, _makeView and the rest) with SwiftUI's own
// defaults, by name. Ferry works views out its own way (Render.swift) and
// never calls these, but they have to be here, with the names, shapes and
// types a Mac's SwiftUI gives them, for the app to load. The names and
// shapes come from the app's own list of what it calls and from
// OpenSwiftUI, an MIT-licensed open source SwiftUI written from the public
// interface; nothing here is Apple's.

import AppKit
import os

/// A value in SwiftUI's graph; Ferry keeps no graph, so it holds nothing.
public struct _GraphValue<Value>: Equatable {
    var _index: Int = 0
    init() {}
    public static func == (a: _GraphValue<Value>, b: _GraphValue<Value>) -> Bool { a._index == b._index }
}

public struct _Graph { init() {} }
public struct _GraphInputs { init() {} }
public struct _ViewInputs { init() {} }
public struct _ViewOutputs { init() {} }
public struct _ViewListInputs { init() {} }
public struct _ViewListOutputs { init() {} }
public struct _ViewListCountInputs { init() {} }
public struct _SceneInputs { init() {} }
public struct _SceneOutputs { init() {} }
public struct _CommandsInputs { init() {} }
public struct _CommandsOutputs { init() {} }
public struct _ResolvedCommands { init() {} }
public struct _DynamicPropertyBuffer { init() {} }

extension View {
    public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs { _ViewListOutputs() }
    public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? { nil }
}

extension ViewModifier {
    public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                                 body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                                     body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs { _ViewListOutputs() }
    public static func _viewListCount(inputs: _ViewListCountInputs,
                                      body: (_ViewListCountInputs) -> Int?) -> Int? { nil }
}

extension Scene {
    public static func _makeScene(scene: _GraphValue<Self>, inputs: _SceneInputs) -> _SceneOutputs { _SceneOutputs() }
}

extension Commands {
    public static func _makeCommands(content: _GraphValue<Self>, inputs: _CommandsInputs) -> _CommandsOutputs { _CommandsOutputs() }
    public func _resolve(into resolved: inout _ResolvedCommands) {}
}

extension DynamicProperty {
    public static func _makeProperty<V>(in buffer: inout _DynamicPropertyBuffer, container: _GraphValue<V>,
                                        fieldOffset: Int, inputs: inout _GraphInputs) {}
    public static var _propertyBehaviors: UInt32 { 0 }
}

// ---- NSViewRepresentable's parts a Mac's SwiftUI lays out with

/// A size offered to a view, either way or both left open.
@frozen public struct _ProposedSize: Hashable {
    public var width: CGFloat?
    public var height: CGFloat?
    public init(width: CGFloat?, height: CGFloat?) { self.width = width; self.height = height }
}

/// The size a parent offers, as macOS 13's layout gives it.
@frozen public struct ProposedViewSize: Equatable {
    public var width: CGFloat?
    public var height: CGFloat?
    public static let zero = ProposedViewSize(width: 0, height: 0)
    public static let unspecified = ProposedViewSize(width: nil, height: nil)
    public static let infinity = ProposedViewSize(width: .infinity, height: .infinity)
    @inlinable public init(width: CGFloat?, height: CGFloat?) { self.width = width; self.height = height }
    @inlinable public init(_ size: CGSize) { self.width = size.width; self.height = size.height }
    @inlinable public func replacingUnspecifiedDimensions(by size: CGSize = CGSize(width: 10, height: 10)) -> CGSize {
        CGSize(width: width ?? size.width, height: height ?? size.height)
    }
}

public struct _LayoutTraits { init() {} }
public enum _IdentifiedViewTree { case empty }
public struct _PlatformViewRepresentableLayoutOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}

extension NSViewRepresentable {
    public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs { _ViewOutputs() }
    public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs { _ViewListOutputs() }
    public var body: Never { fatalError("\(Self.self) is drawn by AppKit; it has no body") }
    public func _identifiedViewTree(in nsView: NSViewType) -> _IdentifiedViewTree { .empty }
    public func _overrideSizeThatFits(_ size: inout CGSize, in proposedSize: _ProposedSize, nsView: NSViewType) {}
    public func _overrideLayoutTraits(_ layoutTraits: inout _LayoutTraits, for nsView: NSViewType) {}
    public static func _modifyBridgedViewInputs(_ inputs: inout _ViewInputs) {}
    public static var _invalidatesSizeOnConstraintChanges: Bool { true }
    public static func _layoutOptions(_ provider: NSViewType) -> _PlatformViewRepresentableLayoutOptions { [] }
    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSViewType, context: Context) -> CGSize? { nil }
}

/// The log a Mac's SwiftUI tells of an app's mistakes in (as OS_os_log,
/// what an app built on a Mac sees a log as).
public enum Log {
    public static var runtimeIssuesLog: OS_os_log { OS_os_log(subsystem: "com.apple.runtime-issues", category: "SwiftUI") }
}

extension AlignmentID {
    public static func _combineExplicit(childValue: CGFloat, _ n: Int, into parentValue: inout CGFloat?) {
        if n == 0 { parentValue = childValue } else if let p = parentValue { parentValue = p + (childValue - p) / CGFloat(n + 1) }
    }
}
