import DesignSystem
import SwiftUI

struct Checkerboard: View {
    var cell: CGFloat = 12

    var body: some View {
        Canvas { canvas, size in
            canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.surface.color))
            let shade = GraphicsContext.Shading.color(Palette.fill2.color)
            for row in 0..<Int((size.height / cell).rounded(.up)) {
                for column in 0..<Int((size.width / cell).rounded(.up)) where (row + column) % 2 == 0 {
                    canvas.fill(Path(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)), with: shade)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
