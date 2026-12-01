# Handoff to and from Windows

Issue #498. Follows `2026-11-30-host-to-host-handoff.md`, whose decision 13 left Windows for later.

## Why

Handoff moves a session between any two Mac or Linux machines. When either end runs Windows it isn't offered: a Windows destination shows "Not supported yet" (`takes_part`, `Problem::Windows`), a session in a `C:` folder has no menu item (`movable`), and a desktop running on Windows leaves itself out of the sheet (`!cfg!(windows)` in `pocket/src/handoff.rs`).

The steps drive each machine through `exec` and `fs.*`, and several of them run Unix tools that a Windows machine doesn't have:

| Step | Unix tool | Where |
|---|---|---|
| Pack: snapshot uncommitted changes | `env GIT_INDEX_FILE=…` | `handoff/src/pack.rs` |
| Pack: clear scratch a quit run left | `find … -mmin +60 -delete` | `handoff/src/pack.rs` |
| Read a file over 16 MB (bundle, transcript) | `dd` | `handoff/src/handoff.rs` |
| Real path of the worktree and the source folder | `pwd -P` | `handoff/src/place.rs`, `transcript.rs` |
| Find the transcript | `find -L` | `handoff/src/transcript.rs` |
| Codex home on the destination | `sh -c 'printf "${CODEX_HOME:-…}"'` | `handoff/src/transcript.rs` |
| Append without `fs.append` | `sh -c 'cat >>'` | `handoff/src/handoff.rs` |

Everything else already works on Windows: the desktop names a host's Windows paths `C:/Users/…`, which Go and Git for Windows accept; `claude_slug` gives `C--Users-…` as Claude on Windows does; `claude auth status` reports `projectsDirectory`; pocketd finds `claude.cmd` through `PATHEXT`. With `core.autocrlf=true` on the Windows end, laying the uncommitted changes back (`reset --hard carry`, then `reset tip`) shows the same `git status` as the source, with no line-ending noise.

## Decisions

### Scope

1. Every pair of machines hands off, whatever each runs: Mac, Linux or Windows, as source or destination, both directions.
2. This includes the machine the desktop runs on when it is Windows (`Local`): a session in one of its folders moves out, and the sheet offers it as a destination.
3. The flow, what moves, and the words stay as `2026-11-30-host-to-host-handoff.md` sets them. Only the Unix-only calls and the Windows refusals change.
4. No agent tools fallback. The Move button does the whole handoff.

### pocketd gains generic operations, not handoff ones

5. The handoff logic stays in `crates/handoff`. pocketd gains five operations any client may use, none of which knows a handoff is under way:
   - `exec` takes `env`, variables set on top of the login environment for that command.
   - `fs.read` takes `offset`, so a file over the read limit comes over in parts.
   - `env.get { names }` returns those variables' values in the login environment, the one `exec` and agents run with.
   - `fs.realpath { path }` returns the path with links resolved, in `/` form.
   - `fs.find { roots, name, maxDepth }` returns the first file under `roots` whose name matches the glob `name`, following links. A root that isn't there is skipped.
6. One cap names all five: `host.portable.v1`, added to `HostCaps`.
7. `env.get`, `fs.realpath` and `fs.find` take the member scope `exec` and `fs.read` take. None reaches further than `exec` already does.
8. This replaces decision 5 of the earlier plan ("pocketd, the protocol and member scopes don't change") and decision 10 (`env GIT_INDEX_FILE`).

### One way through, on every OS

9. Every step uses the new operations on every machine. The Unix paths go: `dd`, `find`, `env`, `pwd -P`, `sh -c printf` and the `sh -c 'cat >>'` fallback are removed from `crates/handoff`.
10. A host whose pocketd lacks `host.portable.v1`, or `fs.append.v1`, can't take part, whatever OS it runs. The sheet shows `Problem::Outdated` ("Anywhere on {host} needs an update") with the host's Update action, and checks again once it is updated. This applies to a Mac or Linux host too.
11. `Local` gives the same behaviour from `std` on macOS and Windows: `env` on the `Command`, `canonicalize` with Windows' `\\?\` prefix stripped, a directory walk that follows links, `std::env::var`. `login_path()` stays Mac-only.
12. Scratch a quit pack left is cleared by listing `handoff/` and removing `*.index` and `*.pack` older than an hour, instead of `find -delete`.
13. The Codex transcript is looked for under `CODEX_HOME` (from `env.get`, else `{home}/.codex`) as well as the accounts, on the source as on the destination.

### Paths

14. Host paths stay as the desktop names them, `C:/…` on Windows. Joining with `/` stays.
15. A transcript's paths are rewritten to the destination folder in the form its agent writes: `C:\…` on Windows, `/…` elsewhere. From a Windows source, both the `C:\…` and `C:/…` forms of the source folder are rewritten.
16. The fix commands the sheet suggests name the full path (`git clone … {home}/code/{repo}`) instead of `~`, so they run in PowerShell too.

### Refusals that go

17. `Problem::Windows`, `takes_part`, `movable`'s `/` test and the `!cfg!(windows)` checks on this machine go.

## Steps

1. **pocketd.** The five operations, `host.portable.v1`, scopes, Go tests on macOS, Linux and Windows. No desktop change.
2. **Desktop.** `Host` gains `env`, `realpath`, `find` and reading at an offset; `remote::Client` and `Local` implement them. Pack, place and transcript use them, and the Unix paths go. `Problem::Outdated` and the Windows refusals change. The tests in `crates/handoff` that are ignored on Windows run there.

## Proof

- Go tests for each new operation, Windows included.
- `cargo test -p handoff` on Windows and macOS, with a test that rewrites a transcript from a `/Users/…` folder to a `C:\…` one and back.
- `verify-anywhere`: a fake pocketd reporting `os: windows` is offered as a destination, and an outdated one reads `Outdated`.
- End to end on a Windows PC with WSL Ubuntu as the Unix machine, its pocketd connected as a host over SSH, and the PC's own pocketd connected as a Windows host. With Claude, and with Codex where it runs:
  - Ubuntu → Windows host, and back;
  - this Windows PC → Ubuntu, and back;
  - Ubuntu → a second Unix host, as before.
  Each run shows the branch, its commits and the uncommitted changes on the destination with the same `git status` as the source, and the conversation open there with its paths on the destination's folder.
- A run on a real Mac is welcome but not required.

## Done when

- The sheet offers a connected Windows host, and this machine when it runs Windows, and Move is enabled once their checks pass.
- A session on Windows has the Move item and hands off to Mac or Linux.
- A Claude session and a Codex session each move Mac or Linux → Windows and Windows → Mac or Linux with branch, commits, uncommitted changes (no line-ending noise) and conversation.
- A host without `host.portable.v1` reads `Outdated` and offers its update.
- A handoff between two Unix machines does what it does today.
- `crates/handoff` runs no `sh`, `find`, `dd`, `env` or `pwd`.
