// SPDX-License-Identifier: GPL-3.0-or-later
//
// Work a view starts and what it listens to (freemac 1.230), with the
// names Apple's SwiftUI documentation gives them: task, which runs an
// async action while the view is there and cancels it when the view goes
// (or, with an id, when the id changes); onReceive, which listens to a
// Combine publisher for as long as the view is there; the alignment
// guides, taken (views line up as their stack's alignment says);
// LabeledContent; the environment's locale; and #Preview, Xcode's canvas,
// which expands to nothing (sdk/ferry-swift-macros). Written for Ferry.

import AppKit
import Combine

/// What a view keeps of work it started: cancelled with the view's state.
/// The action a subscription calls: the one from the latest pass.
final class _LatestAction<Output> {
    var action: ((Output) -> Void)?
}

/// The objects a value is made on, a few levels down: two publishers made on
/// the same objects send the same values. Class instances are not looked
/// inside, so this ends.
func _objectsKey(_ value: Any) -> [ObjectIdentifier] {
    var out: [ObjectIdentifier] = []
    func walk(_ v: Any, _ depth: Int) {
        let m = Mirror(reflecting: v)
        if m.displayStyle == .class {
            out.append(ObjectIdentifier(v as AnyObject))
            return
        }
        if m.displayStyle == .optional, m.children.isEmpty { return }
        guard depth < 4 else { return }
        for c in m.children { walk(c.value, depth + 1) }
    }
    walk(value, 0)
    return out
}

final class _ViewWork {
    var task: Task<Void, Never>?
    var id: AnyHashable?
    var value: Any?
    var cancellable: AnyCancellable?
    deinit { task?.cancel() }

    /// How many views' tasks are running (kept on the main thread), which
    /// the test driver waits for before it shows the windows.
    static var running = 0

    func start(_ priority: TaskPriority, _ action: @escaping @Sendable () async -> Void) {
        task?.cancel()
        _ViewWork.running += 1
        task = Task(priority: priority) {
            await action()
            DispatchQueue.main.async { _ViewWork.running -= 1 }
        }
    }
}

extension Slot {
    func work(_ key: Int) -> _ViewWork {
        if let w = values[key] as? _ViewWork { return w }
        let w = _ViewWork()
        values[key] = w
        return w
    }
}

extension View {
    /// Calls the action with each value the publisher sends while the view is there.
    @inlinable public func onReceive<P: Publisher>(_ publisher: P, perform action: @escaping (P.Output) -> Void) -> some View
        where P.Failure == Never {
        SubscriptionView(content: self, publisher: publisher, action: action)
    }

    /// Where the view sits against its stack's other views, by a guide of
    /// the stack's alignment; taken, and the view lines up as the stack's
    /// alignment says.
    @inlinable public func alignmentGuide(_ g: HorizontalAlignment,
                                          computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View {
        modifier(_AlignmentWritingModifier(key: g.key, computeValue: unsafeBitCast(computeValue, to: (@Sendable (ViewDimensions) -> CGFloat).self)))
    }
    @inlinable public func alignmentGuide(_ g: VerticalAlignment,
                                          computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View {
        modifier(_AlignmentWritingModifier(key: g.key, computeValue: unsafeBitCast(computeValue, to: (@Sendable (ViewDimensions) -> CGFloat).self)))
    }
}

/// A view that calls an action with each value a publisher sends while the
/// view is there.
@frozen public struct SubscriptionView<PublisherType: Publisher, Content: View>: View, _PrimitiveView
    where PublisherType.Failure == Never {
    public typealias Body = Never
    public var content: Content
    public var publisher: PublisherType
    public var action: (PublisherType.Output) -> Void
    @inlinable public init(content: Content, publisher: PublisherType, action: @escaping (PublisherType.Output) -> Void) {
        self.content = content
        self.publisher = publisher
        self.action = action
    }
    /// The publisher is subscribed to once, and again when it is another
    /// one: one made on other objects, as when a status bar's label is
    /// handed the next tab's cursor publisher (freemac 1.399, CodeEdit). A
    /// publisher of plain values, such as a timer made anew in a body, keeps
    /// its subscription. Each value goes to the action of the latest pass.
    func _resolve(_ cx: ResolveContext) -> RNode {
        let n = cx.resolve(content, at: 0)
        let work = cx.host.slot(cx.path).work(-4)
        cx.host.visited.insert(cx.path)
        let box: _LatestAction<PublisherType.Output>
        if let b = work.value as? _LatestAction<PublisherType.Output> {
            box = b
        } else {
            box = _LatestAction()
            work.value = box
        }
        box.action = action
        let key = _objectsKey(publisher)
        if work.cancellable == nil || (!key.isEmpty && work.id != AnyHashable(key)) {
            work.cancellable?.cancel()
            work.id = AnyHashable(key)
            work.cancellable = publisher.sink { [weak box] in box?.action?($0) }
        }
        return n
    }
}

/// A label beside what it labels: a value, or a control.
public struct LabeledContent<Label, Content> {
    let label: Label
    let content: Content
    @Environment(\._labelsHidden) var _hidden
    @Environment(\._labeledContentStyle) var _style
}

extension EnvironmentValues {
    var _labeledContentStyle: (any LabeledContentStyle)? { self[_LabeledContentStyleKey.self] }
}

extension LabeledContent: View where Label: View, Content: View {
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.content = content()
        self.label = label()
    }
    public var body: some View {
        // the label at the leading edge, taking the room the content leaves;
        // with labels hidden, the content alone (freemac 1.286)
        // an app's own style lays them out as it likes (freemac 1.288)
        if let _style, !_hidden {
            return AnyView(_makeLabeledContent(_style, AnyView(label), AnyView(content)))
        }
        return AnyView(HStack(alignment: .firstTextBaseline) {
            if !_hidden { label.frame(maxWidth: .infinity, alignment: .leading) }
            content
        })
    }
}

extension LabeledContent where Label == Text, Content: View {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.label = Text(titleKey)
        self.content = content()
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.label = Text(title)
        self.content = content()
    }
}

extension LabeledContent where Label == Text, Content == Text {
    public init<S: StringProtocol>(_ titleKey: LocalizedStringKey, value: S) {
        self.label = Text(titleKey)
        self.content = Text(value)
    }
    @_disfavoredOverload
    public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2) {
        self.label = Text(title)
        self.content = Text(value)
    }
}

private struct LocaleKey: EnvironmentKey { static let defaultValue: Locale = NSLocale.current }

extension EnvironmentValues {
    /// The locale views format and look up their words for.
    public var locale: Locale {
        get { self[LocaleKey.self] }
        set { self[LocaleKey.self] = newValue }
    }
}

/// A preview for Xcode's canvas, which has nothing to show on freemac: it
/// expands to nothing.
@freestanding(declaration)
public macro Preview(_ name: String? = nil, body: @escaping @MainActor () -> any View) =
    #externalMacro(module: "FerrySwiftMacros", type: "PreviewMacro")

@freestanding(declaration)
public macro Preview(_ name: String? = nil, body: @escaping @MainActor () -> NSView) =
    #externalMacro(module: "FerrySwiftMacros", type: "PreviewMacro")
