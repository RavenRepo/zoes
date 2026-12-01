import AppKit
import Domain
import Foundation
import Testing
@testable import DesignSystem

@Suite("Icons")
struct IconTests {
    @Test("a file's badge names its language from the extension, and an unknown kind gets the bare page", arguments: [
        ("src/lib/connect.ts", "TS", 0x3178C6), ("App.TSX", "TSX", 0x2B8FB3), ("package.json", "{}", 0x8A6A1F), ("README.md", "MD", 0x555550),
        ("Sources/Wire/Caps.swift", "SW", 0xE2552E), ("ci.yaml", "YML", 0xA13D63), ("shot.PNG", "IMG", 0x2E8C6E), ("run.sh", "$_", 0x3C7A3C),
    ] as [(String, String, UInt32)])
    func fileTypes(_ path: String, _ label: String, _ rgb: UInt32) {
        #expect(FileType.of(path) == FileType(label: label, rgb: rgb))
    }

    @Test("a name without a known extension has no badge")
    func noBadge() {
        #expect(FileType.of("Makefile") == nil)
        #expect(FileType.of(".gitignore") == nil)
        #expect(FileType.of("notes.weird") == nil)
    }

    @Test("every UI icon resolves to an SF Symbol or one of the desktop's outlines")
    func symbols() {
        for icon in Icon.allCases where DesktopIcon(rawValue: icon.systemName) == nil {
            #expect(NSImage(systemSymbolName: icon.systemName, accessibilityDescription: nil) != nil, "\(icon) → \(icon.systemName)")
        }
    }

    @Test("every pixel icon ships, and a project keeps the same one")
    @MainActor func pixels() {
        for icon in PixelIcon.allCases { #expect(icon.image?.width == 128, "\(icon)") }
        #expect(PixelIcon.stable(for: "Ferry") == PixelIcon.stable(for: "Ferry"))
        #expect(Set(["Ferry", "Atlas", "Quill", "Lumen", "Orbit", "Kite"].map(PixelIcon.stable)).count > 2)
    }

    @Test("the design's sample projects wear the icons it draws, and any other name keeps its hash")
    func sampleFaces() {
        #expect(ProjectFace.sample("Ferry") == .pixel(.rocket))
        #expect(ProjectFace.sample("Harbor") == .pixel(.coffee))
        #expect(ProjectFace.sample("Orbit") == .initial("Orbit"))
        #expect(ProjectFace.sample("Kite") == ProjectFace.hashed("Kite"))
    }

    @Test("Claude Code, omp and Antigravity sit on their brand's tint, the rest on the neutral tile")
    func tileTints() {
        #expect(AgentTile.colors("claude").ink == Token(0xD97757FF, 0xD97757FF))
        #expect(AgentTile.colors("antigravity").fill.light == 0xE6F0FFFF)
        #expect(AgentTile.colors("codex").fill == Token(0xF2F2F0FF, 0x2A2A28FF))
        #expect(AgentTile.colors("codex") == AgentTile.colors("hermes"))
        #expect(Radius.agentTile(28) == 8.1 && Radius.agentTile(44) == 12.8 && Radius.agentTile(16) == 4.6)
    }

    @Test("every agent's mark fills the same box on a tile")
    func marksFit() {
        for agent in AgentName.allCases {
            let box = AgentTile.fitted(Mark.of(agent).shape).boundingRect
            #expect(abs(max(box.width, box.height) - 24) < 0.01, "\(agent)")
            #expect(abs(box.midX - 12) < 0.01 && abs(box.midY - 12) < 0.01, "\(agent)")
        }
    }

    @Test("the seal's scallops stay inside its 16-unit box")
    func seal() {
        let box = Seal.scallop.boundingRect
        #expect(box.minX >= 0.3 && box.maxX <= 15.7 && box.minY >= 0.3 && box.maxY <= 15.7)
    }

    @Test("queued and paused read as such")
    func glyphLabels() {
        #expect(StatusGlyph.label(.queued) == "Queued")
        #expect(StatusGlyph.label(.status(.needsYou)) == "Needs you")
    }
}
