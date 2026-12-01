import SwiftUI

/// Lazy, so it holds lists that grow with the repo.
@MainActor
public struct GroupCard<Data: RandomAccessCollection, ID: Hashable, Row: View>: View {
    let data: Data
    let id: KeyPath<Data.Element, ID>
    let separatorInset: CGFloat
    let row: (Data.Element) -> Row

    public init(_ data: Data, id: KeyPath<Data.Element, ID>, separatorInset: CGFloat = RowHeight.separatorInset, @ViewBuilder row: @escaping (Data.Element) -> Row) {
        self.data = data
        self.id = id
        self.separatorInset = separatorInset
        self.row = row
    }

    public var body: some View {
        let first = data.first.map { $0[keyPath: id] }
        LazyVStack(spacing: 0) {
            ForEach(data, id: id) { element in
                row(element).overlay(alignment: .top) {
                    if element[keyPath: id] != first { RowSeparator(inset: separatorInset) }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .cardBackground()
    }
}

extension GroupCard where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, separatorInset: CGFloat = RowHeight.separatorInset, @ViewBuilder row: @escaping (Data.Element) -> Row) {
        self.init(data, id: \.id, separatorInset: separatorInset, row: row)
    }
}

@MainActor
public struct RowSeparator: View {
    let inset: CGFloat

    public init(inset: CGFloat = RowHeight.separatorInset) {
        self.inset = inset
    }

    public var body: some View {
        Rectangle().fill(Palette.line.color).frame(height: Border.width).padding(.leading, inset)
    }
}

@MainActor
public struct GroupRow<Leading: View, Meta: View, Trailing: View>: View {
    let title: String
    let leading: Leading
    let meta: Meta
    let trailing: Trailing

    public init(_ title: String, @ViewBuilder leading: () -> Leading, @ViewBuilder meta: () -> Meta, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.leading = leading()
        self.meta = meta()
        self.trailing = trailing()
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    public var body: some View {
        let large = typeSize.isAccessibilitySize
        HStack(spacing: Space.m) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typography.rowTitle).foregroundStyle(Palette.text.color).lineLimit(large ? 3 : 1)
                meta
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing.font(Typography.meta).foregroundStyle(Palette.text3.color)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, large ? Space.s : 0)
        .frame(minHeight: Meta.self == EmptyView.self ? RowHeight.single : RowHeight.double)
        .contentShape(Rectangle())
    }
}

extension GroupRow where Meta == EmptyView {
    public init(_ title: String, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, leading: leading, meta: { EmptyView() }, trailing: trailing)
    }
}

@MainActor
public struct RowValue: View {
    let value: String?
    let chevron: Bool

    public init(_ value: String? = nil, chevron: Bool = true) {
        self.value = value
        self.chevron = chevron
    }

    public var body: some View {
        HStack(spacing: Space.s) {
            if let value { Text(value).font(Typography.body).foregroundStyle(Palette.text2.color) }
            if chevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text3.color) }
        }
    }
}

@MainActor
public struct RowIcon: View {
    let icon: Icon

    public init(_ icon: Icon) {
        self.icon = icon
    }

    public var body: some View {
        icon.image(size: 16).font(.system(size: 14)).foregroundStyle(Palette.text.color)
            .frame(width: 28, height: 28)
            .background(Palette.fill.color, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
    }
}
