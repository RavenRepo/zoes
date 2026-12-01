import DesignSystem
import Domain
import Foundation
import Stores
import SwiftTerm
import SwiftUI
import Wire

#if os(iOS)
    import UIKit
#else
    import AppKit
#endif

/// One terminal, attached: drawn at its own size and scrolled across, or fit to the phone on request.
@MainActor
public struct TerminalScreenView: View {
    let store: TerminalStore
    let terminalId: String
    let title: String
    /// The Mac, so a banner can open the chat of the terminal's agent.
    let mac: String?
    let projects: [Project]
    @State private var session: TerminalSession?
    @State private var fit = false
    @State private var pinch: CGFloat = 1
    @State private var area = CGSize.zero
    @State private var confirmClose = false
    @State private var pendingPaste: String?
    @State private var problem: String?
    @AppStorage("terminal.fontSize") private var savedFontSize = Double(Fit.defaultFontSize)
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    public init(store: TerminalStore, terminalId: String, title: String, mac: String? = nil, projects: [Project] = []) {
        self.store = store
        self.terminalId = terminalId
        self.title = title
        self.mac = mac
        self.projects = projects
    }

    /// A screen already fed, for the gallery.
    init(store: TerminalStore, session: TerminalSession, title: String, mac: String? = nil, projects: [Project] = []) {
        self.store = store
        terminalId = session.id
        self.title = title
        self.mac = mac
        self.projects = projects
        _session = State(initialValue: session)
    }

    public var body: some View {
        VStack(spacing: 0) {
            let open = store.attachments[terminalId]
            if let banner = TerminalBanner(state: open?.state, writesOff: store.writesOff, askOpen: open?.askOpen == true, problem: problem,
                                           chat: chat) {
                banner
            }
            if let session {
                surface(session)
            } else {
                Color.clear
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let session {
                KeyBar(held: session.sticky.held, enabled: writable, press: { press($0, session) }, toggle: { session.sticky.toggle($0) },
                       paste: paste)
            }
        }
        .topBar { bar }.screenBackground()
        .confirmationDialog("Close this terminal?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Close Terminal", role: .destructive, action: close)
        } message: {
            Text("Its shell and whatever runs in it end, on your Mac too.")
        }
        .confirmationDialog("Paste \(pendingPaste.map(Self.lineCount) ?? 0) lines?", isPresented: pasting, titleVisibility: .visible) {
            Button("Paste") { if let text = pendingPaste { send(Paste.bytes(text, bracketed: false)) } }
        } message: {
            Text("Each line runs as a command as it arrives.")
        }
        .onAppear(perform: open)
        .onDisappear { store.detach(terminalId) }
    }

    private var writable: Bool {
        !store.writesOff && store.attachments[terminalId]?.state == .live
    }

    /// The chat of the agent running in the terminal, where its permission card is.
    private var chat: Route? {
        guard let mac, let agentId = store.terminal(terminalId)?.agentId else { return nil }
        return .chat(mac: mac, agentId: agentId)
    }

    private var pasting: Binding<Bool> {
        Binding(get: { pendingPaste != nil }, set: { if !$0 { pendingPaste = nil } })
    }

    private var bar: some View {
        TopBar {
            BackButton()
        } center: {
            TopBarTitle(title) {
                if let terminal = store.terminal(terminalId) {
                    Text("\(TerminalGroup.crumbs(terminal.cwd, in: projects)) · \(session?.cols ?? terminal.cols)×\(session?.rows ?? terminal.rows)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .truncationMode(.head)
                }
            }
        } trailing: {
            textSize
            more
        }
    }

    private func surface(_ session: TerminalSession) -> some View {
        let card = scheme == .light
        return screen(session)
            .background(Palette.terminal.color)
            .clipShape(RoundedRectangle(cornerRadius: card ? Radius.card : 0, style: .continuous))
            .overlay {
                if card { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.line.color, lineWidth: Border.width) }
            }
            .padding(EdgeInsets(top: Space.s, leading: card ? Space.m : 0, bottom: card ? Space.s : 0, trailing: card ? Space.m : 0))
            .frame(maxHeight: .infinity)
    }

