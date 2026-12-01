import ChatModel
import DesignSystem
import Domain
import SwiftUI
import Wire

/// The `/` command menu, the `@` file picker or the `@mcp/` server picker, opening over the composer: eight rows
/// showing, the rest a scroll away.
@MainActor
struct SuggestList: View {
    let rows: SuggestRows
    let selected: Int
    let provider: String
    let signsIn: (String) -> Bool
    let acting: (String) -> ClientMessage.AgentMcp.Action?
    let pick: (Int) -> Void
    /// The room over the composer it may take, no more than `maxHeight`.
    var height = SuggestList.maxHeight

    static let rowHeight: CGFloat = 44
    static let headerHeight: CGFloat = 27
    static let maxHeight = rowHeight * CGFloat(Suggest.shown) + headerHeight + 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.popover, style: .continuous)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 11, weight: .semibold)).tracking(0.66).textCase(.uppercase).foregroundStyle(Palette.text3.color)
                    .padding(EdgeInsets(top: 10, leading: 14, bottom: 6, trailing: 14))
                    .frame(height: Self.headerHeight, alignment: .bottom)
                switch rows {
                case .commands(_, _, let list):
                    ForEach(Array(list.enumerated()), id: \.offset) { i, c in
                        row(i) {
                            Text("/\(c.name)").font(.system(size: 13.5, weight: .semibold, design: .monospaced)).foregroundStyle(Palette.text.color)
                        }
                        .accessibilityHint(c.description)
                    }
                case .files(_, let query, let paths):
                    ForEach(Array(paths.enumerated()), id: \.offset) { i, path in
                        row(i) { file(path, query) }
                    }
                case .servers(_, _, nil, _):
                    note("Checking MCP servers…", Palette.text3)
                case .servers(_, _, .failure(let e)?, _):
                    note(e.message, Palette.red)
                case .servers(_, let query, .success(let all)?, _) where all.isEmpty:
                    note(query.isEmpty ? "No MCP servers found" : "No matching MCP servers", Palette.text3)
                case .servers(_, _, .success(let all)?, let pickable):
                    ForEach(Array(all.enumerated()), id: \.offset) { i, s in server(i, s, pickable: i < pickable) }
                }
            }
            .padding(.bottom, 4)
        }
        .frame(maxHeight: min(height, Self.maxHeight))
        .fixedSize(horizontal: false, vertical: true)
        .background(Palette.surface.color, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.line.color, lineWidth: Border.width))
        .shadow(color: .black.opacity(0.15), radius: 20, y: 18)
    }

    private var title: String {
        switch rows {
        case .commands: "Commands"
        case .files: "Files"
        case .servers: "MCP servers"
        }
    }

    private func row<Content: View>(_ i: Int, enabled: Bool = true, @ViewBuilder _ content: () -> Content) -> some View {
        Button {
            Haptics.tap()
            pick(i)
        } label: {
            HStack(spacing: 10) { content() }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
                .background(i == selected && enabled ? Palette.fill.color : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func file(_ path: String, _ query: String) -> some View {
        let slash = path.lastIndex(of: "/")
        let name = slash.map { String(path[path.index(after: $0)...]) } ?? path
        let folder = slash.map { String(path[...$0]) } ?? ""
        let typed = query.split(separator: "/").last.map(String.init) ?? ""
        let bold = !typed.isEmpty && name.hasPrefix(typed) ? typed.count : 0
        return Group {
            FileTypeIcon(path, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text(name.prefix(bold)).fontWeight(.bold))\(Text(name.dropFirst(bold)))").font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.text.color)
                if !folder.isEmpty {
                    Text(folder).font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.text3.color).truncationMode(.head)
                }
            }
            .lineLimit(1)
        }
    }

    private func server(_ i: Int, _ s: McpServer, pickable: Bool) -> some View {
        let (label, tone) = Mcp.label(provider, s, signingIn: signsIn(s.name), acting: acting(s.name))
        let place = [AgentName.who(provider), s.scope ?? ""] + (Mcp.action(provider, s) != nil ? [Mcp.status(s, signingIn: signsIn(s.name))] : [])
        return row(i, enabled: pickable) {
            BrandMark(provider, size: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name).font(.system(size: 14)).lineLimit(1)
                Text(place.filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Palette.text3.color).lineLimit(1)
            }
            .foregroundStyle((pickable ? Palette.text : Palette.text3).color)
            Spacer(minLength: 4)
            Text(label).font(.system(size: 11)).foregroundStyle(color(tone).color)
        }
    }

    private func color(_ tone: Mcp.Tone) -> Token {
        switch tone {
        case .muted: Palette.text3
        case .dim: Palette.text3
        case .waiting: Palette.amber
        case .link: Palette.accent
        }
    }

    private func note(_ text: String, _ color: Token) -> some View {
        Text(text).font(ChatFont.caption).foregroundStyle(color.color).padding(.horizontal, 14).frame(minHeight: Self.rowHeight)
    }
}
