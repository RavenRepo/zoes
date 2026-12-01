import DesignSystem
import SwiftUI

@MainActor
struct PrEmpty: View {
    let title: String
    var mood: Mascot.Mood = .waiting
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Mascot(mood, size: 112)
            Text(title).font(Typography.headline).foregroundStyle(Palette.text.color).padding(.top, Space.s)
            if let detail {
                Text(detail).textStyle(.footnote).foregroundStyle(Palette.text2.color).multilineTextAlignment(.center).padding(.top, 6)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.action(.secondary, size: .small)).padding(.top, Space.m)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
