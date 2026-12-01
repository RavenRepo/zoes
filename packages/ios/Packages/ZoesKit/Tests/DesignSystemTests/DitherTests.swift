import Foundation
import Testing
@testable import DesignSystem

@Suite("Dither")
struct DitherTests {
    /// FNV-1a over the RGBA bytes, as `design/dither.js` paints them into its canvas for the same parameters.
    static func fnv(_ bytes: [UInt8]) -> UInt32 {
        bytes.reduce(2_166_136_261 as UInt32) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }

    @Test("each scene paints the same pixels as the design's renderer", arguments: [
        (Dither.home(dark: false), CGSize(width: 393, height: 420), 131, 140, 139_477_264),
        (Dither.home(dark: true), CGSize(width: 393, height: 420), 131, 140, 708_248_950),
        (Dither.newSession("claude", dark: false), CGSize(width: 393, height: 470), 131, 157, 710_611_461),
        (Dither.composerGlow("claude", dark: true), CGSize(width: 393, height: 300), 131, 100, 2_864_951_521),
        (Dither.scanner, CGSize(width: 393, height: 852), 131, 284, 919_014_482),
    ] as [(Dither, CGSize, Int, Int, UInt32)])
    func matchesTheDesign(_ dither: Dither, _ size: CGSize, _ cols: Int, _ rows: Int, _ hash: UInt32) {
        let grid = dither.grid(size)
        #expect(grid.cols == cols && grid.rows == rows)
        #expect(Self.fnv(dither.pixels(cols: cols, rows: rows)) == hash)
    }

    @Test("the order-8 matrix holds every threshold once, the order-4 one the design's own")
    func matrices() {
        let eight = Dither.matrix(8).flatMap(\.self).map { Int($0 * 64 - 0.5) }
        #expect(Set(eight) == Set(0..<64))
        #expect(Dither.matrix(4)[0] == [0.5, 8.5, 2.5, 10.5].map { $0 / 16 })
    }

    @Test("the hash keeps JavaScript's 32-bit wrap")
    func hash() {
        for (x, y, s) in [(0, 0, 11), (131, 9, 21), (57, 140, 3)] {
            let h = Dither.hash(x, y, s)
            #expect(h >= 0 && h <= 1)
        }
        #expect(Dither.hash(3, 4, 11) != Dither.hash(4, 3, 11))
    }

    @Test("Claude, Cursor and OpenCode take their own tint, and agents without one the neutral")
    func tints() {
        #expect(AgentTint.of("claude") == .orange)
        #expect(AgentTint.of("cursor") == .indigo)
        #expect(AgentTint.of("opencode") == .green)
        #expect(AgentTint.of("codex") == .neutral)
        #expect(AgentTint.of("grok") == .neutral)
        #expect(AgentTint.of("someone-new") == .neutral)
    }

    @Test("a dither renders once per grid and is then served from the cache")
    @MainActor func cache() {
        let a = DitherCache.image(.confirm, cols: 40, rows: 30)
        let b = DitherCache.image(.confirm, cols: 40, rows: 30)
        #expect(a != nil && a === b)
    }
}
