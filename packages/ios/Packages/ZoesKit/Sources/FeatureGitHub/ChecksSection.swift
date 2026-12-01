import DesignSystem
import SwiftUI
import Wire

@MainActor
struct ChecksSection: View {
    let pr: PullRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader("Checks", count: PullRequestText.checksCount(pr))
            if pr.runs.isEmpty {
                Text("No checks on this branch").textStyle(.footnote).foregroundStyle(Palette.text2.color)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .padding(.horizontal, Space.m)
                    .cardBackground()
            } else {
                GroupCard(Array(PullRequestText.orderedChecks(pr).enumerated()), id: \.offset) { CheckRow(run: $0.element) }
            }
        }
    }
}
