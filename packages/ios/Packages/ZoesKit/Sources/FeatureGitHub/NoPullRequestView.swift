import DesignSystem
import Domain
import SwiftUI

@MainActor
struct NoPullRequestView: View {
    let newPr: NewPr
    let mac: PrMac
    let tree: String
    let refresh: @MainActor () async -> Void
    let create: () -> Void

    var body: some View {
        ScrollView {
            if newPr.hasCommits {
                VStack(spacing: 0) {
                    VStack(spacing: Space.s) {
                        Mascot(.waiting, size: 112)
                        Text("Ready to open").font(Typography.headline).foregroundStyle(Palette.text.color)
                    }
                    .padding(.top, 40)
                    if !newPr.commits.isEmpty { commits.padding(.top, Space.section) }
                }
                .padding(.horizontal, Space.l)
            } else {
                PrEmpty(title: "Nothing to open yet").containerRelativeFrame(.vertical)
            }
        }
        .screenBackground()
        .refreshable { await refresh() }
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
    }

    private var commits: some View {
        VStack(spacing: Space.m) {
            GroupCard(newPr.commits, id: \.sha, separatorInset: Space.m) { commit in
                NavigationLink(value: Route.commit(mac: mac.id, tree: tree, sha: commit.sha)) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(commit.subject).font(Typography.rowTitle).foregroundStyle(Palette.text.color).lineLimit(1)
                        Text(String(commit.sha.prefix(7))).font(Typography.branch).foregroundStyle(Palette.text2.color)
                    }
                    .padding(.horizontal, Space.m)
                    .frame(maxWidth: .infinity, minHeight: RowHeight.double, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let ahead = newPr.ahead, ahead > newPr.commits.count {
                NavigationLink("Show all in History", value: Route.history(mac: mac.id, tree: tree))
                    .font(Typography.footnote)
                    .foregroundStyle(Palette.accent.color)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: Space.s) {
            if newPr.hasCommits {
                Button(action: create) {
                    HStack(spacing: Space.s) {
                        Icon.prOpen.image(size: 16)
                        Text("Create pull request")
                    }
                }
                .buttonStyle(.action(.primary, fullWidth: true))
                .disabled(mac.offline)
            }
            NavigationLink(value: Route.changes(mac: mac.id, tree: tree)) {
                HStack(spacing: Space.s) {
                    Icon.commit.image(size: 16)
                    Text("Go to Changes")
                }
            }
            .buttonStyle(.action(.secondary, fullWidth: true))
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, 10)
    }
}
