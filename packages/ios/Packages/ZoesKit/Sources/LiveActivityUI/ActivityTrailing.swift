import ActivityModel
import SwiftUI

@MainActor
public struct ActivityTrailing: View {
    let trailing: ActivityDisplay.Trailing

    public init(_ trailing: ActivityDisplay.Trailing) {
        self.trailing = trailing
    }

    public var body: some View {
        switch trailing {
        case .needs(let n):
            Text(n == 1 ? "Needs you" : "!\(n)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ActivityInk.needsYou)
                .accessibilityLabel("\(n) \(n == 1 ? "needs" : "need") you")
        case .timer(let since):
            Text(timerInterval: since...Date.distantFuture, countsDown: false)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 56)
        case .unseen(let n):
            Label("\(n)", systemImage: "checkmark")
                .labelStyle(.titleAndIcon)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .accessibilityLabel("\(n) done")
        case .none:
            EmptyView()
        }
    }
}
