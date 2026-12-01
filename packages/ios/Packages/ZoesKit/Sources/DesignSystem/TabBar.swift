import SwiftUI

public struct TabItem: Identifiable, Hashable, Sendable {
    public var id: String { title }
    public let title: String
    public let icon: Icon
    /// Nil or 0 shows none.
    public let badge: Int?

    public init(_ title: String, icon: Icon, badge: Int? = nil) {
        self.title = title
        self.icon = icon
        self.badge = badge
    }
}

@MainActor
public struct TabBar: View {
    let items: [TabItem]
    let selected: String
    let select: (String) -> Void

    public init(_ items: [TabItem], selected: String, select: @escaping (String) -> Void) {
        self.items = items
        self.selected = selected
        self.select = select
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                Button { select(item.id) } label: {
                    VStack(spacing: 3) {
                        item.icon.image(size: 24).font(.system(size: 20))
                            .frame(height: 24)
                            .overlay(alignment: .topLeading) {
                                if let badge = item.badge, badge > 0 { TabBadge(count: badge).offset(x: 15, y: -4) }
                            }
                        Text(item.title).font(Typography.micro)
                    }
                    .foregroundStyle((item.id == selected ? Palette.text : Palette.text3).color)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .frame(height: 49, alignment: .top)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.id == selected ? .isSelected : [])
                .accessibilityValue(item.badge.map { "\($0) need you" } ?? "")
            }
        }
        .background {
            ZStack {
                Rectangle().fill(.bar)
                Palette.surface.color.opacity(0.88)
            }
            .overlay(alignment: .top) { Palette.line.color.frame(height: Border.width) }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

@MainActor
public struct TabBadge: View {
    let count: Int

    public init(count: Int) {
        self.count = count
    }

    public var body: some View {
        Text("\(count)")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Token.fixed(0xE5484DFF).color, in: Capsule(style: .circular))
    }
}
