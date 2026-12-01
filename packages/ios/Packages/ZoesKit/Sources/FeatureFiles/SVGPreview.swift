import DesignSystem
import Domain
import SwiftUI

@MainActor
struct SVGPreview: View {
    let source: String
    let name: String
    let copy: () -> Void

    private static let excerptLines = 6

    var body: some View {
        ScrollView {
            VStack(spacing: Space.m) {
                PictureCard(height: 300) { SVGView(source: source) }
                excerpt
            }
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.l)
        }
    }

    private var excerpt: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.s) {
                FileTypeIcon(name, size: 14)
                Text(name).font(Typography.branch).foregroundStyle(Palette.text2.color).lineLimit(1)
                Spacer(minLength: 0)
                Button(action: copy) { Icon.copy.image(size: 14).foregroundStyle(Palette.text2.color).hitTarget() }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy Source")
            }
            .padding(.leading, Space.m)
            .padding(.trailing, Space.xs)
            .frame(height: 36)
            RowSeparator(inset: 0)
            Text(lines)
                .font(Typography.code)
                .foregroundStyle(Palette.text.color)
                .lineLimit(Self.excerptLines)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.m)
        }
        .background(Palette.codeBackground.color)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.line.color, lineWidth: Border.width))
    }

    private var lines: String {
        source.split(separator: "\n", maxSplits: Self.excerptLines, omittingEmptySubsequences: false).prefix(Self.excerptLines).joined(separator: "\n")
    }
}
