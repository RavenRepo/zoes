import DesignSystem
import SwiftUI
import Wire

@MainActor
struct FileRow: View, Equatable {
    let path: String
    let oldPath: String?
    let status: FileStatus
    let added: Int?
    let removed: Int?
    var binary = false
    var depth = 0
    var nameOnly = false

    var body: some View {
        let _ = BodyCount.hit("FileRow")
        let (name, dir) = GitText.split(path)
        HStack(spacing: 10) {
            FileTypeIcon(path, size: 16)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(oldPath.map { "\(GitText.split($0).name) → \(name)" } ?? name)
                    .font(Typography.body)
                    .foregroundStyle(Palette.text.color)
                    .strikethrough(status == .deleted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !nameOnly, !dir.isEmpty {
                    Text(dir)
                        .font(Typography.meta)
                        .foregroundStyle(Palette.text3.color)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .layoutPriority(-1)
                }
            }
            Spacer(minLength: Space.s)
            LineCounts(status: status, added: added, removed: removed, binary: binary)
        }
        .padding(.leading, CGFloat(depth) * GitMetrics.indent)
        .padding(.horizontal, Space.m)
        .frame(minHeight: GitMetrics.fileRow)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct LineCounts: View, Equatable {
    let status: FileStatus?
    let added: Int?
    let removed: Int?
    var binary = false

    var body: some View {
        HStack(spacing: Space.xs) {
            if binary {
                Text("binary").foregroundStyle(Palette.text3.color)
            } else {
                let shown = Self.shown(status)
                if let added, shown.added { Text("+\(added)").foregroundStyle(Palette.green.color) }
                if let removed, shown.removed { Text("−\(removed)").foregroundStyle(Palette.red.color) }
            }
        }
        .font(Typography.diffStat)
    }

    nonisolated static func shown(_ status: FileStatus?) -> (added: Bool, removed: Bool) {
        (status != .deleted, status != .added && status != .untracked)
    }
}

enum GitMetrics {
    static let fileRow: CGFloat = 48
    /// How far each folder of the tree sets its rows in: past a folder row's chevron.
    static let indent: CGFloat = 18
}
