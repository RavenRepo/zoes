use super::catalog::Setting;
use super::{Settings, row};
use crate::util::{ago_long, now_ms};
use gpui_kit::*;
use telemetry::{Kind, Outcome, Record};
use theme::*;

const GROUP: &str = "Help improve Zoes";

pub(super) const ROWS: &[Setting] = &[
    Setting::switch("crash-reports", GROUP, "Send crash reports", |s| s.privacy.crashes, |s, on| s.privacy.crashes = on)
        .hint("If Zoes crashes: which part broke, and your Zoes and macOS version")
        .effect(|d, cx| d.apply_privacy(cx)),
    Setting::switch("usage-statistics", GROUP, "Send usage statistics", |s| s.privacy.usage, |s, on| s.privacy.usage = on)
        .hint("Which features you use, as counts. Never what you type, your code or your terminals")
        .effect(|d, cx| d.apply_privacy(cx)),
    Setting::custom("sent-reports", "Sent from this Mac", "Recent reports", |d, s, cx| d.sent_rows(s, cx)),
];

fn title(r: &Record) -> String {
    match r.kind {
        Kind::Crash => match r.payload["where"].as_str() {
            Some(at) if !at.is_empty() => format!("Crash in {at}"),
            _ => "Crash".into(),
        },
        Kind::Usage => r.payload["event"].as_str().unwrap_or("Usage").replace('_', " "),
    }
}

fn outcome(o: Outcome) -> &'static str {
    match o {
        Outcome::Sent => "Sent",
        Outcome::NoKey => "Not sent: this build has no key",
        Outcome::Failed => "Couldn't send",
    }
}

impl Settings {
    fn sent_rows(&mut self, setting: &'static Setting, _: &mut Context<Self>) -> Div {
        if self.sent.is_empty() {
            return row(setting.label, Some("Nothing has been sent from this Mac."), div());
        }
        let now = now_ms();
        let lines = self.sent.iter().map(|r| {
            let from = if r.from == "pocketd" { "Background service" } else { "App" };
            let when = ago_long(r.at as i64 * 1000, now);
            div()
                .py(px(6.))
                .flex()
                .flex_col()
                .gap(px(1.))
                .child(div().text_size(px(13.)).text_color(TEXT).child(title(r)))
                .child(div().text_size(px(12.)).text_color(TEXT_3).child(format!("{from} · {} · {when}", outcome(r.outcome))))
        });
        div().px(px(14.)).py(px(6.)).flex().flex_col().children(lines)
    }
}

#[cfg(test)]
mod tests {
    use super::{Kind, Outcome, Record, title};
    use serde_json::json;

    #[test]
    fn a_report_reads_as_what_it_was() {
        let crash = Record::new(Kind::Crash, "pocketd", Outcome::Sent, json!({"where": "serve.go:140"}));
        let usage = Record::new(Kind::Usage, "desktop", Outcome::NoKey, json!({"event": "session_started"}));
        assert_eq!([title(&crash), title(&usage)], ["Crash in serve.go:140", "session started"]);
    }
}
