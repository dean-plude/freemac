// SPDX-License-Identifier: GPL-3.0-or-later
//
// TipKit (freemac 1.309, UTM): the tips an app declares to teach a feature,
// with the rules that say when one is shown, the parameters those rules
// read and the actions a tip offers. Written for Ferry from the names in
// Apple's TipKit documentation.
//
// On a Mac the system keeps which tips were seen and decides when one is
// due. Ferry keeps a parameter's value for as long as the app runs, and a
// rule is kept to be tested; a tip is there for the app's own views to show.
import Foundation
import SwiftUI

/// A tip: a title, and what more it says and offers.
public protocol Tip: Identifiable, Sendable {
    var id: String { get }
    var title: Text { get }
    var message: Text? { get }
    var image: Image? { get }
    var actions: [Tips.Action] { get }
    var rules: [Tips.Rule] { get }
    var options: [any TipOption] { get }
}

extension Tip {
    /// A tip is known by its type's name unless it gives one.
    public var id: String { String(describing: Self.self) }
    public var message: Text? { nil }
    public var image: Image? { nil }
    public var actions: [Tips.Action] { [] }
    public var rules: [Tips.Rule] { [] }
    public var options: [any TipOption] { [] }
}

/// Something that changes how a tip is shown, such as how often.
public protocol TipOption: Sendable {}

/// TipKit's types: a tip's actions, rules and parameters.
public enum Tips {
    /// A button a tip offers.
    public struct Action: Identifiable, @unchecked Sendable {
        public let id: String
        public let index: Int?
        let title: String
        let handler: () -> Void

        public init<S: StringProtocol>(id: String? = nil, title: S, perform handler: @escaping () -> Void = {}) {
            self.id = id ?? String(title)
            index = nil
            self.title = String(title)
            self.handler = handler
        }

        init(id: String, index: Int?, title: String, handler: @escaping () -> Void) {
            self.id = id
            self.index = index
            self.title = title
            self.handler = handler
        }

        /// The same action, as the tip's action at this place.
        public func with(index: Int) -> Tips.Action { Action(id: id, index: index, title: title, handler: handler) }

        /// Runs the action, as a press of its button does.
        public func callAsFunction() { handler() }
    }

    /// How a parameter is kept.
    public struct ParameterOption: Sendable {
        let transient: Bool
        /// Kept only while the app runs.
        public static var transient: ParameterOption { ParameterOption(transient: true) }
    }

    /// A value the app sets that a tip's rules read: whether a feature has
    /// been found yet, say.
    @propertyWrapper
    public struct Parameter<Value>: @unchecked Sendable {
        let box: _Box

        final class _Box: @unchecked Sendable {
            let lock = NSLock()
            var value: Any
            init(_ value: Any) { self.value = value }
        }

        public init<Root>(_ root: Root.Type, _ id: String, _ defaultValue: Value, _ options: Tips.ParameterOption...) {
            box = _ParameterStore.box(for: "\(Root.self).\(id)", defaultValue)
        }

        /// The parameter itself, as $name, for a rule to read.
        public var projectedValue: Tips.Parameter<Value> { self }

        public var wrappedValue: Value {
            get {
                box.lock.lock()
                defer { box.lock.unlock() }
                return box.value as! Value
            }
            nonmutating set {
                box.lock.lock()
                box.value = newValue
                box.lock.unlock()
            }
        }
    }

    /// When a tip may be shown: a test of a parameter's value.
    public struct Rule: @unchecked Sendable {
        let test: () -> Bool

        public init<Value>(_ parameter: Tips.Parameter<Value>,
                           _ predicate: (PredicateExpressions.Variable<Value>) -> any StandardPredicateExpression<Bool>)
            where Value: Decodable, Value: Encodable, Value: Sendable {
            let variable = PredicateExpressions.Variable<Value>()
            let expression = predicate(variable)
            test = {
                var bindings = PredicateBindings()
                bindings[variable] = parameter.wrappedValue
                return (try? expression.evaluate(bindings)) ?? false
            }
        }

        /// Whether the rule holds now.
        public var isSatisfied: Bool { test() }
    }

    /// Builds a tip's rules, one per line.
    @resultBuilder
    public struct RuleBuilder {
        public static func buildExpression(_ rule: Tips.Rule) -> [Tips.Rule] { [rule] }
        public static func buildExpression(_ rules: [Tips.Rule]) -> [Tips.Rule] { rules }
        public static func buildPartialBlock(first: [Tips.Rule]) -> [Tips.Rule] { first }
        public static func buildPartialBlock(accumulated: [Tips.Rule], next: [Tips.Rule]) -> [Tips.Rule] { accumulated + next }
        public static func buildBlock(_ rules: [Tips.Rule]...) -> [Tips.Rule] { rules.flatMap { $0 } }
    }

    /// Sets TipKit up for the app; Ferry's tips need nothing set up.
    public static func configure(_ configuration: [any TipsConfigurationOption] = []) throws {}

    /// Forgets which tips were seen.
    public static func resetDatastore() throws {}
}

/// Something about how TipKit keeps and shows its tips.
public protocol TipsConfigurationOption: Sendable {}

/// The values of the app's parameters, by their names.
enum _ParameterStore {
    static let lock = NSLock()
    nonisolated(unsafe) static var boxes: [String: Any] = [:]

    static func box<Value>(for key: String, _ defaultValue: Value) -> Tips.Parameter<Value>._Box {
        lock.lock()
        defer { lock.unlock() }
        if let b = boxes[key] as? Tips.Parameter<Value>._Box { return b }
        let b = Tips.Parameter<Value>._Box(defaultValue)
        boxes[key] = b
        return b
    }
}
