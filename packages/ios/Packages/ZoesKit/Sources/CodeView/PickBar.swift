import DesignSystem
import SwiftUI

#if os(iOS)
    import UIKit
#else
    import AppKit
#endif

@MainActor
struct PickBar: View {
    let quote: CodeQuote
    /// What Copy puts on the clipboard: the lines as they read in the file.
    let copyText: String
    let ask: ((CodeQuote) -> Void)?
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        let count = copyText.components(separatedBy: "\n").count
        FloatingBar {
            Button("Done", action: close).buttonStyle(BarButtonStyle()).fixedSize()
            Text("\(count) line\(count == 1 ? "" : "s")")
                .font(Typography.body.monospacedDigit())
                .foregroundStyle(Palette.text3.color)
                .lineLimit(1)
                .layoutPriority(-1)
                .frame(maxWidth: .infinity)
            Button {
                copy()
            } label: {
                HStack(spacing: Space.s) {
                    (copied ? Icon.check : Icon.copy).image(size: 10).font(.system(size: 10, weight: .semibold))
                    Text(copied ? "Copied" : "Copy")
                }
            }
            .buttonStyle(BarButtonStyle())
            .fixedSize()
            if let ask {
                Button {
                    ask(quote)
                    close()
                } label: {
                    HStack(spacing: Space.s) {
                        Icon.sessions.image(size: 10).font(.system(size: 10, weight: .semibold))
                        Text("Ask in Chat")
                    }
                }
                .buttonStyle(BarButtonStyle(primary: true))
                .fixedSize()
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2.4))
            copied = false
        }
    }

    private func copy() {
        #if os(iOS)
            UIPasteboard.general.string = copyText
        #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(copyText, forType: .string)
        #endif
        Haptics.success()
        copied = true
    }
}
