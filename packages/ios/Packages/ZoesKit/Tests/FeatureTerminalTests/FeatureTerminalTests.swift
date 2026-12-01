import CoreGraphics
import Fixtures
import Foundation
import Testing
import Wire
@testable import FeatureTerminal

private func text(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self) }

@Suite("Keys")
struct KeyTests {
    @Test("characters are encoded by their text, Ctrl to its control byte and Alt behind an escape")
    func characters() {
        #expect(KeyEncoder.bytes(.text("c"), mods: .ctrl) == [3])
        #expect(KeyEncoder.bytes(.text("C"), mods: .ctrl) == [3])
        #expect(KeyEncoder.bytes(.text("b"), mods: .alt) == Array("\u{1b}b".utf8))
        #expect(KeyEncoder.bytes(.text("["), mods: .ctrl) == [0x1b])
        #expect(KeyEncoder.bytes(.text(" "), mods: .ctrl) == [0])
        #expect(KeyEncoder.bytes(.text("/"), mods: .ctrl) == [0x1f])
        #expect(KeyEncoder.bytes(.text("é"), mods: .ctrl) == Array("é".utf8))
        #expect(KeyEncoder.bytes(.text("~")) == Array("~".utf8))
    }

    @Test("arrows follow the program's cursor mode, and a modifier always takes the CSI form")
    func arrows() {
        #expect(text(KeyEncoder.bytes(.up)) == "\u{1b}[A")
        #expect(text(KeyEncoder.bytes(.up, applicationCursor: true)) == "\u{1b}OA")
        #expect(text(KeyEncoder.bytes(.left, mods: .ctrl, applicationCursor: true)) == "\u{1b}[1;5D")
        #expect(text(KeyEncoder.bytes(.right, mods: [.ctrl, .alt])) == "\u{1b}[1;7C")
        #expect(text(KeyEncoder.bytes(.pageUp)) == "\u{1b}[5~")
        #expect(text(KeyEncoder.bytes(.pageDown, mods: .alt)) == "\u{1b}[6;3~")
    }

    @Test("escape and tab are their bytes, behind an escape with Alt")
    func escapeAndTab() {
        #expect(KeyEncoder.bytes(.escape) == [0x1b])
        #expect(KeyEncoder.bytes(.tab) == [0x09])
        #expect(KeyEncoder.bytes(.tab, mods: .alt) == [0x1b, 0x09])
    }

    @Test("a sticky Ctrl applies to the next key, from the bar or the keyboard, then lets go")
    func sticky() {
        var mods = StickyMods()
        mods.toggle(.ctrl)
        #expect(mods.typed(Array("c".utf8)) == [3])
        #expect(mods.typed(Array("c".utf8)) == Array("c".utf8))
        mods.toggle(.alt)
        mods.toggle(.alt)
        #expect(mods.held.isEmpty)
        mods.toggle(.alt)
        #expect(text(mods.press(.left, applicationCursor: false)) == "\u{1b}[1;3D")
        #expect(mods.held.isEmpty)
    }
}

@Suite("Paste")
struct PasteTests {
    @Test("a bracketed paste is wrapped")
    func bracketed() {
        #expect(Paste.bytes("ls\n", bracketed: true) == Array("\u{1b}[200~ls\n\u{1b}[201~".utf8))
    }

    @Test("unbracketed newlines become returns")
    func returns() {
        #expect(Paste.bytes("a\nb", bracketed: false) == Array("a\rb".utf8))
    }

    @Test("control bytes are stripped from pastes")
    func stripped() {
        #expect(Paste.bytes("a\u{1b}[201~b", bracketed: true) == Array("\u{1b}[200~a [201~b\u{1b}[201~".utf8))
        #expect(Paste.bytes("x\u{03}y", bracketed: false) == Array("x y".utf8))
    }

