import DesignSystem
import SwiftUI

@MainActor
struct ErrorRow: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.red.color)
            Text(message).font(Typography.body).foregroundStyle(Palette.red.color).textSelection(.enabled)
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark").hitTarget() }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}
