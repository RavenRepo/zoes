import ChatModel
import DesignSystem
import Domain
import ImageIO
import SwiftUI

@MainActor
struct PromptBubble: View {
    let text: String
    let images: [String]
    let at: Int?

    var body: some View {
        let _ = BodyCount.hit("PromptBubble")
        BubbleBody(text: text, images: images)
            .contextMenu {
                Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(text) }
            }
            .accessibilityHint(at.map { "Sent \(TimeText.clock(ms: $0))" } ?? "")
    }
}

/// The bubble itself, shared by prompts in the transcript and sends on their way.
@MainActor
struct BubbleBody: View {
    static let maxWidth: CGFloat = 300
    static let lineHeight: CGFloat = 21

    let text: String
    let images: [String]
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var collapses: Bool { fullHeight > CGFloat(Bubble.collapsedLines) * Self.lineHeight + 1 }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !images.isEmpty { ImageTiles(paths: images) }
            if !text.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    BubbleText(text: text)
                        .lineLimit(expanded ? nil : Bubble.collapsedLines)
                        .background(alignment: .topLeading) {
                            BubbleText(text: text).fixedSize(horizontal: false, vertical: true).hidden()
                                .onHeight { fullHeight = $0 }
                        }
                    if collapses {
                        Button {
                            let tween = Bubble.tween(fullHeight - CGFloat(Bubble.collapsedLines) * Self.lineHeight)
                            withAnimation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: tween)) {
                                expanded.toggle()
                            }
                        } label: {
                            HStack(spacing: Space.xs) {
                                Text(expanded ? "Show less" : "Show more")
                                Image(systemName: expanded ? "chevron.up" : "chevron.down").imageScale(.small)
                            }
                            .font(ChatFont.caption.weight(.medium))
                            .foregroundStyle(Palette.text2.color)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Palette.fill.color, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20, style: .continuous))
                .frame(maxWidth: Self.maxWidth, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// A prompt's text with `/commands` tinted and `@path` mentions as a file icon and the name.
@MainActor
struct BubbleText: View {
    let text: String

    var body: some View {
        Self.styled(text)
            .font(ChatFont.bubble)
            .lineSpacing(BubbleBody.lineHeight - 15 * 1.19)
            .foregroundStyle(Palette.text.color)
            .textSelection(.enabled)
    }

    static func styled(_ text: String) -> Text {
        Bubble.segments(text).reduce(Text(verbatim: "")) { acc, s in
            switch s.kind {
            case .plain: Text("\(acc)\(Text(verbatim: s.text))")
            case .command: Text("\(acc)\(Text(verbatim: s.text).foregroundStyle(Palette.accent.color))")
            case .mention: Text("\(acc)\(Text("\(Image(systemName: "doc")) \(s.text)").foregroundStyle(Palette.accent.color))")
            }
        }
    }
}

/// The phone sees only an image's path on the Mac, so a tile names the file, unless `promptImages` can load it.
@MainActor
struct ImageTiles: View {
    let paths: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(paths, id: \.self) { ImageTile(path: $0) }
        }
    }
}

extension EnvironmentValues {
    /// Set only by gallery scenes, as the phone can't read them.
    @Entry var promptImages: [String: Data] = [:]
}

@MainActor
private struct ImageTile: View {
    let path: String
    @Environment(\.promptImages) private var images
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFill()
            } else {
                VStack(spacing: 2) {
                    Icon.photo.image(size: 18).font(.system(size: 16))
                    Text(FileChip.name(path)).font(.system(size: 9)).lineLimit(1).truncationMode(.middle)
                }
                .foregroundStyle(Palette.text2.color)
                .padding(4)
            }
        }
        .frame(width: 64, height: 64)
        .cardBackground(Palette.fill2, radius: Radius.card, line: Palette.line)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityLabel(path)
        .task(id: path) {
            guard let data = images[path] else { return }
            image = await Self.decode(data)
        }
    }

    nonisolated private static func decode(_ data: Data) async -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
