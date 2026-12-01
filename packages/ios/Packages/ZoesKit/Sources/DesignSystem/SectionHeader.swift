import SwiftUI

@MainActor
public struct SectionHeader<Trailing: View>: View {
    let title: String
    let count: String?
    let trailing: Trailing

    public init(_ title: String, count: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.count = count
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(title).font(Typography.groupHeader).foregroundStyle(Palette.text2.color)
            if let count { Text(count).font(TextStyle.groupHeader.weight(.medium).font).foregroundStyle(Palette.text3.color) }
            Spacer(minLength: 0)
            trailing.foregroundStyle(Palette.text3.color)
        }
        .padding(.horizontal, Space.xs)
        .padding(.bottom, Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionHeader where Trailing == EmptyView {
    public init(_ title: String, count: String? = nil) {
        self.init(title, count: count) { EmptyView() }
    }
}
