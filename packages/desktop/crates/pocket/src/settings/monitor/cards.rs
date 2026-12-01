//! The selected host's header and its CPU, Memory, Disk and Network cards.

use super::chart::{Trace, chart, top};
use super::{HostFacts, ago, cpu_line, disk_line, gb, live_line, mem_line, net_line, rate, size, too_old};
use crate::settings::Settings;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use hosts::stats::{Level, Pressure, Sample, Series, Stats};
use theme::*;

pub(super) const BLUE: Token = Token::new(0x2f72dcff, 0x3e8ef7ff);
/// Up and write: told from blue under protanopia, where violet isn't, and apart from the warning amber.
pub(super) const ORANGE: Token = Token::new(0xb8642cff, 0xd4864aff);

pub(super) fn level_color(level: Level, normal: Token) -> Token {
    match level {
        Level::Normal => normal,
        Level::Busy => WAITING_TEXT,
        Level::Critical => FAILED_TEXT,
    }
}

fn dot_color(level: Level) -> Token {
    match level {
        Level::Normal => TEXT_4,
        Level::Busy => WAITING_DOT,
        Level::Critical => FAILED,
    }
}

fn card(title: &'static str, aside: String, level: Level, body: Vec<AnyElement>) -> Div {
    let edge = match level {
        Level::Normal => Hsla::transparent_black(),
        Level::Busy => Hsla::from(WAITING_DOT).opacity(0.45),
        Level::Critical => Hsla::from(FAILED).opacity(0.5),
    };
    let head = div()
        .flex()
        .items_center()
        .justify_between()
        .text_size(px(12.))
        .child(div().font_weight(FontWeight::MEDIUM).text_color(TEXT_2).child(title))
        .child(div().text_color(TEXT_3).child(aside));
    div()
        .flex_1()
        .min_w(px(260.))
        .p(px(15.))
        .flex()
        .flex_col()
        .gap(px(8.))
        .rounded(px(10.))
        .bg(SURFACE)
        // A ring is a shadow painted beneath the card; a coloured one would show through the translucent SURFACE.
        .border_1()
        .border_color(edge)
        .shadow(vec![ui::ring(SEPARATOR, 0.5), ui::shadow(rgba(0x00000009), 1., 2.)])
        .child(head)
        .children(body)
}

fn figure(value: String, unit: &'static str, color: Token) -> Div {
    div()
        .flex()
        .items_baseline()
        .gap(px(4.))
        .child(div().text_size(px(26.)).line_height(px(32.)).font_weight(FontWeight::SEMIBOLD).text_color(color).child(value))
        .child(div().text_size(px(12.5)).text_color(TEXT_2).child(unit))
}

fn status(text: String, level: Level) -> Div {
    div()
        .flex()
        .items_center()
        .gap(px(6.))
        .min_h(px(16.))
        .text_size(px(12.))
        .text_color(TEXT_2)
        .child(ui::dot(6., dot_color(level)))
        .child(div().truncate().child(text))
}

fn timed(chart: impl IntoElement, height: f32, live: bool) -> Div {
    let (from, to) = if live { ("60s ago", "now") } else { ("60s before", "last report") };
    div()
        .flex()
        .flex_col()
        .gap(px(4.))
        .child(div().h(px(height)).w_full().child(chart))
        .child(div().flex().justify_between().text_size(px(11.)).text_color(TEXT_3).child(from).child(to))
}

fn scale_label(text: String) -> Div {
    div().text_size(px(11.)).text_color(TEXT_3).child(text)
}

fn fact(label: &'static str, value: impl IntoElement) -> Div {
    div().flex_1().flex().flex_col().gap(px(2.)).child(div().text_size(px(11.5)).text_color(TEXT_3).child(label)).child(value)
}

fn of(used: String, total: String) -> Div {
    div().flex().items_baseline().gap(px(4.)).text_size(px(12.5)).text_color(TEXT).child(used).child(div().text_color(TEXT_2).child(format!("of {total} GB")))
}

