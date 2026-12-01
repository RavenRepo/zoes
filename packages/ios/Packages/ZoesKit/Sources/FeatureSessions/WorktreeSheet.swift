import DesignSystem
import Domain
import Stores
import SwiftUI
import Wire

/// Inside a `NavigationStack`, which the Base and Branch pickers push on.
@MainActor
struct WorktreeSheet: View {
    let project: String?
    @Binding var draft: NewSessionDraft
    let branches: BranchList?
    var branchError: String?
    var retryBranches: () -> Void = {}
    let canChooseSource: Bool
    let taken: Set<String>
    /// Nil leaves the row out, for a session's worktree, which `agent.create` sets up.
    let setup: Binding<Bool>?
    let actionTitle: String
    var actionEnabled = true
    var problem: String?
    var progress: CreationProgress?
    let cancel: () -> Void
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(project.map { "New Worktree in \($0)" } ?? "New Worktree", actionTitle: actionTitle, actionEnabled: actionEnabled, cancel: cancel, action: action)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let progress {
                        progress
                    } else {
                        WorktreeFields(
                            draft: $draft, branches: branches, branchError: branchError, retryBranches: retryBranches, canChooseSource: canChooseSource,
                            taken: taken)
                    }
                    if let setup {
                        Color.clear.frame(height: Space.xl)
                        setupRow(setup)
                        Text("The project’s setup runs in its own terminal, which stays open.")
                            .font(Typography.meta).foregroundStyle(Palette.text2.color).padding(EdgeInsets(top: Space.s, leading: 4, bottom: 0, trailing: 4))
                    }
                    if let problem {
                        Text(problem).font(Typography.meta).foregroundStyle(Palette.red.color).padding(EdgeInsets(top: Space.s, leading: 4, bottom: 0, trailing: 4))
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.l)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Palette.surface.color.ignoresSafeArea())
        #if os(iOS)
            .hidesNavigationBar()
            .presentationDragIndicator(.hidden)
        #endif
    }

    private func setupRow(_ isOn: Binding<Bool>) -> some View {
        GroupRow("Run setup", leading: {
            Icon.play.image(size: 14).foregroundStyle(Palette.text.color).frame(width: 28, height: 28)
                .cardBackground(Palette.fill, radius: Radius.small)
        }, trailing: {
            Toggle("Run setup", isOn: isOn).labelsHidden().toggleStyle(.switch).tint(Palette.greenBar.color)
        })
        .cardBackground()
    }
}
