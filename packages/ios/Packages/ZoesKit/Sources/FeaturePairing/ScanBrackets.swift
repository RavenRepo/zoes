import SwiftUI

struct ScanBrackets: View {
    var body: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { corner in
                Corner()
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .butt))
                    .frame(width: 44, height: 44)
                    .rotationEffect(.degrees(Double(corner) * 90))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: [.topLeading, .topTrailing, .bottomTrailing, .bottomLeading][corner])
            }
        }
        .accessibilityHidden(true)
    }

    private struct Corner: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            let line: CGFloat = 1.5
            path.move(to: CGPoint(x: line, y: rect.maxY))
            path.addLine(to: CGPoint(x: line, y: 20))
            path.addArc(center: CGPoint(x: 20, y: 20), radius: 20 - line, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            path.addLine(to: CGPoint(x: rect.maxX, y: line))
            return path
        }
    }
}
