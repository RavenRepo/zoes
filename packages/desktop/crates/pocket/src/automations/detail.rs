use super::Automations;
use super::glyph::{glyph, label, tone};
use super::logic::{columns, duration_text, feed, stamp, trigger_text};
use super::overview::CARD_MIN;
use super::parts::{card, grid};
use crate::util::now_ms;
use agents::automations::Run;
use chrono::Local;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use std::sync::Arc;
use theme::*;

impl Automations {
    /// Automation `i`'s own page: what waits on the user from it, its card, then its recent runs.
    pub(super) fn detail(&mut self, i: usize, width: f32, cx: &mut Context<Self>) -> Vec<AnyElement> {
        let now = now_ms();
        let data = Arc::clone(&self.data);
        let auto = &data.items[i];
        let mut body: Vec<AnyElement> =
            data.waiting().filter(|r| r.automation_id == auto.id).enumerate().map(|(n, r)| self.need_card(n, r, cx).into_any_element()).collect();
        body.push(grid(columns(width, CARD_MIN)).mb(px(20.)).child(self.card(i, auto, now, cx)).into_any_element());
        body.push(self.feed(&auto.id, now, cx).into_any_element());
        body
    }

    fn feed(&self, id: &str, now: i64, cx: &mut Context<Self>) -> Div {
        let runs = feed(&self.data.runs, id);
        let head =
            div().h(px(26.)).mb(px(10.)).flex().items_center().text_size(px(13.)).font_weight(FontWeight::SEMIBOLD).text_color(TEXT_2).child("Recent runs");
        let rows = if runs.is_empty() {
            vec![div().p(px(22.)).flex().justify_center().text_size(px(13.)).text_color(TEXT_3).child("No runs yet.")]
        } else {
            runs.into_iter().enumerate().map(|(i, r)| self.feed_row(i, r, now, cx)).collect()
        };
        div().flex().flex_col().child(head).child(card().overflow_hidden().children(rows))
    }

    fn feed_row(&self, i: usize, r: &Run, now: i64, cx: &mut Context<Self>) -> Div {
        let note = [&r.summary, &r.why].into_iter().find(|t| !t.is_empty()).cloned();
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
                    .child(div().truncate().text_size(px(13.)).font_weight(FontWeight::SEMIBOLD).text_color(tone(r.status)).child(label(r.status)))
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
                    .children(note.map(|n| div().line_clamp(2).text_color(TEXT_2).child(n)))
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
