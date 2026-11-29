use super::logic::GAP;
use super::{Automations, Menu};
use crate::desktop::chrome::pill;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use theme::*;

pub fn card() -> Div {
    div().rounded(px(12.)).bg(SURFACE).shadow(ui::row_shadow())
}

/// A small heading over `body`.
pub fn section(label: &str, body: impl IntoElement) -> Div {
    div()
        .flex()
        .flex_col()
        .gap(px(8.))
        .child(div().pl(px(4.)).text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(TEXT_3).child(label.to_string()))
        .child(body)
}

/// Equal-width choices in a tray; `roomy` is the larger one the trigger card uses.
pub fn segmented(
    id: &'static str,
    labels: &[&'static str],
    selected: usize,
    roomy: bool,
    on: fn(&mut Automations, usize, &mut Context<Automations>),
    cx: &mut Context<Automations>,
) -> Div {
    let (pad, h, gutter, inner, outer, size) = if roomy { (3., 26., 12., 8., 11., 12.5) } else { (2., 24., 9., 7., 9., 12.) };
    div().flex().flex_none().p(px(pad)).gap(px(2.)).rounded(px(outer)).bg(FILL_3).children(labels.iter().enumerate().map(|(i, label)| {
        div()
            .id((id, i))
            .h(px(h))
            .px(px(gutter))
            .flex()
            .items_center()
            .rounded(px(inner))
            .cursor_pointer()
            .whitespace_nowrap()
            .text_size(px(size))
            .when(i == selected, |d| d.bg(SURFACE).shadow(ui::row_shadow()).text_color(TEXT).font_weight(FontWeight::SEMIBOLD))
            .when(i != selected, |d| d.text_color(TEXT_2).font_weight(FontWeight::MEDIUM))
            .child(*label)
            .on_click(cx.listener(move |this, _: &ClickEvent, _, cx| on(this, i, cx)))
    }))
}

/// "parent › title".
pub fn crumbs(parent: &str, title: impl IntoElement) -> Div {
    div()
        .flex_1()
        .min_w_0()
        .flex()
        .items_center()
        .gap(px(6.))
        .child(div().flex_none().text_color(TEXT_3).child(parent.to_string()))
        .child(icon("chevron-right", 12., TEXT_4))
        .child(div().min_w_0().truncate().font_weight(FontWeight::SEMIBOLD).child(title))
}

/// A button in a card's row: a bar pill, smaller.
pub fn small(id: impl Into<ElementId>, v: ui::Variant, icon: Option<&str>, label: &str) -> Stateful<Div> {
    pill(id, v, icon, label).h(px(26.)).px(px(10.)).gap(px(5.)).text_size(px(12.5))
}

/// A group's heading: its name, then how many it holds.
pub fn heading(label: &str, count: usize) -> Div {
    div()
        .flex()
        .items_center()
        .gap(px(8.))
        .mb(px(10.))
        .text_size(px(13.))
        .font_weight(FontWeight::SEMIBOLD)
        .text_color(TEXT_2)
        .child(label.to_string())
        .child(div().font_weight(FontWeight::NORMAL).text_color(TEXT_4).child(count.to_string()))
}

/// Cards laid `cols` across, `GAP` apart.
pub fn grid(cols: u16) -> Div {
    div().grid().grid_cols(cols).gap(px(GAP)).mb(px(24.))
}

impl Automations {
    pub(super) fn menu_toggle(&self, button: Stateful<Div>, menu: Menu, open: bool, cx: &mut Context<Self>) -> Stateful<Div> {
        ui::popover_trigger(button, open, cx.listener(move |this, _: &MouseDownEvent, _, cx| this.toggle_menu(menu, cx)))
    }

    /// The editor's scrolling column: centred, 760 wide, `gap` between blocks.
    pub(super) fn detail_body(&self, id: &'static str, gap: f32, body: impl IntoIterator<Item = AnyElement>) -> Stateful<Div> {
        div()
            .id(id)
            .flex_1()
            .min_h_0()
            .overflow_y_scroll()
            .child(div().max_w(px(760.)).mx_auto().pt(px(28.)).px(px(32.)).pb(px(48.)).flex().flex_col().gap(px(gap)).children(body))
    }
}
