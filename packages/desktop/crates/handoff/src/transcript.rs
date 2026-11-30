//! Carrying a conversation: its transcript file on the source machine, written where the same agent on the
//! destination looks for it, with the source's folder swapped for the destination's.

use crate::{Host, TIMEOUT, run};

/// A conversation's transcript on the source machine.
#[derive(Clone, Debug, PartialEq)]
pub struct Transcript {
    pub provider: String,
    pub id: String,
    pub file: String,
    /// Codex's path under its `sessions` folder, kept on the destination; Claude's goes under the destination folder's
    /// own name.
    pub rel: String,
}

/// Finds conversation `id` of `provider` on `host`: in the agent's own folder, else in an Anywhere account's.
pub fn find(host: &dyn Host, provider: &str, id: &str) -> Option<Transcript> {
    // The id goes into a `find -name` pattern, where `*`, `?` or `[` would match another conversation's file.
    if !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
        return None;
    }
    let home = host.home().ok()?;
    let (own, sub, name) = match provider {
        "claude" => (format!("{home}/.claude/projects"), "projects", format!("{id}.jsonl")),
        _ => (format!("{home}/.codex/sessions"), "sessions", format!("rollout-*-{id}.jsonl")),
    };
    // Accounts made before the shared home moved stay where they were made.
    let mut accounts = vec![format!("{home}/.anywhere/accounts/{provider}")];
    if let Ok(shared) = host.shared() {
        accounts.push(format!("{shared}/accounts/{provider}"));
    }
    let mut roots = vec![own];
    for dir in &accounts {
        roots.extend(found(host, &home, &[dir, "-mindepth", "1", "-maxdepth", "1", "-type", "d"]).map(|a| format!("{a}/{sub}")));
    }
    let mut argv: Vec<&str> = roots.iter().map(String::as_str).collect();
    argv.extend(["-type", "f", "-name", &name, "-print", "-quit"]);
    let file = found(host, &home, &argv).next()?;
    let rel = roots.iter().find_map(|r| file.strip_prefix(&format!("{r}/")))?.to_string();
    Some(Transcript { provider: provider.into(), id: id.into(), file, rel })
}

/// What `find`, following links as the agents' folders may be, prints for `args` on `host`. A folder that isn't
/// there fails the command but not the search of the others.
fn found(host: &dyn Host, home: &str, args: &[&str]) -> impl Iterator<Item = String> {
    let mut argv = vec!["find", "-L"];
    argv.extend_from_slice(args);
    let out = host.exec(home, &argv, TIMEOUT).map(|o| o.stdout).unwrap_or_default();
    String::from_utf8_lossy(&out).lines().map(String::from).collect::<Vec<_>>().into_iter()
}

/// `cwd` on `host` as a transcript may name it: as given, and as it resolves.
pub fn paths(host: &dyn Host, cwd: &str) -> Vec<String> {
    let mut list = vec![cwd.to_string()];
    if let Some(real) = run(host, cwd, &["pwd", "-P"]).ok().filter(|p| p != cwd) {
        list.push(real);
    }
    list
}

/// Claude's folder name for a project at `path`: each character that isn't a letter or digit becomes `-`.
pub fn claude_slug(path: &str) -> String {
    path.chars().map(|c| if c.is_ascii_alphanumeric() { c } else { '-' }).collect()
}

/// `text` with `from`, and each path under it, pointing at `to` instead, wherever it appears: as a JSON value or
/// inside one, such as a message naming a file. A longer name that starts the same, like `from2`, stays.
pub fn moved(text: &str, from: &str, to: &str) -> String {
    let json = |s: &str| serde_json::to_string(s).unwrap_or_default();
    let (from, to) = (json(from), json(to));
    let (from, to) = (&from[1..from.len() - 1], &to[1..to.len() - 1]);
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find(from) {
        let after = &rest[at + from.len()..];
        let whole = !after.starts_with(|c: char| c.is_alphanumeric() || matches!(c, '-' | '_' | '.'));
        out.push_str(&rest[..at]);
        out.push_str(if whole { to } else { from });
        rest = after;
    }
    out + rest
}

