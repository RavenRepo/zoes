import DesignSystem
import PushSupport
import SwiftUI

/// The system draws these; the previews show what the app's categories and alerts become.
@MainActor
struct NotificationCard<Content: View>: View {
    let title: String
    let detail: String?
    let time: String
    let expanded: Bool
    @ViewBuilder let content: Content

    private static var ink: Color { Token.fixed(0x1A1A18FF).color }
    private static var quiet: Color { Token.fixed(0x6E6E68FF).color }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: expanded ? .center : .top, spacing: 10) {
                NotificationIcon()
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        if !expanded { Text(time).font(.system(size: 13)).foregroundStyle(Self.quiet) }
                    }
                    if expanded {
                        Text([detail, time].compactMap(\.self).joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Self.quiet).lineLimit(1)
                    } else {
                        content.font(.system(size: 14.5)).lineSpacing(2)
                    }
                }
            }
            if expanded { content.font(.system(size: 14.5)) }
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, expanded ? 14 : 12)
        .background(Token.fixed(0xCFCFD3FF).color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .light)
    }
}

@MainActor
struct NotificationIcon: View {
    private static let field = Dither(.field, palette: [0x1B1730FF, 0x2C2650FF, 0x4A3E92FF, 0xE59A6BFF], cell: 2, fade: 2...3)

    var body: some View {
        ZStack {
            DitherBackground(Self.field)
            Mascot(.waiting, size: 31)
        }
        .frame(width: 38, height: 38)
        .clipShape(RoundedRectangle(cornerRadius: 9.12, style: .continuous))
        .padding(.top, 2)
    }
}

@MainActor
struct NotificationActions: View {
    let category: String

    var body: some View {
        let actions = NotificationCategory.actions.first { $0.id == category }?.actions ?? []
        VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                Text(action.title)
                    .font(.system(size: 16))
                    .foregroundStyle(action.style == .destructive ? Token.fixed(0xC33A32FF).color : Token.fixed(0x1A1A18FF).color)
                    .padding(.horizontal, Space.l)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .overlay(alignment: .top) { if index > 0 { Color.black.opacity(0.08).frame(height: Border.width) } }
            }
        }
        .background(Token.fixed(0xCFCFD3FF).color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

@MainActor
struct NotificationBackdrop<Content: View>: View {
    let blurred: Bool
    let top: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .top) {
            LockBackdrop(blurred: blurred)
            VStack(spacing: 8) { content }.padding(.horizontal, 10).padding(.top, top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}