impl Settings {
    pub(in crate::settings) fn host_detail(&self, facts: &HostFacts, cx: &mut Context<Self>) -> Div {
        let m = &self.monitor;
        let series = m.watch.shown();
        let reach = m.watch.reach.get(&facts.id);
        let live = facts.online && m.watch.frozen.is_none();
        let head = self.detail_head(facts, series.and_then(Series::latest), cx);
        let body: AnyElement = match (reach, series.and_then(|s| Some((s, s.latest()?, s.now()?)))) {
            (Some(r), _) if !r.stats => empty_state(
                "radar",
                if r.os == "windows" { "No metrics on Windows yet".into() } else { "This pocketd can't report metrics".into() },
                if r.os == "windows" {
                    "Live CPU, memory, disk and network readings come to Mac and Linux hosts first.".into()
                } else {
                    format!("Update pocketd on {} to see live CPU, memory, disk and network.", facts.name)
                },
            ),
            (_, Some((series, latest, now))) => {
                let samples = series.samples();
                let cards = metric_cards(latest, &now, &samples, facts.agents, live);
                let offline =
                    (!facts.online).then(|| div().text_size(px(12.)).text_color(TEXT_3).child(format!("Offline \u{b7} last seen {} ago", seen_ago(latest.t))));
                let procs = self.process_list(!facts.online, cx);
                div().flex().flex_col().gap(px(12.)).children(offline).child(cards.when(!facts.online, |d| d.opacity(0.55))).child(procs).into_any_element()
            }
            _ if facts.online => {
                div().py(px(28.)).flex().justify_center().text_size(px(12.5)).text_color(TEXT_3).child("Loading metrics\u{2026}").into_any_element()
            }
            _ => empty_state("server", format!("{} isn\u{2019}t connected", facts.name), "Its readings show here once it\u{2019}s back.".into()),
        };
        div().flex().flex_col().gap(px(14.)).child(head).child(body)
    }

    fn detail_head(&self, facts: &HostFacts, latest: Option<&Stats>, cx: &mut Context<Self>) -> Div {
        let mut line: Vec<String> = Vec::new();
        if let Some(s) = latest {
            line.extend([&s.system, &s.machine].into_iter().filter(|v| !v.is_empty()).cloned());
        }
        line.extend(facts.address.clone());
        line.extend(facts.version.as_ref().filter(|v| !v.is_empty()).map(|v| format!("pocketd {v}")));
        let booted = latest.filter(|s| s.boot > 0).map(|s| (s.t / 1000 - s.boot).max(0) as u64);
        line.extend(booted.or(facts.uptime).map(|u| format!("up {}", ago(u))));
        let paused = self.monitor.watch.frozen.is_some();
        let reports = self.monitor.watch.reach.get(&facts.id).is_none_or(|r| r.stats);
        let toggle = (facts.online && reports).then(|| {
            let (label, color) = if paused { ("Paused", TEXT_4) } else { ("Live", SUCCESS) };
            div()
                .id("monitor-live")
                .h(px(24.))
                .px(px(8.))
                .flex()
                .items_center()
                .gap(px(6.))
                .rounded(px(6.))
                .cursor_pointer()
                .hover(|d| d.bg(FILL_2))
                .text_size(px(12.))
                .text_color(TEXT_2)
                .child(ui::dot(6., color))
                .child(label)
                .tooltip(move |window, cx| {
                    gpui_kit::component::tooltip::Tooltip::new(if paused { "Back to live" } else { "Pause to inspect" }).build(window, cx)
                })
                .on_click(cx.listener(|this, _: &ClickEvent, _, cx| {
                    this.monitor.watch.toggle_pause();
                    cx.notify();
                }))
        });
        div()
            .flex()
            .items_end()
            .justify_between()
            .gap(px(12.))
            .child(
                div()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(2.))
                    .child(div().text_size(px(15.)).font_weight(FontWeight::SEMIBOLD).text_color(TEXT).child(facts.name.clone()))
                    .child(div().truncate().text_size(px(12.)).text_color(TEXT_3).child(line.join(" \u{b7} "))),
            )
            .children(toggle)
    }
}

fn empty_state(glyph: &'static str, title: String, text: String) -> AnyElement {
    div()
        .py(px(36.))
        .flex()
        .flex_col()
        .items_center()
        .gap(px(6.))
        .rounded(px(10.))
        .bg(FILL_1)
        .child(icon(glyph, 18., TEXT_4))
        .child(div().mt(px(4.)).text_size(px(13.)).font_weight(FontWeight::MEDIUM).text_color(TEXT_2).child(title))
        .child(div().text_size(px(12.)).text_color(TEXT_3).child(text))
        .into_any_element()
}

