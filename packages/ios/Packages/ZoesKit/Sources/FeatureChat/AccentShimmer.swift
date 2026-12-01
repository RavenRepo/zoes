import DesignSystem
import SwiftUI

extension View {
    func accentShimmer(_ active: Bool = true) -> some View {
        modifier(AccentShimmer(active: active))
    }
}

private struct AccentShimmer: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if active && !reduceMotion {
            content.overlay {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                    let phase = Self.phase(at: context.date)
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: phase - 0.15), .init(color: Self.band, location: phase),
                            .init(color: .clear, location: phase + 0.15),
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .mask(content)
                }
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }

    private static let band = Color(red: 0xC3 / 255, green: 0x9C / 255, blue: 0xF5 / 255)

    static func phase(at date: Date) -> Double {
        let period = 2.2
        return 1.2 - 1.4 * date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
    }
}
