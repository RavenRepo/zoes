import SwiftUI

@MainActor
public struct Seal: View {
    let size: CGFloat
    let disc: Bool

    public init(size: CGFloat = 16, disc: Bool = false) {
        self.size = size
        self.disc = disc
    }

    public var body: some View {
        Canvas { canvas, box in
            let k = box.width / 16
            canvas.scaleBy(x: k, y: k)
            canvas.fill(Self.scallop, with: .color(Palette.success.color))
            var check = Path()
            check.move(to: CGPoint(x: 5, y: 8.3))
            check.addLine(to: CGPoint(x: 7.1, y: 10.4))
            check.addLine(to: CGPoint(x: 11.1, y: 5.9))
            canvas.stroke(check, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .background {
            if disc { Circle().fill(Palette.success.color.opacity(0.13)).frame(width: size * 44 / 32, height: size * 44 / 32) }
        }
        .accessibilityHidden(true)
    }

    /// As the desktop's polygon draws them.
    nonisolated static let scallop: Path = {
        var path = Path()
        for k in 0..<120 {
            let phi = 2 * Double.pi * Double(k) / 120
            let r = 7.15 + 0.45 * cos(10 * phi)
            let point = CGPoint(x: 8 + r * sin(phi), y: 8 - r * cos(phi))
            if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }()
}
