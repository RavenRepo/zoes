import ActivityModel
import Foundation
import Testing
@testable import LiveActivityUI

@Suite("Live Activity UI")
struct LiveActivityUITests {
    @Test("Allow and Deny show only for a plain ask while the Mac is reachable")
    func answerable() throws {
        let states = Dictionary(uniqueKeysWithValues: LiveActivityGallery.states().map { ($0.name, $0.snapshot) })
        let needs = try #require(states["needs-you"])
        #expect(needs.answer?.mac == "mingos-mbp" && needs.answer?.request == "r-needs")
        var stale = needs
        stale.isStale = true
        #expect(stale.answer == nil)
        #expect(states["working"]?.answer == nil && states["all-done"]?.answer == nil)
    }

    @Test("the whole activity opens its top session, or the Mac when nothing is on top")
    func links() throws {
        let states = Dictionary(uniqueKeysWithValues: LiveActivityGallery.states().map { ($0.name, $0.snapshot) })
        #expect(states["needs-you"]?.link.absoluteString == "anywhere://mac/mingos-mbp/agent/a-needs")
        #expect(states["all-done"]?.link.absoluteString == "anywhere://mac/mingos-mbp")
    }

    @Test("each state leads with the status its glyph names, and a stale one reads as idle")
    func status() throws {
        let states = Dictionary(uniqueKeysWithValues: LiveActivityGallery.states().map { ($0.name, $0.snapshot) })
        #expect(states["needs-you"]?.status == .needsYou && states["working"]?.status == .working && states["failed"]?.status == .failed)
        #expect(states["stale"]?.status == .idle)
    }

    @Test("the card reads as the design's: the session, what it asks and where, and the Mac's counts")
    func lines() throws {
        let states = Dictionary(uniqueKeysWithValues: LiveActivityGallery.states().map { ($0.name, $0.snapshot) })
        let working = try #require(states["working"])
        #expect(working.title == "Live Activity for build status" && working.subtitle() == "Working · live-activity")
        #expect(working.footer == "MacBook Pro · 2 working · 3 done")
        #expect(try #require(states["needs-you"]).footer == "MacBook Pro · 2 need you · 1 working · 3 done")
    }

    @Test("the island shows an ask's command on its own line, and keeps it out of the subtitle")
    func command() throws {
        let states = Dictionary(uniqueKeysWithValues: LiveActivityGallery.states().map { ($0.name, $0.snapshot) })
        let asking = try #require(states["needs-you-command"])
        #expect(asking.command == "pnpm add -D @wallet/mock-provider")
        #expect(asking.subtitle(withSubject: false) == "Allow Bash? · fix/wallet-retry")
        #expect(states["needs-you"]?.command == nil && states["working"]?.command == nil)
    }

    @MainActor
    @Test("the gallery renders the design's Lock Screen and island scenes")
    func gallery() {
        let names = LiveActivityGallery.scenes.map(\.name)
        #expect(names.prefix(3) == ["d16.1", "d16.2", "d16.3"] && names.contains("live-activity-stale"))
    }

    @MainActor
    @Test("an answer goes to the app's handler, and without one it fails")
    func answering() async throws {
        Answering.handler = nil
        await #expect(throws: Answering.Unavailable.self) { try await Answering.answer(mac: "m", request: "r", decision: "allow") }
        nonisolated(unsafe) var got: [String] = []
        Answering.handler = { mac, request, decision in got = [mac, request, decision] }
        try await Answering.answer(mac: "m", request: "r", decision: "deny")
        #expect(got == ["m", "r", "deny"])
        Answering.handler = nil
    }
}
