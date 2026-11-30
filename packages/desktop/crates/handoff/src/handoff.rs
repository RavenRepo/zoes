//! Handing a session off from one machine to another: what the destination must have first, packing the worktree on
//! the source, placing it on the destination, carrying the conversation, and the summary a session starts from when
//! its conversation can't move.

pub mod checks;
pub mod pack;
pub mod place;
pub mod summary;
pub mod transcript;

use std::io;
use std::path::Path;
use std::process::Command;
use std::sync::OnceLock;
use std::time::Duration;

pub use git::Output;

/// What a handoff does on a machine, the source or the destination: run commands and read and write files there.
/// Every path is that machine's.
pub trait Host: Send + Sync {
    fn exec(&self, cwd: &str, argv: &[&str], timeout: Duration) -> io::Result<Output>;
    /// The whole file at `path`.
    fn read(&self, path: &str) -> io::Result<Vec<u8>>;
    fn write(&self, path: &str, data: &[u8]) -> io::Result<()>;
    fn append(&self, path: &str, data: &[u8]) -> io::Result<()>;
    /// Adds what zstd `frame` decodes to at the end of the file at `path`.
    fn append_frame(&self, path: &str, frame: &[u8]) -> io::Result<()>;
    fn mkdir(&self, path: &str) -> io::Result<()>;
    /// The size of the file at `path`, `None` when nothing is there.
    fn size(&self, path: &str) -> io::Result<Option<u64>>;
    fn remove(&self, path: &str) -> io::Result<()>;
    fn home(&self) -> io::Result<String>;
    /// The home every channel on the host shares, which holds its worktrees.
    fn shared(&self) -> io::Result<String>;
}

impl Host for hosts::remote::Client {
    fn exec(&self, cwd: &str, argv: &[&str], timeout: Duration) -> io::Result<Output> {
        git::Exec::exec(self, cwd, argv, None, timeout)
    }

    // fs.read answers with at most `MAX_READ` bytes, so a bigger file comes over in parts through `dd`.
    fn read(&self, path: &str) -> io::Result<Vec<u8>> {
        match git::Exec::read(self, path, git::MAX_READ) {
            Err(e) if e.kind() == io::ErrorKind::FileTooLarge => {}
            read => return read,
        }
        let size = git::Exec::stat(self, path)?.ok_or(io::ErrorKind::NotFound)?.size as usize;
        read_in_parts(&|argv| git::Exec::exec(self, "", argv, None, TIMEOUT), path, size, git::MAX_READ / BLOCK)
    }

    fn write(&self, path: &str, data: &[u8]) -> io::Result<()> {
        hosts::remote::Client::write(self, path, data, false)
    }

