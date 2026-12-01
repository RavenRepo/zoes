import DesignSystem
import SwiftUI

/// Tint picked by name, so a project keeps its colour.
@MainActor
struct ProjectChip: View {
    let name: String
    var size: CGFloat = 16

    nonisolated private static let tints: [(fill: Token, ink: Token)] = [
        (Token(0xFBEDE4FF, 0x3A2A22FF), Token(0xB5522AFF, 0xE58A5EFF)),
        (Token(0xE6ECFAFF, 0x222B40FF), Token(0x2F54B0FF, 0x8FAAF0FF)),
        (Token(0xF4EAF3FF, 0x35263AFF), Token(0x8B3A7CFF, 0xD58AC6FF)),
        (Token(0xF5F1DBFF, 0x38341CFF), Token(0x7A6500FF, 0xD9BE45FF)),
        (Token(0xE5F3ECFF, 0x1F3328FF), Token(0x23704AFF, 0x5FC38CFF)),
        (Token(0xEEEEECFF, 0x2A2A28FF), Token(0x3A3A37FF, 0xCFCFCBFF)),
    ]

    var body: some View {
        let tint = Self.tint(name)
        let shape = RoundedRectangle(cornerRadius: size * 0.4, style: .continuous)
        Text(name.prefix(1).uppercased())
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(tint.ink.color)
            .frame(width: size, height: size)
            .background(tint.fill.color, in: shape)
            .overlay(shape.strokeBorder(Palette.line.color, lineWidth: Border.width))
            .accessibilityHidden(true)
    }

    nonisolated static func tint(_ name: String) -> (fill: Token, ink: Token) {
        let sum = name.unicodeScalars.reduce(UInt32(5381)) { $0 &* 33 &+ $1.value }
        return tints[Int(sum % UInt32(tints.count))]
    }
}
