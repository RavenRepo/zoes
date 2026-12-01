import DesignSystem
import DiffModel
import Domain
import SwiftUI
import Wire

@MainActor
struct ChangeActions {
    let fold: (String) -> Void
    let stage: (_ paths: [String], _ staged: Bool) -> Void
    let stageAll: (ChangeSection) -> Void
    let discard: ([String]) -> Void
}

/// Equal lines skip their body, so a status read redraws only the rows that changed.
@MainActor
struct ChangeLineView: View, Equatable {
    let line: ChangeLine
    let mac: String
    let tree: String
    let chat: String?
    /// The tree shows each file's name alone under its folder's row.
    let nameOnly: Bool
    let folded: Bool
    /// Nil while a filter hides rows it would still stage.
    let stageAll: String?
    let count: Int
    let writable: Bool
    let busy: Bool
    /// In `==` so every row redraws on entering or leaving select mode; picks are read in `body` and left out, so a pick redraws
    /// only the rows on screen.
    let selecting: Bool
    let selection: ChangeSelection
    let swiped: SwipeOpen
    let actions: ChangeActions
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = GitMetrics.fileRow
    @ScaledMetric(relativeTo: .body) private var folderHeight: CGFloat = RowHeight.single

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.line == b.line && a.nameOnly == b.nameOnly && a.folded == b.folded && a.mac == b.mac && a.tree == b.tree && a.chat == b.chat && a.stageAll == b.stageAll
            && a.count == b.count && a.writable == b.writable && a.busy == b.busy && a.selecting == b.selecting
    }

    var body: some View {
        switch line.row {
        case .header(let section, _):
            ChangeSectionHeader(
                section: section, count: count, folded: folded, stageAll: stageAll, busy: busy, fold: { actions.fold(section.rawValue) },
                stage: { actions.stageAll(section) }
            )
            .padding(.top, Space.xl - Space.xs)
        case .folder(_, let key, let label, let depth, let open):
            Button {
                actions.fold(key)
            } label: {
                FolderRow(label: label, depth: depth, open: open).frame(maxHeight: .infinity)
            }
            .buttonStyle(RowPress())
            .frame(height: folderHeight)
            .cell(line)
        case .file(let section, let f, let depth):
            file(section, f, depth: depth)
            .frame(height: rowHeight)
            .swipe(line.id, open: swiped, leading: stageAction(section, f), trailing: discardAction(section, f))
            .contextMenu {
                let staged = section == .staged
                if writable {
                    Button(staged ? "Unstage" : "Stage", systemImage: staged ? "minus.circle" : "plus.circle") { actions.stage([f.path], !staged) }
                    if !staged {
                        Button("Discard Changes…", systemImage: "arrow.uturn.backward", role: .destructive) { actions.discard([f.path]) }
                    }
                }
                Button("Copy Path", systemImage: "doc.on.doc") { Pasteboard.copy(f.path) }
            }
            .cell(line)
        }
    }

    @ViewBuilder
    private func file(_ section: ChangeSection, _ f: GitFile, depth: Int) -> some View {
        let row = FileRow(
            path: f.path, oldPath: f.oldPath, status: f.status, added: f.added, removed: f.removed, binary: f.binary == true, depth: depth,
            nameOnly: nameOnly)
        if selecting {
            let picked = selection.ids.contains(line.id)
            Button {
                selection.toggle(line.id)
            } label: {
                HStack(spacing: 0) {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle((picked ? Palette.accent : Palette.line2).color)
                        .padding(.leading, Space.m)
                    row
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            .accessibilityAddTraits(picked ? .isSelected : [])
        } else {
            NavigationLink(value: Route.diff(mac: mac, tree: tree, path: f.path, staged: section == .staged, chat: chat)) {
                row.frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
        }
    }

    private func stageAction(_ section: ChangeSection, _ f: GitFile) -> SwipeAction? {
        guard !selecting, writable else { return nil }
        let staged = section == .staged
        return SwipeAction(title: staged ? "Unstage" : "Stage", tint: staged ? Token.fixed(0x5E5E59FF).color : Token.fixed(0x3D3D3AFF).color) {
            actions.stage([f.path], !staged)
        }
    }

    private func discardAction(_ section: ChangeSection, _ f: GitFile) -> SwipeAction? {
        guard !selecting, writable, section == .changes else { return nil }
        return SwipeAction(title: "Discard", tint: Palette.redBar.color) { actions.discard([f.path]) }
    }
}

private struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Palette.press.color : .clear)
    }
}

enum Pasteboard {
    @MainActor static func copy(_ text: String) {
        #if os(iOS)
            UIPasteboard.general.string = text
        #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
