import DesignSystem
import SwiftUI

@MainActor
struct FindBar: View {
    @Binding var query: String
    let position: String
    let hasMatches: Bool
    let step: (Int) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            HStack(spacing: 10) {
                Icon.search.image(size: 16).foregroundStyle(Palette.text3.color)
                TextField("Find", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundStyle(Palette.text.color)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { step(1) }
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                Text(position)
                    .font(Typography.meta.monospacedDigit())
                    .foregroundStyle(Palette.text2.color)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, Space.m)
            .frame(height: 40)
            .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder((focused ? Palette.text : Palette.line).color, lineWidth: Border.width)
            }
            stepButton("Previous Match", systemName: "chevron.up", by: -1)
            stepButton("Next Match", systemName: "chevron.down", by: 1)
        }
        .padding(EdgeInsets(top: Space.xs, leading: Space.l, bottom: Space.s, trailing: Space.l))
        .background(Palette.bg.color)
        .onAppear { focused = true }
    }

    private func stepButton(_ label: String, systemName: String, by: Int) -> some View {
        Button { step(by) } label: { CircleMenuLabel(systemName: systemName) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .disabled(!hasMatches)
            .opacity(hasMatches ? 1 : 0.45)
    }
}
