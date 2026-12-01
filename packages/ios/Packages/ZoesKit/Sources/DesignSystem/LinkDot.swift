import Domain
import SwiftUI

/// The dot beside a Mac's name: green online, amber while redialing, red when it can't be used, grey once stopped.
public struct LinkDot: View {
    let tone: LinkTone

    public init(_ tone: LinkTone) {
        self.tone = tone
    }

    public var body: some View {
        Circle().fill(Self.color(tone).color).frame(width: 8, height: 8)
    }

    public nonisolated static func color(_ tone: LinkTone) -> Token {
        switch tone {
        case .up: Palette.greenBar
        case .trying: Palette.amberDot
        case .lost: Palette.redBar
        case .off: Palette.text3
        }
    }
}
