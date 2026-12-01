import DesignSystem
import SwiftUI

@MainActor
struct PrBottomBar<Content: View>: View {
    let padding: CGFloat
    @ViewBuilder let content: Content

    init(padding: CGFloat = Space.m, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .raised(in: RoundedRectangle(cornerRadius: Radius.composer, style: .continuous), fill: Palette.surface)
            .padding(.horizontal, Space.l)
            .background(alignment: .bottom) {
                LinearGradient(
                    stops: [.init(color: Palette.bg.color.opacity(0), location: 0), .init(color: Palette.bg.color, location: 0.4)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 180)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
    }
}
