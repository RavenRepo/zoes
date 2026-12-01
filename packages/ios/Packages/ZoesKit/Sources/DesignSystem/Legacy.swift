import SwiftUI

/// Use `EmptyState`.
@MainActor
public struct Placeholder: View {
    let title: String
    let systemImage: String
    let detail: String?
    let actionTitle: String
    let action: (() -> Void)?

    public init(_ title: String, systemImage: String, detail: String? = nil, actionTitle: String = "Try Again", action: (() -> Void)? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.detail = detail
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        EmptyState(
            title, figure: { Image(systemName: systemImage).font(.system(size: 28)).foregroundStyle(Palette.text3.color) }, detail: detail,
            actionTitle: action == nil ? nil : actionTitle, action: action)
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }
}
