// Animated changes for Ferry's SwiftUI (freemac 1.426).
//
// A change made inside withAnimation, or under .animation(_:value:) when
// its value changes, no longer jumps: each view that moved, grew, turned
// or faded is drawn going from how it looked before the change to how it
// looks after it, along the animation's curve, and views that appear fade
// in. Ferry's SwiftUI places every view itself, so it can see where each
// one was and where it goes, and steps the views between the two with a
// timer.

import AppKit
import Foundation

private func _ex(_ x: Double) -> Double { Double(exp(CGFloat(x))) }
private func _co(_ x: Double) -> Double { Double(cos(CGFloat(x))) }
private func _si(_ x: Double) -> Double { Double(sin(CGFloat(x))) }

final class _Animator: NSObject {
    static let shared = _Animator()

    /// The animation withAnimation asked for, until the changes made in
    /// its body have been drawn.
    nonisolated(unsafe) static var requested: Animation?

    /// After withAnimation's body: the updates its changes queued run with
    /// the animation, and then it is put away.
    static func keep(_ animation: Animation?, replacing was: Animation?) {
        requested = animation
        kept = true
        Scheduler.shared.later { _Animator.requested = was; _Animator.kept = false }
    }

    /// Whether the changes of a finished withAnimation are waiting to be
    /// drawn. Another withAnimation draws them first, with their own
    /// animation, so that each keeps its own (freemac 1.437).
    nonisolated(unsafe) static var kept = false

    /// How long an animation takes to settle.
    static func length(_ a: Animation) -> Double {
        let b = a.box
        return cycle(a) * Double(max(b.repeats, 1))
    }

    /// How long one run of an animation takes.
    static func cycle(_ a: Animation) -> Double {
        let b = a.box
        guard b.curve == 4, b.damping < 0.8 else { return b.duration }
        return max(b.duration, min(3 * b.duration, 4 * b.duration / (2 * .pi * max(b.damping, 0.01))))
    }

    /// What an animation changes about a view.
    struct Look: Equatable {
        var frame: CGRect
        var size: CGSize        // its bounds, which differ when it is scaled
        var alpha: CGFloat
        var turn: CGFloat
    }

    static func look(_ v: NSView) -> Look {
        Look(frame: v.frame, size: v.bounds.size, alpha: v.alphaValue, turn: v.frameCenterRotation)
    }

    /// A clip around a view: its shape, the rect it was cut to, and the
    /// view that fills that rect, which it moves with.
    struct Clip {
        var shape: ((CGRect) -> NSBezierPath)?
        var rect: CGRect
        weak var follow: NSView?
    }

    private struct Tween {
        weak var view: NSView?
        var from: Look
        var to: Look
        var start: Double
        var delay: Double
        var length: Double
        var curve: Int
        var bezier: UnitCurve?
        var damping: Double
        var duration: Double
        var clips: [Clip]?
        var onEnd: (() -> Void)?
        var repeats = 1
        var autoreverses = false
    }

    private var tweens: [ObjectIdentifier: Tween] = [:]
    private var timer: Timer?