fn seen_ago(t: i64) -> String {
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_millis() as i64);
    ago((now - t).max(0) as u64 / 1000)
}

/// Seconds before the newest reading each sample was taken.
fn ages(samples: &[Sample]) -> Vec<f32> {
    let newest = samples.last().map_or(0, |s| s.t);
    samples.iter().map(|s| (newest - s.t) as f32 / 1000.).collect()
}

fn metric_cards(s: &Stats, now: &Sample, samples: &[Sample], running: usize, live: bool) -> Div {
    let row = |a: Div, b: Div| div().flex().flex_wrap().gap(px(12.)).child(a).child(b);
    div()
        .flex()
        .flex_col()
        .gap(px(12.))
        .child(row(cpu_card(s, now, samples, running, live), memory_card(s, now, samples, running, live)))
        .child(row(disk_card(s, now, samples, live), network_card(s, now, samples, live)))
}

fn cpu_card(s: &Stats, now: &Sample, samples: &[Sample], running: usize, live: bool) -> Div {
    let level = Level::of(now.cpu);
    let values = samples.iter().map(|x| x.cpu).collect();
    let trace = Trace { values, color: level_color(level, TEXT_2).into(), fill: true };
    card(
        "CPU",
        format!("{} cores", s.cores),
        level,
        vec![
            figure(format!("{:.0}", now.cpu), "%", level_color(level, TEXT)).into_any_element(),
            status(cpu_line(now.cpu, running, s.cores), level).into_any_element(),
            scale_label("100%".into()).into_any_element(),
            timed(chart(vec![trace], ages(samples), 100., true), 120., live).into_any_element(),
        ],
    )
}

fn memory_card(s: &Stats, now: &Sample, samples: &[Sample], running: usize, live: bool) -> Div {
    let level = Level::of(now.mem_pct);
    let total = s.mem.total.max(1);
    let colors = [BLUE, TEXT_4, ORANGE, TEXT_3];
    let tint = |i: usize, cache: bool| if cache { Hsla::from(FILL_4) } else { colors[i.min(colors.len() - 1)].into() };
    let bar = div()
        .h(px(6.))
        .w_full()
        .flex()
        .gap(px(2.))
        .rounded(px(3.))
        .overflow_hidden()
        .bg(FILL_2)
        .children(s.mem.parts.iter().enumerate().map(|(i, p)| div().h_full().w(relative(p.bytes as f32 / total as f32)).bg(tint(i, p.cache))));
    let legend = div().flex().flex_wrap().gap_y(px(4.)).children(s.mem.parts.iter().enumerate().map(|(i, p)| {
        div()
            .w(relative(0.5))
            .pr(px(12.))
            .flex()
            .items_center()
            .gap(px(6.))
            .text_size(px(12.))
            .child(div().size(px(8.)).rounded(px(2.)).bg(tint(i, p.cache)))
            .child(div().flex_1().text_color(TEXT_2).child(p.name.clone()))
            .child(div().flex().items_baseline().gap(px(3.)).text_color(TEXT).child(gb(p.bytes)).child(div().text_size(px(11.)).text_color(TEXT_3).child("GB")))
    }));
    let values = samples.iter().map(|x| x.mem_pct).collect();
    let trace = Trace { values, color: level_color(level, TEXT_2).into(), fill: true };
    let pressure = match s.mem.pressure {
        Pressure::Unknown => None,
        p => {
            let (word, l) = match p {
                Pressure::High => ("High", Level::Busy),
                Pressure::Elevated => ("Elevated", Level::Busy),
                _ => ("Normal", Level::Normal),
            };
            Some(fact("Pressure", div().flex().items_center().gap(px(6.)).text_size(px(12.5)).text_color(TEXT).child(ui::dot(6., dot_color(l))).child(word)))
        }
    };
    let swap = (s.mem.swap_total > 0).then(|| fact("Swap", of(gb(s.mem.swap_used), gb(s.mem.swap_total))));
    let facts = (swap.is_some() || pressure.is_some()).then(|| div().flex().gap(px(12.)).children(swap).children(pressure));
    let used = div()
        .flex()
        .items_baseline()
        .gap(px(4.))
        .child(figure(gb(now.mem_used), "", level_color(level, TEXT)))
        .child(div().text_size(px(12.5)).text_color(TEXT_2).child(format!("/ {} GB", gb(s.mem.total))));
    card(
        "Memory",
        format!("{} GB", gb(s.mem.total)),
        level,
        [
            Some(used.into_any_element()),
            Some(status(mem_line(now, s.mem.total, running), level).into_any_element()),
            Some(bar.into_any_element()),
            Some(legend.into_any_element()),
            Some(timed(chart(vec![trace], ages(samples), 100., true), 36., live).into_any_element()),
            facts.map(IntoElement::into_any_element),
        ]
        .into_iter()
        .flatten()
        .collect(),
    )
}

