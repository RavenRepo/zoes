import DesignSystem
import SwiftUI

@MainActor
public struct FloatingBar<Content: View>: View {
    let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: Space.s) { content }
            .padding(.horizontal, Space.s)
            .frame(height: 52)
            .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.composer, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.composer, style: .continuous).strokeBorder(Palette.line.color, lineWidth: Border.width))
            .floatingShadow()
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.xs)
            .background(alignment: .bottom) {
                LinearGradient(colors: [Palette.bg.color.opacity(0), Palette.bg.color], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.4))
                    .frame(height: 150)
                    .allowsHitTesting(false)
            }
    }
}

public struct BarButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var isEnabled

    public init(primary: Bool = false) {
        self.primary = primary
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle((primary ? Palette.textInverse : Palette.text).color)
            .padding(.horizontal, Space.m)
            .frame(height: 36)
            .background((primary ? Palette.text : Palette.surface).color, in: Capsule(style: .circular))
            .overlay { if !primary { Capsule(style: .circular).strokeBorder(Palette.line.color, lineWidth: Border.width) } }
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.45)
    }
}