    @Test("a multi-line paste is not safe")
    func safe() {
        #expect(Paste.isSafe("ls -la"))
        #expect(!Paste.isSafe("ls\nrm -rf ~"))
        #expect(!Paste.isSafe("a\u{1b}[201~b"))
    }

    @Test("a paste that could run commands asks unless turned off or bracketed")
    func asks() {
        let lines = "rm -rf build\nmake\n"
        #expect(Paste.asks(confirm: true, bracketed: false, lines))
        #expect(!Paste.asks(confirm: false, bracketed: false, lines))
        #expect(!Paste.asks(confirm: true, bracketed: true, lines))
        #expect(!Paste.asks(confirm: true, bracketed: false, "hello"))
    }
}

@Suite("Terminal list")
struct TerminalListTests {
    @Test("terminals group by their project, a Local with its project, and the ones agents started come last")
    func groups() {
        let groups = TerminalGroup.of(Sample.terminals, locals: Sample.locals, projects: Sample.projects)
        #expect(groups.map(\.title) == ["zoes", "website", "Started by agents"])
        #expect(groups[0].terminals.map(\.id) == ["t-shell", "t-review"])
        #expect(groups[2].terminals.map(\.id) == ["t-a-working"])
    }

    @Test("a terminal outside every project, or in a Local the phone doesn't know yet, is grouped by its folder")
    func unknownPlace() {
        let groups = TerminalGroup.of(
            [Terminal(id: "t1", cwd: "/srv/app", cols: 80, rows: 24, localId: "new"), Terminal(id: "t2", cwd: "/srv/web", cols: 80, rows: 24)], locals: [])
        #expect(groups.map(\.title) == ["app", "web"])
    }

    @Test("a linked worktree inside the project shows relative to it, any other folder from home")
    func place() {
        let group = TerminalGroup.of(DesignSample.terminals, locals: [], projects: DesignSample.projects)[0]
        #expect(group.title == "Ferry")
        #expect(group.place("/Users/mingo/code/ferry/.worktrees/wallet-retry") == ".worktrees/wallet-retry")
        #expect(group.place("/Users/mingo/code/ferry/.worktrees/wallet-retry/src") == ".worktrees/wallet-retry/src")
        #expect(group.place("/Users/mingo/code/ferry") == "~/code/ferry")
        #expect(group.place("/Users/mingo/code/ferry/api") == "~/code/ferry/api")
    }

    @Test("the line under a terminal's title names its project folder and its linked worktree")
    func crumbs() {
        #expect(TerminalGroup.crumbs("/Users/mingo/code/ferry/.worktrees/wallet-retry", in: DesignSample.projects) == "ferry · wallet-retry")
        #expect(TerminalGroup.crumbs("/Users/mingo/code/ferry/api", in: DesignSample.projects) == "ferry")
        #expect(TerminalGroup.crumbs("/srv/app", in: DesignSample.projects) == "app")
    }

    @Test("a program in the foreground is working, a bare shell idle, an exited terminal exited, and an agent follows its session")
    func states() {
        func terminal(_ title: String?, agent: String? = nil, exited: Bool? = nil) -> Terminal {
            Terminal(id: "t", cwd: "/", cols: 80, rows: 24, title: title, agentId: agent, exited: exited)
        }
        #expect(TerminalState.of(terminal("pnpm dev"), agentWorking: false) == .working)
        #expect(TerminalState.of(terminal("zsh"), agentWorking: false) == .idle)
        #expect(TerminalState.of(terminal("-zsh"), agentWorking: false) == .idle)
        #expect(TerminalState.of(terminal(nil), agentWorking: false) == .idle)
        #expect(TerminalState.of(terminal("pnpm dev", exited: true), agentWorking: false) == .exited)
        #expect(TerminalState.of(terminal("claude", agent: "a1"), agentWorking: true) == .working)
        #expect(TerminalState.of(terminal("claude", agent: "a1"), agentWorking: false) == .idle)
    }

