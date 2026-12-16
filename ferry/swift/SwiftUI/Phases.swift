// SPDX-License-Identifier: GPL-3.0-or-later
//
// Animations that step through phases (freemac 1.430), as macOS 14's
// SwiftUI declares them, written in Ferry's own words:
//   PhaseAnimator            a view drawn at each phase in turn, animated
//                            from one to the next, over and over or once
//                            each time a trigger changes
//   View.phaseAnimator       the same around the view it modifies
//   PlaceholderContentView   the view an animator's content is given in
//                            place of the view it modifies
// Before, apps that used them could not start: the names were missing.
import AppKit
import Foundation

/// Stands for the view an animator modifies, in the content it is given.
public struct PlaceholderContentView<Value>: View {
    var _content: AnyView
    init(_ content: AnyView) { _content = content }
    public var body: some View { _content }
}

/// What a phase animator's trigger is compared by.
struct _PhaseTrigger: Equatable {
    let value: Any
    let same: (Any) -> Bool
    init<T: Equatable>(_ v: T) {
        value = v
        same = { ($0 as? T) == v }
    }
    static func == (a: _PhaseTrigger, b: _PhaseTrigger) -> Bool { a.same(b.value) }
}

/// Which run of the phases is the live one; an older run stops.
final class _PhaseRun {
    var generation = 0
}

/// A view drawn at each of its phases in turn. With no trigger it goes
/// round them for as long as it is shown; with one it goes through them
/// once, back to the first, whenever the trigger changes.
public struct PhaseAnimator<Phase: Equatable, Content: View>: View {
    let phases: [Phase]
    let trigger: _PhaseTrigger?
    let content: (Phase) -> Content
    let animation: (Phase) -> Animation?
    @State private var at = 0
    @State private var run = _PhaseRun()

    public init(_ phases: some Sequence<Phase>, trigger: some Equatable,
                @ViewBuilder content: @escaping (Phase) -> Content,
                animation: @escaping (Phase) -> Animation? = { _ in .default }) {
        self.phases = Array(phases)
        self.trigger = _PhaseTrigger(trigger)
        self.content = content
        self.animation = animation
    }

    public init(_ phases: some Sequence<Phase>, @ViewBuilder content: @escaping (Phase) -> Content,
                animation: @escaping (Phase) -> Animation? = { _ in .default }) {
        self.phases = Array(phases)
        self.trigger = nil
        self.content = content
        self.animation = animation
    }

    public var body: some View {
        let n = phases.count
        precondition(n > 0, "PhaseAnimator needs at least one phase")
        let run = self.run, forever = trigger == nil
        return content(phases[min(at, n - 1)])
            .onAppear { if forever { go(from: at, forever: true) } }
            .onDisappear { run.generation += 1 }
            .onChange(of: trigger) { _ in go(from: at, forever: false) }
    }

    /// Moves to each next phase once the change to the one before has been
    /// drawn, with that phase's animation.
    private func go(from start: Int, forever: Bool) {
        let run = self.run
        run.generation += 1
        let n = phases.count, gen = run.generation
        guard n > 1 else { return }
        let phases = self.phases, animation = self.animation, at = $at
        func step(_ next: Int) {
            guard run.generation == gen else { return }
            let a = animation(phases[next])
            withAnimation(a) { at.wrappedValue = next }
            if !forever && next == 0 { return }
            let wait = a.map { $0.box.delay + _Animator.length($0) } ?? 0
            DispatchQueue.main.asyncAfter(deadline: .now() + max(wait, 1.0 / 60)) { step((next + 1) % n) }
        }
        step((start + 1) % n)
    }
}

extension View {
    /// Draws the view through each phase in turn whenever the trigger
    /// changes, ending at the first.
    public func phaseAnimator<Phase: Equatable>(_ phases: some Sequence<Phase>, trigger: some Equatable,
                                                @ViewBuilder content: @escaping (PlaceholderContentView<Self>, Phase) -> some View,
                                                animation: @escaping (Phase) -> Animation? = { _ in .default }) -> some View {
        let me = PlaceholderContentView<Self>(AnyView(self))
        return PhaseAnimator(phases, trigger: trigger, content: { content(me, $0) }, animation: animation)
    }

    /// Draws the view through each phase in turn, over and over.
    public func phaseAnimator<Phase: Equatable>(_ phases: some Sequence<Phase>,
                                                @ViewBuilder content: @escaping (PlaceholderContentView<Self>, Phase) -> some View,
                                                animation: @escaping (Phase) -> Animation? = { _ in .default }) -> some View {
        let me = PlaceholderContentView<Self>(AnyView(self))
        return PhaseAnimator(phases, content: { content(me, $0) }, animation: animation)
    }
}
