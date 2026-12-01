import SwiftUI

@MainActor
public struct CircleMenuLabel: View {
    let systemName: String
    var size: CGFloat = 16

    public init(icon: Icon) {
        systemName = icon.systemName
        size = icon.circleGlyphSize
    }

    public init(systemName: String) {
        self.systemName = systemName
    }

    public var body: some View {
        Image.named(systemName, size: 18)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Palette.text.color)
            .frame(width: 36, height: 36)
            .background(Palette.surface.color, in: Circle())
            .overlay(Circle().strokeBorder(Palette.line.color, lineWidth: Border.width))
            .padding(4)
            .contentShape(Circle())
            .padding(-4)
    }
}
