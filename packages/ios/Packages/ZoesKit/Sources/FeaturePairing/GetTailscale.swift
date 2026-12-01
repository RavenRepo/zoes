import DesignSystem
import SwiftUI

struct GetTailscale: View {
    var body: some View {
        HStack(spacing: Space.xs) {
            Text("No Tailscale yet?").foregroundStyle(Palette.text2.color)
            Link("Get Tailscale", destination: Tailscale.appStore).foregroundStyle(Palette.accent.color)
        }
        .textStyle(.footnote)
    }
}