/// Where `t` goes on the host, for a session in `cwd` there.
fn destination(host: &dyn Host, t: &Transcript, cwd: &str) -> Result<String, String> {
    match t.provider.as_str() {
        "claude" => {
            let status = run(host, "", &["claude", "auth", "status"]).unwrap_or_default();
            let projects = serde_json::from_str::<serde_json::Value>(&status).ok().and_then(|v| v["projectsDirectory"].as_str().map(String::from));
            let projects = match projects {
                Some(p) => p,
                None => format!("{}/.claude/projects", host.home().map_err(|e| e.to_string())?),
            };
            Ok(format!("{projects}/{}/{}.jsonl", claude_slug(cwd), t.id))
        }
        _ => {
            let codex = run(host, "", &["sh", "-c", "printf %s \"${CODEX_HOME:-$HOME/.codex}\""])?;
            Ok(format!("{codex}/sessions/{}", t.rel))
        }
    }
}

/// How much of a transcript goes to the host in one write when it isn't framed. A transcript runs to a hundred
/// megabytes, and one write holding it all keeps every other call to the host waiting, with nothing to show how far it
/// got.
pub const CHUNK: usize = 4 << 20;

/// How much of a transcript one zstd frame holds. Its images come twice, in a message and in its tool result, too far
/// apart for zstd's usual window; a window as big as the frame finds them, which makes it about 4× smaller.
pub const FRAME: usize = 16 << 20;

