//! `docs/TELEMETRY.md` names every field sent.

pub mod crash;
pub mod log;
pub mod send;

use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};

pub use crash::Crash;
pub use log::{Kind, Outcome, Record};
pub use send::Keys;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Choice {
    pub crashes: bool,
    pub usage: bool,
}

/// Every usage event Zoes sends; nothing else is.
#[derive(Clone, Debug, PartialEq)]
pub enum Event {
    AppOpened,
    SessionStarted { agent: String, sessions_open: usize },
}

impl Event {
    fn name(&self) -> &'static str {
        match self {
            Event::AppOpened => "app_opened",
            Event::SessionStarted { .. } => "session_started",
        }
    }

    fn properties(&self) -> Vec<(&'static str, Value)> {
        match self {
            Event::AppOpened => Vec::new(),
            Event::SessionStarted { agent, sessions_open } => vec![("agent", json!(agent)), ("sessions_open", json!(sessions_open))],
        }
    }
}

pub fn new_install_id() -> String {
    uuid::Uuid::new_v4().simple().to_string()
}

pub struct Telemetry {
    log: PathBuf,
    pending: PathBuf,
    install: String,
    keys: Keys,
    crashes: Arc<AtomicBool>,
    usage: AtomicBool,
    os: Arc<OnceLock<String>>,
}

impl Telemetry {
    pub fn new(home: &Path, install: String, choice: Choice, keys: Keys) -> Self {
        let t = Self {
            log: home.join("logs/telemetry.jsonl"),
            pending: home.join("logs/crash-pending.jsonl"),
            install,
            keys,
            crashes: Arc::new(AtomicBool::new(false)),
            usage: AtomicBool::new(false),
            os: Arc::default(),
        };
        t.set(choice);
        t
    }

    pub fn set(&self, choice: Choice) {
        self.crashes.store(choice.crashes, Ordering::Relaxed);
        self.usage.store(choice.usage, Ordering::Relaxed);
    }

    pub fn crashes(&self) -> bool {
        self.crashes.load(Ordering::Relaxed)
    }

    pub fn log_path(&self) -> &Path {
        &self.log
    }

    /// No PostHog person profile, no GeoIP.
    pub fn usage_payload(&self, event: &Event) -> Value {
        let mut properties = serde_json::Map::new();
        for (k, v) in event.properties() {
            properties.insert(k.into(), v);
        }
        properties.insert("app".into(), json!(channel::version()));
        properties.insert("os".into(), json!(self.os()));
        properties.insert("$process_person_profile".into(), json!(false));
        properties.insert("$geoip_disable".into(), json!(true));
        json!({"event": event.name(), "distinct_id": self.install, "properties": properties})
    }

    /// Blocks on the network, so call it off the UI thread.
    pub fn track(&self, event: Event) {
        if !self.usage.load(Ordering::Relaxed) {
            return;
        }
        let payload = self.usage_payload(&event);
        let outcome = self.keys.send_usage(&payload);
        log::append(&self.log, &Record::new(Kind::Usage, "desktop", outcome, payload));
    }

    /// Drops them unsent if crash reports were turned off since. Blocks on the network, so call it off the UI thread.
    pub fn send_pending_crashes(&self) {
        let crashes = crash::take_pending(&self.pending);
        if !self.crashes.load(Ordering::Relaxed) {
            return;
        }
        for payload in crashes {
            let outcome = self.keys.send_crash(&payload);
            log::append(&self.log, &Record::new(Kind::Crash, "desktop", outcome, payload));
        }
    }

    /// The next launch sends what this writes; a crashing process can't be trusted to post.
    pub fn install_panic_hook(&self) {
        let (pending, crashes, install, os) = (self.pending.clone(), self.crashes.clone(), self.install.clone(), self.os.clone());
        let previous = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            if crashes.load(Ordering::Relaxed) {
                let location = info.location().map(|l| format!("{}:{}", crash::file_name(l.file()), l.line()));
                let backtrace = std::backtrace::Backtrace::force_capture().to_string();
                let os = os.get_or_init(os_version);
                crash::write_pending(&pending, &Crash::from_backtrace("panic", location, &backtrace).payload(&install, os, "desktop"));
            }
            previous(info);
        }));
    }

    fn os(&self) -> &str {
        self.os.get_or_init(os_version)
    }
}

fn os_version() -> String {
    if cfg!(target_os = "macos") {
        let out = std::process::Command::new("sw_vers").arg("-productVersion").output();
        if let Some(v) = out.ok().and_then(|o| String::from_utf8(o.stdout).ok()).map(|v| v.trim().to_string()).filter(|v| !v.is_empty()) {
            return format!("macOS {v}");
        }
    }
    std::env::consts::OS.to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn home() -> PathBuf {
        let dir = std::env::temp_dir().join(format!("zoes-telemetry-{}", new_install_id()));
        std::fs::create_dir_all(dir.join("logs")).expect("temp home");
        dir
    }

    #[test]
    fn nothing_is_recorded_while_usage_is_off() {
        let home = home();
        let t = Telemetry::new(&home, new_install_id(), Choice::default(), Keys::none());
        t.track(Event::AppOpened);
        assert!(log::recent(t.log_path(), 10).is_empty());
    }

    #[test]
    fn a_build_without_a_key_records_what_it_would_have_sent() {
        let home = home();
        let t = Telemetry::new(&home, "abc".into(), Choice { crashes: false, usage: true }, Keys::none());
        t.track(Event::SessionStarted { agent: "claude".into(), sessions_open: 3 });
        let records = log::recent(t.log_path(), 10);
        assert_eq!(records.len(), 1);
        assert_eq!(records[0].outcome, Outcome::NoKey);
        assert_eq!(records[0].payload["event"], "session_started");
        assert_eq!(records[0].payload["distinct_id"], "abc");
        assert_eq!(records[0].payload["properties"]["sessions_open"], 3);
    }

    #[test]
    fn usage_asks_for_no_person_profile_and_no_location() {
        let t = Telemetry::new(&home(), "abc".into(), Choice::default(), Keys::none());
        let p = t.usage_payload(&Event::AppOpened);
        assert_eq!(p["properties"]["$process_person_profile"], false);
        assert_eq!(p["properties"]["$geoip_disable"], true);
    }

    #[test]
    fn pending_crashes_are_dropped_unsent_once_crash_reports_are_off() {
        let home = home();
        let t = Telemetry::new(&home, "abc".into(), Choice::default(), Keys::none());
        crash::write_pending(&t.pending, &Crash::from_backtrace("panic", None, "").payload("abc", "macOS 26.1", "desktop"));
        t.send_pending_crashes();
        assert!(log::recent(t.log_path(), 10).is_empty());
        assert!(!t.pending.exists());
    }

    #[test]
    fn pending_crashes_are_recorded_once_while_crash_reports_are_on() {
        let home = home();
        let t = Telemetry::new(&home, "abc".into(), Choice { crashes: true, usage: false }, Keys::none());
        crash::write_pending(&t.pending, &Crash::from_backtrace("panic", Some("diff.rs:3".into()), "").payload("abc", "macOS 26.1", "desktop"));
        t.send_pending_crashes();
        t.send_pending_crashes();
        let records = log::recent(t.log_path(), 10);
        assert_eq!(records.len(), 1);
        assert_eq!(records[0].kind, Kind::Crash);
        assert_eq!(records[0].payload["where"], "diff.rs:3");
    }
}
