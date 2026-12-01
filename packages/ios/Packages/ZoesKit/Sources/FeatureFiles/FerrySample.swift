import Fixtures
import Foundation
import Wire

enum FerrySample {
    static let tree = "/Users/mingo/code/ferry/.worktrees/wallet-retry"
    static let place = (project: "Ferry", branch: "fix/wallet-retry")
    private static let changed = Int(Date().timeIntervalSince1970 * 1000) - 3 * 86_400_000

    static var listings: [String: [FsEntry]] {
        func dir(_ name: String) -> FsEntry { FsEntry(name: name, dir: true, size: 192, mtime: changed) }
        func file(_ name: String, _ size: Int = 1_200) -> FsEntry { FsEntry(name: name, dir: false, size: size, mtime: changed) }
        func files(_ count: Int) -> [FsEntry] { (1...count).map { file("file\($0).ts") } }
        return [
            "": [dir(".github"), dir("docs"), dir("src"), file("icon.png", 86_016), file("logo.svg", 1_434), file("package.json"), file("README.md")],
            "docs": files(6),
            "src": [dir("ui"), dir("util"), dir("wallet"), file("App.tsx")],
            "src/ui": files(24),
            "src/util": files(5),
            "src/wallet": [file("client.ts"), file("connect.ts"), file("retry.test.ts"), file("session.ts"), file("sync.ts")],
        ]
    }

    static let searchResults = [
        "src/wallet/connect.ts", "src/wallet/connection-state.ts", "src/ui/wallet/WalletConnectButton.tsx", "src/wallet/__tests__/connect.test.ts",
    ]

    static let connect = """
        import { connect } from './client'
        import { sleep } from '../util'

        const MAX_TRIES = 3
        const BASE_MS = 1000

        export async function connectWithRetry(o: ConnectOptions) {
          let lastError: unknown
          for (let i = 0; i < MAX_TRIES; i++) {
            try {
              return await connect(o)
            } catch (e) {
              lastError = e
              await sleep(BASE_MS * 2 ** i)
            }
          }
          throw new WalletTimeout({ cause: lastError })
        }

        // Callers should use connectWithRetry, never retry by hand.
        export { connect as connectOnce }

        """

    static let readme = """
        # Ferry

        Book and track ferries across the bay.

        ## Getting started

        - Install deps with `pnpm i`
        - Copy `.env.example` to `.env`
        - Run `pnpm dev`

        ```
        pnpm i
        pnpm dev --host
        ```

        ## Wallet

        Always connect through `connectWithRetry`. It retries three times and throws `WalletTimeout`.

        > Never call `connect()` in a loop.

        """

    static let logo = """
        <svg viewBox="0 0 200 200">
          <circle cx="100" cy="112" r="72" fill="#8ee6cc" fill-opacity="0.35"/>
          <g fill="#1a1a1e" stroke="#1a1a1e" stroke-width="5">
            <path d="M112 72l16-28"/><circle cx="128" cy="44" r="6"/>
            <path stroke="none" d="M50 120a50 50 0 0 1 100 0v40l-17-12-16 12-17-12-17 12-16-12-17 12z"/>
          </g>
          <g fill="#fff"><rect x="80" y="100" width="12" height="26" rx="6"/><rect x="104" y="100" width="12" height="26" rx="6"/></g>
        </svg>
        """

    static func read(_ path: String) -> FsRead {
        switch path {
        case "src/wallet/connect.ts":
            FsRead(tree: tree, path: path, kind: .text, size: connect.utf8.count, mtime: changed, text: connect, language: "typescript")
        case "README.md":
            FsRead(tree: tree, path: path, kind: .text, size: readme.utf8.count, mtime: changed, text: readme, language: "markdown")
        case "logo.svg":
            FsRead(tree: tree, path: path, kind: .text, size: 1_434, mtime: changed, text: logo, language: "text", mime: "image/svg+xml")
        default:
            FsRead(tree: tree, path: path, kind: .image, size: 86_016, mtime: changed, mime: "image/png", data: Sample.png)
        }
    }
}
