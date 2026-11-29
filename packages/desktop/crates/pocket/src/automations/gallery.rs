use super::Automations;
use super::logic::{columns, when_label};
use super::parts::{card, grid, heading, small};
use super::starters::{Category, STARTERS, in_category, unused};
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use theme::*;
use ui::Variant;

/// The least a starter card narrows to before the grid drops a column.
const STARTER_MIN: f32 = 260.;
/// How many unused starters the shelf under the cards lists until "Show all".
const SHELF: usize = 4;

fn tint(c: Category) -> Token {
    match c {
        Category::Reviews => GOAL_TEXT,
        Category::CodeHealth => SUCCESS_TEXT,
        Category::Releases => MERGED,
        Category::Housekeeping => WAITING_TEXT,
    }
}

impl Automations {
    /// The page before any automation exists: what one is, then the starters to begin from.
    pub(super) fn gallery(&mut self, width: f32, cx: &mut Context<Self>) -> Vec<AnyElement> {
        let hero = div()
            .max_w(px(640.))
            .mx_auto()
            .pt(px(30.))
            .pb(px(22.))
            .flex()
            .flex_col()
            .items_center()
            .child(icon("bolt", 22., TEXT_2))
            .child(div().mt(px(12.)).mb(px(8.)).text_size(px(22.)).font_weight(FontWeight::BOLD).child("Put an agent on a schedule"))
            .child(div().text_center().text_size(px(13.5)).line_height(px(21.)).text_color(TEXT_2).child(
                "An automation starts an agent in one of your projects at a set time, or when a webhook is called. Each run is a session you can open and answer. Pick a starter to begin; you can change everything after.",
            ));
        let tabs = div()
            .flex()
            .justify_center()
            .gap(px(4.))
            .mb(px(16.))
            .child(self.category_tab(None, cx))
            .children(Category::ALL.map(|c| self.category_tab(Some(c), cx)));
        let scratch = div()
            .id("starter-scratch")
            .min_h(px(150.))
            .p(px(14.))
            .flex()
            .flex_col()
            .justify_center()
            .gap(px(6.))
            .rounded(px(13.))
            .border_1()
            .border_color(SEPARATOR)
            .cursor_pointer()
            .hover(|d| d.bg(FILL_1))
            .child(icon("plus", 18., TEXT_2))
            .child(div().text_size(px(14.)).font_weight(FontWeight::SEMIBOLD).child("Start from scratch"))
            .child(div().text_size(px(12.5)).text_color(TEXT_2).child("Write the prompt and pick the trigger yourself."))
            .on_click(cx.listener(|this, _: &ClickEvent, window, cx| this.edit(None, window, cx)));
        let cards = grid(columns(width, STARTER_MIN)).children(in_category(self.category).into_iter().map(|i| self.starter_card(i, cx))).child(scratch);
        vec![hero.into_any_element(), tabs.into_any_element(), cards.into_any_element()]
    }

    fn category_tab(&self, category: Option<Category>, cx: &mut Context<Self>) -> Stateful<Div> {
        let on = self.category == category;
        let name = category.map_or("All", Category::label);
        let count = category.map(|c| in_category(Some(c)).len());
        div()
            .id(("starter-category", category.map_or(0, |c| c as usize + 1)))
            .h(px(28.))
            .px(px(12.))
            .flex()
            .items_center()
            .gap(px(4.))
            .rounded(px(14.))
            .cursor_pointer()
            .text_size(px(12.5))
            .font_weight(FontWeight::MEDIUM)
            .when(on, |d| d.bg(FILL_4).text_color(TEXT))
            .when(!on, |d| d.text_color(TEXT_2).hover(|d| d.bg(FILL_2)))
            .child(name)
            .children(count.map(|n| div().text_color(TEXT_4).child(n.to_string())))
            .on_click(cx.listener(move |this, _: &ClickEvent, _, cx| {
                this.category = category;
                cx.notify();
            }))
    }

    fn starter_card(&self, i: usize, cx: &mut Context<Self>) -> Div {
        let s = &STARTERS[i];
        let color = tint(s.category);
        let top = div()
            .flex()
            .items_center()
            .gap(px(11.))
            .child(div().size(px(32.)).flex_none().flex().items_center().justify_center().rounded(px(9.)).bg(FILL_3).child(icon(s.icon, 16., color)))
            .child(
                div()
                    .min_w_0()
                    .child(div().truncate().text_size(px(14.)).font_weight(FontWeight::SEMIBOLD).child(s.title))
                    .child(div().mt(px(1.)).text_size(px(11.5)).font_weight(FontWeight::MEDIUM).text_color(color).child(s.category.label())),
            );
        let foot = div()
            .mt_auto()
            .flex()
            .items_center()
            .gap(px(6.))
            .text_size(px(12.))
            .text_color(TEXT_3)
            .child(icon("clock", 12., TEXT_3))
            .child(div().min_w_0().truncate().child(when_label(&s.schedule())))
            .child(
                div().ml_auto().child(
                    small(("starter-use", i), Variant::Secondary, None, "Use")
                        .on_click(cx.listener(move |this, _: &ClickEvent, window, cx| this.use_starter(i, window, cx))),
                ),
            );
        card()
            .min_h(px(150.))
            .p(px(14.))
            .rounded(px(13.))
            .flex()
            .flex_col()
            .gap(px(9.))
            .child(top)
            .child(div().line_clamp(2).text_size(px(12.5)).line_height(px(18.)).text_color(TEXT_2).child(s.blurb))
            .child(foot)
    }

    /// Under the cards, the starters no automation is named after yet.
    pub(super) fn shelf(&self, width: f32, cx: &mut Context<Self>) -> Option<Div> {
        let left = unused(&self.data.items);
        if left.is_empty() {
            return None;
        }
        let more = (left.len() > SHELF).then(|| {
            ui::link("starters-all", if self.all_starters { "Show fewer" } else { "Show all" })
                .ml_auto()
                .text_size(px(12.5))
                .font_weight(FontWeight::NORMAL)
                .text_color(ACCENT_LINK)
                .on_click(cx.listener(|this, _: &ClickEvent, _, cx| {
                    this.all_starters = !this.all_starters;
                    cx.notify();
                }))
        });
        let shown = if self.all_starters { left.len() } else { SHELF };
        let cards = left.iter().take(shown).map(|&i| self.starter_card(i, cx)).collect::<Vec<_>>();
        Some(div().child(heading("Starters", left.len()).children(more)).child(grid(columns(width, STARTER_MIN)).children(cards)))
    }

    /// Opens the editor on a new automation filled in from starter `i`.
    pub(crate) fn use_starter(&mut self, i: usize, window: &mut Window, cx: &mut Context<Self>) {
        self.edit(None, window, cx);
        let f = &mut self.form;
        f.v.fill(&STARTERS[i]);
        f.load(window, cx);
    }
}