fn pair(first: (String, &'static str, &'static str), second: (String, &'static str, &'static str), marks: [Div; 2]) -> Div {
    let [a, b] = marks;
    let one = |(value, unit, what): (String, &'static str, &'static str), mark: Div| {
        div()
            .flex()
            .items_baseline()
            .gap(px(5.))
            .child(div().self_center().child(mark))
            .child(div().text_size(px(26.)).line_height(px(32.)).font_weight(FontWeight::SEMIBOLD).text_color(TEXT).child(value))
            .child(div().text_size(px(12.5)).text_color(TEXT_2).child(if what.is_empty() { unit.to_string() } else { format!("{unit} {what}") }))
    };
    div().flex().flex_wrap().items_baseline().gap_x(px(16.)).child(one(first, a)).child(one(second, b))
}

fn disk_card(s: &Stats, now: &Sample, samples: &[Sample], live: bool) -> Div {
    let (line, level) = disk_line(&s.disk.volumes);
    let (r, ru) = rate(now.disk_read);
    let (w, wu) = rate(now.disk_write);
    let figures = pair((r, ru, "read"), (w, wu, "write"), [ui::dot(7., BLUE), ui::dot(7., ORANGE)]);
    let volumes = s.disk.volumes.iter().map(|v| {
        let l = Level::of(v.pct());
        div()
            .flex()
            .flex_col()
            .gap(px(4.))
            .child(
                div()
                    .flex()
                    .items_baseline()
                    .gap(px(6.))
                    .text_size(px(12.5))
                    .child(div().text_color(TEXT).font_weight(FontWeight::MEDIUM).child(v.name.clone()))
                    .child(div().flex_1().truncate().text_color(TEXT_3).child(v.mount.clone()))
                    .child(div().text_color(level_color(l, TEXT)).child(format!("{:.0}%", v.pct()))),
            )
            .child(
                div()
                    .h(px(4.))
                    .w_full()
                    .rounded(px(2.))
                    .bg(FILL_2)
                    .child(div().h_full().rounded(px(2.)).w(relative(v.pct() / 100.)).bg(level_color(l, TEXT_4))),
            )
            .child(div().text_size(px(11.5)).text_color(TEXT_2).child(format!("{} used \u{b7} {} free", size(v.used), size(v.total.saturating_sub(v.used)))))
    });
    let reads: Vec<f32> = samples.iter().map(|x| x.disk_read as f32).collect();
    let writes: Vec<f32> = samples.iter().map(|x| x.disk_write as f32).collect();
    let max = top(&[&reads, &writes], 1e6);
    let (m, mu) = rate(max as f64);
    let traces = vec![Trace { values: reads, color: BLUE.into(), fill: false }, Trace { values: writes, color: ORANGE.into(), fill: false }];
    let count = s.disk.volumes.len();
    card(
        "Disk",
        if count == 1 { "1 volume".into() } else { format!("{count} volumes") },
        level,
        std::iter::once(figures.into_any_element())
            .chain((!line.is_empty()).then(|| status(line, level).into_any_element()))
            .chain(volumes.map(IntoElement::into_any_element))
            .chain([scale_label(format!("{m} {mu}")).into_any_element(), timed(chart(traces, ages(samples), max, false), 44., live).into_any_element()])
            .collect(),
    )
}

