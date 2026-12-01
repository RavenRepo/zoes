import DesignSystem
import Stores
import SwiftUI
import Wire

struct ResolveAction {
    let title: String
    let progress: String?
    let run: () -> Void
}

@MainActor
struct MergeBar: View {
    let store: GitHubStore
    let model: TreePullRequest
    let pr: PullRequest
    let offline: Bool
    let cleanup: WorktreeCleanup?
    @Binding var deleteAfter: Bool
    @Binding var method: MergeMethod
    @Binding var choosing: Bool
    let resolve: ResolveAction?
    let merged: () -> Void

    @State private var merging = false

    var body: some View {
        PrBottomBar {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: Space.s) { action }
                if let note { Text(note).textStyle(.meta).foregroundStyle(Palette.text2.color).lineLimit(2) }
                if cleanup != nil, !pr.draft { deleteToggle }
            }
        }
        .confirmationDialog("Merge #\(pr.number) into \(pr.base)?", isPresented: $merging, titleVisibility: .visible) {
            let chosen = method
            Button(chosen.label) {
                Task {
                    await store.merge(model.tree, method: chosen)
                    if model.pr?.state == "MERGED" {
                        Haptics.success()
                        merged()
                    } else {
                        Haptics.warning()
                    }
                }
            }
        } message: {
            Text(deleteAfter && cleanup != nil ? "The branch stays; then the worktree is deleted." : "The branch stays.")
        }
    }

    @ViewBuilder
    private var action: some View {
        if pr.draft {
            Button {
                Haptics.tap()
                Task { await store.markReady(model.tree) }
            } label: {
                Text(model.busy ?? "Ready for review")
            }
            .buttonStyle(.action(.primary, fullWidth: true))
            .disabled(model.busy != nil || offline)
        } else if pr.gate == .conflicts, let resolve {
            Button {
                Haptics.tap()
                resolve.run()
            } label: {
                Text(resolve.title)
            }
            .buttonStyle(.action(.primary, fullWidth: true))
            .disabled(resolve.progress != nil || offline)
        } else {
            let ready = pr.gate == .ready && model.busy == nil && !offline
            HStack(spacing: 0) {
                Button { merging = true } label: {
                    HStack(spacing: Space.s) {
                        Icon.branch.image(size: 16)
                        Text(method.label)
                    }
                    .padding(.horizontal, Space.l)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .opacity(ready ? 1 : 0.45)
                }
                .disabled(!ready)
                Button { choosing.toggle() } label: {
                    Icon.chevronDown.image(size: 14)
                        .frame(width: 48, height: 44)
                        .background(Palette.textInverse.color.opacity(0.12))
                        .overlay(alignment: .leading) { Palette.textInverse.color.opacity(0.2).frame(width: Border.width) }
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Merge method")
                .accessibilityValue(method.label)
            }
            .buttonStyle(.plain)
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(Palette.textInverse.color)
            .background(Palette.text.color)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
    }

    private var note: String? {
        PullRequestText.mergeNote(pr, busy: model.busy, resolving: resolve?.progress)
    }

    private var deleteToggle: some View {
        HStack(spacing: Space.s) {
            Toggle("Delete the worktree after merging", isOn: $deleteAfter)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Palette.greenBar.color)
                .fixedSize()
                .scaleEffect(0.7, anchor: .leading)
                .frame(width: 36, height: 22, alignment: .leading)
            Text("Delete the worktree after merging").textStyle(.meta).foregroundStyle(Palette.text2.color)
        }
        .accessibilityElement(children: .combine)
    }
}
