import DesignSystem
import Domain
import SwiftUI
import Wire

@MainActor
struct PrHeader: View {
    let pr: PullRequest
    /// The tree's own branch; `pr.head` is only a commit.
    let branch: String?
    let provider: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                PrStateChip(state: pr.state, draft: pr.draft)
                Text("#\(pr.number)").font(Typography.diffStat).foregroundStyle(Palette.text2.color)
            }
            .padding(.bottom, Space.s)
            Text(pr.title).textStyle(.title).foregroundStyle(Palette.text.color)
            route.padding(.top, Space.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var route: some View {
        HStack(spacing: 5) {
            if let provider {
                AgentTile(provider, size: 16)
                Text(AgentName.full(provider) ?? provider)
                Text("·").foregroundStyle(Palette.text3.color)
            }
            if let branch {
                Text(branch).font(Typography.branch).truncationMode(.middle)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium))
            }
            Text(PullRequestText.baseBranch(pr.base)).font(Typography.branch)
        }
        .font(Typography.meta)
        .foregroundStyle(Palette.text2.color)
        .lineLimit(1)
    }
}