fn network_card(s: &Stats, now: &Sample, samples: &[Sample], live: bool) -> Div {
    let (d, du) = rate(now.net_down);
    let (u, uu) = rate(now.net_up);
    let arrow = |glyph: &'static str, color: Token| div().text_size(px(15.)).text_color(color).child(glyph);
    let figures = pair((d, du, ""), (u, uu, ""), [arrow("\u{2193}", BLUE), arrow("\u{2191}", ORANGE)]);
    let down: Vec<f32> = samples.iter().map(|x| x.net_down as f32).collect();
    let up: Vec<f32> = samples.iter().map(|x| x.net_up as f32).collect();
    let max = top(&[&down, &up], 1e6);
    let (m, mu) = rate(max as f64);
    let traces = vec![Trace { values: down, color: BLUE.into(), fill: true }, Trace { values: up, color: ORANGE.into(), fill: false }];
    let tailnet = (!s.net.tailnet.is_empty()).then(|| {
        div()
            .flex()
            .justify_between()
            .text_size(px(12.))
            .child(div().text_color(TEXT_3).child("Tailscale"))
            .child(div().font_family(MONO).text_color(TEXT).child(s.net.tailnet.clone()))
    });
    card(
        "Network",
        s.net.iface.clone(),
        Level::Normal,
        [
            Some(figures.into_any_element()),
            Some(div().text_size(px(12.)).text_color(TEXT_2).child(net_line(s)).into_any_element()),
            Some(scale_label(format!("{m} {mu}")).into_any_element()),
            Some(timed(chart(traces, ages(samples), max, false), 96., live).into_any_element()),
            tailnet.map(IntoElement::into_any_element),
        ]
        .into_iter()
        .flatten()
        .collect(),
    )
}

/// A row's buttons, as wide in every row so their meters line up.
pub(in crate::settings) fn actions_column() -> Div {
    div().flex_none().w(px(132.)).flex().justify_end().items_center()
}

/// `CPU      37%` over a bar filled as far, the bar coloured past its threshold.
fn meter(label: &'static str, w: f32, value: Div, pct: f32, level: Level) -> Div {
    let bar = div().h_full().rounded(px(1.5)).w(relative(pct.clamp(0., 100.) / 100.)).bg(level_color(level, TEXT_3));
    div()
        .flex_none()
        .w(px(w))
        .flex()
        .flex_col()
        .gap(px(5.))
        .child(div().flex().items_baseline().justify_between().child(div().text_size(px(11.)).text_color(TEXT_3).child(label)).child(value))
        .child(div().h(px(3.)).w_full().rounded(px(1.5)).bg(FILL_2).child(bar))
}

impl Settings {
    /// A row's CPU and RAM meters and its agents, from the newest reading of a host online; nothing without one.
    pub(in crate::settings) fn row_meters(&self, id: &str, online: bool, running: usize) -> Option<Div> {
        let series = self.monitor.watch.series.get(id).filter(|_| online)?;
        let (latest, now) = (series.latest()?, series.now()?);
        let (cpu, mem) = (Level::of(now.cpu), Level::of(now.mem_pct));
        let cpu_value = div().text_color(level_color(cpu, TEXT)).child(format!("{:.0}%", now.cpu));
        let mem_value = div()
            .flex()
            .items_baseline()
            .child(div().text_color(level_color(mem, TEXT)).child(gb(now.mem_used)))
            .child(div().text_size(px(11.)).text_color(TEXT_3).child(format!("/{} GB", gb(latest.mem.total))));
        let agents = div()
            .flex_none()
            .w(px(60.))
            .flex()
            .items_baseline()
            .gap(px(4.))
            .child(div().text_size(px(11.)).text_color(TEXT_3).child("Agents"))
            .child(div().text_color(TEXT).child(running.to_string()));
        let meters = div()
            .flex_none()
            .flex()
            .items_start()
            .gap(px(12.))
            .text_size(px(12.5))
            .whitespace_nowrap()
            .child(meter("CPU", 108., cpu_value, now.cpu, cpu))
            .child(meter("RAM", 120., mem_value, now.mem_pct, mem))
            .child(agents);
        Some(meters)
    }

    /// A row's second line from what the host reported, or `None` to keep its link's own: when an offline host was last
    /// heard from, why a pocketd too old has no readings, or what the machine is.
    pub(in crate::settings) fn reading_line(&self, id: &str, online: bool, version: Option<&str>) -> Option<String> {
        let watch = &self.monitor.watch;
        let latest = watch.series.get(id).and_then(Series::latest);
        if !online {
            return latest.map(|s| format!("Offline \u{b7} last seen {} ago", seen_ago(s.t)));
        }
        if watch.reach.get(id).is_some_and(|r| !r.stats) {
            return Some(too_old(version));
        }
        latest.and_then(|s| live_line(id == super::THIS_MAC, s))
    }
}
