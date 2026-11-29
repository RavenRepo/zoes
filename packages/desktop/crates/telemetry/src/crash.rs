//! A crash never carries its message, which can hold what the user typed, nor a path past the file's own name.

use serde::Serialize;
use serde_json::{Value, json};
use std::io::Write;
use std::path::Path;

const MAX_FRAMES: usize = 40;

#[derive(Debug, PartialEq, Serialize)]
pub struct Frame {
    pub function: String,
    pub file: Option<String>,
    pub line: Option<u32>,
}

#[derive(Debug, PartialEq)]
pub struct Crash {
    pub kind: String,
    pub location: Option<String>,
    pub frames: Vec<Frame>,
}

pub fn file_name(path: &str) -> &str {
    path.rsplit(['/', '\\']).next().unwrap_or(path)
}

impl Crash {
    /// Reads Rust's backtrace text: a `N: function` line, then an optional `at path:line:col`.
    pub fn from_backtrace(kind: &str, location: Option<String>, backtrace: &str) -> Self {
        let mut frames: Vec<Frame> = Vec::new();
        for line in backtrace.lines().map(str::trim) {
            if let Some(at) = line.strip_prefix("at ") {
                if let Some(frame) = frames.last_mut() {
                    let mut parts = at.rsplitn(3, ':');
                    let (_col, line, path) = (parts.next(), parts.next(), parts.next());
                    if let Some(path) = path {
                        frame.file = Some(file_name(path).to_string());
                        frame.line = line.and_then(|l| l.parse().ok());
                    }
                }
            } else if let Some((n, function)) = line.split_once(": ")
                && n.chars().all(|c| c.is_ascii_digit())
            {
                frames.push(Frame { function: strip_hash(function).to_string(), file: None, line: None });
            }
        }
        frames.retain(|f| !is_machinery(&f.function));
        frames.truncate(MAX_FRAMES);
        Self { kind: kind.to_string(), location, frames }
    }

    pub fn payload(&self, install: &str, os: &str, from: &str) -> Value {
        json!({
            "kind": self.kind,
            "where": self.location,
            "frames": self.frames,
            "app": channel::version(),
            "os": os,
            "install": install,
            "from": from,
        })
    }
}

/// `pocket::main::h1a2b3c4d5e6f7a8b` → `pocket::main`.
fn strip_hash(function: &str) -> &str {
    match function.rsplit_once("::h") {
        Some((name, hash)) if hash.len() == 16 && hash.chars().all(|c| c.is_ascii_hexdigit()) => name,
        _ => function,
    }
}

fn is_machinery(function: &str) -> bool {
    ["std::", "core::", "alloc::", "backtrace::", "rust_begin_unwind", "__rust", "<alloc::", "<core::", "<std::"].iter().any(|p| function.starts_with(p))
        || function.starts_with("telemetry::")
}

pub fn write_pending(path: &Path, payload: &Value) {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).ok();
    }
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
        writeln!(f, "{payload}").ok();
    }
}

pub fn take_pending(path: &Path) -> Vec<Value> {
    let Ok(text) = std::fs::read_to_string(path) else { return Vec::new() };
    std::fs::remove_file(path).ok();
    text.lines().filter_map(|l| serde_json::from_str(l).ok()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const BACKTRACE: &str = "   0: std::backtrace_rs::backtrace::libunwind::trace
             at /rustc/abc/library/std/src/../../backtrace/src/backtrace/libunwind.rs:117:9
   1: telemetry::Telemetry::install_panic_hook::{{closure}}
             at ./crates/telemetry/src/telemetry.rs:120:33
   2: pocket::git_ui::diff::DiffState::apply::h0123456789abcdef
             at /Users/someone/work/secret-repo/packages/desktop/crates/pocket/src/git_ui/diff.rs:212:9
   3: pocket::main
   4: core::ops::function::FnOnce::call_once
             at /rustc/abc/library/core/src/ops/function.rs:250:5";

    #[test]
    fn a_backtrace_keeps_our_functions_with_only_their_file_names() {
        let c = Crash::from_backtrace("panic", Some("diff.rs:212".into()), BACKTRACE);
        assert_eq!(
            c.frames,
            vec![
                Frame { function: "pocket::git_ui::diff::DiffState::apply".into(), file: Some("diff.rs".into()), line: Some(212) },
                Frame { function: "pocket::main".into(), file: None, line: None },
            ]
        );
    }

    #[test]
    fn a_crash_payload_holds_no_path() {
        let payload = Crash::from_backtrace("panic", Some("diff.rs:212".into()), BACKTRACE).payload("abc", "macOS 26.1", "desktop").to_string();
        assert!(!payload.contains('/'), "{payload}");
        assert!(!payload.contains("someone") && !payload.contains("secret-repo"), "{payload}");
    }

    #[test]
    fn file_name_takes_either_separator() {
        assert_eq!([file_name("/a/b/c.rs"), file_name("C:\\a\\c.go"), file_name("c.rs"), file_name("")], ["c.rs", "c.go", "c.rs", ""]);
    }

    #[test]
    fn a_function_named_like_a_hash_keeps_its_name() {
        assert_eq!([strip_hash("a::hello"), strip_hash("a::h0123456789abcdef")], ["a::hello", "a"]);
    }

    #[test]
    fn pending_crashes_are_taken_once() {
        let path = std::env::temp_dir().join(format!("zoes-pending-{}.jsonl", crate::new_install_id()));
        write_pending(&path, &json!({"kind": "panic"}));
        write_pending(&path, &json!({"kind": "panic"}));
        assert_eq!(take_pending(&path).len(), 2);
        assert!(take_pending(&path).is_empty());
    }
}
