import DesignSystem
import DiffModel
import SwiftUI

@MainActor
struct GraphCell: View {
    let edges: GraphEdges
    let column: Int
    let color: LaneColor
    let lanes: Int
    nonisolated static let laneWidth: CGFloat = 14
    nonisolated static let maxLanes = 8

    var body: some View {
        Canvas { ctx, size in
            let mid = size.height / 2
            let dot = CGPoint(x: Self.x(column), y: mid)
            for t in edges.through {
                stroke(&ctx, from: CGPoint(x: Self.x(t.from), y: 0), to: CGPoint(x: Self.x(t.to), y: size.height), t.color)
            }
            for e in edges.into {
                stroke(&ctx, from: CGPoint(x: Self.x(e.column), y: 0), to: dot, e.color)
            }
            for e in edges.out {
                stroke(&ctx, from: dot, to: CGPoint(x: Self.x(e.column), y: size.height), e.color)
            }
            let r: CGFloat = 5
            let ring = Path(ellipseIn: CGRect(x: dot.x - r, y: dot.y - r, width: r * 2, height: r * 2))
            ctx.fill(ring, with: .color(Palette.surface.color))
            ctx.stroke(ring, with: .color(Self.token(color).color), lineWidth: 2)
        }
        .frame(width: Self.width(lanes))
        .clipped()
        .accessibilityHidden(true)
    }

    private func stroke(_ ctx: inout GraphicsContext, from: CGPoint, to: CGPoint, _ color: LaneColor) {
        var p = Path()
        p.move(to: from)
        if from.x == to.x {
            p.addLine(to: to)
        } else {
            let midY = (from.y + to.y) / 2
            p.addCurve(to: to, control1: CGPoint(x: from.x, y: midY), control2: CGPoint(x: to.x, y: midY))
        }
        ctx.stroke(p, with: .color(Self.token(color).color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    nonisolated static func x(_ lane: Int) -> CGFloat { laneWidth * (CGFloat(lane) + 0.5) }

    nonisolated static func width(_ lanes: Int) -> CGFloat { laneWidth * CGFloat(max(lanes, 1)) }

    nonisolated static func token(_ color: LaneColor) -> Token {
        switch color {
        case .head: Palette.accent
        case .upstream, .base, .lane: Palette.text3
        }
    }
}
