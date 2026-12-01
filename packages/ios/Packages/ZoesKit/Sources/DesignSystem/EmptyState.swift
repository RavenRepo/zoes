import SwiftUI

@MainActor
public struct EmptyState<Figure: View>: View {
    let title: String
    let detail: String?
    let actionTitle: String?
    let action: (() -> Void)?
    let figure: Figure

    /// `figure` comes before the action so a trailing closure is always the action.
    public init(_ title: String, @ViewBuilder figure: () -> Figure, detail: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.actionTitle = actionTitle
        self.action = action
        self.figure = figure()
    }

    public var body: some View {
        VStack(spacing: 0) {
            figure.padding(.bottom, 10)
            Text(title).textStyle(.headline).foregroundStyle(Palette.text.color)
            if let detail {
                Text(detail).textStyle(.footnote).foregroundStyle(Palette.text2.color).multilineTextAlignment(.center).padding(.top, Space.xs)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.action(.secondary, size: .small)).padding(.top, Space.m)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension EmptyState where Figure == Mascot {
    public init(_ title: String, mood: Mascot.Mood = .waiting, detail: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.init(title, figure: { Mascot(mood, size: 72) }, detail: detail, actionTitle: actionTitle, action: action)
    }
}
