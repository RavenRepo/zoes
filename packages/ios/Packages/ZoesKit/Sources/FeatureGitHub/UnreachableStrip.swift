import DesignSystem
import SwiftUI

/// A strip over a PR gh couldn't refresh: it shows what gh last said, with Retry.
@MainActor
struct UnreachableStrip: View {
    let retry: () -> Void

    var body: some View {
        Banner("Couldn't reach GitHub", leading: .icon(.offline), actionTitle: "Retry", action: retry)
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.s)
    }
}
