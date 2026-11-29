//! pocketd appends to the same file (`internal/crashreport`), so the record shape is shared.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::io::Write;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Crash,
    Usage,
}

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Sent,
    /// This build has no key for the service, so it sent nothing.
    NoKey,
    Failed,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct Record {
    /// Seconds since the Unix epoch.
    pub at: u64,
    pub kind: Kind,
    /// "desktop" or "pocketd".
    pub from: String,
    pub outcome: Outcome,
    pub payload: Value,
}

impl Record {
    pub fn new(kind: Kind, from: &str, outcome: Outcome, payload: Value) -> Self {
        let at = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs());
        Self { at, kind, from: from.to_string(), outcome, payload }
    }
}

pub fn append(path: &Path, record: &Record) {
    let Ok(mut line) = serde_json::to_string(record) else { return };
    line.push('\n');
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).ok();
    }
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
        // One write, so a record pocketd appends at the same moment can't land inside this one.
        f.write_all(line.as_bytes()).ok();
    }
}

pub fn recent(path: &Path, n: usize) -> Vec<Record> {
    let Ok(text) = std::fs::read_to_string(path) else { return Vec::new() };
    text.lines().rev().filter_map(|l| serde_json::from_str(l).ok()).take(n).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn recent_reads_newest_first_and_skips_a_torn_line() {
        let path = std::env::temp_dir().join(format!("zoes-log-{}.jsonl", crate::new_install_id()));
        append(&path, &Record::new(Kind::Usage, "desktop", Outcome::Sent, json!({"event": "app_opened"})));
        std::fs::OpenOptions::new().append(true).open(&path).and_then(|mut f| writeln!(f, "{{\"at\":")).expect("torn line");
        append(&path, &Record::new(Kind::Crash, "pocketd", Outcome::NoKey, json!({"kind": "panic"})));
        let r = recent(&path, 10);
        assert_eq!(r.iter().map(|r| r.kind).collect::<Vec<_>>(), [Kind::Crash, Kind::Usage]);
        assert_eq!(recent(&path, 1).len(), 1);
    }

    #[test]
    fn a_record_reads_as_pocketd_writes_it() {
        let line = r#"{"at":1764300000,"kind":"crash","from":"pocketd","outcome":"failed","payload":{"kind":"panic"}}"#;
        let r: Record = serde_json::from_str(line).expect("pocketd's record");
        assert_eq!((r.kind, r.outcome, r.from.as_str()), (Kind::Crash, Outcome::Failed, "pocketd"));
    }
}
