use super::logic::values;
use super::{Activity, ActivityEvent, Menu};
use crate::desktop::chrome::popup_closing;
use gpui_kit::component::input::Input;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use theme::*;
use ui::value_row;

impl Activity {
    pub(crate) fn filters(&self, cx: &mut Context<Self>) -> Div {
        let search = div()
            .w(px(220.))
            .h(px(32.))
            .px(px(12.))
            .flex()
            .items_center()
            .gap(px(8.))
            .rounded(px(16.))
            .bg(FILL_3)
            .child(icon("search", 14., TEXT_2))
            .child(div().flex_1().min_w_0().text_size(px(13.)).child(Input::new(&self.search).appearance(false).p_0()));
        div().flex().items_center().gap(px(8.)).child(search).children(Menu::ALL.map(|menu| self.activity_filter_chip(menu, cx)))
    }

    fn activity_filter_chip(&self, menu: Menu, cx: &mut Context<Self>) -> Div {
        let open = self.menu == Some(menu);
        let picked = self.filters.picks(menu).len();
        let text = if picked == 0 { menu.label().to_string() } else { format!("{} · {picked}", menu.label()) };
        let chip = ui::popover_trigger(
            ui::button(("activity-filter-chip", menu as usize), ui::Variant::Secondary, None, text).when(open || picked > 0, |d| d.bg(FILL_4)).child(icon(
                "chevron-down",
                12.,
                TEXT_2,
            )),
            open,
            cx.listener(move |_, _: &MouseDownEvent, _, cx| cx.emit(ActivityEvent::OpenMenu(menu))),
        );
        div().relative().child(chip).when(open, |d| d.child(self.activity_filter_menu(menu, cx)))
    }

    fn activity_filter_menu(&self, menu: Menu, cx: &mut Context<Self>) -> Div {
        let rows: Vec<_> = values(&self.grouped.items, menu)
            .into_iter()
            .enumerate()
            .map(|(i, (value, count))| {
                let on = self.filters.picks(menu).contains(&value);
                let (lead, name) = match menu {
                    Menu::Project => (icon("folder", 13., TEXT_3).into_any_element(), self.name_of(&value)),
                    Menu::Agent => (theme::provider_icon(&value, 12., TEXT_2).into_any_element(), self.name_of(&value)),
                    Menu::Host => (icon("server", 13., TEXT_3).into_any_element(), self.name_of(&value)),
                };
                value_row(("activity-filter", i), on, lead, &name, count).on_click(cx.listener(move |this, _: &ClickEvent, _, cx| {
                    this.filters.toggle(menu, &value);
                    cx.emit(ActivityEvent::Changed);
                    cx.notify();
                }))
            })
            .collect();
        let popup = popup_closing("activity-filter-menu", 260., cx.listener(|_, _: &MouseDownEvent, _, cx| cx.emit(ActivityEvent::CloseMenus)));
        ui::dropdown_right(36., ui::menu_in("activity-filter-in", popup.children(rows)))
    }

    fn name_of(&self, value: &str) -> String {
        self.side.names.get(value).cloned().unwrap_or_else(|| value.to_string())
    }
}