/// Writes `t`, read on `source`, on `host` for a session in `to` there, moved from `from` on the source, and checks
/// every byte landed. `framed` sends it as zstd frames, for a host whose pocketd has `fs.append`. `sent(done, total)`
/// after each write.
pub fn carry(
    source: &dyn Host,
    host: &dyn Host,
    t: &Transcript,
    from: &[&str],
    to: &str,
    framed: bool,
    sent: &mut dyn FnMut(usize, usize),
) -> Result<String, String> {
    let mut text = String::from_utf8(source.read(&t.file).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    for f in from {
        text = moved(&text, f, to);
    }
    let path = destination(host, t, to)?;
    let parent = path.rsplit_once('/').map_or("", |(dir, _)| dir);
    host.mkdir(parent).map_err(|e| e.to_string())?;
    host.write(&path, &[]).map_err(|e| e.to_string())?;
    let mut done = 0;
    for piece in text.as_bytes().chunks(if framed { FRAME } else { CHUNK }) {
        if framed { frame(piece).and_then(|f| host.append_frame(&path, &f)) } else { host.append(&path, piece) }.map_err(|e| e.to_string())?;
        done += piece.len();
        sent(done, text.len());
    }
    match host.size(&path).map_err(|e| e.to_string())? {
        Some(n) if n == text.len() as u64 => Ok(path),
        _ => Err("The conversation didn’t arrive whole".into()),
    }
}

fn frame(piece: &[u8]) -> std::io::Result<Vec<u8>> {
    let mut zstd = zstd::bulk::Compressor::new(1)?;
    zstd.set_parameter(zstd::zstd_safe::CParameter::WindowLog(FRAME.ilog2()))?;
    zstd.set_parameter(zstd::zstd_safe::CParameter::EnableLongDistanceMatching(true))?;
    zstd.compress(piece)
}

#[cfg(test)]
mod tests {
    use super::{CHUNK, FRAME, carry, claude_slug, find, moved, paths};
    use crate::testing::{folder, scratch};

    #[test]
    fn claude_names_a_project_folder_by_its_path_with_dashes() {
        assert_eq!(claude_slug("/Users/me/.anywhere/worktrees/app/feat-x"), "-Users-me--anywhere-worktrees-app-feat-x");
    }

    #[test]
    fn a_moved_transcript_points_at_the_host_folder_and_paths_under_it_even_in_messages_but_not_lookalikes() {
        let line = r#"{"cwd":"/Users/me/app","file":"/Users/me/app/src/a.rs","other":"/Users/me/app2","dot":"/Users/me/app.old","said":"Fixed in /Users/me/app/src/a.rs."}"#;
        assert_eq!(
            moved(line, "/Users/me/app", "/home/dev/w"),
            r#"{"cwd":"/home/dev/w","file":"/home/dev/w/src/a.rs","other":"/Users/me/app2","dot":"/Users/me/app.old","said":"Fixed in /home/dev/w/src/a.rs."}"#
        );
    }

    #[test]
    #[cfg_attr(windows, ignore = "find is a unix host's")]
    fn transcripts_are_found_in_the_agents_own_folder_and_in_account_folders_old_and_new() {
        let home = scratch("find");
        let mac = folder(home.to_str().unwrap());
        let claude = home.join(".anywhere/accounts/claude/acc1/projects/-x");
        std::fs::create_dir_all(&claude).unwrap();
        std::fs::write(claude.join("abc.jsonl"), "{}").unwrap();
        let moved_account = home.join(".zoes/accounts/claude/acc2/projects/-y");
        std::fs::create_dir_all(&moved_account).unwrap();
        std::fs::write(moved_account.join("def.jsonl"), "{}").unwrap();
        let codex = home.join(".codex/sessions/2026/11/21");
        std::fs::create_dir_all(&codex).unwrap();
        std::fs::write(codex.join("rollout-2026-11-21T10-00-00-th1.jsonl"), "{}").unwrap();
        let c = find(&mac, "claude", "abc").unwrap();
        assert_eq!(c.file, claude.join("abc.jsonl").to_str().unwrap());
        assert_eq!(c.rel, "-x/abc.jsonl");
        assert_eq!(find(&mac, "claude", "def").unwrap().rel, "-y/def.jsonl");
        let x = find(&mac, "codex", "th1").unwrap();
        assert_eq!(x.rel, "2026/11/21/rollout-2026-11-21T10-00-00-th1.jsonl");
        assert_eq!(find(&mac, "claude", "nope"), None);
        assert_eq!(find(&mac, "claude", "a*"), None, "an id is a name, never a pattern");
    }

    #[test]
    #[cfg_attr(windows, ignore = "find is a unix host's")]
    fn a_transcript_behind_a_linked_folder_is_found_but_not_one_outside_an_accounts_projects() {
        let home = scratch("find-links");
        let mac = folder(home.to_str().unwrap());
        let elsewhere = home.join("elsewhere/-x");
        std::fs::create_dir_all(&elsewhere).unwrap();
        std::fs::write(elsewhere.join("abc.jsonl"), "{}").unwrap();
        std::fs::create_dir_all(home.join(".claude")).unwrap();
        #[cfg(unix)]
        std::os::unix::fs::symlink(home.join("elsewhere"), home.join(".claude/projects")).unwrap();
        assert_eq!(find(&mac, "claude", "abc").unwrap().rel, "-x/abc.jsonl");
        let stray = home.join(".anywhere/accounts/claude/acc1/plugins/p/projects/-y");
        std::fs::create_dir_all(&stray).unwrap();
        std::fs::write(stray.join("stray.jsonl"), "{}").unwrap();
        assert_eq!(find(&mac, "claude", "stray"), None);
    }

    #[test]
    #[cfg_attr(windows, ignore = "a transcript names a unix host's paths")]
    fn a_folder_reached_through_a_link_is_named_both_ways() {
        let root = scratch("paths");
        let real = root.join("real");
        std::fs::create_dir_all(&real).unwrap();
        let link = root.join("link");
        #[cfg(unix)]
        std::os::unix::fs::symlink(&real, &link).unwrap();
        let mac = folder(root.to_str().unwrap());
        assert_eq!(paths(&mac, link.to_str().unwrap()), vec![link.to_str().unwrap().to_string(), real.to_str().unwrap().to_string()]);
        assert_eq!(paths(&mac, real.to_str().unwrap()), vec![real.to_str().unwrap().to_string()]);
    }

    #[test]
    #[cfg_attr(windows, ignore = "the stand-in host runs Git Bash, whose paths are MSYS's, not a unix host's")]
    fn a_codex_conversation_lands_under_the_hosts_codex_home_with_its_folder_moved() {
        let home = scratch("carry-mac");
        let dir = home.join(".codex/sessions/2026/11/21");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("rollout-x-th1.jsonl"), "{\"cwd\":\"/Users/me/app\"}\n").unwrap();
        let mac = folder(home.to_str().unwrap());
        let t = find(&mac, "codex", "th1").unwrap();
        let host_home = scratch("carry-host");
        let host = folder(host_home.to_str().unwrap());
        let path = carry(&mac, &host, &t, &["/Users/me/app"], "/home/dev/w", false, &mut |_, _| {}).unwrap();
        assert_eq!(path, format!("{}/.codex/sessions/2026/11/21/rollout-x-th1.jsonl", host_home.display()));
        assert_eq!(std::fs::read_to_string(path).unwrap(), "{\"cwd\":\"/home/dev/w\"}\n");
    }

    #[test]
    #[cfg_attr(windows, ignore = "find is a unix host's")]
    fn a_transcript_longer_than_one_write_lands_whole_and_says_how_far_it_got() {
        let home = scratch("chunks-mac");
        let dir = home.join(".codex/sessions/2026/11/22");
        std::fs::create_dir_all(&dir).unwrap();
        let line = format!("{{\"cwd\":\"/Users/me/app\",\"pad\":\"{}\"}}\n", "x".repeat(1000));
        let body = line.repeat(2 * CHUNK / line.len() + 100);
        std::fs::write(dir.join("rollout-x-th2.jsonl"), &body).unwrap();
        let mac = folder(home.to_str().unwrap());
        let t = find(&mac, "codex", "th2").unwrap();
        let host_home = scratch("chunks-host");
        let host = folder(host_home.to_str().unwrap());
        let mut heard = vec![];
        let path = carry(&mac, &host, &t, &["/Users/me/app"], "/home/dev/w", false, &mut |done, of| heard.push((done, of))).unwrap();
        let landed = std::fs::read_to_string(path).unwrap();
        assert_eq!(landed, moved(&body, "/Users/me/app", "/home/dev/w"));
        let total = landed.len();
        assert!(total > 2 * CHUNK);
        assert_eq!(heard, vec![(CHUNK, total), (2 * CHUNK, total), (total, total)]);
    }

    #[test]
    #[cfg_attr(windows, ignore = "find is a unix host's")]
    fn a_framed_transcript_lands_whole_and_says_how_far_it_got() {
        let home = scratch("frames-mac");
        let dir = home.join(".codex/sessions/2026/11/22");
        std::fs::create_dir_all(&dir).unwrap();
        let line = format!("{{\"cwd\":\"/Users/me/app\",\"pad\":\"{}\"}}\n", "x".repeat(1000));
        let body = line.repeat(FRAME / line.len() + 100);
        std::fs::write(dir.join("rollout-x-th3.jsonl"), &body).unwrap();
        let mac = folder(home.to_str().unwrap());
        let t = find(&mac, "codex", "th3").unwrap();
        let host_home = scratch("frames-host");
        let host = folder(host_home.to_str().unwrap());
        let mut heard = vec![];
        let path = carry(&mac, &host, &t, &["/Users/me/app"], "/home/dev/w", true, &mut |done, of| heard.push((done, of))).unwrap();
        let landed = std::fs::read_to_string(path).unwrap();
        assert_eq!(landed, moved(&body, "/Users/me/app", "/home/dev/w"));
        let total = landed.len();
        assert!(total > FRAME);
        assert_eq!(heard, vec![(FRAME, total), (total, total)]);
    }
}
