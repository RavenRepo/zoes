import ActivityModel
import DesignSystem
import Domain
import SwiftUI

public struct ActivitySnapshot: Hashable, Sendable {
    public var attributes: MacActivity
    public var state: MacActivity.ContentState
    public var isStale: Bool
    public var entry: ActivityTitles.Entry

    public init(attributes: MacActivity, state: MacActivity.ContentState, isStale: Bool, entry: ActivityTitles.Entry) {
        self.attributes = attributes
        self.state = state
        self.isStale = isStale
        self.entry = entry
    }

    public var link: URL { ActivityDisplay.link(mac: attributes.mac, top: state.top) }

    public var answer: (mac: String, request: String)? {
        guard !isStale, let top = state.top, top.answerable, let request = top.request else { return nil }
        return (attributes.mac, request)
    }

    public var status: Status { isStale ? .idle : Self.status(ActivityDisplay.glyph(state)) }

    public var title: String { state.top == nil ? attributes.macName : entry.title }

    /// The island leaves the subject out when it shows the command on its own line.
    public func subtitle(withSubject: Bool = true) -> String {
        if isStale { return ActivityDisplay.offline(attributes.macName) }
        guard let top = state.top else { return ActivityDisplay.summary(state) }
        let ask = withSubject ? ActivityDisplay.ask(top) : top.verb.flatMap { $0.isEmpty ? nil : $0 } ?? ActivityDisplay.label(top.status)
        return entry.place.isEmpty ? ask : "\(ask) · \(entry.place)"
    }

    public var footer: String { "\(attributes.macName) · \(ActivityDisplay.summary(state))" }

    public var command: String? { answer == nil ? nil : state.top?.subject }

    public nonisolated static func status(_ glyph: ActivityDisplay.Glyph) -> Status {
        switch glyph {
        case .needsYou: .needsYou
        case .failed: .failed
        case .working: .working
        case .done: .done
        case .idle: .idle
        }
    }
}

/// Dark whatever the appearance.
enum ActivityInk {
    static let lockSubtitle = Token.fixed(0xC9C6D8FF).color
    static let lockFooter = Token.fixed(0xA9A5BCFF).color
    static let islandSubtitle = Token.fixed(0xA9A9A3FF).color
    static let command = Token.fixed(0xDADAD5FF).color
    static let needsYou = Token.fixed(0xF0A04AFF).color
}

@MainActor
struct ActivityTile: View {
    let snapshot: ActivitySnapshot
    let size: CGFloat
    var ringed = true

    var body: some View {
        AgentTile(snapshot.entry.provider, size: size, running: ringed && !snapshot.isStale && snapshot.state.top?.status == MacActivity.Top.working)
    }
}