    // A pocketd without fs.append only replaces a file with fs.write, so the bytes go through a shell's stdin.
    fn append(&self, path: &str, data: &[u8]) -> io::Result<()> {
        let out = git::Exec::exec(self, "", &["sh", "-c", r#"cat >> "$1""#, "sh", path], Some(data), TIMEOUT)?;
        if out.success() { Ok(()) } else { Err(io::Error::other(String::from_utf8_lossy(&out.stderr).trim().to_string())) }
    }

    fn append_frame(&self, path: &str, frame: &[u8]) -> io::Result<()> {
        hosts::remote::Client::append_frame(self, path, frame)
    }

    fn mkdir(&self, path: &str) -> io::Result<()> {
        hosts::remote::Client::mkdir(self, path, true)
    }

    fn size(&self, path: &str) -> io::Result<Option<u64>> {
        Ok(git::Exec::stat(self, path)?.map(|s| s.size))
    }

    fn remove(&self, path: &str) -> io::Result<()> {
        hosts::remote::Client::remove(self, path, false)
    }

    fn home(&self) -> io::Result<String> {
        hosts::remote::Client::home(self)
    }

    fn shared(&self) -> io::Result<String> {
        self.shared_dir()
    }
}

const BLOCK: usize = 1 << 20;

/// The `size` bytes of the file at `path`, read `blocks` blocks at a time with `dd` run through `exec`.
fn read_in_parts(exec: &dyn Fn(&[&str]) -> io::Result<Output>, path: &str, size: usize, blocks: usize) -> io::Result<Vec<u8>> {
    let (input, bs, count) = (format!("if={path}"), format!("bs={BLOCK}"), format!("count={blocks}"));
    let mut data = Vec::with_capacity(size);
    while data.len() < size {
        let skip = format!("skip={}", data.len() / BLOCK);
        let out = exec(&["dd", &input, &bs, &skip, &count])?;
        if !out.success() {
            return Err(io::Error::other(String::from_utf8_lossy(&out.stderr).trim().to_string()));
        }
        data.extend_from_slice(&out.stdout);
        // Only the file's end comes back short; a part that does so before `size` met a file that shrank.
        if out.stdout.len() < blocks * BLOCK && data.len() < size {
            return Err(io::Error::other(format!("{path} stopped at {} of {size} bytes", data.len())));
        }
    }
    Ok(data)
}

/// The `PATH` the user's login shell sets. An app opened from the Finder has only launchd's, which leaves out where
/// `claude` and `codex` are installed.
fn login_path() -> Option<&'static str> {
    static PATH: OnceLock<Option<String>> = OnceLock::new();
    // A profile that hangs leaves the app's own PATH, rather than every step on this Mac waiting on it.
    let printed = || daemon::run_login_until(&["printenv", "PATH"], "/", "", |line| line.starts_with('/'), Duration::from_secs(10));
    PATH.get_or_init(|| printed().ok().and_then(|out| out.lines().map(str::trim).rfind(|l| !l.is_empty()).map(String::from))).as_deref()
}

/// This Mac as a `Host`, with `home` as `HOME` for what it runs.
pub struct Local {
    pub home: String,
    /// Anywhere's shared home here, which holds its worktrees and accounts.
    pub shared: String,
}

impl Host for Local {
    fn exec(&self, cwd: &str, argv: &[&str], _: Duration) -> io::Result<Output> {
        // As pocketd's exec does.
        if !Path::new(cwd).is_absolute() {
            return Err(io::Error::other("paths must be absolute"));
        }
        // git behind `env` still keeps the repo's config from running anything, as every local git does.
        let at = argv.iter().position(|a| !(a.contains('=') || *a == "env")).unwrap_or(argv.len());
        let argv: Vec<String> = match git::guarded(cwd, &argv[at..]) {
            Ok(guarded) => argv[..at].iter().map(|a| (*a).to_string()).chain(guarded).collect(),
            Err(refused) => return Ok(refused),
        };
        let (program, args) = argv.split_first().ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "no command"))?;
        let mut cmd = Command::new(program);
        if let Some(path) = login_path() {
            cmd.env("PATH", path);
        }
        let out = cmd.args(args).env("HOME", &self.home).current_dir(cwd).output()?;
        Ok(Output { code: out.status.code().unwrap_or(-1), stdout: out.stdout, stderr: out.stderr })
    }

    fn read(&self, path: &str) -> io::Result<Vec<u8>> {
        std::fs::read(path)
    }

    fn write(&self, path: &str, data: &[u8]) -> io::Result<()> {
        std::fs::write(path, data)
    }

    fn append(&self, path: &str, data: &[u8]) -> io::Result<()> {
        use std::io::Write;
        std::fs::OpenOptions::new().append(true).open(path)?.write_all(data)
    }

    fn append_frame(&self, path: &str, frame: &[u8]) -> io::Result<()> {
        self.append(path, &zstd::decode_all(frame)?)
    }

    fn mkdir(&self, path: &str) -> io::Result<()> {
        std::fs::create_dir_all(path)
    }

    fn size(&self, path: &str) -> io::Result<Option<u64>> {
        Ok(std::fs::metadata(path).ok().map(|m| m.len()))
    }

    fn remove(&self, path: &str) -> io::Result<()> {
        std::fs::remove_file(path)
    }

    fn home(&self) -> io::Result<String> {
        Ok(self.home.clone())
    }

    fn shared(&self) -> io::Result<String> {
        Ok(self.shared.clone())
    }
}

/// How long one command on the host may take; a fetch of a large bundle is the slowest.
pub const TIMEOUT: Duration = Duration::from_secs(120);

/// The handoff's steps in the order they run, as the progress sheet lists them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Step {
    /// Interrupt the agent's turn.
    Stop,
    Pack,
    Send,
    Worktree,
    Conversation,
    Start,
    /// The host's session is up with its conversation.
    Check,
}

/// `working`: the agent is mid-turn; `conversation`: its conversation moves, else a new session starts from a summary.
pub fn steps(working: bool, conversation: bool) -> Vec<Step> {
    let mut list = Vec::new();
    if working {
        list.push(Step::Stop);
    }
    list.extend([Step::Pack, Step::Send, Step::Worktree]);
    if conversation {
        list.push(Step::Conversation);
    }
    list.push(Step::Start);
    if conversation {
        list.push(Step::Check);
    }
    list
}

impl Step {
    pub fn label(self, host: &str, agent: &str) -> String {
        match self {
            Step::Stop => "Stop this turn".into(),
            Step::Pack => "Pack the code".into(),
            Step::Send => format!("Send to {host}"),
            Step::Worktree => "Make the worktree".into(),
            Step::Conversation => "Bring the conversation".into(),
            Step::Start => format!("Start {agent}"),
            Step::Check => "Check the history".into(),
        }
    }
}

/// The agents whose conversation moves to another machine: their transcripts are files, and they fork from one.
pub fn carries_conversation(provider: &str) -> bool {
    matches!(provider, "claude" | "codex")
}

/// Why `provider`'s session with `conversation` (its provider session id) can't continue on a host; `None` when it can.
pub fn why_not(provider: &str, agent: &str, conversation: Option<&str>) -> Option<String> {
    if conversation.is_none() {
        return Some("Anywhere didn’t start this session, so it can’t read the conversation.".into());
    }
    (!carries_conversation(provider)).then(|| format!("{agent}’s conversation can’t move to another machine yet."))
}

/// `s` as one shell word.
pub fn quoted(s: &str) -> String {
    format!("'{}'", s.replace('\'', r"'\''"))
}

