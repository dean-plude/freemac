// SPDX-License-Identifier: GPL-3.0-or-later
//
// The SwiftUI names an app uninstaller written in SwiftUI uses (Pearcleaner,
// freemac 1.304): a date picker, redaction and text case in the
// environment, scroll indicators, 3D rotation and position, a container
// shape, a border, and the modifiers Ferry takes without drawing anything
// of its own for them yet. Written from Apple's public SwiftUI
// documentation and OpenSwiftUI (MIT); nothing here is Apple's.

import AppKit
import Foundation
import UniformTypeIdentifiers

// ---- dates

/// The parts of a date a date picker lets the person change.
public struct DatePickerComponents: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static var hourAndMinute: DatePickerComponents { .init(rawValue: 0x0c) }
    public static var date: DatePickerComponents { .init(rawValue: 0x1c << 3) }
}

/// A field for a date. Ferry shows it as a text field holding the date in
/// the person's own format, which takes a date typed the same way.
public struct DatePicker<Label: View>: View, _PrimitiveView {
    public typealias Body = Never
    let title: String
    let selection: Binding<Date>
    let components: DatePickerComponents
    func _resolve(_ cx: ResolveContext) -> RNode {
        let f = DateFormatter()
        f.dateStyle = components.contains(.date) ? .mediumStyle : .noStyle
        f.timeStyle = components.contains(.hourAndMinute) ? .shortStyle : .noStyle
        let sel = selection
        let text = Binding<String>(get: { f.string(from: sel.wrappedValue) },
                                   set: { if let d = f.date(from: $0) { sel.wrappedValue = d } })
        let field = cx.child("field").resolve(TextField<Text>(f.string(from: sel.wrappedValue), text: text))
        if cx.environment[_LabelsHiddenKey.self] || title.isEmpty { return field }
        return RNode(.stack(.horizontal, 6, alignment: 0), children: [cx.child("label").resolve(Text(verbatim: title)), field])
    }
}

extension DatePicker where Label == Text {
    public init(_ titleKey: LocalizedStringKey, selection: Binding<Date>,
                displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
        title = titleKey.resolved(table: nil, bundle: Bundle.main)
        self.selection = selection
        components = displayedComponents
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, selection: Binding<Date>,
                                   displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
        self.title = String(title)
        self.selection = selection
        components = displayedComponents
    }
}

// ---- the environment

/// Why a view's content is hidden behind placeholders.
public struct RedactionReasons: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let placeholder = RedactionReasons(rawValue: 1 << 0)
    public static let privacy = RedactionReasons(rawValue: 1 << 1)
    public static let invalidated = RedactionReasons(rawValue: 1 << 2)
}

extension Text {
    /// Which case text is shown in.
    public enum Case: Hashable, Sendable {
        case uppercase
        case lowercase
    }
}

private struct _RedactionReasonsKey: EnvironmentKey { static var defaultValue: RedactionReasons { [] } }
private struct _TextCaseKey: EnvironmentKey { static var defaultValue: Text.Case? { nil } }
private struct _TintStyleKey: EnvironmentKey { static var defaultValue: AnyShapeStyle? { nil } }

extension EnvironmentValues {
    public var redactionReasons: RedactionReasons {
        get { self[_RedactionReasonsKey.self] }
        set { self[_RedactionReasonsKey.self] = newValue }
    }
    public var textCase: Text.Case? {
        get { self[_TextCaseKey.self] }
        set { self[_TextCaseKey.self] = newValue }
    }
    public var tint: AnyShapeStyle? {
        get { self[_TintStyleKey.self] }
        set { self[_TintStyleKey.self] = newValue }
    }
}

extension View {
    /// Shows the content as placeholders; Ferry still shows it as it is.
    public func redacted(reason: RedactionReasons) -> some View { _environment { $0.redactionReasons.formUnion(reason) } }
    public func unredacted() -> some View { _environment { $0.redactionReasons = [] } }
    public func textCase(_ textCase: Text.Case?) -> some View { _environment { $0.textCase = textCase } }
}

// ---- scrolling

/// Whether a scroll view shows its scroll bars.
public struct ScrollIndicatorVisibility: Equatable, Sendable {
    let _raw: Int
    public static var automatic: ScrollIndicatorVisibility { .init(_raw: 0) }
    public static var visible: ScrollIndicatorVisibility { .init(_raw: 1) }
    public static var hidden: ScrollIndicatorVisibility { .init(_raw: 2) }
    public static var never: ScrollIndicatorVisibility { .init(_raw: 3) }
}

