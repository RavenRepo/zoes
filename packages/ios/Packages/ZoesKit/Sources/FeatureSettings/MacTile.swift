import DesignSystem
import SwiftUI

struct MacTile: View {
    var body: some View {
        LaptopOutline(size: 16).foregroundStyle(Palette.text.color)
            .frame(width: 28, height: 28)
            .background(Palette.fill.color, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
    }
}

struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .regular)).foregroundStyle(Palette.text3.color)
    }
}
