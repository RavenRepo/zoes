import DesignSystem
import SwiftUI

@MainActor
struct OnboardingAnswerArt: View {
    let live: Bool
    @State private var beat = Beat.waiting
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Beat: Int, Comparable {
        case waiting, finger, tap, lifted, gone, away, working

        static func < (a: Beat, b: Beat) -> Bool { a.rawValue < b.rawValue }

        static let script: [(at: Double, beat: Beat, animation: Animation)] = [
            (1.15, .finger, OnboardingCurve.ease),
            (1.62, .tap, .easeInOut(duration: 0.13)),
            (1.75, .lifted, .easeInOut(duration: 0.13)),
            (1.92, .gone, .easeOut(duration: 0.2)),
            (2.0, .away, .easeIn(duration: 0.38)),
            (2.15, .working, .easeOut(duration: 0.22)),
        ]
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            OnboardingRow(provider: "claude", title: "Wallet connect retry loop", status: beat >= .working ? .working : .needsYou)
                .arrives(live, from: .up)
                .frame(width: OnboardingArt.width - 48)
                .offset(x: 24, y: 116)
            ask
                .opacity(beat >= .away ? 0 : 1)
                .scaleEffect(beat >= .away && !reduceMotion ? 0.97 : 1)
                .offset(y: beat >= .away && !reduceMotion ? 46 : 0)
                .arrives(live, from: .up, delay: 0.45, calm: 0.2)
                .frame(width: OnboardingArt.width - 48)
                .offset(x: 24, y: 212)
        }
        .frame(width: OnboardingArt.width, height: OnboardingArt.height, alignment: .topLeading)
        .task(id: live) {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { beat = .waiting }
            guard live else { return }
            let start = ContinuousClock.now
            for step in Beat.script {
                try? await Task.sleep(until: start + .seconds(step.at))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : step.animation) { beat = step.beat }
            }
        }
    }

    private var ask: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                AgentTile("claude", size: 20)
                Text("Claude Code  ·  Ferry").font(.system(size: 12)).foregroundStyle(Palette.text2.color)
            }
            Text("Allow Bash?").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text.color).padding(.top, 10)
            Text("pnpm add -D @wallet/retry")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.text.color)
                .padding(.horizontal, Space.m)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.fill.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.top, 10)
            HStack(spacing: 10) {
                Button("Deny") {}.buttonStyle(.action(.secondary, fullWidth: true))
                Button("Allow once") {}
                    .buttonStyle(.action(.primary, fullWidth: true))
                    .brightness(beat == .tap ? -0.18 : 0)
                    .scaleEffect(beat == .tap && !reduceMotion ? 0.97 : 1)
                    .overlay { finger }
            }
            .padding(.top, 14)
        }
        .padding(Space.l)
        .cardBackground(radius: 20)
        .floatingShadow()
    }

    private var finger: some View {
        let down = beat >= .finger || reduceMotion
        return Circle()
            .fill(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.32))
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
            .shadow(color: .black.opacity(0.18), radius: 7, y: 4)
            .frame(width: 44, height: 44)
            .scaleEffect(beat == .tap && !reduceMotion ? 0.8 : down ? 1 : 1.15)
            .offset(x: down ? 18 : 66, y: down ? 0 : 74)
            .opacity(beat >= .finger && beat < .gone ? 1 : 0)
    }
}
