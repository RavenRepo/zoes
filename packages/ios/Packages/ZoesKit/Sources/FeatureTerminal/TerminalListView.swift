import DesignSystem
import Domain
import Stores
import SwiftUI
import Wire

@MainActor
struct TerminalListView: View {
    let host: HostModel
    @State private var closing: Terminal?
    @State private var creating = false
    @State private var opened: String?
    @State private var problem: String?
    @State private var area = CGSize.zero
    @AppStorage("terminal.fontSize") private var fontSize = Double(Fit.defaultFontSize)
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @Environment(\.macSwitch) private var macSwitch
    @Environment(\.showInDetail) private var showInDetail

    private var store: TerminalStore { host.terminals }
    private var mac: String { host.hello?.serverId ?? host.id }
    private var canCreate: Bool { store.available && !store.writesOff }

    /// On a phone a terminal opens where this list is, so a new one is made to fit there. A pad opens it in another column.
    private var newGrid: (cols: Int, rows: Int)? {
        #if os(iOS)
            guard sizeClass == .compact, area != .zero else { return nil }
            return Fit.newTerminal(in: area, fontSize: CGFloat(fontSize))
        #else
            return nil
        #endif
    }

    var body: some View {
        content
            .onGeometryChange(for: CGSize.self, of: \.size) { area = $0 }
            .topBar { bar }.screenBackground()
            .overlay(alignment: .bottom) {
                if store.available, !store.terminals.isEmpty { newTerminalButton }
            }
            .sheet(isPresented: $creating) {
                NewTerminalSheet(store: store, grid: newGrid, projects: host.workspace.projects) { id in opened = id }
            }
            .navigationDestination(item: $opened) { id in
                TerminalScreenView(store: store, terminalId: id, title: store.terminal(id)?.title ?? "Shell", projects: host.workspace.projects)
            }
            .confirmationDialog("Close this terminal?", isPresented: closingShown, titleVisibility: .visible, presenting: closing) { t in
                Button("Close Terminal", role: .destructive) { close(t) }
            } message: { t in
                Text("\(t.title ?? "The shell") and whatever runs in it end, on your Mac too.")
            }
    }

    private var bar: some View {
        TopBar {
            if showInDetail == nil { BackButton() } else { Color.clear.frame(width: 36, height: 36) }
        } center: {
            macPill
        } trailing: {
            CircleButton(.plus, label: "New Terminal") { creating = true }
                .disabled(!canCreate)
                .opacity(canCreate ? 1 : 0.4)
        }
    }

    @ViewBuilder
    private var macPill: some View {
        let pill = HStack(spacing: Space.s) {
            Dot(host.reachability(at: .now) == .online ? Dot.online : Dot.reconnecting)
            Icon.laptop.image(size: 17).foregroundStyle(Palette.text.color)
            Text(host.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text.color).lineLimit(1)
            if macSwitch?.othersWaiting == true { Dot(Dot.unread, size: 7) }
            if macSwitch != nil { Icon.chevronDown.image(size: 14).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text3.color) }
        }
        .padding(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: macSwitch == nil ? Space.m : 10))
        .frame(height: 36)
        .background(Palette.surface.color, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line.color, lineWidth: Border.width))
        if let macSwitch {
            Menu { MacSwitchMenu(macSwitch: macSwitch) } label: { pill }.menuIndicator(.hidden).buttonStyle(.plain)
        } else {
            pill
        }
    }

    @ViewBuilder
    private var content: some View {
        if !store.available {
            VStack(spacing: 0) {
                title
                EmptyState("Update Zoes on your Mac", figure: { Icon.terminal.image(size: 28).foregroundStyle(Palette.text3.color) },
                           detail: "This Mac's version can't share its terminals yet.")
                    .frame(maxHeight: .infinity)
            }
        } else if !store.listed && store.terminals.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { store.refresh() }
        } else if store.terminals.isEmpty {
            VStack(spacing: 0) {
                title
                EmptyState("No terminals", figure: { Icon.terminal.image(size: 28).foregroundStyle(Palette.text3.color) },
                           detail: "Open a shell in one of your projects.", actionTitle: canCreate ? "New Terminal" : nil) { creating = true }
                    .frame(maxHeight: .infinity)
            }
        } else {
            list
        }
    }

    private var title: some View {
        LargeTitle("Terminals")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 18, leading: Space.l, bottom: Space.m, trailing: Space.l))
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title
                if let problem {
                    Text(problem).font(Typography.footnote).foregroundStyle(Palette.red.color).padding(.horizontal, Space.l).padding(.bottom, Space.s)
                }
                VStack(alignment: .leading, spacing: Space.xl) {
                    ForEach(TerminalGroup.of(store.terminals, locals: store.locals, projects: host.workspace.projects)) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            SectionHeader(group.title)
                            GroupCard(group.terminals) { t in row(t, in: group) }
                        }
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.bottom, 96)
            }
        }
        .refreshable { store.refresh() }
    }

    private func row(_ t: Terminal, in group: TerminalGroup) -> some View {
        let session = t.agentId.flatMap { host.sessions.session($0) }
        let state = TerminalState.of(t, agentWorking: session?.status == .working)
        return PushRow(value: Route.terminal(mac: mac, terminalId: t.id)) {
            TerminalRow(
                terminal: t, agent: session.map { ($0.summary.title, $0.summary.provider) }, state: state,
                place: group.place(t.cwd)
            )
            .equatable()
        }
        .contextMenu {
            Button("Copy Path", systemImage: "doc.on.doc") { copy(t.cwd) }
            if !store.writesOff {
                Button("Close Terminal", systemImage: "xmark.circle", role: .destructive) { closing = t }
            }
        }
    }

    private var newTerminalButton: some View {
        Button { creating = true } label: {
            HStack(spacing: Space.s) {
                Icon.plus.image(size: 16)
                Text("New terminal").font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Palette.text.color)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .raised(in: RoundedRectangle(cornerRadius: Radius.popover, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canCreate)
        .opacity(canCreate ? 1 : 0.4)
        .padding(EdgeInsets(top: 0, leading: Space.l, bottom: Space.l, trailing: Space.l))
    }

    private var closingShown: Binding<Bool> {
        Binding(get: { closing != nil }, set: { if !$0 { closing = nil } })
    }

    private func close(_ t: Terminal) {
        Task {
            do {
                try await store.close(t.id)
                Haptics.success()
            } catch {
                Haptics.warning()
                problem = "Couldn't close \(t.title ?? "the terminal")"
            }
        }
    }

    private func copy(_ text: String) {
        #if os(iOS)
            UIPasteboard.general.string = text
        #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
