import DesignSystem
import SwiftUI

/// On the phone they run `AnswerIntent` without opening the app; in the gallery they only show.
@MainActor
public struct AnswerButtons: View {
    public enum Placement: Hashable, Sendable {
        case lockScreen, island
    }

    let mac: String
    let request: String
    let placement: Placement

    public init(mac: String, request: String, placement: Placement = .lockScreen) {
        self.mac = mac
        self.request = request
        self.placement = placement
    }

    public var body: some View {
        let island = placement == .island
        let allow = button("Allow", decision: "allow", fill: Token.fixed(island ? 0xF3F3F0FF : 0xF4F2FFFF).color, ink: Token.fixed(island ? 0x111111FF : 0x15122AFF).color)
        let deny = button("Deny", decision: "deny", fill: island ? Token.fixed(0x2A2A28FF).color : .white.opacity(0.12), ink: .white)
        Split(weights: island ? [1, 1.4] : [1, 1], spacing: Space.s) {
            if island {
                deny
                allow
            } else {
                allow
                deny
            }
        }
    }

    private struct Split: Layout {
        let weights: [CGFloat]
        let spacing: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            CGSize(width: proposal.width ?? 0, height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let room = bounds.width - spacing * CGFloat(subviews.count - 1)
            var x = bounds.minX
            for (view, weight) in zip(subviews, weights) {
                let width = room * weight / weights.reduce(0, +)
                view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
                x += width + spacing
            }
        }
    }

    @ViewBuilder
    private func button(_ title: String, decision: String, fill: Color, ink: Color) -> some View {
        let label = Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(height: placement == .island ? 38 : 40)
            .background(fill, in: placement == .island ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)))
        #if os(iOS)
            Button(intent: AnswerIntent(mac: mac, request: request, decision: decision)) { label }.buttonStyle(.plain)
        #else
            Button {} label: { label }.buttonStyle(.plain)
        #endif
    }
}
