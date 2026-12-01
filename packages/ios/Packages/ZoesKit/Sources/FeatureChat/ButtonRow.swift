import DesignSystem
import SwiftUI

struct ButtonRow: Layout {
    let primary: CGFloat
    var spacing = Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width } + gaps(subviews)
        let height = widths(width, subviews).enumerated().map { i, w in subviews[i].sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max()
        return CGSize(width: width, height: height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (i, w) in widths(bounds.width, subviews).enumerated() {
            subviews[i].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }

    private func gaps(_ subviews: Subviews) -> CGFloat { spacing * CGFloat(max(subviews.count - 1, 0)) }

    private func widths(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        guard !subviews.isEmpty else { return [] }
        let unit = max(width - gaps(subviews), 0) / (CGFloat(subviews.count - 1) + primary)
        return subviews.indices.map { $0 == subviews.count - 1 ? unit * primary : unit }
    }
}
