# Handoff between any two machines

> Decisions 5, 10 and 13 are replaced by `2026-12-01-windows-handoff.md`, which brings Windows in.

## Why

Handoff moves a session from this Mac to a connected host. It can't move one from a host to another host, or from a host back to this Mac. The source is always this Mac:

- `can_hand_off` (`pocket/src/handoff.rs`) refuses any session whose `cwd` is on a host.
- `handoff::pack` runs git with `std::process::Command` in the source's folder.
- `transcript::find` walks this Mac's home, and `mac_paths` resolves the folder with `std::fs::canonicalize`.
- The `Host` trait in `crates/handoff` describes only the destination.

A user with two hosts, or with work started on a host, has no way to move it.

## Decisions

### One flow for every pair of machines

1. This Mac is a machine like any host. A handoff goes from any machine to any other: host to host, this Mac to a host, and a host to this Mac. There is one flow, and moving from this Mac to a host is one case of it.
2. What moves is what moves today: the branch, its commits and every uncommitted change in one git bundle, and for Claude and Codex the transcript with its paths rewritten, started with `fork`. Other agents start from the summary.
3. The source session is treated as it is today: a turn in progress is stopped, and the session stays where it was.
4. Desktop only. iOS doesn't hand off.

### Where the bytes go

5. The desktop runs every step and carries the bytes, as it does today: it reads from the source and writes to the destination. The two pocketds never talk to each other, and neither knows a handoff is under way. pocketd, the protocol and member scopes don't change.
6. The handoff uses only what `hosts::remote::Client` offers (`exec`, `fs.*`, launch) and never anything specific to SSH. Anywhere Cloud (`2026-11-25-anywhere-cloud.md`, decision 13) carries pocketd's protocol unchanged over its channel, so a handoff works over the relay with no change here. Handing a bundle straight from host to host would need machine-to-machine scopes that the cloud plan doesn't give a machine (decision 9 and the spike's finding 2). It can come later as its own step, if a handoff must survive the desktop closing.

### The source is a `Host`

7. `crates/handoff` gets a `Host` for this Mac (`Local`), and every step takes the source as `&dyn Host` as it takes the destination. Packing, finding the transcript, resolving the folder's real path, reading the origin and checking which commits the branch holds all go through it. Stopping the turn uses the outbox, which already routes an interrupt to the host that runs the agent.
8. `Host` gains `read`, which returns a whole file. On a host it reads in parts below pocketd's limits.
9. Pack runs on the source, reads the whole bundle into the desktop's memory, and removes the scratch index, the bundle file and the carry ref on the source in the same step. After Pack the source may go offline without harm, and none of the handoff's files or refs is left on it. A bundle leaves out what origin has, so it is small.
10. pocketd's guard acts only on a command that starts with `git`. The scratch index is set with `env GIT_INDEX_FILE=…`, so those commands turn the repo's `core.fsmonitor` off themselves. `add` runs the repo's filters, as it does under the guard.
11. The transcript is read whole from the source and written to the destination in parts, as today.

### Choosing the destination

12. The sheet offers every connected host and this Mac, but never the machine the session is on. Hosts that aren't connected are listed greyed out, as today.
13. Only Mac and Linux machines take part. When either end runs Windows, the handoff isn't offered: a Windows source has no menu item, and a Windows destination shows "Not supported yet". Windows, on either end or both, is a later piece of work.
14. On this Mac, the worktree goes where the user's other worktrees go, `Store::worktrees_dir` (the folder in Settings, else the shared home's `worktrees`). On a host, it goes in the shared home's `worktrees`, as today.
15. The agent on the destination runs on its `builtin` account, wherever it is. Its transcript goes in that agent's default folder there.

### Failure

16. Each step checks the machines it uses: the source for Stop, Pack and the conversation, the destination for every step. A machine going offline stops the run at its step with "{machine} went offline". When that machine comes back, the run retries, as it does today for the destination.
17. Cancel and failure clean up the destination as today. The source holds nothing to clean (decision 9).

### Words

18. The sheet names the source machine instead of "this Mac": "Nothing changed on {source}". "You can close this Mac" shows only when the source is this Mac; from a host it says "{source} can be shut down". "Keep this Mac awake until it's done" stays, because the desktop carries the bytes.

## Steps

Two PRs.

1. **Refactor.** Add `Host::read` and `Local`, and move pack, transcript find, real path, origin and holds onto `&dyn Host`. The desktop passes `Local` as the source. Nothing a user sees changes. Tests run the steps with a folder standing in for both machines.
2. **Feature.** Allow a host session in `can_hand_off`, list this Mac and leave out the source in the sheet, refuse Windows ends, retry when the source comes back, put the worktree on this Mac in `Store::worktrees_dir`, and change the words. Prove it with `verify-anywhere`.

## Done when

- A session on host A hands off to host B: the worktree on B holds the branch, its commits and the uncommitted changes, and a Claude session opens on B with its conversation.
- A session on a host hands off to this Mac, and the worktree lands in `Store::worktrees_dir`.
- A handoff from this Mac to a host does what it does today.
- The sheet never offers the session's own machine, and shows a Windows machine as not supported.
- When the source goes offline mid-run, the run stops at its step and goes on once the source is back.
- `crates/handoff` makes no call to `std::process::Command` or `std::fs` for the source, apart from inside `Local`.