    var running: Bool { !tweens.isEmpty }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    /// Draws a view going from one look to another.
    func run(_ v: NSView, from: Look, to: Look, _ a: Animation, _ clips: [Clip]?, onEnd: (() -> Void)? = nil) {
        let b = a.box
        let length = _Animator.cycle(a)
        guard length > 0 || b.delay > 0 else { apply(v, to, clips); onEnd?(); return }
        tweens[ObjectIdentifier(v)] = Tween(view: v, from: from, to: to, start: _Animator.now(), delay: b.delay,
                                           length: length, curve: b.curve, bezier: b.bezier, damping: b.damping, duration: b.duration,
                                           clips: clips, onEnd: onEnd, repeats: b.repeats, autoreverses: b.autoreverses)
        apply(v, from, clips)
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    /// Before a layout, the views on their way somewhere are turned and
    /// sized as they will end, since the layout sets those only for views
    /// it scales or turns itself; it sets their place and opacity.
    func settle(_ views: [NSView]) {
        guard !tweens.isEmpty else { return }
        for v in views {
            guard let tw = tweens[ObjectIdentifier(v)] else { continue }
            if v.frameCenterRotation != tw.to.turn { v.frameCenterRotation = tw.to.turn }
            // put where it will end first, so the layout setting the same
            // frame leaves its bounds alone (1.430: a change elsewhere, as a
            // keyframe animator makes every frame, cut a resize short)
            if v.frame != tw.to.frame { v.frame = tw.to.frame }
            if v.bounds.size != tw.to.size { v.bounds = CGRect(origin: .zero, size: tw.to.size) }
        }
    }

    /// Stops a view where it is meant to be.
    func stop(_ v: NSView) {
        guard let tw = tweens.removeValue(forKey: ObjectIdentifier(v)) else { return }
        apply(v, tw.to, tw.clips)
        tw.onEnd?()
    }

    /// After a layout, the views on their way somewhere: those still going
    /// to where the layout put them are drawn where they are on the way, and
    /// those the layout sent elsewhere stop there.
    /// Whether a view is on its way to how it looks now: a change made
    /// meanwhile to another view leaves it going as it was (1.430).
    func heading(_ v: NSView) -> Bool { tweens[ObjectIdentifier(v)] != nil }

    func redraw(_ views: [NSView], _ clips: [ObjectIdentifier: [Clip]]) {
        guard !tweens.isEmpty else { return }
        let t = _Animator.now()
        for v in views {
            let id = ObjectIdentifier(v)
            guard let tw = tweens[id] else { continue }
            if _Animator.look(v) == tw.to {
                tweens[id]?.clips = clips[id]
                apply(v, at(tw, t), clips[id])
            } else {
                tweens[id] = nil
            }
        }
    }

    /// How far along the curve a tween is, from 0 to 1 (a spring may go past 1).
    /// Whether a tween has run all its runs.
    private func finished(_ tw: Tween, _ t: Double) -> Bool {
        tw.repeats > 0 && t - tw.start - tw.delay >= tw.length * Double(tw.repeats)
    }

    private func progress(_ tw: Tween, _ t: Double) -> Double {
        var e = t - tw.start - tw.delay
        if e <= 0 { return 0 }
        if finished(tw, t) || tw.length <= 0 { return 1 }
        // where it is in this run, and whether this run goes back
        let k = (e / tw.length).rounded(.down)
        e -= k * tw.length
        let back = tw.autoreverses && Int(k) % 2 == 1
        let p = curved(tw, e)
        return back ? 1 - p : p
    }

    private func curved(_ tw: Tween, _ e: Double) -> Double {
        if e >= tw.length { return 1 }
        let x = e / tw.length
        switch tw.curve {
        case 1: return x
        case 5: return tw.bezier?.value(at: x) ?? x
        case 2: return x * x * x
        case 3: let y = 1 - x; return 1 - y * y * y
        case 4:
            // a spring that settles in about its response time
            let w = 2 * Double.pi / max(tw.duration, 0.001)
            let z = min(max(tw.damping, 0), 1)
            if z >= 0.999 { return 1 - (1 + w * e) * _ex(-w * e) }
            let wd = w * (1 - z * z).squareRoot()
            return 1 - _ex(-z * w * e) * (_co(wd * e) + z * w / wd * _si(wd * e))
        default: let y = 2 - 2 * x; return x < 0.5 ? 4 * x * x * x : 1 - y * y * y / 2
        }
    }

    private func at(_ tw: Tween, _ t: Double) -> Look {
        let p = CGFloat(progress(tw, t))
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        let f = CGRect(x: mix(tw.from.frame.minX, tw.to.frame.minX), y: mix(tw.from.frame.minY, tw.to.frame.minY),
                       width: max(0, mix(tw.from.frame.width, tw.to.frame.width)),
                       height: max(0, mix(tw.from.frame.height, tw.to.frame.height)))
        return Look(frame: f,
                    size: CGSize(width: max(0, mix(tw.from.size.width, tw.to.size.width)),
                                 height: max(0, mix(tw.from.size.height, tw.to.size.height))),
                    alpha: min(1, max(0, mix(tw.from.alpha, tw.to.alpha))),
                    turn: mix(tw.from.turn, tw.to.turn))
    }

    private func apply(_ v: NSView, _ l: Look, _ clips: [Clip]?) {
        if v.frame != l.frame { v.frame = l.frame }
        if v.bounds.size != l.size { v.bounds = CGRect(origin: .zero, size: l.size) }
        if v.alphaValue != l.alpha { v.alphaValue = l.alpha }
        if v.frameCenterRotation != l.turn { v.frameCenterRotation = l.turn }
        // its clips cut again where it is now: a clip filled by a view, such
        // as a rounded card's colour, goes with that view, and the edges of
        // a scroll view stay where they are
        guard let clips, !clips.isEmpty else { return }
        let f = l.frame
        let kx = f.width > 0 && l.size.width > 0 ? l.size.width / f.width : 1
        let ky = f.height > 0 && l.size.height > 0 ? l.size.height / f.height : 1
        v._ferryClipPaths = clips.map { c in
            let d = c.follow.map { $0 === v ? f : $0.frame } ?? c.rect
            let r = CGRect(x: (d.minX - f.minX) * kx, y: (d.minY - f.minY) * ky, width: d.width * kx, height: d.height * ky)
            return c.shape?(r) ?? NSBezierPath(rect: r)
        }
    }

    private func step() {
        let t = _Animator.now()
        for (id, tw) in tweens {
            guard let v = tw.view else { tweens[id] = nil; continue }
            if finished(tw, t) {
                apply(v, tw.to, tw.clips)
                tweens[id] = nil
                tw.onEnd?()
            } else {
                apply(v, at(tw, t), tw.clips)
            }
        }
        if tweens.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }
}
