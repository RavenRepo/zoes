import DesignSystem
import DiffModel
import SwiftUI

@MainActor
struct DiffHeader: View {
    let path: String
    let doc: DiffDocument?

    var body: some View {
        let (name, dir) = GitText.split(path)
        HStack(spacing: Space.s) {
            FileTypeIcon(path, size: 16)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(doc?.oldPath.map { "\(GitText.split($0).name) → \(name)" } ?? name)
                    .font(Typography.body).foregroundStyle(Palette.text.color).lineLimit(1).truncationMode(.middle)
                if !dir.isEmpty {
                    Text(dir).font(Typography.meta).foregroundStyle(Palette.text3.color).lineLimit(1).truncationMode(.head).layoutPriority(-1)
                }
                Icon.chevronDown.image(size: 14).font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.text3.color)
            }
            Spacer(minLength: Space.s)
            if let doc, doc.state == .rows {
                LineCounts(status: nil, added: doc.added, removed: doc.removed)
                DiffBlocks(added: doc.added, removed: doc.removed)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, Space.l)
        .frame(height: 44)
        .background(Palette.surface.color)
        .overlay(alignment: .top) { Palette.line.color.frame(height: Border.width) }
        .overlay(alignment: .bottom) { Palette.line.color.frame(height: Border.width) }
    }
}

@MainActor
private struct DiffBlocks: View {
    let added: Int
    let removed: Int

    var body: some View {
        let blocks = GitText.diffstat(added: added, removed: removed)
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5).fill(tint(i, blocks).color).frame(width: 6, height: 6)
            }
        }
    }

    private func tint(_ i: Int, _ blocks: (added: Int, removed: Int, neutral: Int)) -> Token {
        i < blocks.added ? Palette.greenBar : i < blocks.added + blocks.removed ? Palette.redBar : Palette.line2
    }
}
