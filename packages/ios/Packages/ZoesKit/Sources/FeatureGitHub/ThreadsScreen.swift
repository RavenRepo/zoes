import ChatModel
import DesignSystem
import Domain
import Stores
import SwiftUI
import Wire

/// A PR's review threads by file: reply, resolve and reopen, with Undo, and send one or all open ones to the agent.
@MainActor
struct ThreadsScreen: View {
    let store: GitHubStore
    let model: TreePullRequest
    var mac = PrMac()
    var now: Int?
    var fix = FixContext()

    @State private var filter = ThreadFilter()
    @State private var replying: ReviewThread?
    @State private var fixing: FixRequest?

    init(
        store: GitHubStore, model: TreePullRequest, mac: PrMac = PrMac(), now: Int? = nil, filter: ThreadFilter = ThreadFilter(),
        fix: FixContext = FixContext()
    ) {
        self.store = store
        self.model = model
        self.mac = mac
        self.now = now
        self.fix = fix
        _filter = State(initialValue: filter)
    }

    var body: some View {
        let threads = model.pr?.threads ?? []
        let shown = ThreadGroups.group(threads, filter).flatMap(\.threads)
        ScrollView {
            LazyVStack(spacing: Space.m) {
                SegmentedControl(
                    [Segment("open", title: "Unresolved \(ThreadGroups.unresolved(threads))"), Segment("all", title: "All \(threads.count)")],
                    selected: filter.resolved ? "all" : "open"
                ) { filter.resolved = $0 == "all" }
                .padding(.top, Space.xs)
                .padding(.bottom, Space.xs)
                if threads.contains(where: \.outdated) { outdatedToggle }
                if let empty = ThreadGroups.empty(threads, filter) { emptyRow(empty) }
                ForEach(shown) { thread in
                    VStack(spacing: Space.s) {
                        ThreadCard(
                            thread: thread, now: now ?? Int(Date().timeIntervalSince1970), file: file(thread), offline: mac.offline,
                            sent: model.fixing?.threads.contains(thread.id) ?? false, provider: fix.target.provider, send: send(thread)
                        ) {
                            replying = thread
                        } resolve: { resolved in
                            Haptics.tap()
                            Task { await store.resolve(model.tree, thread: thread.id, resolved: resolved) }
                        }
                        if let body = model.unposted[thread.id] {
                            UnpostedReply(text: body, offline: mac.offline) {
                                Task { await store.reply(model.tree, thread: thread.id, body: body) }
                            } edit: {
                                store.unpost(model.tree, thread: thread.id, edit: true)
                                replying = thread
                            } delete: {
                                store.unpost(model.tree, thread: thread.id, edit: false)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.xl)
        }
        .screenBackground()
        .topBar { TopBar { TopBarTitle("Comments") { if let number = model.pr?.number { Text("#\(number)") } } } }
        .navigationTitle("Comments")
        .errorAlert(model)
        .sendsFixes($fixing, store: store, tree: model.tree, context: fix)
        .animation(.default, value: filter)
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                ToastBar(notice.text, actionTitle: "Undo", act: notice.undo == nil ? nil : { Task { await store.undo(model.tree) } }).disabled(mac.offline)
            }
        }
        .animation(.snappy, value: model.notice)
        .sheet(item: $replying) { thread in
            ReplySheet(thread: thread, draft: model.drafts[thread.id] ?? "", footer: PullRequestText.postsAs(login: store.status?.login, mac: mac.name),
                       offline: mac.offline) {
                model.drafts[thread.id] = $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
            } send: { body in
                Task { await store.reply(model.tree, thread: thread.id, body: body) }
            }
        }
    }

    private var outdatedToggle: some View {
        HStack {
            Button { filter.outdated.toggle() } label: { Chip("Outdated", style: filter.outdated ? .on : .outlined) }
                .buttonStyle(.plain)
                .accessibilityValue(filter.outdated ? "Shown" : "Hidden")
            Spacer(minLength: 0)
        }
    }

    /// Send to the agent's title and action, nil when the thread can't be sent.
    private func send(_ thread: ReviewThread) -> (title: String, action: () -> Void)? {
        guard fix.canSend(fixing: model.fixing), let pr = model.pr else { return nil }
        return (fix.target.title("Send to"), { fixing = FixRequest(prompt: FixPrompt.fix(pr, checks: [], threads: [thread]), threads: [thread.id]) })
    }

    /// The file a thread is on, at its line on the new side; the old side's line isn't in today's file.
    private func file(_ thread: ReviewThread) -> Route {
        .file(mac: mac.id, tree: model.tree, path: thread.path, line: thread.left == true ? nil : thread.line)
    }

    @ViewBuilder
    private func emptyRow(_ empty: ThreadGroups.Empty) -> some View {
        HStack(spacing: Space.s) {
            switch empty {
            case .noComments:
                Text("No review comments yet").foregroundStyle(Palette.text2.color)
            case .outdatedHidden(let n):
                Text("\(n) outdated \(n == 1 ? "conversation" : "conversations") hidden").foregroundStyle(Palette.text2.color)
                Spacer(minLength: 0)
                Button { filter.outdated = true } label: { Text("Show").hitTarget() }.buttonStyle(.plain).foregroundStyle(Palette.accent.color)
            case .allResolved:
                Seal()
                Text("All conversations resolved").foregroundStyle(Palette.text.color)
            }
        }
        .font(Typography.footnote)
        .padding(.horizontal, Space.m)
        .frame(maxWidth: .infinity, minHeight: RowHeight.single, alignment: .leading)
        .cardBackground()
    }
}
