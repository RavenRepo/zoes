import DesignSystem
import Stores
import SwiftUI
import Wire

/// Picks where a new shell opens: a project's worktree, or one of its Locals.
@MainActor
struct NewTerminalSheet: View {
    let store: TerminalStore
    /// The cols × rows the new terminal opens at; nil leaves it to the Mac.
    let grid: (cols: Int, rows: Int)?
    let created: (String) -> Void
    @State private var projects: [Project]
    @State private var project: String?
    @State private var place: String?
    @State private var opening = false
    @State private var problem: String?
    @State private var loaded: Bool
    @Environment(\.dismiss) private var dismiss

    init(store: TerminalStore, grid: (cols: Int, rows: Int)? = nil, projects: [Project] = [], created: @escaping (String) -> Void) {
        self.store = store
        self.grid = grid
        self.created = created
        _projects = State(initialValue: projects)
        _loaded = State(initialValue: !projects.isEmpty)
        _project = State(initialValue: projects.first?.path)
        _place = State(initialValue: projects.first.flatMap { TerminalPlace.places(in: $0, locals: store.locals).first?.id })
    }

    private var chosenProject: Project? { projects.first { $0.path == project } }
    private var places: [TerminalPlace] { chosenProject.map { TerminalPlace.places(in: $0, locals: store.locals) } ?? [] }
    private var chosenPlace: TerminalPlace? { places.first { $0.id == place } ?? places.first }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader("New terminal", actionTitle: "Open", actionEnabled: chosenPlace != nil && !opening, cancel: { dismiss() }, action: open)
            if let chosenProject {
                VStack(spacing: Space.l) {
                    card(chosenProject)
                    if let problem { Text(problem).font(Typography.footnote).foregroundStyle(Palette.red.color) }
                }
                .padding(.horizontal, Space.l)
                .padding(.top, Space.s)
            } else if !loaded, problem == nil {
                ProgressView().frame(maxWidth: .infinity).padding(Space.xxl)
            } else {
                EmptyState(problem ?? "No projects", detail: problem == nil ? "Add a project on your Mac to open a shell in it." : nil).padding(Space.xl)
            }
            Spacer(minLength: 0)
            Button(action: open) {
                HStack(spacing: Space.s) {
                    if opening { ProgressView().controlSize(.small) } else { Icon.terminal.image(size: 16) }
                    Text("Open terminal")
                }
            }
            .buttonStyle(.action(.primary, fullWidth: true))
            .disabled(chosenPlace == nil || opening)
            .padding(EdgeInsets(top: Space.xl, leading: Space.l, bottom: 44, trailing: Space.l))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(340), .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Radius.sheet)
        .presentationBackground(Palette.sheet.color)
        .task { await load() }
    }

    private func card(_ chosen: Project) -> some View {
        VStack(spacing: 0) {
            Menu {
                ForEach(projects) { p in
                    Button { choose(p) } label: { if p.path == project { Label(p.name, systemImage: "checkmark") } else { Text(p.name) } }
                }
            } label: {
                row(chosen.name, leading: { ProjectIcon(.initial(chosen.name), size: 28) }, value: nil)
            }
            RowSeparator(inset: RowHeight.separatorInset)
            Menu {
                ForEach(places) { p in
                    Button { place = p.id } label: { if p.id == chosenPlace?.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) } }
                }
            } label: {
                row(chosenPlace?.name ?? "", leading: { RowIcon(.worktree) }, value: chosenPlace?.kindLabel, mono: chosenPlace?.kind != .local)
            }
            .disabled(places.isEmpty)
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .cardBackground()
    }

    private func row<Leading: View>(_ title: String, @ViewBuilder leading: () -> Leading, value: String?, mono: Bool = false) -> some View {
        HStack(spacing: Space.m) {
            leading()
            Text(title)
                .font(mono ? .system(size: 13.5, weight: .medium, design: .monospaced) : Typography.rowTitle)
                .foregroundStyle(Palette.text.color)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            RowValue(value, chevron: true).font(Typography.meta)
        }
        .padding(.horizontal, Space.m)
        .frame(minHeight: RowHeight.single)
        .contentShape(Rectangle())
    }

    private func choose(_ p: Project) {
        project = p.path
        place = TerminalPlace.places(in: p, locals: store.locals).first?.id
    }

    private func load() async {
        guard projects.isEmpty else { return }
        do {
            let loaded = try await store.projects()
            projects = loaded
            self.loaded = true
            if let first = loaded.first { choose(first) }
        } catch {
            problem = "Couldn't load your projects"
        }
    }

    private func open() {
        guard let chosen = chosenPlace, !opening else { return }
        Task {
            opening = true
            defer { opening = false }
            do {
                let id = try await store.create(cwd: chosen.cwd, localId: chosen.localId, cols: grid?.cols, rows: grid?.rows)
                Haptics.success()
                dismiss()
                created(id)
            } catch {
                Haptics.warning()
                problem = "Couldn't open a terminal there"
            }
        }
    }
}
