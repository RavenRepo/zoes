import ChatModel
import DesignSystem
import Wire

struct ToolSummary: Hashable, Sendable {
    enum Outcome: Hashable, Sendable {
        case none
        case count(String)
        case diff(added: Int, removed: Int)
    }

    var icon: Icon
    var verb: String
    var arg: String
    var outcome: Outcome

    static func of(_ call: Call) -> ToolSummary {
        let ok = call.status == .ok
        let output = call.output ?? ""
        switch call.kind {
        case .read(let path):
            return ToolSummary(icon: .read, verb: "Read", arg: path, outcome: ok && !output.isEmpty ? .count(count(lines(output), "line")) : .none)
        case .edit(let path, let diff):
            return ToolSummary(icon: .edit, verb: "Edit", arg: path, outcome: diff.map { .diff(added: $0.additions, removed: $0.deletions) } ?? .none)
        case .write(let path, let diff):
            return ToolSummary(icon: .write, verb: "Write", arg: path, outcome: diff.map { .diff(added: $0.additions, removed: $0.deletions) } ?? .none)
        case .search:
            return ToolSummary(icon: .search, verb: "Search", arg: toolLine(call).arg.string, outcome: ok ? .count(count(lines(output), "result")) : .none)
        case .fetch(let url):
            return ToolSummary(icon: .webFetch, verb: "Fetch", arg: url, outcome: .none)
        case .page(let title, _, _):
            return ToolSummary(icon: .webFetch, verb: "Show", arg: title, outcome: .none)
        case .shell:
            let (verb, arg) = toolLine(call)
            return ToolSummary(icon: .bash, verb: verb.isEmpty ? "Bash" : verb, arg: arg.string, outcome: .none)
        case .other(let input, _) where call.name == "Skill" && !input.isEmpty:
            return ToolSummary(icon: .slash, verb: "Skill", arg: toolLine(call).arg.string, outcome: .none)
        case .other, .agent, .question:
            let (verb, arg) = toolLine(call)
            return verb.isEmpty
                ? ToolSummary(icon: .gear, verb: arg.string, arg: "", outcome: .none)
                : ToolSummary(icon: .gear, verb: verb, arg: arg.string, outcome: .none)
        }
    }

    private static func lines(_ output: String) -> Int {
        let bytes = output.utf8
        guard let end = bytes.lastIndex(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D }) else { return 0 }
        return bytes[...end].count { $0 == 0x0A } + 1
    }

    private static func count(_ n: Int, _ noun: String) -> String {
        n == 0 ? "No \(noun)s" : "\(n) \(noun)\(n == 1 ? "" : "s")"
    }
}
