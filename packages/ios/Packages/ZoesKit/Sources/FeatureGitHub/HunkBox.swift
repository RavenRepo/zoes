import DesignSystem
import SwiftUI

@MainActor
struct HunkBox: View {
    let lines: [HunkLines.Line]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: 0) {
                    Text(line.number.map(String.init) ?? "").foregroundStyle(Palette.text3.color)
                        .frame(width: 30, alignment: .trailing).padding(.trailing, Space.s)
                    Text(line.text.isEmpty ? " " : line.text).foregroundStyle(Palette.text.color).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(TextStyle.branch.weight(.regular).font)
                .frame(height: 18)
                .padding(.trailing, 10)
                .background(fill(line.text))
                .overlay(alignment: .leading) {
                    if let bar = bar(line.text) { bar.color.frame(width: 3) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.codeBackground.color)
    }

    private func fill(_ text: String) -> Color {
        HunkLines.isAdded(text) ? Palette.greenBackground.color : HunkLines.isRemoved(text) ? Palette.redBackground.color : .clear
    }

    private func bar(_ text: String) -> Token? {
        HunkLines.isAdded(text) ? Palette.greenBar : HunkLines.isRemoved(text) ? Palette.redBar : nil
    }
}
