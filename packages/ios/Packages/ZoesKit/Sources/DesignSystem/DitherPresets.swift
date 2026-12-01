import Domain

extension Dither {
    public static func home(dark: Bool) -> Dither {
        dark
            ? Dither(.field, palette: [nil, 0x1C1A2AFF, 0x2C2650FF, 0x4A3E92FF, 0xC9845FFF], fade: 0.42...0.98, seed: 11, gain: 0.9)
            : Dither(.field, palette: [nil, 0xECEAF3FF, 0xDEDAEEFF, 0xCFC8E8FF], fade: 0.42...0.98, seed: 11)
    }

    public static func onboarding(dark: Bool) -> Dither {
        dark
            ? Dither(.field, palette: [nil, 0x1C1A2AFF, 0x2C2650FF, 0x4A3E92FF, 0xC9845FFF], fade: 0.45...1, seed: 5, gain: 0.9)
            : Dither(.field, palette: [nil, 0xECEAF3FF, 0xDEDAEEFF, 0xCFC8E8FF, 0xE9C2AAFF], fade: 0.45...1, seed: 5)
    }

    public static func newSession(_ provider: String, dark: Bool) -> Dither {
        Dither(.horizon, palette: [nil] + AgentTint.of(provider).tones(dark: dark), fade: 0.62...1, seed: 21, gain: dark ? 1.08 : 0.95)
    }

    public static func composerGlow(_ provider: String, dark: Bool) -> Dither {
        let tones = AgentTint.of(provider).tones(dark: dark)
        return Dither(.glow, palette: [nil] + (dark ? tones : Array(tones.prefix(2))), bayer: 8, fade: 0...0.75, reversed: true, seed: 4, gain: dark ? 1 : 0.85)
    }

    public static let welcome = Dither(.field, palette: [nil, 0xECEAF3FF, 0xDEDAEEFF, 0xCFC8E8FF, 0xE9C2AAFF], fade: 0.45...1, seed: 5)

    public static let confirm = Dither(.field, palette: [nil, 0xECEAF3FF, 0xDEDAEEFF, 0xCFC8E8FF], fade: 0.4...1, seed: 7)

    public static func ended(fade: Double = 0.4) -> Dither {
        Dither(.field, palette: [nil, 0xF1ECEAFF, 0xEADCD9FF, 0xE2CBC7FF], fade: fade...1, seed: 9)
    }

    public static let scanner = Dither(.orb, palette: [nil, 0x1A1A19FF, 0x262624FF, 0x333331FF], bayer: 8, fade: 2...3, seed: 3)

    public static let lockScreen = Dither(.horizon, palette: [nil, 0x1D1834FF, 0x2B2454FF, 0x433889FF, 0x7F70D6FF], cell: 4, fade: 1.1...1.2, seed: 21, gain: 0.85)
}

public struct AgentTint: Hashable, Sendable {
    public let light: [UInt32]
    public let dark: [UInt32]

    public func tones(dark isDark: Bool) -> [UInt32?] { (isDark ? dark : light).map { $0 } }

    public static let neutral = AgentTint(light: [0xE6E6E2FF, 0xCDCDC8FF, 0xA9A9A3FF], dark: [0x1E1E1CFF, 0x353532FF, 0x6E6E68FF])
    public static let indigo = AgentTint(light: [0xE2E0F3FF, 0xC2BEEAFF, 0x9893DAFF], dark: [0x1D1834FF, 0x332B66FF, 0x7F70D6FF])
    public static let green = AgentTint(light: [0xD8EDE1FF, 0xA9D6BBFF, 0x6DB98DFF], dark: [0x142A1EFF, 0x1F5236FF, 0x3FB461FF])
    public static let orange = AgentTint(light: [0xF6D9C9FF, 0xEDB396FF, 0xE08A62FF], dark: [0x3B2218FF, 0x7A3D24FF, 0xD9714AFF])
    public static let blue = AgentTint(light: [0xDFE8F7FF, 0xB9CCF0FF, 0x83A3E6FF], dark: [0x162036FF, 0x233F78FF, 0x4C7BE0FF])
    public static let magenta = AgentTint(light: [0xF1DDEBFF, 0xE2B6D4FF, 0xC97AB0FF], dark: [0x2C1828FF, 0x55284CFF, 0xA64C90FF])

    public static func of(_ provider: String) -> AgentTint {
        switch AgentName(rawValue: provider) {
        case .claude: orange
        case .cursor: indigo
        case .opencode: green
        case .antigravity: blue
        case .omp: magenta
        default: neutral
        }
    }
}
