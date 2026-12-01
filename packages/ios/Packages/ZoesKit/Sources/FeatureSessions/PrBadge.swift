import DesignSystem
import Domain
import SwiftUI
import Wire

@MainActor
struct PrBadge: View {
    let item: PrItem

    var body: some View {
        HStack(spacing: 3) {
            Text("#\(item.number) ·")
            if let status = Self.tone(item).status { StatusGlyph(status, size: 11) }
            Text(Self.tone(item) == .merged ? "merged" : "checks")
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("Pull request \(SessionText.pullRequest(item))")
    }

    enum Tone: Hashable {
        case merged, neutral, failed, working, success

        var status: Status? {
            switch self {
            case .failed: .failed
            case .working: .working
            case .success: .done
            case .merged, .neutral: nil
            }
        }
    }

    /// Merged reads as done; failing checks, conflicts or requested changes as failed; running checks as working.
    nonisolated static func tone(_ item: PrItem) -> Tone {
        if item.state == "MERGED" { return .merged }
        if item.state == "CLOSED" || item.draft { return .neutral }
        if item.checks.failed > 0 || [.conflicts, .checksFailed, .changesRequested].contains(item.gate) { return .failed }
        if item.checks.pending > 0 || item.gate == .checksRunning { return .working }
        return .success
    }
}
