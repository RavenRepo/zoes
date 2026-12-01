import DesignSystem
import DiffModel
import Domain
import Stores
import SwiftUI
import Wire

/// The files are a lazy stack of fixed-height rows rather than a `List`, which rediffs every row on each status read
/// (~300 ms a refresh at 1500 files on the Mac). Lines are made once per read, view and fold, and each row reads only its
/// own selection and swipe state.
@MainActor
struct ChangesScreen: View {
    let host: HostModel
    let mac: String
    let tree: String
    /// The agent whose chat opened Changes, which takes quotes from its diffs.
    let chat: String?
    let open: ((Route) -> Void)?
    @AppStorage private var asTree: Bool
    /// The branch this worktree's Compare is against; nil is its base.
    @AppStorage private var picked: String?
    @State private var comparing = false
    @State private var choosing = false
    @State private var scopeMenu: Bool
    @State private var scopeFrame = CGRect.zero
    @State private var draft: CommitDraft
    @State private var commitFrame = CGRect.zero
    @State private var folded: Set<String> = []
    @State private var swiped: SwipeOpen
    @State private var selection: ChangeSelection
    @State private var lines = ChangeLines()
    @State private var filter = ""
    @State private var discarding: [String]?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        host: HostModel, mac: String, tree: String, chat: String? = nil, open: ((Route) -> Void)? = nil, held: [String: HorizontalEdge] = [:],
        scopeMenu: Bool = false, menuOpen: Bool = false, message: String = "", selected: Set<String>? = nil, defaults: UserDefaults = .standard
    ) {
        self.host = host
        self.mac = mac
        self.tree = tree
        self.chat = chat
        self.open = open
        _picked = AppStorage("git.compare.\(tree)")
        _asTree = AppStorage(wrappedValue: false, "git.changes.tree", store: defaults)
        _swiped = State(initialValue: SwipeOpen(held: held))
        _selection = State(initialValue: ChangeSelection(selected))
        _scopeMenu = State(initialValue: scopeMenu)
        let draft = CommitDraft()
        draft.menuOpen = menuOpen
        draft.message = message
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let _ = BodyCount.hit("ChangesScreen")
        let store = host.git
        let changes = store.changes(tree)
        let offline = host.link != .online
        let against = host.hello?.has(Caps.compare) == true ? picked ?? changes.head?.base : nil
        Group {
            if changes.head == nil, !changes.loading, offline || changes.error != nil {
                EmptyPane(
                    offline ? "Can't reach \(host.name)" : "Couldn't read the changes", systemImage: offline ? "wifi.slash" : "exclamationmark.triangle",
                    detail: offline ? nil : changes.error
                ) {
                    changes.error = nil
                    Task { await store.refresh(tree) }
                }
            } else if comparing, let against {
                CompareList(host: host, tree: tree, against: against) { if picked != nil { picked = nil } }
            } else {
                uncommitted(changes, writable: !offline)
            }
        }
        .screenBackground()
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if changes.head != nil {
                    TimelineView(.explicit(host.reachabilityMarks)) { _ in
                        if let asOf = host.staleAsOf(at: .now) { StaleStrip(mac: host.name, asOf: asOf) }
                    }
                }
                if changes.head != nil {
                    scope(against: against, count: changes.files.count)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { GitTitle("Changes", branch: changes.head?.branch) }
        }
        .navigationTitle("Changes")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !comparing, changes.head != nil {
                if selection.selecting {
                    SelectionBar(selection: selection, writable: !offline, done: toggleSelecting, stage: { stage($0, staged: $1) }, discard: { discarding = $0 })
                } else {
                    CommitComposer(store: store, changes: changes, draft: draft)
                        .disabled(offline)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { commitFrame = $0 }
                }
            }
        }
        .navigationDestination(for: CompareFileRoute.self) { r in
            DiffScreen(host: host, tree: r.tree, path: r.path, at: .base(rev: r.against), files: .compare(against: r.against), chat: chat, open: open)
        }
        .sheet(isPresented: $choosing) {
            ComparePicker(host: host, tree: tree, base: changes.head?.base, picked: $picked)
        }
        .confirmationDialog(
            discardTitle, isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } }), titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                guard let paths = discarding else { return }
                selection.ids = []
                Haptics.warning()
                Task { await store.discard(tree, paths: paths) }
            }
        } message: {
            Text(GitText.discardFacts(discarding ?? [], files: changes.files))
        }
        .overlay { menus(against: against, store: store, changes: changes) }
        .onChange(of: picked) { if picked != nil { comparing = true } }
        .onAppear { store.show(tree) }
        .onDisappear { store.hide(tree) }
    }

    private func scope(against: String?, count: Int) -> some View {
        let title = comparing ? against.map { "vs \($0)" } ?? "Uncommitted" : "Uncommitted"
        return HStack(spacing: Space.s) {
            Button {
                withAnimation(menuSpring) { scopeMenu.toggle() }
            } label: {
                ComposerPill(title, state: scopeMenu ? .open : .closed) { Color.clear.frame(width: Space.xs, height: 0) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Scope")
            .accessibilityValue(title)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { scopeFrame = $0 }
            if !comparing { FilterField(prompt: "Filter \(count.formatted()) files", text: $filter) }
            if comparing { Spacer(minLength: 0) }
        }
        .padding(EdgeInsets(top: Space.xs, leading: Space.l, bottom: Space.m, trailing: Space.l))
    }

    private var menuSpring: Animation? { reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12) }

    private func menuPop(from anchor: UnitPoint) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.96, anchor: anchor).combined(with: .opacity)
    }

    private func menus(against: String?, store: GitStore, changes: TreeChanges) -> some View {
        GeometryReader { screen in
            let origin = screen.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                if scopeMenu || draft.menuOpen {
                    (draft.menuOpen ? Color(red: 24 / 255, green: 24 / 255, blue: 22 / 255).opacity(0.12) : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { closeMenus() }
                        .transition(.opacity)
                }
                if scopeMenu {
                    MenuCard(scopeSections(against: against), width: 240)
                        .transition(menuPop(from: .topLeading))
                        .offset(x: scopeFrame.minX - origin.x, y: scopeFrame.maxY - origin.y + Space.xs)
                }
                if draft.menuOpen {
                    MenuCard(commitSections(store: store, changes: changes), width: 230)
                        .transition(menuPop(from: .bottomTrailing))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, Space.l)
                        // Grows upward from a line over Commit, so its height, which follows Dynamic Type, needn't be known.
                        .frame(height: 0, alignment: .bottom)
                        .offset(y: commitFrame.minY - origin.y - Space.s)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(scopeMenu || draft.menuOpen)
        .animation(menuSpring, value: scopeMenu)
        .animation(menuSpring, value: draft.menuOpen)
    }

    private func closeMenus() {
        withAnimation(menuSpring) {
            scopeMenu = false
            draft.menuOpen = false
        }
    }

    /// The design's scope rows, then the view and select mode, which it leaves out, in sections of their own.
    private func scopeSections(against: String?) -> [MenuSection] {
        var sections: [MenuSection] = []
        if let against {
            var items = [
                MenuItem("Uncommitted", checked: !comparing) { comparing = false; closeMenus() },
                MenuItem("vs \(against)", checked: comparing) { comparing = true; closeMenus() },
                MenuItem("Compare Against…") { choosing = true; closeMenus() },
            ]
            if picked != nil { items.append(MenuItem("Compare Against the Base") { picked = nil; closeMenus() }) }
            sections.append(MenuSection(leadingChecks: true, items: items))
        }
        guard !comparing else { return sections }
        sections.append(MenuSection(leadingChecks: true, items: [
            MenuItem("List", checked: !asTree) { asTree = false; closeMenus() },
            MenuItem("Tree", checked: asTree) { asTree = true; closeMenus() },
        ]))
        sections.append(MenuSection(items: [MenuItem("Select Files") { closeMenus(); toggleSelecting() }]))
        return sections
    }

    private func commitSections(store: GitStore, changes: TreeChanges) -> [MenuSection] {
        [
            MenuSection(items: [
                MenuItem("Amend Last Commit", checked: draft.amend) { draft.amend.toggle(); closeMenus() },
                MenuItem("Commit & Push") {
                    closeMenus()
                    draft.commit(.push, store: store, changes: changes, askMessage: {}, dismissKeyboard: {})
                },
            ])
        ]
    }

    private func uncommitted(_ changes: TreeChanges, writable: Bool) -> some View {
        let store = host.git
        let lines = lines.lines(changes, tree: asTree, folded: folded, filter: filter)
        let actions = ChangeActions(
            fold: { ChangeTree.toggleFold(&folded, $0) }, stage: { stage($0, staged: $1) }, stageAll: { stageAll($0) }, discard: { discarding = $0 })
        let busy = changes.busy != nil || changes.bulk != nil || !writable
        let filtering = !filter.trimmingCharacters(in: .whitespaces).isEmpty
        return ScrollView {
            LazyVStack(spacing: 0) {
                VStack(spacing: Space.l) {
                    if let head = changes.head {
                        BranchCard(store: store, changes: changes, head: head, mac: mac).disabled(!writable)
                    } else if changes.loading {
                        HStack { ProgressView(); Text("Reading changes…").foregroundStyle(Palette.text3.color) }
                    }
                    if let error = changes.error {
                        ErrorRow(message: error) { changes.error = nil }
                    }
                    if changes.head != nil, changes.files.isEmpty {
                        Label("No changes", systemImage: "checkmark.circle").foregroundStyle(Palette.text3.color)
                    }
                }
                .padding(.horizontal, Space.l)
                ForEach(lines) { line in
                    let header = line.header
                    ChangeLineView(
                        line: line, mac: mac, tree: tree, chat: chat, nameOnly: asTree, folded: header.map { folded.contains($0.section.rawValue) } ?? false,
                        stageAll: filtering ? nil : header.map { GitText.stageAll($0.section, bulk: changes.bulk) },
                        count: header.map { filtering ? $0.paths.count : changes.count($0.section) } ?? 0,
                        writable: writable, busy: busy, selecting: selection.selecting, selection: selection, swiped: swiped, actions: actions
                    )
                    .equatable()
                }
                if changes.nextCursor != nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, Space.l)
                        .onAppear { Task { await store.loadMore(tree) } }
                }
            }
            .padding(.bottom, 160)
        }
        .refreshable { await store.refresh(tree) }
        .closesSwipe(swiped)
    }

    private func toggleSelecting() {
        swiped.close()
        selection.selecting.toggle()
        if !selection.selecting { selection.ids = [] }
    }

    private var discardTitle: String {
        let n = discarding?.count ?? 0
        return n == 1 ? "Discard changes to \(GitText.split(discarding![0]).name)?" : "Discard changes to \(n) files?"
    }

    private func stage(_ paths: [String], staged: Bool) {
        guard !paths.isEmpty else { return }
        Haptics.tap()
        selection.ids = []
        Task { await host.git.stage(tree, paths: paths, staged: staged) }
    }

    private func stageAll(_ section: ChangeSection) {
        Haptics.tap()
        Task { await host.git.stageAll(tree, section: section) }
    }
}

extension ChangeLine {
    fileprivate var header: (section: ChangeSection, paths: [String])? {
        if case .header(let s, let paths) = row { (s, paths) } else { nil }
    }
}
