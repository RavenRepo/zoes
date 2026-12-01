# Host monitor: build plan

Builds the Claude Design prototype "Settings · Hosts" (claude.ai/artifact/Q614388ii3CoUkH8bvb7UQ): Settings › Hosts shows each host's live CPU, memory, disk, network and processes. Charts cover the last 60 seconds and update once a second.

## Shape

Each host's pocketd reports its own machine through one new ops verb, `stats`. The desktop already reaches every host's ops socket (`hosts::remote::Client`, and `Endpoint::own()` for this Mac), so no new transport is needed.

The reply is stateless: cumulative counters plus the time they were read. The desktop keeps the last 61 replies per host and derives every rate from them, so pocketd keeps no per-client state and samples nothing while no one is looking.

### Wire: `stats` (ops socket, cap `stats.v1`)

Request `{"op":"stats","id":"7","procs":true}`. `procs` asks for the process list too; the desktop only asks for it for the selected host.

Reply `{"ev":"stats","id":"7","stats":{…}}`, or `{"ev":"error",…}`:

```json
{
  "t": 1764500000123,
  "boot": 1763000000,
  "machine": "Apple M3 Max",
  "system": "macOS 15.6",
  "cores": 12,
  "cpu": { "busy": 81234, "total": 912345 },
  "load": [2.1, 1.8, 1.5],
  "mem": {
    "total": 38654705664,
    "parts": [
      { "name": "App", "bytes": 1 },
      { "name": "Wired", "bytes": 1 },
      { "name": "Compressed", "bytes": 1 },
      { "name": "Cached", "bytes": 1, "cache": true }
    ],
    "swapUsed": 0, "swapTotal": 0,
    "pressure": "normal"
  },
  "disk": { "read": 1, "written": 1, "volumes": [{ "name": "root", "mount": "/", "used": 1, "total": 1 }] },
  "net": { "iface": "en0", "rx": 1, "tx": 1, "tailnet": "100.71.30.9" },
  "procs": [{ "pid": 1, "ppid": 0, "user": "root", "name": "launchd", "cmd": "/sbin/launchd", "cpuMs": 1, "rss": 1, "start": 1764000000000 }]
}
```

- `t`: unix ms when read. `boot`: unix seconds the machine booted. `procs[].start`: unix ms the process started, so a reused pid is told from the same process. `procs[].restricted` (omitted when false): the OS hides the process's CPU and memory (macOS: other users' processes, unless pocketd is root), so `cpuMs` and `rss` are 0 and the UI shows "—". `cmd` is cut at 200 bytes on a UTF-8 boundary. `cpu.busy`/`cpu.total`: cumulative ticks over all cores. `cpuMs`: a process's cumulative user+system CPU time.
- `mem.parts`: the OS's own split. A part with `cache: true` is reclaimable and not counted as used. macOS: App, Wired, Compressed, Cached. Linux: App, Kernel, Compressed (only when zswap holds pages), Cached.
- `pressure`: `normal` | `elevated` | `high`, from the OS (macOS `kern.memorystatus_vm_pressure_level`, Linux PSI `some avg10`: <10, <30, else high). Omitted when the OS doesn't say (no PSI, sysctl failed).
- `disk.read`/`written`: cumulative bytes over physical disks. `volumes`: real, local filesystems only.
- `net.rx`/`tx`: cumulative bytes of the primary interface `iface` only, as a VPN or bridge would count the same traffic twice. Linux: the default route's interface, else the busiest. macOS: the busiest that isn't loopback, utun, tailscale, bridge, awdl, llw. `tailnet` is optional.
- Gated as `Own` in `peer/check.go`, like `exec`: argv can carry secrets. Never cached by `cache_key`.
- Windows: the cap isn't advertised and the op answers an error.

### Desktop data

- `hosts::stats` (model crate, no GPUI): `Stats` (the reply), `Series` (a ring of the last 61 `Stats` for one host) and `Sample` (rates derived from two neighbours: cpu %, memory used, disk read/write B/s, net down/up B/s). Process rows derive per-core CPU% from two `procs` lists keyed by pid. Process sorting, filtering and tree flattening are free functions over plain rows.
- `pocket::settings::monitor`: `Monitor` state (series per host id, selected host, paused, process sort, filter, tree, the poll task). Polls each online host that has `stats.v1` once a second, only while Settings › Hosts shows; the selected host's ask includes `procs`. A reply applies only if its host is still listed.

## Done when

1. pocketd answers `stats` on macOS and Linux with the fields above. Its Linux parsers are pure functions over bytes, tested from testdata on any OS. `GOOS=linux` and `GOOS=windows` builds pass.
2. `stats.v1` is in `HostCaps` on macOS and Linux only.
3. The host list shows, per host: status dot, name, machine line, summary (`CPU 31% · RAM 18.4/36 GB · 3 agents`) and CPU/RAM/NET sparklines. Offline hosts say so; a pocketd without `stats.v1` says "pocketd X · update needed for metrics". Row actions, menus and inline panels keep working.
4. Selecting a host shows its header (name, system, address, pocketd version, uptime, Live/Paused) and four cards: CPU (%, status line, 60s chart), Memory (used/total, stacked parts, chart, swap, pressure), Disk (read/write rates, volumes with used/free bars, chart), Network (down/up rates, totals since boot, chart, Tailscale address).
5. Amber over 80%, red over 95%, on the number, a dot and a status line.
6. The process list: PID, Process (name + command), User, CPU%, MEM%, RSS; sort by any column (again flips); a filter over name, command, user and PID; a Tree toggle; virtualized rows.
7. Pause freezes the view while data keeps arriving; Live jumps back to now.
8. The capture fixture answers `stats` for devbox with a deterministic series, and one host lacks the cap.
