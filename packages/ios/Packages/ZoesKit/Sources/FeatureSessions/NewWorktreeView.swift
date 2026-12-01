import DesignSystem
import Domain
import Stores
import SwiftUI
import Wire

@MainActor
struct NewWorktreeView: View {
    let host: HostModel
    @State private var draft: NewSessionDraft
    @State private var setup = true
    @State private var requestId: String?
    @Environment(\.dismiss) private var dismiss
    private let seeded: BranchList?

    init(host: HostModel, project: String, source: NewSessionDraft.Source = .new, name: String = "", branches: BranchList? = nil) {
        self.host = host
        var draft = NewSessionDraft(project: project, place: .newWorktree)
        draft.seed = Int.random(in: 0..<1_000_000)
        draft.source = source
        draft.name = name
        _draft = State(initialValue: draft)
        seeded = branches
    }

    private var workspace: WorkspaceStore { host.workspace }
    private var project: Project? { workspace.project(draft.project) }
    private var mainTree: String { NewSessionView.main(of: project) ?? draft.project }
    private var branches: BranchList? { seeded ?? workspace.branches[mainTree] }
    private var taken: Set<String> { Places.taken(project: project, branches: branches) }
    private var problem: String? { draft.problem(taken: taken) }

    var body: some View {
        WorktreeSheet(
            project: project?.name, draft: $draft, branches: branches, branchError: workspace.branchErrors[mainTree],
            retryBranches: { Task { await loadBranches() } }, canChooseSource: true, taken: taken, setup: requestId == nil ? $setup : nil,
            actionTitle: "Create", actionEnabled: requestId == nil && problem == nil, problem: requestId == nil ? problem : nil,
            progress: requestId.map { id in
                CreationProgress(creation: workspace.creations[id]) {
                    workspace.forget(creation: id)
                    requestId = nil
                }
            },
            cancel: {
                if let requestId { workspace.forget(creation: requestId) }
                dismiss()
            }, action: create)
        .task { await loadBranches() }
    }

    /// A failure lands in `branchErrors`, which the branch pickers show.
    private func loadBranches() async {
        _ = try? await workspace.loadBranches(tree: mainTree)
    }

    private func create() {
        let id = WorkspaceStore.newRequestId()
        var request = draft.worktreeCreate(taken: taken, setup: setup)
        request.requestId = id
        requestId = id
        Task {
            do {
                _ = try await workspace.createWorktree(request)
                Haptics.success()
                workspace.forget(creation: id)
                dismiss()
            } catch {
                Haptics.warning()
            }
        }
    }
}
