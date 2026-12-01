import SwiftUI

/// The app's icon as a notification shows it: the mascot on its dither.
@MainActor
public struct NotificationIcon: View {
    private static let field = Dither(.field, palette: [0x1B1730FF, 0x2C2650FF, 0x4A3E92FF, 0xE59A6BFF], cell: 2, fade: 2...3)

    let size: CGFloat

    public init(size: CGFloat = 38) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            DitherBackground(Self.field)
            Mascot(.waiting, size: size * 31 / 38)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}
