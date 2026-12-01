import Fixtures
import Foundation
import Wire

enum DesignSample {
    static let projects = [
        Project(path: "/Users/mingo/code/ferry", name: "Ferry", worktrees: [
            Worktree(name: "ferry", path: "/Users/mingo/code/ferry", branch: "main", isMain: true),
            Worktree(name: "wallet-retry", path: "/Users/mingo/code/ferry/.worktrees/wallet-retry", branch: "fix/wallet-retry", isMain: false),
        ]),
        Project(path: "/Users/mingo/code/atlas", name: "Atlas", worktrees: [
            Worktree(name: "atlas", path: "/Users/mingo/code/atlas", branch: "main", isMain: true),
        ]),
    ]

    static let terminals = [
        Terminal(id: "t-dev", cwd: "/Users/mingo/code/ferry/.worktrees/wallet-retry", cols: 120, rows: 40, title: "pnpm dev"),
        Terminal(id: "t-zsh", cwd: "/Users/mingo/code/ferry", cols: 120, rows: 40, title: "zsh"),
        Terminal(id: "t-xcode", cwd: "/Users/mingo/code/atlas", cols: 120, rows: 40, title: "xcodebuild test", exited: true),
        Terminal(id: "t-tail", cwd: "/Users/mingo/code/atlas/api", cols: 120, rows: 40, title: "tail -f server.log"),
        Terminal(id: "t-test", cwd: "/Users/mingo/code/ferry", cols: 120, rows: 40, title: "pnpm test --watch", agentId: "a-retry"),
        Terminal(id: "t-build", cwd: "/Users/mingo/code/atlas", cols: 120, rows: 40, title: "swift build", agentId: "a-flight", exited: true),
    ]

    static var agents: [AgentSummary] {
        var retry = Sample.agents[0]
        (retry.id, retry.terminalId, retry.title, retry.provider, retry.status) = ("a-retry", "t-test", "Wallet connect retry loop", "claude", .working)
        var flight = Sample.agents[1]
        (flight.id, flight.terminalId, flight.title, flight.provider, flight.status) = ("a-flight", "t-build", "Flight map arc rendering", "codex", .idle)
        return [retry, flight]
    }

    static let screen = Data([
        "\u{1b}[90m~/code/ferry/.worktrees/wallet-retry\u{1b}[0m \u{1b}[34mfix/wallet-retry\u{1b}[0m\r\n",
        "\u{1b}[32m❯\u{1b}[0m pnpm dev\r\n\r\n",
        "  \u{1b}[32mVITE v6.0.7\u{1b}[0m  ready in \u{1b}[1m412 ms\u{1b}[0m\r\n\r\n",
        "  \u{1b}[32m➜\u{1b}[0m  Local:   \u{1b}[34mhttp://localhost:5173/\u{1b}[0m\r\n",
        "  \u{1b}[32m➜\u{1b}[0m  Network: \u{1b}[90muse --host to expose\u{1b}[0m\r\n\r\n",
        "\u{1b}[90m10:52:14\u{1b}[0m \u{1b}[34m[hmr]\u{1b}[0m update /src/wallet/connect.ts\r\n",
        "\u{1b}[90m10:52:15\u{1b}[0m \u{1b}[33m[wallet]\u{1b}[0m connect attempt 1/3\r\n",
        "\u{1b}[90m10:52:16\u{1b}[0m \u{1b}[33m[wallet]\u{1b}[0m timeout, retrying in 1000ms\r\n",
        "\u{1b}[90m10:52:17\u{1b}[0m \u{1b}[33m[wallet]\u{1b}[0m connect attempt 2/3\r\n",
        "\u{1b}[90m10:52:17\u{1b}[0m \u{1b}[32m[wallet]\u{1b}[0m connected ✓\r\n",
        "\u{1b}[90m10:53:02\u{1b}[0m \u{1b}[34m[hmr]\u{1b}[0m update /src/ui/wallet/Sheet.tsx\r\n",
        "\u{1b}[90m10:53:40\u{1b}[0m \u{1b}[31m[wallet]\u{1b}[0m WalletTimeout after 3 tries\r\n",
        "\u{1b}[90m         cause: ECONNRESET\u{1b}[0m\r\n",
    ].joined().utf8)
}
