use super::glyph::{glyph, label};
use super::logic::{Filter, Stats, columns, duration_text, feed, stamp, stats, trigger_text};
use super::parts::{card, grid, heading, small};
use super::{Automations, AutomationsEvent};
use crate::util::{ago_long, now_ms};
use agents::Decision;
use agents::automations::Run;
use chrono::Local;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use std::sync::Arc;
use theme::*;
use ui::Variant;

/// The least a card narrows to before the grid drops a column.
const CARD_MIN: f32 = 330.;

impl Automations {
    /// The page once there are automations: the tiles, what waits on the user, the cards, unused starters, then the runs.
    pub(super) fn overview(&mut self, width: f32, cx: &mut Context<Self>) -> Vec<AnyElement> {
        let now = now_ms();
        let data = Arc::clone(&self.data);
        let ran = !data.runs.is_empty();
        let mut body = Vec::new();
        if ran {
            body.push(self.tiles(stats(&data.items, &data.runs, now), cx).into_any_element());
        }
        body.extend(data.waiting().enumerate().map(|(i, r)| self.need_card(i, r, cx).into_any_element()));
        let cols = columns(width, CARD_MIN);
        for active in [true, false] {
            let group: Vec<usize> = (0..data.items.len()).filter(|&i| data.items[i].enabled == active).collect();
            if group.is_empty() {
                continue;
            }
            body.push(heading(if active { "Active" } else { "Paused" }, group.len()).into_any_element());
            body.push(grid(cols).children(group.into_iter().map(|i| self.card(i, &data.items[i], now, cx))).into_any_element());
        }
        body.extend(self.shelf(width, cx).map(IntoElement::into_any_element));
        if ran {
            body.push(self.feed(now, cx).into_any_element());
        }
        body
    }

    fn name_of(&self, id: &str) -> String {
        self.data.items.iter().find(|a| a.id == id).map(|a| a.name.clone()).unwrap_or_default()
    }