    @Test("a project offers its folder, its worktrees by branch and its Locals to open a shell in")
    func places() throws {
        let project = try #require(Sample.projects.first)
        let places = TerminalPlace.places(in: project, locals: Sample.locals)
        #expect(places.map(\.name) == ["main", "calm-otter", "fix/login", "Review"])
        #expect(places.map(\.kindLabel) == ["folder", "worktree", "worktree", "Local"])
        #expect(places.last?.localId == "review")
        #expect(places.last?.cwd == nil)
        #expect(places.first?.cwd == project.path)
    }
}

@Suite("Fit")
struct FitTests {
    @Test("a phone fits the cols and rows its cells fill, within what a program can use")
    func grid() {
        let cell = CGSize(width: 7, height: 14)
        #expect(Fit.grid(CGSize(width: 393, height: 600), cell: cell) == (56, 42))
        #expect(Fit.grid(CGSize(width: 50, height: 20), cell: cell) == (20, 5))
        #expect(Fit.grid(CGSize(width: 393, height: 600), cell: .zero) == (80, 24))
    }

    @Test("a terminal created on a phone fills its width, so it needs no sideways scrolling, and stops above the key bar")
    @MainActor
    func newTerminal() {
        let grid = Fit.newTerminal(in: CGSize(width: 393, height: 700), fontSize: 11)
        let screen = TerminalSession(id: "t1", cols: grid.cols, rows: grid.rows, fontSize: 11).surface
        let cell = Fit.cell(fontSize: 11)
        #expect(screen.width + 2 * Fit.inset <= 393)
        #expect(screen.width + cell.width + 2 * Fit.inset > 393)
        #expect(screen.height + 2 * Fit.inset <= 700 - KeyBar.height)
        #expect(screen.height + cell.height + 2 * Fit.inset > 700 - KeyBar.height)
    }

    @Test("a monospaced cell is as wide at every letter and grows with the font")
    func cell() {
        let small = Fit.cell(fontSize: 11)
        let large = Fit.cell(fontSize: 22)
        #expect(small.width > 5 && small.width < 9)
        #expect(abs(large.width - small.width * 2) < 0.5)
        #expect(large.height > small.height)
    }

    @Test("pinching zooms the font in half points, within its range")
    func zoom() {
        #expect(Fit.zoom(11, by: 1.5) == 16.5)
        #expect(Fit.zoom(11, by: 0.1) == Fit.fontSizes.lowerBound)
        #expect(Fit.zoom(20, by: 3) == Fit.fontSizes.upperBound)
    }
}

@Suite("Terminal session")
@MainActor
struct TerminalSessionTests {
    @Test("a snapshot replaces the screen at the terminal's size, and output draws on it")
    func snapshot() {
        let s = TerminalSession(id: "t1")
        s.feed(Data("old screen".utf8))
        s.replace(cols: 60, rows: 10, with: Data("$ ".utf8))
        #expect(s.cols == 60 && s.terminal.cols == 60 && s.terminal.rows == 10)
        s.feed(Data("echo hi\r\nhi\r\n$ ".utf8))
        #expect(Array(s.lines().prefix(3)) == ["$ echo hi", "hi", "$ "])
        #expect(!s.lines().joined().contains("old"))
    }

    @Test("the session reports the program's cursor and paste modes, for the keys it sends")
    func modes() {
        let s = TerminalSession(id: "t1")
        #expect(!s.applicationCursor && !s.bracketedPaste)
        s.feed(Data("\u{1b}[?1h\u{1b}[?2004h".utf8))
        #expect(s.applicationCursor && s.bracketedPaste)
    }

    @Test("a sample shell screen draws its prompt and output")
    func sample() {
        let s = TerminalSession(id: "t1", cols: 100, rows: 12)
        s.replace(cols: 100, rows: 12, with: Sample.shellScreen)
        #expect(s.lines()[0].hasPrefix("mingo@mbp ~/dev/zoes (main) $ git status --short"))
    }
}