    private func screen(_ session: TerminalSession) -> some View {
        GeometryReader { geo in
            ScrollView([.horizontal, .vertical]) {
                Screen(session: session) { bytes in send(session.sticky.typed(bytes)) }
                    .frame(width: session.surface.width, height: session.surface.height, alignment: .topLeading)
                    .scaleEffect(pinch, anchor: .topLeading)
                    .padding(Fit.inset)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.topLeading)
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { pinch = $0.magnification }
                    .onEnded { value in
                        pinch = 1
                        zoom(to: Fit.zoom(session.fontSize, by: value.magnification), session)
                    }
            )
            .onAppear { area = geo.size }
            .onChange(of: geo.size) { _, size in
                area = size
                if fit { fitNow(session) }
            }
        }
    }

    private var textSize: some View {
        Menu {
            if let session {
                Button("Larger Text", systemImage: "textformat.size.larger") { zoom(to: session.fontSize + 1, session) }
                    .disabled(session.fontSize >= Fit.fontSizes.upperBound)
                Button("Smaller Text", systemImage: "textformat.size.smaller") { zoom(to: session.fontSize - 1, session) }
                    .disabled(session.fontSize <= Fit.fontSizes.lowerBound)
            }
        } label: {
            CircleMenuLabel(systemName: "textformat.size")
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("Text Size")
    }

    private var more: some View {
        Menu {
            Button("Paste", systemImage: "doc.on.clipboard", action: paste).disabled(!writable)
            Toggle(isOn: Binding(get: { fit }, set: { on in
                fit = on
                if on, let session { fitNow(session) }
            })) {
                Label("Fit to Phone", systemImage: "arrow.down.right.and.arrow.up.left")
            }
            .disabled(store.writesOff)
            Divider()
            Button("Close Terminal", systemImage: "xmark.circle", role: .destructive) { confirmClose = true }
                .disabled(store.writesOff)
        } label: {
            CircleMenuLabel(icon: .more)
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("More")
    }

    private func open() {
        let session = session ?? {
            let listed = store.terminal(terminalId)
            return TerminalSession(id: terminalId, cols: listed?.cols ?? 80, rows: listed?.rows ?? 24, fontSize: CGFloat(savedFontSize))
        }()
        self.session = session
        // Already open (the gallery's, or one a reconnect will attach again) keeps its screen.
        if store.attachments[terminalId] == nil { store.attach(terminalId, sink: session) }
    }

    private func press(_ key: TerminalKey, _ session: TerminalSession) {
        send(session.sticky.press(key, applicationCursor: session.applicationCursor))
    }

    private func send(_ bytes: [UInt8]) {
        guard writable else { return }
        store.input(terminalId, Data(bytes))
    }

    private func paste() {
        guard let text = Self.clipboard(), !text.isEmpty, let session else { return }
        if Paste.asks(confirm: true, bracketed: session.bracketedPaste, text) {
            pendingPaste = text
        } else {
            send(Paste.bytes(text, bracketed: session.bracketedPaste))
        }
    }

    private func fitNow(_ session: TerminalSession) {
        guard area.width > 0, area.height > 0 else { return }
        let grid = Fit.screen(area, cell: session.cell)
        guard grid.cols != session.cols || grid.rows != session.rows else { return }
        store.resize(terminalId, cols: grid.cols, rows: grid.rows)
    }

    private func zoom(to size: CGFloat, _ session: TerminalSession) {
        session.setFontSize(size)
        savedFontSize = Double(session.fontSize)
        #if os(iOS)
            // The view reflowed its screen to the new cell size; a fresh snapshot redraws it as pocketd has it.
            store.attach(terminalId, sink: session)
        #endif
        if fit { fitNow(session) }
    }

    private func close() {
        Task {
            do {
                try await store.close(terminalId)
                Haptics.success()
                dismiss()
            } catch {
                Haptics.warning()
                problem = "Couldn't close the terminal"
            }
        }
    }

    nonisolated static func lineCount(_ text: String) -> Int {
        text.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    static func clipboard() -> String? {
        #if os(iOS)
            UIPasteboard.general.string
        #else
            NSPasteboard.general.string(forType: .string)
        #endif
    }
}

/// What stands between the phone and a live screen, if anything.
@MainActor
struct TerminalBanner: View {
    enum Tone { case neutral, waiting, failed }

    let text: String
    let icon: Icon
    let tone: Tone
    let busy: Bool
    /// Where the banner's Open button goes, if it has one.
    var link: Route?

    init?(state: TerminalAttachment.State?, writesOff: Bool, askOpen: Bool = false, problem: String?, chat: Route? = nil) {
        let shown: (String, Icon, Tone, Bool)
        switch state {
        case .attaching?: shown = ("Connecting…", .refresh, .neutral, true)
        case .offline?: shown = ("Reconnecting to your Mac…", .offline, .waiting, true)
        case .exited(let code)?:
            shown = (code == 0 ? "The shell exited" : "Exited with code \(code)", .stop, code == 0 ? .neutral : .failed, false)
        case .gone?: shown = ("This terminal has ended", .stop, .neutral, false)
        case .live?, nil:
            if let problem {
                shown = (problem, .question, .failed, false)
            } else if askOpen {
                shown = ("Waiting on a permission: answer it on its card in the chat. Keys are refused until then.", .hand, .waiting, false)
                link = chat
            } else if writesOff {
                shown = ("View only: terminals are off for phones on this Mac", .eye, .waiting, false)
            } else {
                return nil
            }
        }
        (text, icon, tone, busy) = shown
    }

    private var colors: (text: Token, fill: Token) {
        switch tone {
        case .neutral: (Palette.text2, Palette.fill2)
        case .waiting: (Palette.amber, Palette.amberBackground)
        case .failed: (Palette.red, Palette.redBackground)
        }
    }

    var body: some View {
        HStack(spacing: Space.s) {
            if busy { ProgressView().controlSize(.small) } else { icon.image(size: 16) }
            Text(text).font(Typography.footnote).lineLimit(2)
            Spacer(minLength: 0)
            if let link {
                NavigationLink(value: link) { Text("Open").font(Typography.footnote.weight(.semibold)) }
            }
        }
        .foregroundStyle(colors.text.color)
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.s)
        .background(colors.fill.color)
    }
}

/// The emulator's drawing: SwiftTerm's view on the phone, its screen as text on the Mac.
@MainActor
struct Screen: View {
    let session: TerminalSession
    let typed: ([UInt8]) -> Void

    var body: some View {
        #if os(iOS)
            PhoneScreen(session: session, typed: typed)
        #else
            let _ = session.revision
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(session.lines().enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line).lineLimit(1).fixedSize()
                }
            }
            .font(.system(size: session.fontSize, design: .monospaced))
            .foregroundStyle(Palette.terminalText.color)
        #endif
    }
}

