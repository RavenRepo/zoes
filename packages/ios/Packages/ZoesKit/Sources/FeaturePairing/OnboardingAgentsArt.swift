import DesignSystem
import SwiftUI

@MainActor
struct OnboardingAgentsArt: View {
    let live: Bool

    private struct Chip {
        let provider: String
        let name: String
        let at: CGPoint
        let from: CGSize
        let drift: CGSize
        let period: Double
    }

    private static let chips = [
        Chip(provider: "claude", name: "Claude Code", at: CGPoint(x: 22, y: 62), from: CGSize(width: -260, height: 0), drift: CGSize(width: 3, height: -4), period: 6.2),
        Chip(provider: "codex", name: "Codex", at: CGPoint(x: 264, y: 50), from: CGSize(width: 260, height: 0), drift: CGSize(width: -3, height: -3), period: 5.6),
        Chip(provider: "cursor", name: "Cursor", at: CGPoint(x: 10, y: 166), from: CGSize(width: -260, height: 0), drift: CGSize(width: 4, height: 3), period: 6.8),
        Chip(provider: "grok", name: "Grok", at: CGPoint(x: 298, y: 154), from: CGSize(width: 260, height: 0), drift: CGSize(width: -4, height: 4), period: 5.9),
        Chip(provider: "opencode", name: "OpenCode", at: CGPoint(x: 26, y: 270), from: CGSize(width: -260, height: 0), drift: CGSize(width: 3, height: 4), period: 6.5),
        Chip(provider: "pi", name: "Pi", at: CGPoint(x: 314, y: 262), from: CGSize(width: 260, height: 0), drift: CGSize(width: -3, height: -4), period: 5.4),
        Chip(provider: "hermes", name: "Hermes", at: CGPoint(x: 72, y: 356), from: CGSize(width: 0, height: 320), drift: CGSize(width: 4, height: -3), period: 6.9),
        Chip(provider: "antigravity", name: "Antigravity", at: CGPoint(x: 202, y: 364), from: CGSize(width: 0, height: 320), drift: CGSize(width: -4, height: -3), period: 6.1),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Mascot(.waiting, size: 128)
                .drifts(by: CGSize(width: 0, height: -6), period: 3.6)
                .frame(width: 128, height: 128)
                .offset(x: (OnboardingArt.width - 128) / 2, y: 116)
            ForEach(Array(Self.chips.enumerated()), id: \.offset) { index, chip in
                pill(chip)
                    .drifts(by: chip.drift, period: chip.period)
                    .arrives(live, from: .fly(chip.from.width, chip.from.height), delay: 0.2 + Double(index) * 0.12, calm: Double(index) * 0.04)
                    .offset(x: chip.at.x, y: chip.at.y)
            }
        }
        .frame(width: OnboardingArt.width, height: OnboardingArt.height, alignment: .topLeading)
    }

    private func pill(_ chip: Chip) -> some View {
        HStack(spacing: 7) {
            BrandMark(chip.provider, size: 18)
            Text(chip.name).font(.system(size: 13.5, weight: .medium))
        }
        .foregroundStyle(Palette.text.color)
        .padding(.leading, 9)
        .padding(.trailing, 13)
        .frame(height: 34)
        .background(Palette.surface.color, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line.color, lineWidth: Border.width))
        .floatingShadow()
        .fixedSize()
    }
}
