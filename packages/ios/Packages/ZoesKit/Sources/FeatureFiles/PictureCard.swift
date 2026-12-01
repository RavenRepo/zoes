import DesignSystem
import SwiftUI

@MainActor
struct PictureCard<Content: View>: View {
    var height: CGFloat = 360
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Checkerboard())
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.line.color, lineWidth: Border.width))
    }
}