    fn tiles(&self, s: Stats, cx: &mut Context<Self>) -> Div {
        let tile = |key: &str, value: Div| {
            card()
                .py(px(11.))
                .px(px(14.))
                .flex()
                .flex_col()
                .gap(px(3.))
                .child(div().text_size(px(12.)).text_color(TEXT_3).child(key.to_string()))
                .child(value.flex().items_baseline().gap(px(6.)).text_size(px(19.)).line_height(px(24.)).font_weight(FontWeight::SEMIBOLD))
        };
        let count = |n: usize, warn: Token| div().when(n > 0, |d| d.text_color(warn)).child(n.to_string());
        let pick = |id: &'static str, filter: Filter, tile: Div| {
            let on = self.filter.as_ref() == Some(&filter);
            tile.id(id)
                .cursor_pointer()
                .hover(|d| d.bg(FILL_2))
                .when(on, |d| d.shadow(vec![ui::ring(SEPARATOR, 1.)]))
                .on_click(cx.listener(move |this, _: &ClickEvent, _, cx| this.pick_filter(filter.clone(), cx)))
        };
        let of = div().text_size(px(12.)).font_weight(FontWeight::NORMAL).text_color(TEXT_3).child(format!("of {}", s.total));
        div()
            .grid()
            .grid_cols(4)
            .gap(px(10.))
            .mb(px(16.))
            .child(tile("Active", div().child(s.active.to_string()).child(of)))
            .child(tile("Runs · 7 days", div().child(s.week.to_string())))
            .child(pick("tile-failed", Filter::Failed, tile("Failed · 7 days", count(s.failed, FAILED))))
            .child(pick("tile-waiting", Filter::Waiting, tile("Needs you", count(s.waiting, WAITING_TEXT))))
    }

    /// A run waiting on the user, with the answers it takes here.
    fn need_card(&self, i: usize, run: &Run, cx: &mut Context<Self>) -> Div {
        let name = self.name_of(&run.automation_id);
        let ask = self.run_ask(run, format!("{name} paused until you answer"));
        let agent = run.agent_id.clone();
        let open = (!agent.is_empty()).then(|| {
            small(("need-open", i), Variant::Secondary, None, "Open")
                .on_click(cx.listener(move |this, _: &ClickEvent, _, cx| this.open_run_session(&agent, cx)))
        });
        let answers = self.pending_of(run).map(|p| {
            let (deny, allow) = (p.request_id.clone(), p.request_id.clone());
            [
                small(("need-deny", i), Variant::Secondary, None, "Deny").on_click(
                    cx.listener(move |_, _: &ClickEvent, _, cx| cx.emit(AutomationsEvent::Resolve { request: deny.clone(), decision: Decision::Deny })),
                ),
                small(("need-allow", i), Variant::Primary, None, "Allow once").bg(WAITING).text_color(ON_WAITING).on_click(
                    cx.listener(move |_, _: &ClickEvent, _, cx| cx.emit(AutomationsEvent::Resolve { request: allow.clone(), decision: Decision::Allow })),
                ),
            ]
        });
        div()
            .mb(px(12.))
            .py(px(12.))
            .px(px(14.))
            .flex()
            .items_center()
            .gap(px(12.))
            .rounded(px(12.))
            .bg(WAITING_BG)
            .child(icon("warning", 16., WAITING_TEXT))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .text_size(px(13.))
                    .line_height(px(19.))
                    .child(
                        div()
                            .flex()
                            .gap(px(6.))
                            .child(div().font_weight(FontWeight::SEMIBOLD).child(name))
                            .child(div().text_color(TEXT_3).child(format!("· {}", ago_long(run.started_at, now_ms())))),
                    )
                    .child(ask),
            )
            .children(open)
            .children(answers.into_iter().flatten())
    }

    fn feed(&self, now: i64, cx: &mut Context<Self>) -> Div {
        let runs = feed(&self.data.runs, self.filter.as_ref(), now);
        let chip = self.filter.as_ref().map(|f| {
            let name = match f {
                Filter::Automation(id) => self.name_of(id),
                Filter::Failed => "Failed".into(),
                Filter::Waiting => "Needs you".into(),
            };
            div()
                .h(px(26.))
                .pl(px(10.))
                .pr(px(4.))
                .flex()
                .items_center()
                .gap(px(6.))
                .rounded(px(13.))
                .bg(FILL_3)
                .text_size(px(12.5))
                .font_weight(FontWeight::MEDIUM)
                .text_color(TEXT)
                .child(name)
                .child(
                    div()
                        .id("feed-filter-clear")
                        .size(px(18.))
                        .flex()
                        .items_center()
                        .justify_center()
                        .rounded(px(9.))
                        .cursor_pointer()
                        .hover(|d| d.bg(FILL_4))
                        .child(icon("x", 10., TEXT_2))
                        .on_click(cx.listener(|this, _: &ClickEvent, _, cx| {
                            this.filter = None;
                            cx.notify();
                        })),
                )
        });
        let head = div()
            .flex()
            .items_center()
            .gap(px(8.))
            .h(px(26.))
            .mt(px(4.))
            .mb(px(10.))
            .text_size(px(13.))
            .font_weight(FontWeight::SEMIBOLD)
            .text_color(TEXT_2)
            .child("Recent runs")
            .children(chip);
        let rows = if runs.is_empty() {
            vec![div().p(px(22.)).flex().justify_center().text_size(px(13.)).text_color(TEXT_3).child("No runs match.")]
        } else {
            runs.into_iter().enumerate().map(|(i, r)| self.feed_row(i, r, now, cx)).collect()
        };
        div().flex().flex_col().child(head).child(card().overflow_hidden().children(rows))
    }

    fn feed_row(&self, i: usize, r: &Run, now: i64, cx: &mut Context<Self>) -> Div {
        let name = self.name_of(&r.automation_id);
        let note = [&r.summary, &r.why].into_iter().find(|t| !t.is_empty()).cloned().unwrap_or_else(|| label(r.status).to_string());
        let why = (!r.summary.is_empty() && !r.why.is_empty()).then(|| r.why.clone());
        let agent = r.agent_id.clone();
        let open = (!agent.is_empty()).then(|| {
            div()
                .id(("feed-open", i))
                .flex()
                .items_center()
                .gap(px(4.))
                .cursor_pointer()
                .text_size(px(12.5))
                .font_weight(FontWeight::MEDIUM)
                .text_color(ACCENT_LINK)
                .child("Open")
                .child(icon("external", 12., ACCENT_LINK))
                .on_click(cx.listener(move |this, _: &ClickEvent, _, cx| this.open_run_session(&agent, cx)))
        });
        div()
            .py(px(11.))
            .pr(px(14.))
            .pl(px(16.))
            .flex()
            .items_start()
            .gap(px(14.))
            .when(i > 0, |d| d.border_t(px(0.5)).border_color(HAIRLINE))
            .child(div().w(px(18.)).flex_none().pt(px(1.)).child(glyph(r.status, 14., ("feed-glyph", i))))
            .child(
                div()
                    .w(px(170.))
                    .min_w(px(60.))
                    .flex()
                    .flex_col()
                    .gap(px(2.))
                    .child(div().truncate().text_size(px(13.)).font_weight(FontWeight::SEMIBOLD).child(name))
                    .child(div().truncate().text_size(px(12.)).text_color(TEXT_3).child(trigger_text(r, &Local))),
            )
            .child(
                div()
                    .flex_1()
                    .min_w(px(100.))
                    .flex()
                    .flex_col()
                    .gap(px(2.))
                    .text_size(px(12.5))
                    .line_height(px(18.))
                    .child(div().line_clamp(2).text_color(TEXT_2).child(note))
                    .children(why.map(|w| div().text_color(TEXT_3).child(w))),
            )
            .child(
                div()
                    .w(px(120.))
                    .min_w(px(60.))
                    .overflow_hidden()
                    .whitespace_nowrap()
                    .flex()
                    .flex_col()
                    .items_end()
                    .gap(px(2.))
                    .text_size(px(12.))
                    .text_color(TEXT_3)
                    .child(stamp(r.started_at, now, &Local))
                    .child(duration_text(r.started_at, r.finished_at)),
            )
            .child(div().w(px(56.)).flex_none().flex().justify_end().children(open))
    }
}
