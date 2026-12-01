import DesignSystem
import Domain
import Stores
import SwiftUI

/// "Opening <session> when <Mac> connects…" while a tapped link waits for its Mac, with a way to give up on it.
@MainActor
struct HeldLinkRow: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        Banner(text, leading: .working, actionTitle: "Don’t open", action: dismiss)
            .padding(.horizontal, Space.l)
            .padding(.top, Space.xs)
            .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// The row for a held chat link on a paired Mac; nil for anything else.
    static func text(_ link: DeepLink?, app: AppModel) -> String? {
        guard case .agent(let mac, let agentId)? = link, let host = app.host(mac: mac) else { return nil }
        let title = host.sessions.session(agentId)?.summary.title
        return text(session: title?.isEmpty == false ? title : nil, mac: host.name)
    }

    nonisolated static func text(session: String?, mac: String) -> String {
        "Opening \(session ?? "the session") when \(mac) connects…"
    }
}
