import SwiftUI

/// Always neutral: status is a dot or glyph, never a coloured chip.
@MainActor
public struct Chip: View {
    public enum Style: Hashable, Sendable {
        case filled, outlined, on
    }

    let text: String
    let icon: Icon?
    let mono: Bool
    let style: Style
    let large: Bool

    public init(_ text: String, icon: Icon? = nil, mono: Bool = false, style: Style = .filled, large: Bool = false) {
        self.text = text
        self.icon = icon
        self.mono = mono
        self.style = style
        self.large = large
    }

    public var body: some View {
        HStack(spacing: large ? 6 : 5) {
            if let icon { icon.image(size: 12).font(.system(size: large ? 12 : 11, weight: .medium)) }
            Text(text).font(mono ? Typography.branch : .system(size: large ? 13 : 12, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle((style == .on ? Palette.textInverse : Palette.text).color)
        .padding(.horizontal, large ? Space.m : 9)
        .frame(height: large ? 32 : 24)
        .background(fill, in: Capsule(style: .circular))
        .overlay {
            if style == .outlined { Capsule(style: .circular).strokeBorder(Palette.line.color, lineWidth: Border.width) }
        }
    }

    private var fill: Color {
        switch style {
        case .filled: Palette.fill.color
        case .outlined: .clear
        case .on: Palette.text.color
        }
    }
}
