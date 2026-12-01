import SwiftUI

struct ScanLine: View {
    var at: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let at {
            line(at)
        } else if reduceMotion {
            line(0.52)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                line(0.5 + 0.34 * sin(t * 2.2))
            }
        }
    }

    private func line(_ fraction: Double) -> some View {
        GeometryReader { box in
            Capsule().fill(Scan.line)
                .frame(height: 2)
                .shadow(color: Scan.line.opacity(0.6), radius: 9)
                .padding(.horizontal, 24)
                .offset(y: box.size.height * fraction)
        }
        .accessibilityHidden(true)
    }
}
