import DesignSystem
import SwiftUI

/// Data, so the app's system menu and the gallery's drawing of it list the same rows.
struct Choice: Identifiable {
    let title: String
    var icon: Icon?
    var checked = false
    var destructive = false
    let action: @MainActor () -> Void

    var id: String { title }

    var item: MenuItem {
        MenuItem(title, icon: icon, checked: checked, destructive: destructive, action: action)
    }
}

@MainActor
struct ChoiceButtons: View {
    let choices: [Choice]

    init(_ choices: [Choice]) {
        self.choices = choices
    }

    var body: some View {
        ForEach(choices) { choice in
            Button(role: choice.destructive ? .destructive : nil, action: choice.action) {
                if choice.checked {
                    Label(choice.title, systemImage: "checkmark")
                } else if let icon = choice.icon {
                    Label { Text(choice.title) } icon: { icon.image(size: 17) }
                } else {
                    Text(choice.title)
                }
            }
        }
    }
}

@MainActor
struct ChoiceMenu<Content: View>: View {
    let icon: Icon
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: {
            icon.image(size: 18)
                .font(.system(size: icon == .more ? 15 : 16, weight: .medium))
                .foregroundStyle(Palette.text.color)
                .frame(width: 36, height: 36)
                .background(Palette.surface.color, in: Circle())
                .overlay(Circle().strokeBorder(Palette.line.color, lineWidth: Border.width))
                .padding(4)
                .contentShape(Circle())
                .padding(-4)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
    }
}
