import DesignSystem
import SwiftUI

/// Stands in for the system menu the + opens, which doesn't render in the gallery.
@MainActor
struct AttachMenuStandIn: View {
    private static let rows: [(title: String, icon: Icon)] = [
        ("Photo Library", .photo), ("Take Photo", .camera), ("Choose File", .read), ("Paste Image", .copy),
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        VStack(spacing: 0) {
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { index, row in
                HStack {
                    Text(row.title).font(Typography.body)
                    Spacer(minLength: Space.s)
                    row.icon.image(size: 14).font(.system(size: 13, weight: .light)).foregroundStyle(Palette.text2.color)
                }
                .foregroundStyle(Palette.text.color)
                .padding(.horizontal, 14)
                .frame(height: RowHeight.single)
                .overlay(alignment: .top) {
                    if index > 0 { Palette.line.color.frame(height: Border.width) }
                }
            }
        }
        .frame(width: 220)
        .background(Palette.menu.color, in: shape)
        .overlay(shape.strokeBorder(Palette.line.color, lineWidth: Border.width))
        .floatingShadow()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
