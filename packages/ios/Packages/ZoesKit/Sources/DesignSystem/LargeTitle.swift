import SwiftUI

@MainActor
public struct LargeTitle: View {
    let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title).textStyle(.largeTitle).foregroundStyle(Palette.text.color).accessibilityAddTraits(.isHeader)
    }
}
