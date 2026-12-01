import DesignSystem
import SwiftUI

@MainActor
struct EmptyPane: View {
    let title: String
    let systemImage: String
    var detail: String?
    var retry: (() -> Void)?

    init(_ title: String, systemImage: String, detail: String? = nil, retry: (() -> Void)? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.detail = detail
        self.retry = retry
    }

    var body: some View {
        EmptyState(
            title, figure: { Image(systemName: systemImage).font(.system(size: 28)).foregroundStyle(Palette.text3.color) }, detail: detail,
            actionTitle: retry == nil ? nil : "Try Again", action: retry
        )
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }
}
