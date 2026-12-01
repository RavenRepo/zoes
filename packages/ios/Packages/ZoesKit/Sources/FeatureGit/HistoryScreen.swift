import DesignSystem
import DiffModel
import Domain
import Foundation
import Stores
import SwiftUI
import Wire

/// A tree's history with its graph, fifty commits a page, loading more as the list nears its end.
@MainActor
struct HistoryScreen: View {
    let host: HostModel
    let mac: String
    let tree: String
    /// False in the gallery: shows the log the store holds and reads no more.
    let reads: Bool
    @AppStorage private var all: Bool

    init(host: HostModel, mac: String, tree: String, defaults: UserDefaults = .standard, reads: Bool = true) {
        self.host = host
        self.mac = mac
        self.tree = tree
        self.reads = reads
        _all = AppStorage(wrappedValue: false, "git.history.all", store: defaults)
    }

    var body: some View {
        let store = host.git
        let history = store.history(tree)
        let head = store.changes(tree).head
        // Rows are built lazily, after a reload may have emptied the store's own lists, so they read these copies.
        let layout = history.layout
        let commits = history.commits
        let tips = history.tips
        let lanes = min(layout.width, GraphCell.maxLanes)
        let now = Int(Date().timeIntervalSince1970)
        ScrollView {
            VStack(spacing: Space.l) {
                allBranches
                if !commits.isEmpty {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(zip(commits.indices, commits)), id: \.1.sha) { i, commit in
                            NavigationLink(value: Route.commit(mac: mac, tree: tree, sha: commit.sha)) {
                                HistoryRow(
                                    commit: commit, edges: GraphEdges(layout.rows[i], sha: commit.sha, parents: commit.parents.count),
                                    column: layout.rows[i].column, color: layout.rows[i].color, lanes: lanes,
                                    labels: Self.labels(commit.sha, tips: tips, head: head), now: now)
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .top) {
                                if i > 0 { RowSeparator(inset: Space.s + GraphCell.width(lanes) + Space.s) }
                            }
                            .onAppear {
                                if reads, i >= commits.count - 10 { Task { await store.loadHistory(tree, all: all) } }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .cardBackground()
                }
                if history.loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let error = history.error {
                    ErrorRow(message: error) { history.error = nil }
                } else if history.commits.isEmpty, !history.more {
                    Text("No commits yet").foregroundStyle(Palette.text3.color)
                }
            }
            .padding(EdgeInsets(top: Space.xs, leading: Space.l, bottom: Space.xl, trailing: Space.l))
        }
        .screenBackground()
        .toolbar {
            ToolbarItem(placement: .principal) { GitTitle("History", branch: head?.branch) }
        }
        .navigationTitle("History")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await store.refreshHistory(tree) }
        .task(id: all) {
            guard reads else { return }
            if history.all != all || history.commits.isEmpty { await store.loadHistory(tree, all: all) }
        }
        // The tree's rev moves with a commit made here or anywhere else; a first page with the same tips changes nothing.
        .task(id: head?.rev) {
            if reads, !history.commits.isEmpty { await store.refreshHistory(tree) }
        }
        .onAppear { store.show(tree) }
        .onDisappear { store.hide(tree) }
    }

    private var allBranches: some View {
        HStack(spacing: Space.m) {
            RowIcon(.branch)
            Text("All Branches").font(Typography.rowTitle).foregroundStyle(Palette.text.color)
            Spacer(minLength: 0)
            Toggle("All Branches", isOn: $all).labelsHidden().toggleStyle(.switch).tint(Palette.greenBar.color)
        }
        .padding(.horizontal, Space.m)
        .frame(minHeight: RowHeight.single)
        .cardBackground()
    }

    /// The tips pointing at a commit, named from the tree's status where it knows them.
    nonisolated static func labels(_ sha: String, tips: LogTips, head: GitHead?) -> [TipLabel] {
        var out: [TipLabel] = []
        if sha == tips.head { out.append(TipLabel(name: tips.branch ?? "HEAD", color: .head)) }
        if sha == tips.upstream { out.append(TipLabel(name: head?.upstream ?? "upstream", color: .upstream)) }
        if sha == tips.base { out.append(TipLabel(name: head?.base ?? "base", color: .base)) }
        return out
    }
}

struct TipLabel: Hashable {
    let name: String
    let color: LaneColor
}
