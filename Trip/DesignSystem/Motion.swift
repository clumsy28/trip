import SwiftUI
import UIKit

/// Trip's motion tokens and the one place that decides what Reduce Motion turns them into.
///
/// Rules (from the project's design notes):
/// - Anything that appears, disappears, moves or resizes because of a tap gets a short transition; neighbours
///   slide to close the gap instead of jumping.
/// - No motion for things that happen many times a minute (typing in search, live scan counters, the finger
///   panning the map) – motion there only makes the app feel slow.
/// - Everything is a spring or an interruptible transaction, so a quick second tap retargets instead of
///   restarting.
/// - With Reduce Motion on, transitions that slide, scale or zoom become a cross-fade, fills and bounces are
///   skipped, and the remaining in-place layout changes (a list closing a gap) use a short 0.2 s ease.
enum Motion {
    /// Chips, rows, labels, sections changing inside a screen.
    static let standard = Animation.snappy(duration: 0.3, extraBounce: 0)
    /// Selection and press feedback: emoji, colors, calendar cells, check marks.
    static let quick = Animation.snappy(duration: 0.2, extraBounce: 0)
    /// Larger content swaps: a step, a phase, a whole map.
    static let gentle = Animation.smooth(duration: 0.4)
    /// Values that fill in (progress ring and bars) the first time a screen shows them.
    static let fill = Animation.smooth(duration: 0.7)
    /// What every animation becomes under Reduce Motion.
    static let reduced = Animation.easeInOut(duration: 0.2)

    /// Reduce Motion, or the DEBUG `-reduceMotion` launch flag used by the motion walkthrough.
    static var isReduced: Bool {
        if UIAccessibility.isReduceMotionEnabled { return true }
        #if DEBUG
        return LaunchOptions.reduceMotion
        #else
        return false
        #endif
    }

    static func resolve(_ animation: Animation) -> Animation {
        isReduced ? reduced : animation
    }
}

/// `withAnimation` with a Trip token; under Reduce Motion the change cross-fades instead of moving.
@discardableResult
func withMotion<Result>(_ animation: Animation = Motion.standard, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.resolve(animation), body)
}

extension View {
    /// Insertion / removal transition that becomes a plain fade under Reduce Motion.
    func motionTransition(_ transition: AnyTransition) -> some View {
        modifier(MotionTransitionModifier(transition: transition))
    }

    /// `.animation(_:value:)` with a Trip token, faded under Reduce Motion.
    func motionAnimation<Value: Equatable>(_ animation: Animation = Motion.standard, value: Value) -> some View {
        modifier(MotionAnimationModifier(animation: animation, value: value))
    }
}

private struct MotionTransitionModifier: ViewModifier {
    let transition: AnyTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion || Motion.isReduced ? .opacity : transition)
    }
}

private struct MotionAnimationModifier<Value: Equatable>: ViewModifier {
    let animation: Animation
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion || Motion.isReduced ? Motion.reduced : animation, value: value)
    }
}
