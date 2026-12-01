use super::logic::Col;
use super::row::{col_icon, sm_button, state_glyph};
use super::{Activity, ActivityEvent, HEAD_HEIGHT};
use gpui_kit::*;
use theme::*;

impl Activity {
    /// A group's head: a click folds it; an empty one stays folded. Done offers Mark all seen once it holds more than one.
    pub(super) fn activity_head(&self, col: Col, cx: &mut Context<Self>) -> AnyElement {
        let count = self.grouped.columns[col as usize].len();
        let open = count > 0 && !self.folded.contains(&col);
        let (name, color) = col_icon(col);
        let toggle = div()
            .id(("activity-head", col as usize))
            .h(px(28.))
            .pr(px(6.))
            .flex()
            .flex_none()
            .items_center()
            .gap(px(8.))
            .rounded(px(8.))
            .cursor_pointer()
            .text_size(px(13.))
            .line_height(px(18.))
            .font_weight(FontWeight::SEMIBOLD)
            .text_color(if count > 0 { TEXT } else { TEXT_2 })
            .child(state_glyph(name, color, 14., col == Col::Working && count > 0))
            .child(col.name())
            .child(div().text_size(px(12.)).line_height(px(16.)).font_weight(FontWeight::NORMAL).text_color(TEXT_2).child(count.to_string()))
            .child(icon(if open { "chevron-down" } else { "chevron-right" }, 12., TEXT_3))
            .on_click(cx.listener(move |this, _: &ClickEvent, _, cx| {
                cx.stop_propagation();
                this.fold(col, cx);
            }));
        let mark_all = (col == Col::Done && count > 1).then(|| {
            sm_button("activity-seen-all".into(), Some("check"), "Mark all seen", false).on_click(cx.listener(move |this, _: &ClickEvent, _, cx| {
                cx.stop_propagation();
                cx.emit(ActivityEvent::SeenAll(this.grouped.ids(col)));
            }))
        });
        div()
            .w_full()
            .h(px(HEAD_HEIGHT))
            .pl(px(16.))
            .pr(px(12.))
            .flex()
            .items_center()
            .gap(px(8.))
            .bg(FILL_1)
            .border_b_1()
            .border_color(SEPARATOR)
            .child(toggle)
            .child(div().min_w_0().truncate().text_size(px(12.)).line_height(px(16.)).text_color(TEXT_2).child(col.hint()))
            .child(div().flex_1())
            .children(mark_all)
            .into_any_element()
    }
}
