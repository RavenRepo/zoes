import DesignSystem
import SwiftUI
import Wire

@MainActor
struct ImagePreview: View {
    let data: Data
    let name: String
    let read: FsRead?

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                PictureCard { ZoomableImage(data: data, name: name) }
                if !facts.isEmpty {
                    GroupCard(facts, id: \.title, separatorInset: Space.m) { fact in
                        GroupRow(fact.title, leading: { RowIcon(fact.icon) }) { Text(fact.value).font(Typography.body).foregroundStyle(Palette.text2.color) }
                    }
                }
            }
            .padding(Space.l)
        }
    }

    private struct Fact {
        let title: String
        let icon: Icon
        let value: String
    }

    private var facts: [Fact] {
        guard let read else { return [] }
        var out: [Fact] = []
        if let format = ImageFacts.format(read.mime) { out.append(Fact(title: "Format", icon: .photo, value: format)) }
        out.append(Fact(title: "Last changed", icon: .history, value: ImageFacts.changed(read.mtime)))
        return out
    }
}
