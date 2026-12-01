import DesignSystem
import Stores
import SwiftUI

/// `locked` while an armed send waits on them.
@MainActor
public struct AttachmentStrip: View {
    let images: [ChatStore.Attachment]
    let locked: Bool
    let detach: (String) -> Void
    let retry: (String) -> Void

    public init(images: [ChatStore.Attachment], locked: Bool, detach: @escaping (String) -> Void, retry: @escaping (String) -> Void) {
        self.images = images
        self.locked = locked
        self.detach = detach
        self.retry = retry
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(images) { image in
                        AttachmentTile(image: image)
                            .contextMenu {
                                if !locked { Button("Remove", systemImage: "xmark", role: .destructive) { detach(image.id) } }
                            }
                            .accessibilityLabel(image.name)
                            .accessibilityAction(named: "Remove") { if !locked { detach(image.id) } }
                    }
                }
            }
            if let failed = images.first(where: \.failed) { failure(failed) }
        }
    }

    private func failure(_ image: ChatStore.Attachment) -> some View {
        HStack(spacing: Space.s) {
            Text(image.reason ?? "This image didn't upload").foregroundStyle(Palette.red.color).lineLimit(2)
            Spacer(minLength: 0)
            Button { retry(image.id) } label: { Text("Retry").hitTarget() }
            if !locked { Button { detach(image.id) } label: { Text("Remove").hitTarget() } }
        }
        .font(.system(size: 12))
        .buttonStyle(.plain)
        .foregroundStyle(Palette.text.color)
    }
}
