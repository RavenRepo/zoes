use super::Automations;
use crate::desktop::chrome::pill;
use gpui_kit::*;
use ui::Variant;

/// The widest the page's column grows, and its padding either side.
const PAGE_WIDTH: f32 = 1180.;
const PAGE_PAD: f32 = 28.;

impl Render for Automations {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        if self.form.open {
            return self.editor_body(cx).into_any_element();
        }
        if !self.data.loaded {
            return div().flex_1().into_any_element();
        }
        let width = (f32::from(window.viewport_size().width) - self.side.beside).min(PAGE_WIDTH) - 2. * PAGE_PAD;
        let body = if self.data.items.is_empty() { self.gallery(width, cx) } else { self.overview(width, cx) };
        div()
            .id("automations-page")
            .flex_1()
            .min_h_0()
            .overflow_y_scroll()
            .child(div().max_w(px(PAGE_WIDTH)).mx_auto().pt(px(22.)).px(px(PAGE_PAD)).pb(px(64.)).flex().flex_col().children(body))
            .into_any_element()
    }
}

impl Automations {
    pub(crate) fn bar(&mut self, cx: &mut Context<Self>) -> Option<(Div, Div)> {
        if self.form.open {
            return Some(self.editor_bar(cx));
        }
        if !self.data.loaded {
            return None;
        }
        let title = div().flex_1().min_w_0().font_weight(FontWeight::SEMIBOLD).child("Automations");
        let new = if self.data.items.is_empty() {
            pill("automations-scratch", Variant::Secondary, Some("plus"), "Start from scratch")
        } else {
            pill("automations-new", Variant::Primary, Some("plus"), "New automation")
        };
        let right = div().flex().items_center().child(new.on_click(cx.listener(|this, _: &ClickEvent, window, cx| this.edit(None, window, cx))));
        Some((title, right))
    }
}
