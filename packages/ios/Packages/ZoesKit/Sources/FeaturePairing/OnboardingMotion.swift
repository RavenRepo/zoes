import SwiftUI

enum OnboardingCurve {
    static func spring(_ duration: Double) -> Animation { .timingCurve(0.34, 1.56, 0.64, 1, duration: duration) }
    static let page = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.48)
    static let ease = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.42)
}

struct Arrival: Sendable {
    var offset = CGSize.zero
    var scale: CGFloat = 1
    var duration = 0.52

    static let up = Arrival(offset: CGSize(width: 0, height: 28), scale: 0.97)
    static let drop = Arrival(offset: CGSize(width: 0, height: -36), scale: 0.97)
    static let pop = Arrival(scale: 0.6, duration: 0.42)
    static func fly(_ dx: CGFloat, _ dy: CGFloat) -> Arrival { Arrival(offset: CGSize(width: dx, height: dy), scale: 0.86, duration: 0.56) }
}

/// With Reduce Motion it fades in place after `calm`, the delay the design's reduced-motion stylesheet gives it.
private struct Arrives: ViewModifier {
    let live: Bool
    let from: Arrival
    let delay: Double
    let calm: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moved = !shown && !reduceMotion
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(moved ? from.scale : 1)
            .offset(moved ? from.offset : .zero)
            .onChange(of: live, initial: true) { _, live in
                guard live else {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { shown = false }
                    return
                }
                withAnimation(reduceMotion ? .easeOut(duration: 0.2).delay(calm) : OnboardingCurve.spring(from.duration).delay(delay)) {
                    shown = true
                }
            }
    }
}

private struct Drifts: ViewModifier {
    let by: CGSize
    let period: Double
    @State private var away = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(away && !reduceMotion ? by : .zero)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true)) { away = true }
            }
    }
}

extension View {
    func arrives(_ live: Bool, from: Arrival, delay: Double = 0, calm: Double = 0) -> some View {
        modifier(Arrives(live: live, from: from, delay: delay, calm: calm))
    }

    func drifts(by: CGSize, period: Double) -> some View {
        modifier(Drifts(by: by, period: period))
    }
}
