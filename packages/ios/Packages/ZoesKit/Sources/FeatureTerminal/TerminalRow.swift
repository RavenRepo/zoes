import DesignSystem
import SwiftUI
import Wire

@MainActor
struct TerminalRow: View, Equatable {
    let terminal: Terminal
    let agent: (title: String, provider: String)?
    let state: TerminalState
    let place: String

    var body: some View {
        GroupRow(terminal.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Shell") {
            if let agent {
                AgentTile(agent.provider, size: 28)
            } else {
                RowIcon(.terminal)
            }
        } meta: {
            MetaLine((agent.map { [.text($0.title)] } ?? [.mono(place)]) + (state == .exited ? [.text("exited")] : []))
        } trailing: {
            StatusGlyph(state == .working ? .working : .idle)
        }
        .accessibilityElement(children: .combine)
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.terminal == b.terminal && a.agent?.title == b.agent?.title && a.agent?.provider == b.agent?.provider && a.state == b.state && a.place == b.place
    }
}
