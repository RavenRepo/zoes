//! No SDK, so nothing goes out beyond the payload built here.

use crate::log::Outcome;
use serde_json::{Value, json};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const POSTHOG_CAPTURE: &str = "https://eu.i.posthog.com/i/v0/e/";
const TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Clone, Debug, PartialEq)]
pub struct Dsn {
    envelope: String,
    key: String,
}

impl Dsn {
    /// `https://KEY@HOST/PROJECT`, with any path before the project id kept.
    pub fn parse(dsn: &str) -> Option<Self> {
        let (scheme, rest) = dsn.trim().split_once("://")?;
        let (key, rest) = rest.split_once('@')?;
        let (base, project) = rest.trim_end_matches('/').rsplit_once('/')?;
        let key = key.split(':').next()?;
        (!key.is_empty() && !project.is_empty()).then(|| Self { envelope: format!("{scheme}://{base}/api/{project}/envelope/"), key: key.to_string() })
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Keys {
    posthog: Option<(String, String)>,
    sentry: Option<Dsn>,
}

impl Keys {
    pub fn built() -> Self {
        Self {
            posthog: option_env!("ZOES_POSTHOG_KEY").filter(|k| !k.is_empty()).map(|k| (POSTHOG_CAPTURE.to_string(), k.to_string())),
            sentry: option_env!("ZOES_SENTRY_DSN").and_then(Dsn::parse),
        }
    }

    pub fn none() -> Self {
        Self { posthog: None, sentry: None }
    }

    #[cfg(test)]
    pub fn to(posthog: Option<(String, String)>, sentry: Option<&str>) -> Self {
        Self { posthog, sentry: sentry.and_then(Dsn::parse) }
    }

    pub fn send_usage(&self, payload: &Value) -> Outcome {
        let Some((url, key)) = &self.posthog else { return Outcome::NoKey };
        let mut body = payload.clone();
        body["api_key"] = json!(key);
        post(url, &body.to_string())
    }

    pub fn send_crash(&self, payload: &Value) -> Outcome {
        let Some(dsn) = &self.sentry else { return Outcome::NoKey };
        let url = format!("{}?sentry_key={}&sentry_version=7&sentry_client=zoes/{}", dsn.envelope, dsn.key, channel::version());
        post(&url, &envelope(payload))
    }
}

fn post(url: &str, body: &str) -> Outcome {
    let agent: ureq::Agent = ureq::Agent::config_builder().timeout_global(Some(TIMEOUT)).build().into();
    match agent.post(url).header("Content-Type", "application/json").send(body) {
        Ok(_) => Outcome::Sent,
        Err(_) => Outcome::Failed,
    }
}

/// Sentry lists frames oldest first.
pub fn sentry_event(payload: &Value) -> Value {
    let frames: Vec<Value> = payload["frames"]
        .as_array()
        .map(|f| f.iter().rev().map(|f| json!({"function": f["function"], "filename": f["file"], "lineno": f["line"], "in_app": true})).collect())
        .unwrap_or_default();
    let os = payload["os"].as_str().unwrap_or_default();
    let (os_name, os_version) = os.split_once(' ').unwrap_or((os, ""));
    let platform = if payload["from"] == "pocketd" { "go" } else { "native" };
    json!({
        "event_id": uuid::Uuid::new_v4().simple().to_string(),
        "timestamp": SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs()),
        "platform": platform,
        "level": "fatal",
        "release": format!("zoes@{}", payload["app"].as_str().unwrap_or_default()),
        "tags": {"from": payload["from"], "install": payload["install"]},
        "contexts": {"os": {"name": os_name, "version": os_version}},
        "exception": {"values": [{"type": payload["kind"], "value": payload["where"], "stacktrace": {"frames": frames}}]},
    })
}

fn envelope(payload: &Value) -> String {
    let event = sentry_event(payload);
    format!("{}\n{}\n{}\n", json!({"event_id": event["event_id"]}), json!({"type": "event"}), event)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::crash::Crash;
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::TcpListener;

    /// Answers one request with 200 and hands back its path and body.
    fn one_request() -> (String, std::thread::JoinHandle<(String, String)>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let url = format!("http://{}", listener.local_addr().expect("addr"));
        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().expect("accept");
            let mut reader = BufReader::new(stream.try_clone().expect("clone"));
            let mut start = String::new();
            reader.read_line(&mut start).expect("request line");
            let mut length = 0;
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).expect("header");
                if line.trim().is_empty() {
                    break;
                }
                if let Some(v) = line.to_ascii_lowercase().strip_prefix("content-length:") {
                    length = v.trim().parse().expect("length");
                }
            }
            let mut body = vec![0; length];
            reader.read_exact(&mut body).expect("body");
            stream.write_all(b"HTTP/1.1 200 OK\r\ncontent-length: 0\r\n\r\n").expect("answer");
            (start.split(' ').nth(1).unwrap_or_default().to_string(), String::from_utf8(body).expect("utf8"))
        });
        (url, server)
    }

    #[test]
    fn a_dsn_names_its_envelope_endpoint_and_key() {
        let d = Dsn::parse("https://abc123@o1.ingest.de.sentry.io/4507").expect("dsn");
        assert_eq!(d, Dsn { envelope: "https://o1.ingest.de.sentry.io/api/4507/envelope/".into(), key: "abc123".into() });
        assert_eq!(Dsn::parse("https://k@host/prefix/9").map(|d| d.envelope), Some("https://host/prefix/api/9/envelope/".into()));
        assert_eq!([Dsn::parse(""), Dsn::parse("https://host/9"), Dsn::parse("https://@host/9")], [None, None, None]);
    }

    #[test]
    fn usage_posts_its_payload_with_the_key() {
        let (url, server) = one_request();
        let keys = Keys::to(Some((format!("{url}/i/v0/e/"), "phc_test".into())), None);
        assert_eq!(keys.send_usage(&json!({"event": "app_opened", "distinct_id": "abc"})), Outcome::Sent);
        let (path, body) = server.join().expect("server");
        let body: Value = serde_json::from_str(&body).expect("json");
        assert_eq!(path, "/i/v0/e/");
        assert_eq!((body["api_key"].as_str(), body["event"].as_str()), (Some("phc_test"), Some("app_opened")));
    }

    #[test]
    fn a_crash_goes_out_as_an_envelope_with_no_path() {
        let (url, server) = one_request();
        let dsn = format!("{}/1", url.replacen("://", "://pub@", 1));
        let keys = Keys::to(None, Some(&dsn));
        let backtrace = "  0: pocket::main\n      at /Users/someone/secret/pocket/src/main.rs:9:1";
        let payload = Crash::from_backtrace("panic", Some("main.rs:9".into()), backtrace).payload("abc", "macOS 26.1", "desktop");
        assert_eq!(keys.send_crash(&payload), Outcome::Sent);
        let (path, body) = server.join().expect("server");
        assert!(path.starts_with("/api/1/envelope/?sentry_key=pub&"), "{path}");
        let lines: Vec<&str> = body.lines().collect();
        assert_eq!(lines.len(), 3);
        let event: Value = serde_json::from_str(lines[2]).expect("event");
        assert_eq!(event["exception"]["values"][0]["stacktrace"]["frames"][0]["filename"], "main.rs");
        assert_eq!(event["contexts"]["os"], json!({"name": "macOS", "version": "26.1"}));
        assert!(!body.contains("someone") && !body.contains("secret"), "{body}");
        assert!(event.get("user").is_none() && event.get("server_name").is_none());
    }

    #[test]
    fn an_unreachable_service_is_a_failure_not_a_hang() {
        let keys = Keys::to(Some(("http://127.0.0.1:1/".into(), "k".into())), None);
        assert_eq!(keys.send_usage(&json!({})), Outcome::Failed);
    }
}
