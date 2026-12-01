import Domain
import SwiftUI

/// A tile shows only the mark; state lives at the row's trailing edge.
@MainActor
public struct AgentTile: View {
    let provider: String
    let size: CGFloat
    let running: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ provider: String, size: CGFloat = 28, running: Bool = false) {
        self.provider = provider
        self.size = size
        self.running = running
    }

    public var body: some View {
        let colors = Self.colors(provider)
        let radius = Radius.agentTile(size)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(colors.fill.color)
            shape.strokeBorder(colors.line.color, lineWidth: Border.width)
            mark(colors.ink)
        }
        .frame(width: size, height: size)
        .overlay {
            if running { ring(colors.ink, radius: radius) }
        }
        .accessibilityElement()
        .accessibilityLabel(AgentName.full(provider).map { running ? "\($0), running" : $0 } ?? provider)
    }

    @ViewBuilder
    private func mark(_ ink: Token) -> some View {
        if let agent = AgentName(rawValue: provider) {
            let shape = Mark.of(agent).shape
            Mark(shape: Self.fitted(shape)).fill(ink.color).frame(width: size * Self.markScale(size), height: size * Self.markScale(size))
        } else {
            Image(systemName: "sparkle").resizable().scaledToFit().foregroundStyle(ink.color).frame(width: size * 0.5, height: size * 0.5)
        }
    }

    private func ring(_ ink: Token, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
        return ZStack {
            shape.strokeBorder(ink.color.opacity(scheme == .dark ? 0.28 : 0.22), lineWidth: 1.5)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
                let turn = reduceMotion ? 0.3 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                shape.strokeBorder(
                    AngularGradient(
                        stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.55), .init(color: ink.color, location: 0.8), .init(color: .clear, location: 1)],
                        center: .center, angle: .degrees(turn * 360)),
                    lineWidth: 1.5)
            }
        }
        .padding(-4)
        .allowsHitTesting(false)
    }

    /// A 16pt tile gives the mark more room, as the desktop's does.
    nonisolated static func markScale(_ size: CGFloat) -> CGFloat { size <= 16 ? 0.72 : 0.62 }

    /// Scaled on its longer side so every agent's mark sits at the same size.
    nonisolated static func fitted(_ shape: Path) -> Path {
        let box = shape.boundingRect
        guard box.width > 0, box.height > 0 else { return shape }
        let k = 24 / max(box.width, box.height)
        return shape.applying(
            CGAffineTransform(translationX: 12, y: 12).scaledBy(x: k, y: k).translatedBy(x: -box.midX, y: -box.midY))
    }

    public nonisolated static func colors(_ provider: String) -> (fill: Token, line: Token, ink: Token) {
        let tint: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32)
        switch AgentName(rawValue: provider) {
        case .claude: tint = (0xFAEFEB, 0xF5DCD3, 0xD97757, 0x412D26, 0x5F3C30, 0xD97757)
        case .omp: tint = (0xF2ECFE, 0xE3D6FC, 0x9362F4, 0x332946, 0x463568, 0x9362F4)
        case .antigravity: tint = (0xE6F0FF, 0xC9E0FF, 0x3186FF, 0x1F3048, 0x23426C, 0x3186FF)
        default: tint = (0xF2F2F0, 0xE2E2DE, 0x1A1A18, 0x2A2A28, 0x3A3A37, 0xF3F3F0)
        }
        func t(_ light: UInt32, _ dark: UInt32) -> Token { Token(light << 8 | 0xFF, dark << 8 | 0xFF) }
        return (t(tint.0, tint.3), t(tint.1, tint.4), t(tint.2, tint.5))
    }
}