extension View {
    /// Ferry's scroll views show their scroll bars as the system's do.
    public func scrollIndicators(_ visibility: ScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View {
        _wrap { n, _ in n }
    }
}

// ---- geometry

/// A turn about an axis in space; Ferry draws the view flat.
@frozen public struct _Rotation3DEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    public var angle: Angle
    public var axis: (x: CGFloat, y: CGFloat, z: CGFloat)
    public var anchor: UnitPoint
    public var anchorZ: CGFloat
    public var perspective: CGFloat
    @inlinable public init(angle: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat), anchor: UnitPoint = .center,
                           anchorZ: CGFloat = 0, perspective: CGFloat = 1) {
        self.angle = angle
        self.axis = axis
        self.anchor = anchor
        self.anchorZ = anchorZ
        self.perspective = perspective
    }
    public static func == (a: _Rotation3DEffect, b: _Rotation3DEffect) -> Bool {
        a.angle == b.angle && a.axis == b.axis && a.anchor == b.anchor && a.anchorZ == b.anchorZ && a.perspective == b.perspective
    }
}

/// A view placed with its centre at a point of the room its parent gives
/// it, which it takes all of (freemac 1.420; before, Ferry left it where
/// its parent laid it out).
@frozen public struct _PositionLayout: ViewModifier, _PrimitiveModifier {
    public typealias Body = Never
    public var position: CGPoint
    @inlinable public init(position: CGPoint) { self.position = position }
    func _resolve(_ content: any View, _ cx: ResolveContext) -> RNode {
        let inner = cx.resolve(content, at: 0)
        guard position.x.isFinite, position.y.isFinite else { return inner }
        let n = RNode(.padding(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)), children: [inner])
        n.pin = position
        return n
    }
}

extension View {
    public func rotation3DEffect(_ angle: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat), anchor: UnitPoint = .center,
                                 anchorZ: CGFloat = 0, perspective: CGFloat = 1) -> some View {
        modifier(_Rotation3DEffect(angle: angle, axis: axis, anchor: anchor, anchorZ: anchorZ, perspective: perspective))
    }
    public func position(_ position: CGPoint) -> some View { modifier(_PositionLayout(position: position)) }
    public func position(x: CGFloat = 0, y: CGFloat = 0) -> some View { modifier(_PositionLayout(position: CGPoint(x: x, y: y))) }
}

/// The shape a container gives the views inside to fit their corners to.
public struct _ContainerShapeModifier<Shape: InsettableShape>: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    var shape: Shape
}

extension View {
    public func containerShape<T: InsettableShape>(_ shape: T) -> some View { modifier(_ContainerShapeModifier(shape: shape)) }
}

// ---- drawing and text

extension View {
    /// A line round the view, drawn inside its edges.
    public func border<S: ShapeStyle>(_ content: S, width: CGFloat = 1) -> some View {
        overlay(Rectangle().stroke(content, lineWidth: width * 2).clipped())
    }
    /// The texts inside slanted (freemac 1.418).
    public func italic(_ isActive: Bool = true) -> some View { _textLook(isActive ? .italic : nil) }
    public func monospaced(_ isActive: Bool = true) -> some View {
        transformEnvironment(\.font) { f in if isActive { f = (f ?? .body).monospaced() } }
    }
}

// ---- events

extension View {
    /// Which window takes a link opened from outside; Ferry's app has the one.
    public func handlesExternalEvents(preferring: Set<String>, allowing: Set<String>) -> some View { _wrap { n, _ in n } }
    /// A link the app is asked to open; Ferry hands links to the app itself.
    public func onOpenURL(perform action: @escaping (URL) -> Void) -> some View { _wrap { n, _ in n } }
    /// Things dropped on the view, named by their type identifiers.
    public func onDrop(of supportedTypes: [String], isTargeted: Binding<Bool>?,
                       perform action: @escaping ([NSItemProvider]) -> Bool) -> some View {
        onDrop(of: supportedTypes.compactMap { UTType($0) }, isTargeted: isTargeted, perform: action)
    }
    public func onDrop(of supportedTypes: [String], isTargeted: Binding<Bool>?,
                       perform action: @escaping ([NSItemProvider], CGPoint) -> Bool) -> some View {
        onDrop(of: supportedTypes.compactMap { UTType($0) }, isTargeted: isTargeted, perform: action)
    }
}
