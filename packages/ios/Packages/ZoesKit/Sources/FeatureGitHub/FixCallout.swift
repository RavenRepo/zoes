import ChatModel
import DesignSystem
import SwiftUI

/// What there is to fix on the PR, with Send all to its agent; a phone that may only watch is told how to get it.
@MainActor
struct FixCallout: View {
    let checks: Int
    let comments: Int
    /// The button's title, nil when nothing can be sent.
    let send: String?
    let provider: String?
    let canDrive: Bool
    let mac: PrMac
    let action: () -> Void

    var body: some View {
        let (title, detail) = PullRequestText.fixSummary(checks: checks, comments: comments)
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(TextStyle.rowTitle.weight(.semibold).font).foregroundStyle(Palette.text.color)
            Text(detail).textStyle(.meta).foregroundStyle(Palette.text2.color).padding(.top, Space.xxs)
            if let send {
                Button {
                    Haptics.tap()
                    action()
                } label: {
                    HStack(spacing: Space.s) {
                        if let provider { AgentTile(provider, size: 16) }
                        Text(send)
                    }
                }
                .buttonStyle(.action(.primary, size: .small, fullWidth: true))
                .disabled(mac.offline)
                .padding(.top, Space.m)
            }
            if !canDrive { Text(Composer.viewOnly(mac: mac.name)).textStyle(.meta).foregroundStyle(Palette.text2.color).padding(.top, Space.s) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}
