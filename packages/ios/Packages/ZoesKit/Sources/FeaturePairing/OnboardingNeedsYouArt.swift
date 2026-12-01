import DesignSystem
import SwiftUI

@MainActor
struct OnboardingNeedsYouArt: View {
    let live: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            banner
                .frame(width: OnboardingArt.width - 28)
                .arrives(live, from: .drop, delay: 0.95)
                .offset(x: 14, y: 44)
            VStack(spacing: 10) {
                OnboardingRow(provider: "claude", title: "Wallet connect retry loop", status: .needsYou)
                    .arrives(live, from: .up, delay: 0.15)
                OnboardingRow(provider: "cursor", title: "Apple Pay sheet", status: .working)
                    .arrives(live, from: .up, delay: 0.27)
                OnboardingRow(provider: "codex", title: "Tests for backoff", status: .done)
                    .arrives(live, from: .up, delay: 0.39)
            }
            .frame(width: OnboardingArt.width - 48)
            .offset(x: 24, y: 164)
        }
        .frame(width: OnboardingArt.width, height: OnboardingArt.height, alignment: .topLeading)
    }

    private var banner: some View {
        HStack(spacing: 11) {
            NotificationIcon(size: 36)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.s) {
                    Text("Allow Bash?").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text.color)
                    Spacer(minLength: 0)
                    Text("now").font(.system(size: 12)).foregroundStyle(Palette.text2.color)
                }
                Text("Claude Code · Wallet connect retry loop").font(.system(size: 13.5)).foregroundStyle(Palette.text2.color).lineLimit(1)
            }
        }
        .padding(EdgeInsets(top: 11, leading: 11, bottom: 11, trailing: 14))
        .background(Palette.surface.color.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.line.color, lineWidth: Border.width))
        .floatingShadow()
    }
}
