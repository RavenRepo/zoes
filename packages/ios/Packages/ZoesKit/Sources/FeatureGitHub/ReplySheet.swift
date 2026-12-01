import ChatModel
import DesignSystem
import SwiftUI
import Wire

@MainActor
struct ReplySheet: View {
    let thread: ReviewThread
    let footer: String
    let offline: Bool
    let keep: (String) -> Void
    let send: (String) -> Void
    @State private var text: String
    @State private var sent = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    init(
        thread: ReviewThread, draft: String = "", footer: String, offline: Bool = false, keep: @escaping (String) -> Void,
        send: @escaping (String) -> Void
    ) {
        self.thread = thread
        self.footer = footer
        self.offline = offline
        self.keep = keep
        self.send = send
        _text = State(initialValue: draft)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader("Reply", actionTitle: "Send", actionEnabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !offline, cancel: { dismiss() }) {
                Haptics.tap()
                sent = true
                send(text)
                dismiss()
            }
            VStack(alignment: .leading, spacing: Space.s) {
                Text(FixPrompt.place(thread)).font(Typography.branch).foregroundStyle(Palette.text2.color).lineLimit(1).truncationMode(.head)
                TextField(ThreadGroups.replyPrompt(thread), text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Typography.body)
                    .lineLimit(5...12)
                    .focused($focused)
                    .prField()
                Text(footer).textStyle(.meta).foregroundStyle(Palette.text2.color).padding(.horizontal, Space.xs)
            }
            .padding(.horizontal, Space.l)
            Spacer(minLength: 0)
        }
        .background(Palette.sheet.color)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.sheet.color)
        .presentationCornerRadius(Radius.sheet)
        .presentationDragIndicator(.hidden)
        .onAppear { focused = true }
        .onDisappear { if !sent { keep(text) } }
    }
}