/// Runs `argv` on `host` in `cwd`, or its home when `cwd` is empty; its stdout, trimmed, or what it printed on failure.
pub(crate) fn run(host: &dyn Host, cwd: &str, argv: &[&str]) -> Result<String, String> {
    let home;
    let cwd = if cwd.is_empty() {
        home = host.home().map_err(|e| e.to_string())?;
        home.as_str()
    } else {
        cwd
    };
    let out = host.exec(cwd, argv, TIMEOUT).map_err(|e| e.to_string())?;
    if out.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() { format!("{} failed", argv.join(" ")) } else { err })
    }
}

#[cfg(test)]
pub(crate) mod testing {
    use super::Local;
    use std::path::Path;
    use std::process::Command;

    /// A machine that is a folder on this Mac: commands run here, with `home` as their home.
    pub fn folder(home: &str) -> Local {
        Local { home: home.into(), shared: format!("{home}/.zoes") }
    }

    /// The Mac that `repos` made the clone `mac` on, as a machine.
    pub fn mac_of(mac: &str) -> Local {
        folder(Path::new(mac).parent().unwrap().to_str().unwrap())
    }

    pub fn scratch(name: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("handoff-{name}-{}", std::process::id()));
        _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        // On Windows it would come back as `\\?\C:\…`, which git reads as a host name.
        if cfg!(windows) { dir } else { dir.canonicalize().unwrap() }
    }

    pub fn git(dir: &Path, args: &[&str]) -> String {
        let out = Command::new("git")
            .args(["-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"])
            .args(args)
            .current_dir(dir)
            .output()
            .unwrap();
        assert!(out.status.success(), "git {args:?}: {}", String::from_utf8_lossy(&out.stderr));
        String::from_utf8_lossy(&out.stdout).trim().to_string()
    }

    /// An origin with one commit, a Mac clone of it on `branch` with a commit not pushed, and a host clone at `host_home/code/app`.
    pub fn repos(name: &str, branch: &str) -> (std::path::PathBuf, String, String) {
        let root = scratch(name);
        let origin = root.join("origin.git");
        std::fs::create_dir_all(&origin).unwrap();
        git(&origin, &["init", "-q", "--bare"]);
        let mac = root.join("mac/app");
        std::fs::create_dir_all(&mac).unwrap();
        git(&mac, &["init", "-q"]);
        std::fs::write(mac.join("a.txt"), "one\n").unwrap();
        git(&mac, &["add", "."]);
        git(&mac, &["commit", "-qm", "first"]);
        git(&mac, &["remote", "add", "origin", origin.to_str().unwrap()]);
        git(&mac, &["push", "-q", "origin", "main"]);
        git(&mac, &["checkout", "-qb", branch]);
        std::fs::write(mac.join("a.txt"), "two\n").unwrap();
        git(&mac, &["commit", "-qam", "second"]);
        let host_home = root.join("host");
        std::fs::create_dir_all(host_home.join("code")).unwrap();
        git(&host_home.join("code"), &["clone", "-q", origin.to_str().unwrap(), "app"]);
        (root.clone(), mac.to_str().unwrap().into(), host_home.to_str().unwrap().into())
    }
}

#[cfg(test)]
mod tests {
    use super::{BLOCK, Host, Step, read_in_parts, steps, why_not};
    use crate::testing::{folder, scratch};
    use std::time::Duration;

    #[test]
    #[cfg_attr(windows, ignore = "dd is a unix host's")]
    fn a_file_read_in_parts_comes_back_whole_and_one_that_shrinks_says_how_far_it_got() {
        let dir = scratch("parts");
        let home = dir.to_str().unwrap();
        let file = dir.join("big");
        let body: Vec<u8> = (0..BLOCK * 5 + 123).map(|i| (i % 251) as u8).collect();
        std::fs::write(&file, &body).unwrap();
        let host = folder(home);
        let exec = |argv: &[&str]| host.exec(home, argv, Duration::from_secs(10));
        let path = file.to_str().unwrap();
        assert!(read_in_parts(&exec, path, body.len(), 2).unwrap() == body);
        let err = read_in_parts(&exec, path, body.len() + BLOCK * 2, 2).unwrap_err();
        assert!(err.to_string().contains(&format!("stopped at {}", body.len())), "{err}");
    }

    #[test]
    fn a_working_agent_is_stopped_first_and_only_a_moved_conversation_is_checked() {
        assert_eq!(steps(true, true), vec![Step::Stop, Step::Pack, Step::Send, Step::Worktree, Step::Conversation, Step::Start, Step::Check]);
        assert_eq!(steps(false, false), vec![Step::Pack, Step::Send, Step::Worktree, Step::Start]);
    }

    #[test]
    fn only_claude_and_codex_with_a_conversation_carry_it() {
        assert_eq!(why_not("claude", "Claude Code", Some("abc")), None);
        assert_eq!(why_not("codex", "Codex", Some("abc")), None);
        assert!(why_not("grok", "Grok", Some("abc")).unwrap().contains("Grok"));
        assert!(why_not("claude", "Claude Code", None).unwrap().contains("didn’t start"));
    }
}
