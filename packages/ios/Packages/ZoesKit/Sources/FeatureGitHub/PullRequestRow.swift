import DesignSystem
import SwiftUI
import Wire

@MainActor
struct PullRequestRow: View, Equatable {
    let item: PrItem

    var body: some View {
        let status = PullRequestText.listStatus(state: item.state, checks: item.checks)
        HStack(spacing: Space.m) {
            PrGlyph(state: item.state, draft: item.draft)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: 5) {
                    Text("#\(item.number)")
                    Text("·").foregroundStyle(Palette.text3.color)
                    Text((item.tree as NSString).lastPathComponent).font(Typography.branch).truncationMode(.middle)
                }
                .font(Typography.meta)
                .foregroundStyle(Palette.text2.color)
                .lineLimit(1)
                Text(item.title).font(Typography.rowTitle).foregroundStyle(Palette.text.color).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                switch status.kind {
                case .failed?: StatusGlyph(.status(.failed))
                case .working?: StatusGlyph(.status(.working))
                case .passed?: Seal()
                case nil: EmptyView()
                }
                Text(status.text)
            }
            .font(Typography.meta)
            .foregroundStyle(Palette.text3.color)
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.horizontal, Space.m)
        .frame(maxWidth: .infinity, minHeight: RowHeight.double, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
