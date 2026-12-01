import Client
import DesignSystem
import Fixtures
import Stores
import SwiftUI
import Wire

public enum TerminalGallery {
    @MainActor public static var scenes: [GalleryScene] {
        let design: [GalleryScene] = [
            GalleryScene("d13.1") { AnyView(NavigationStack { TerminalListView(host: designHost()) }) },
            GalleryScene("d13.2") { AnyView(designTerminal()) },
            GalleryScene("d13.3", dark: true) { AnyView(designTerminal()) },
            GalleryScene("d13.4") { AnyView(newTerminal()) },
        ]
        let states = [false, true].flatMap { dark in
            let tag = dark ? "dark" : "light"
            return [
                GalleryScene("terminal-shell-\(tag)", dark: dark) {
                    AnyView(screen(id: "t-shell", bytes: Sample.shellScreen, cols: 100, rows: 30, title: "zsh"))
                },
                GalleryScene("terminal-claude-\(tag)", dark: dark) {
                    AnyView(screen(id: "t-a-working", bytes: Sample.claudeScreen, cols: 60, rows: 30, title: "claude", fontSize: 10))
                },
                GalleryScene("terminal-offline-\(tag)", dark: dark) {
                    AnyView(screen(id: "t-shell", bytes: Sample.shellScreen, cols: 100, rows: 30, title: "zsh", offline: true))
                },
                GalleryScene("terminal-ended-\(tag)", dark: dark) {
                    AnyView(screen(id: "t-shell", bytes: Data(), cols: 100, rows: 30, title: "zsh") { store in
                        // The attach the screen sent, c1, refused: the terminal ended before the phone opened it.
                        _ = store.apply(.error(ServerError(message: "This terminal has ended", code: .terminalEnded, replyTo: "c1")))
                    })
                },
                GalleryScene("terminal-ask-\(tag)", dark: dark) {
                    AnyView(screen(id: "t-a-working", bytes: Sample.claudeScreen, cols: 60, rows: 30, title: "claude", fontSize: 10) { store in
                        store.input("t-a-working", Data("y".utf8))
                        _ = store.apply(.error(ServerError(message: "This terminal's session is waiting on a permission", code: .askOpen,
                                                           replyTo: "c2")))
                    })
                },
                GalleryScene("terminal-viewonly-\(tag)", dark: dark) {
                    AnyView(screen(id: "t-shell", bytes: Sample.shellScreen, cols: 100, rows: 30, title: "zsh") { store in
                        _ = store.apply(.hostChanged(HostChanged(host: HostState(tailnet: true, keepingAwake: false, terminals: false))))
                    })
                },
                GalleryScene("terminals-empty-\(tag)", dark: dark) {
                    let h = host()
                    h.apply([.message(.terminalList(TerminalList(terminals: [])))])
                    return AnyView(NavigationStack { TerminalListView(host: h) })
                },
            ]
        }
        return design + states
    }

    @MainActor static func designHost() -> HostModel {
        let h = HostModel(credentials: Credentials(host: "127.0.0.1:9", deviceToken: "t", deviceId: "d1", macName: "MacBook Pro", clientId: "gallery"))
        var hello = Sample.hello
        hello.hostname = "MacBook Pro"
        h.apply([
            .connected(hello), .message(.projectList(ProjectList(projects: DesignSample.projects))),
            .message(.agentList(AgentList(agents: DesignSample.agents))), .message(.terminalList(TerminalList(terminals: DesignSample.terminals))),
        ])
        return h
    }

    @MainActor static func designTerminal() -> some View {
        let store = TerminalStore(post: { _ in })
        _ = store.apply(.terminalList(TerminalList(terminals: DesignSample.terminals)))
        let session = TerminalSession(id: "t-dev", cols: 120, rows: 40, fontSize: 11.5)
        store.attach("t-dev", sink: session)
        _ = store.apply(.terminalAttached(TerminalAttached(terminalId: "t-dev", cols: 120, rows: 40)))
        _ = store.apply(TerminalFrame(kind: .snapshot, terminalId: "t-dev", payload: DesignSample.screen))
        session.sticky.toggle(.ctrl)
        return NavigationStack { TerminalScreenView(store: store, session: session, title: "pnpm dev", projects: DesignSample.projects) }
    }

    /// Drawn over the list, as the sheet's presentation would in the app.
    @MainActor static func newTerminal() -> some View {
        let h = designHost()
        return ZStack(alignment: .bottom) {
            NavigationStack { TerminalListView(host: h) }
            Palette.scrim.color.ignoresSafeArea()
            NewTerminalSheet(store: h.terminals, projects: DesignSample.projects) { _ in }
                .frame(height: 555)
                .background(Palette.sheet.color, in: UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet))
        }
    }

    @MainActor static func host() -> HostModel {
        let h = HostModel(credentials: Credentials(host: "127.0.0.1:9", deviceToken: "t", deviceId: "d1", macName: "Mingo's MacBook Pro", clientId: "gallery"))
        h.apply([.connected(Sample.hello)] + Sample.snapshot.map(ConnectionEvent.message) + [
            .message(.terminalList(TerminalList(terminals: Sample.terminals.filter { $0.exited != true }))),
        ])
        return h
    }

    /// A screen whose attach is c1, answered unless `then` refuses it; `then` runs after the snapshot.
    @MainActor static func screen(id: String, bytes: Data, cols: Int, rows: Int, title: String, fontSize: CGFloat = 9, offline: Bool = false,
                                  then: (TerminalStore) -> Void = { _ in }) -> some View {
        let store = TerminalStore(post: { _ in })
        _ = store.apply(.terminalList(TerminalList(terminals: Sample.terminals.filter { $0.exited != true })))
        let session = TerminalSession(id: id, cols: cols, rows: rows, fontSize: fontSize)
        store.attach(id, sink: session)
        if !bytes.isEmpty {
            _ = store.apply(.terminalAttached(TerminalAttached(terminalId: id, cols: cols, rows: rows)))
            _ = store.apply(TerminalFrame(kind: .snapshot, terminalId: id, payload: bytes))
        }
        then(store)
        if offline { store.disconnected() }
        return NavigationStack { TerminalScreenView(store: store, session: session, title: title, mac: Sample.hello.serverId) }
    }
}
