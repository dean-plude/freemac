// SPDX-License-Identifier: GPL-3.0-or-later
//
// SwiftData in SwiftUI views (freemac 1.433), as macOS 14's SDK declares
// it and as Xcode's app template uses it, written in Ferry's own words:
//   modelContainer(for:) and modelContainer(_:)   on a view or a scene: the
//                     container whose context the views inside work with
//   EnvironmentValues.modelContext, modelContext(_:)
//   @Query            the models of a type, sorted and limited as asked,
//                     brought up to date in the view when the context's
//                     models are inserted, deleted or saved
// A container asked for by its model types is made once and kept, so a
// view's body that names it on every pass works with the same models.
import Foundation
import Observation
import SwiftUI

// ---- the context the views work with

struct _ModelContextKey: EnvironmentKey {
    static var defaultValue: ModelContext { _ModelContainers.empty.mainContext }
}

extension EnvironmentValues {
    /// The context of the container the views inside a modelContainer
    /// modifier work with; an empty one kept in memory elsewhere.
    public var modelContext: ModelContext {
        get { self[_ModelContextKey.self] }
        set { self[_ModelContextKey.self] = newValue }
    }
}

/// The containers made for modelContainer(for:), by their model types.
enum _ModelContainers {
    nonisolated(unsafe) static var made: [String: ModelContainer] = [:]
    nonisolated(unsafe) static let empty: ModelContainer =
        try! ModelContainer(for: Schema([]), configurations: [ModelConfiguration(nil, schema: nil, isStoredInMemoryOnly: true, allowsSave: true, groupContainer: .automatic)])

    static func container(_ types: [any PersistentModel.Type], inMemory: Bool, autosave: Bool, undo: Bool,
                          onSetup: (Result<ModelContainer, any Error>) -> Void) -> ModelContainer {
        let key = types.map { "\($0)" }.joined(separator: ",") + (inMemory ? " in memory" : "")
        if let c = made[key] { return c }
        do {
            let c = try ModelContainer(for: Schema(types), configurations: [ModelConfiguration(nil, schema: nil, isStoredInMemoryOnly: inMemory, allowsSave: true, groupContainer: .automatic)])
            c.mainContext.autosaveEnabled = autosave
            if undo { c.mainContext.undoManager = UndoManager() }
            made[key] = c
            onSetup(.success(c))
            return c
        } catch {
            onSetup(.failure(error))
            return empty
        }
    }
}

extension View {
    /// The views inside work with the container's main context.
    public func modelContainer(_ container: ModelContainer) -> some View {
        environment(\.modelContext, container.mainContext)
    }
    /// The views inside work with a container made for the model type,
    /// kept on disk unless inMemory.
    public func modelContainer(for modelType: any PersistentModel.Type, inMemory: Bool = false,
                               isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                               onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some View {
        modelContainer(_ModelContainers.container([modelType], inMemory: inMemory, autosave: isAutosaveEnabled,
                                                  undo: isUndoEnabled, onSetup: onSetup))
    }
    public func modelContainer(for modelTypes: [any PersistentModel.Type], inMemory: Bool = false,
                               isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                               onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some View {
        modelContainer(_ModelContainers.container(modelTypes, inMemory: inMemory, autosave: isAutosaveEnabled,
                                                  undo: isUndoEnabled, onSetup: onSetup))
    }
    /// The views inside work with this context.
    public func modelContext(_ modelContext: ModelContext) -> some View {
        environment(\.modelContext, modelContext)
    }
}

extension Scene {
    public func modelContainer(_ container: ModelContainer) -> some Scene {
        environment(\.modelContext, container.mainContext)
    }
    public func modelContainer(for modelType: any PersistentModel.Type, inMemory: Bool = false,
                               isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                               onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some Scene {
        modelContainer(_ModelContainers.container([modelType], inMemory: inMemory, autosave: isAutosaveEnabled,
                                                  undo: isUndoEnabled, onSetup: onSetup))
    }
    public func modelContainer(for modelTypes: [any PersistentModel.Type], inMemory: Bool = false,
                               isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                               onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some Scene {
        modelContainer(_ModelContainers.container(modelTypes, inMemory: inMemory, autosave: isAutosaveEnabled,
                                                  undo: isUndoEnabled, onSetup: onSetup))
    }
    public func modelContext(_ modelContext: ModelContext) -> some Scene {
        environment(\.modelContext, modelContext)
    }
}

// ---- @Query

/// The models of a type in the view's context, fetched as the descriptor
/// says each time the view's body reads them.
@propertyWrapper public struct Query<Element: PersistentModel, Result>: DynamicProperty {
    @Environment(\.modelContext) private var _context
    let _descriptor: FetchDescriptor<Element>
    let _animation: Animation?

    init(_descriptor: FetchDescriptor<Element>, animation: Animation?) {
        self._descriptor = _descriptor
        _animation = animation
    }

    /// The context the query fetches from.
    public var modelContext: ModelContext { _context }
    /// Why the last fetch failed, if it did.
    public var fetchError: (any Error)? {
        do { _ = try _context.fetch(_descriptor); return nil } catch { return error }
    }

    public var wrappedValue: Result {
        _context._observeChanges()
        let found = (try? _context.fetch(_descriptor)) ?? []
        return found as! Result
    }

    public mutating func update() {}
}

extension Query where Result == [Element] {
    public init(_ descriptor: FetchDescriptor<Element>, animation: Animation = .default) {
        self.init(_descriptor: descriptor, animation: animation)
    }
    public init(filter: Predicate<Element>? = nil, sort sortDescriptors: [SortDescriptor<Element>] = [],
                animation: Animation = .default) {
        self.init(_descriptor: FetchDescriptor(predicate: filter, sortBy: sortDescriptors), animation: animation)
    }
    public init<Value: Comparable>(filter: Predicate<Element>? = nil, sort keyPath: KeyPath<Element, Value>,
                                   order: SortOrder = .forward, animation: Animation = .default) {
        self.init(_descriptor: FetchDescriptor(predicate: filter, sortBy: [SortDescriptor(keyPath, order: order)]),
                  animation: animation)
    }
    public init(_ descriptor: FetchDescriptor<Element>, transaction: Transaction?) {
        self.init(_descriptor: descriptor, animation: transaction?.animation)
    }
    public init(filter: Predicate<Element>? = nil, sort sortDescriptors: [SortDescriptor<Element>] = [],
                transaction: Transaction?) {
        self.init(_descriptor: FetchDescriptor(predicate: filter, sortBy: sortDescriptors), animation: transaction?.animation)
    }
    public init<Value: Comparable>(filter: Predicate<Element>? = nil, sort keyPath: KeyPath<Element, Value?>,
                                   order: SortOrder = .forward, animation: Animation = .default) {
        self.init(_descriptor: FetchDescriptor(predicate: filter, sortBy: [SortDescriptor(keyPath, order: order)]),
                  animation: animation)
    }
}
