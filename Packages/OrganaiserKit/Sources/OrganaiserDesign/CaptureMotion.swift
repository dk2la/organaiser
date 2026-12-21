import SwiftUI

/// The one custom motion in the app (ADR 0004): in the Capture sheet the live transcript and then each
/// Proposal card rise into place, one after another. With Reduce Motion on, they just appear.
/// Every other change uses the standard system animations.
public struct CaptureMotion: Hashable, Sendable {
    /// How far below its place an item starts, in points.
    public var offsetY: CGFloat
    /// The item's starting scale.
    public var scale: CGFloat
    /// Seconds one item takes to settle.
    public var duration: Double
    /// Seconds between one card and the next.
    public var stagger: Double
    /// The longest any card waits, so a Capture with many Proposals does not trickle in.
    public var maxDelay: Double

    static let standard = CaptureMotion(offsetY: 12, scale: 0.97, duration: 0.35, stagger: 0.06, maxDelay: 0.3)

    /// The motion, or nil when Reduce Motion is on.
    public static func spec(reduceMotion: Bool) -> CaptureMotion? {
        reduceMotion ? nil : standard
    }

    /// Seconds the card at `index` (from 0) waits before it rises in.
    public static func delay(ofCard index: Int, reduceMotion: Bool) -> Double {
        guard let spec = spec(reduceMotion: reduceMotion) else { return 0 }
        return min(Double(max(index, 0)) * spec.stagger, spec.maxDelay)
    }
}

public extension View {
    /// The Capture sheet's custom motion: the view rises and fades into place when it first appears,
    /// `index` places after the first. With Reduce Motion on it simply appears.
    func captureAppearance(index: Int = 0) -> some View {
        modifier(CaptureAppearance(index: index))
    }
}

private struct CaptureAppearance: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    func body(content: Content) -> some View {
        let motion = hasAppeared ? nil : CaptureMotion.spec(reduceMotion: reduceMotion)
        content
            .opacity(motion == nil ? 1 : 0)
            .offset(y: motion?.offsetY ?? 0)
            .scaleEffect(motion?.scale ?? 1, anchor: .top)
            .onAppear {
                guard !hasAppeared, let spec = CaptureMotion.spec(reduceMotion: reduceMotion) else {
                    hasAppeared = true
                    return
                }
                withAnimation(
                    .spring(duration: spec.duration, bounce: 0.15)
                        .delay(CaptureMotion.delay(ofCard: index, reduceMotion: reduceMotion))
                ) {
                    hasAppeared = true
                }
            }
    }
}
