import DesignSystem
import ImageIO
import Stores
import SwiftUI

@MainActor
struct AttachmentTile: View {
    let image: ChatStore.Attachment
    @State private var picture: CGImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        Group {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(Palette.text3.color).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.fill.color)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(shape)
        .overlay(shape.strokeBorder((image.failed ? Palette.failed : Palette.line).color, lineWidth: Border.width))
        .overlay {
            if image.path == nil && !image.failed { ProgressView().controlSize(.small) }
            if image.failed { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white, Palette.failed.color) }
        }
        .task(id: image.thumbnail) {
            guard let data = image.thumbnail else { return picture = nil }
            picture = await Self.decode(data)
        }
    }

    nonisolated private static func decode(_ data: Data) async -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
