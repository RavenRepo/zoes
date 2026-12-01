import CodeView
import DesignSystem
import SwiftUI

@MainActor
struct DiffBar: View {
    let previous: (() -> Void)?
    let next: (() -> Void)?
    /// "Stage" or "Unstage"; nil for a diff that can't be staged.
    let stage: String?
    let staging: () -> Void
    /// Stage is on; not while the Mac is offline.
    let writable: Bool

    var body: some View {
        FloatingBar {
            Button { previous?() } label: {
                Label("Previous File", systemImage: "chevron.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(BarButtonStyle())
            .disabled(previous == nil)
            Button { next?() } label: {
                Label("Next File", systemImage: "chevron.down").frame(maxWidth: .infinity)
            }
            .buttonStyle(BarButtonStyle())
            .disabled(next == nil)
            if let stage {
                Button(stage, action: staging).buttonStyle(BarButtonStyle(primary: true)).disabled(!writable)
            }
        }
    }
}
