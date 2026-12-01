import Domain
import Foundation
import Wire

public struct TerminalGroup: Identifiable, Hashable, Sendable {
    public static let agentsId = "agents"

    public let id: String
    public let title: String
    /// Nil for the agents' group.
    public let project: String?
    public let linked: [String]
    public let terminals: [Terminal]

    public nonisolated static func of(_ terminals: [Terminal], locals: [Local], projects: [Project] = []) -> [TerminalGroup] {
        var order: [String] = []
        var byGroup: [String: [Terminal]] = [:]
        var titles: [String: (title: String, project: Project?)] = [:]
        for t in terminals {
            let key: String
            if t.agentId != nil {
                key = agentsId
                titles[key] = ("Started by agents", nil)
            } else if let project = project(of: t, locals: locals, projects: projects) {
                key = "project:" + project.path
                titles[key] = (project.name, project)
            } else {
                key = t.localId.map { "local:\($0)" } ?? t.cwd
                let local = t.localId.flatMap { id in locals.first { $0.id == id } }
                let name = local?.name ?? (t.cwd as NSString).lastPathComponent
                titles[key] = (name.isEmpty ? t.cwd : name, nil)
            }
            if byGroup[key] == nil { order.append(key) }
            byGroup[key, default: []].append(t)
        }
        let ordered = order.filter { $0 != agentsId } + order.filter { $0 == agentsId }
        return ordered.map { key in
            TerminalGroup(
                id: key, title: titles[key]!.title, project: titles[key]!.project?.path,
                linked: titles[key]!.project.map { $0.worktrees.filter { !$0.isMain }.map(\.path) } ?? [], terminals: byGroup[key]!)
        }
    }

    private nonisolated static func project(of terminal: Terminal, locals: [Local], projects: [Project]) -> Project? {
        if let id = terminal.localId, let local = locals.first(where: { $0.id == id }) {
            return projects.first { $0.path == local.project }
        }
        return projects.first { project in
            ([project.path] + project.worktrees.map(\.path)).contains { terminal.cwd == $0 || terminal.cwd.hasPrefix($0 + "/") }
        }
    }

    public nonisolated func place(_ cwd: String) -> String {
        guard let project, cwd.hasPrefix(project + "/"),
            linked.contains(where: { $0.hasPrefix(project + "/") && (cwd == $0 || cwd.hasPrefix($0 + "/")) })
        else { return FileText.home(cwd) }
        return String(cwd.dropFirst(project.count + 1))
    }

    public nonisolated static func crumbs(_ cwd: String, in projects: [Project]) -> String {
        for project in projects {
            let tree = project.worktrees.filter { cwd == $0.path || cwd.hasPrefix($0.path + "/") }.max { $0.path.count < $1.path.count }
            guard tree != nil || cwd == project.path || cwd.hasPrefix(project.path + "/") else { continue }
            let name = FileText.baseName(project.path)
            guard let tree, !tree.isMain, tree.path != project.path else { return name }
            return name + " · " + FileText.baseName(tree.path)
        }
        return FileText.baseName(cwd)
    }
}
