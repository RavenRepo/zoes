import DesignSystem
import SwiftUI

@MainActor
struct KeyBar: View {
    let held: KeyMods
    let enabled: Bool
    let press: (TerminalKey) -> Void
    let toggle: (KeyMods) -> Void
    let paste: () -> Void

    /// Its keys and the padding above and below them.
    nonisolated static let height = keyHeight + 2 * inset
    private nonisolated static let keyHeight: CGFloat = 36
    private nonisolated static let inset = Space.s

    private nonisolated static let bar = Token.fixed(0x1A1A19FF)
    private nonisolated static let key = Token.fixed(0x2A2A28FF)
    private nonisolated static let keyText = Token.fixed(0xEDEDE8FF)
    private nonisolated static let keyOn = Token.fixed(0xEDEDE8FF)
    private nonisolated static let keyOnText = Token.fixed(0x111111FF)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                key("esc") { press(.escape) }
                key("tab") { press(.tab) }
                modifier("ctrl", .ctrl)
                modifier("alt", .alt)
                key("←", label: "Left") { press(.left) }
                key("↑", label: "Up") { press(.up) }
                key("↓", label: "Down") { press(.down) }
                key("→", label: "Right") { press(.right) }
                ForEach(["~", "|", "/", "-"], id: \.self) { c in key(c) { press(.text(c)) } }
                key("paste", label: "Paste", paste)
            }
            .padding(.horizontal, Space.s)
            .padding(.vertical, Self.inset)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .background(Self.bar.color.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: Border.width) }
    }

    private func key(_ text: String, label: String? = nil, _ action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            keyFace(text)
        }
        .buttonStyle(KeyStyle(on: false))
        .accessibilityLabel(label ?? text)
    }

    private func modifier(_ text: String, _ mod: KeyMods) -> some View {
        let on = held.contains(mod)
        return Button {
            Haptics.tap()
            toggle(mod)
        } label: {
            keyFace(text)
        }
        .buttonStyle(KeyStyle(on: on))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func keyFace(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .padding(.horizontal, 10)
            .frame(minWidth: Self.keyHeight, minHeight: Self.keyHeight)
    }

    private struct KeyStyle: ButtonStyle {
        let on: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle((on ? KeyBar.keyOnText : KeyBar.keyText).color)
                .background(
                    (on ? KeyBar.keyOn : KeyBar.key).color.opacity(configuration.isPressed ? 0.7 : 1),
                    in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: Border.width))
                .padding(.vertical, Space.xs)
                .contentShape(Rectangle())
                .padding(.vertical, -Space.xs)
        }
    }
}
