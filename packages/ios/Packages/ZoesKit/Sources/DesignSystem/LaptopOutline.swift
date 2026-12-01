import SwiftUI

/// Drawn because SF Symbols' `laptopcomputer` is filled.
public struct LaptopOutline: View {
    let size: CGFloat

    public init(size: CGFloat = 16) {
        self.size = size
    }

    public var body: some View {
        Shape24().stroke(style: StrokeStyle(lineWidth: 1.5 * size / 24, lineCap: .round, lineJoin: .round)).frame(width: size, height: size)
    }

    struct Shape24: Shape {
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 24
            var p = Path()
            p.addRoundedRect(in: CGRect(x: 5 * k, y: 5 * k, width: 14 * k, height: 10 * k), cornerSize: CGSize(width: 1.8 * k, height: 1.8 * k), style: .continuous)
            p.move(to: CGPoint(x: 2.5 * k, y: 19 * k))
            p.addLine(to: CGPoint(x: 21.5 * k, y: 19 * k))
            return p
        }
    }
}
