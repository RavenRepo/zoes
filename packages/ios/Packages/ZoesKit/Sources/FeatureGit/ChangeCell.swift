import DesignSystem
import DiffModel
import SwiftUI

extension View {
    /// Drawn per row, so the card can be a lazy stack.
    func cell(_ line: ChangeLine) -> some View {
        cell(first: line.first, last: line.last)
    }

    func cell(first: Bool, last: Bool) -> some View {
        let r = Radius.card
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: first ? r : 0, bottomLeadingRadius: last ? r : 0, bottomTrailingRadius: last ? r : 0,
            topTrailingRadius: first ? r : 0, style: .continuous)
        return background(Palette.surface.color)
            .overlay(alignment: .top) {
                if !first { RowSeparator() }
            }
            // The edge is drawn past the rows that share it, so the clip leaves only the sides between rows.
            .overlay {
                shape.strokeBorder(Palette.line.color, lineWidth: Border.width)
                    .padding(.top, first ? 0 : -2)
                    .padding(.bottom, last ? 0 : -2)
            }
            .clipShape(shape)
            .padding(.horizontal, Space.l)
    }
}

@MainActor
struct ChangeSectionHeader: View {
    let section: ChangeSection
    let count: Int
    let folded: Bool
    let stageAll: String?
    let busy: Bool
    let fold: () -> Void
    let stage: () -> Void

    /// What each button grows by above and below its text to reach the 44pt target, without taking the room in the list.
    private static let reach: CGFloat = 12

    var body: some View {
        HStack(spacing: 6) {
            Button(action: fold) {
                HStack(spacing: 6) {
                    Text(section.title).font(Typography.groupHeader).foregroundStyle(Palette.text2.color)
                    Text(count.formatted()).font(TextStyle.groupHeader.weight(.medium).font).monospacedDigit().foregroundStyle(Palette.text3.color)
                }
                .padding(.vertical, Self.reach)
                .contentShape(Rectangle())
                .padding(.vertical, -Self.reach)
            }
            .buttonStyle(.plain)
            .accessibilityValue(folded ? "Folded" : "Open")
            Spacer(minLength: 0)
            if let stageAll {
                Button(action: stage) {
                    Text(stageAll).font(TextStyle.groupHeader.weight(.medium).font).monospacedDigit().foregroundStyle(Palette.text2.color)
                        .padding(.vertical, Self.reach)
                        .contentShape(Rectangle())
                        .padding(.vertical, -Self.reach)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .padding(.horizontal, Space.l + Space.xs)
        .padding(.top, 6)
        .padding(.bottom, Space.s)
    }
}
