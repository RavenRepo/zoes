import DesignSystem
import Domain
import SwiftUI
import Wire

@MainActor
struct CommentsRow: View {
    let threads: [ReviewThread]
    let route: Route

    var body: some View {
        // A value link, so the screen is in the stack's path and a file opened from it keeps it.
        NavigationLink(value: route) {
            GroupCard(["comments"], id: \.self, separatorInset: Space.m) { _ in
                GroupRow("Comments", leading: { RowIcon(.sessions) }, trailing: { RowValue(PullRequestText.commentsValue(threads)) })
            }
        }
        .buttonStyle(.plain)
    }
}
