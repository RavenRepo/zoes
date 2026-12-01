import SwiftTerm

enum TerminalColors {
    private static let rgb: [UInt32] = [
        0x2A2A28, 0xF2766E, 0x7BD88F, 0xF3C26B, 0x82AAFF, 0xC792EA, 0x89DDFF, 0xE6E6E1,
        0x7C7C76, 0xFF8F87, 0x98E6A9, 0xF7D48F, 0xA3C0FF, 0xD6AAF2, 0xA9E8FF, 0xFFFFFF,
    ]

    static var ansi: [SwiftTerm.Color] {
        rgb.map { SwiftTerm.Color(red8: UInt16($0 >> 16 & 0xff), green8: UInt16($0 >> 8 & 0xff), blue8: UInt16($0 & 0xff)) }
    }
}