#if os(iOS)
    @MainActor
    struct PhoneScreen: UIViewRepresentable {
        let session: TerminalSession
        let typed: ([UInt8]) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(typed: typed) }

        func makeUIView(context: Context) -> PhoneTerminalView {
            let view = session.view
            view.terminalDelegate = context.coordinator
            view.nativeBackgroundColor = .clear
                        view.backgroundColor = .clear
            return view
        }

        func updateUIView(_ view: PhoneTerminalView, context: Context) {
            context.coordinator.typed = typed
        }

        // SwiftTerm calls its delegate on the main thread, from a protocol that predates actors.
        @MainActor
        final class Coordinator: NSObject, @preconcurrency TerminalViewDelegate {
            var typed: ([UInt8]) -> Void
            init(typed: @escaping ([UInt8]) -> Void) { self.typed = typed }

            func send(source: TerminalView, data: ArraySlice<UInt8>) { typed(Array(data)) }
            // pocketd keeps the size; a phone changes it only through Fit to Phone.
            func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
            func setTerminalTitle(source: TerminalView, title: String) {}
            func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
            func scrolled(source: TerminalView, position: Double) {}
            func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
            func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
                if let url = URL(string: link) { UIApplication.shared.open(url) }
            }
            func clipboardCopy(source: TerminalView, content: Data) {
                if let text = String(data: content, encoding: .utf8) { UIPasteboard.general.string = text }
            }
        }
    }
#endif
