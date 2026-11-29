use crate::desktop::Desktop;
use crate::desktop::chrome::{HEADER, Layout, Overlay, RAIL, Screen, drag_area};
use crate::desktop::pages;
use crate::inbox::{Inbox, hung};
use crate::spaces::switcher::Switcher;
use gpui_kit::component::tooltip::Tooltip;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use theme::*;

/// A button on the global rail, larger than the panel rail's so its selection reads from across the window.
pub(crate) const NAV_SLOT: f32 = 36.;

pub(crate) fn rail_slot(id: impl Into<ElementId>, active: bool) -> Stateful<Div> {
    slot(id, active, 32.)
}

pub(crate) fn slot(id: impl Into<ElementId>, active: bool, side: f32) -> Stateful<Div> {
    ui::control(div().id(id))
        .relative()
        .size(px(side))
        .flex()
        .flex_none()
        .items_center()
        .justify_center()
        .rounded(px(side / 4.))
        .cursor_pointer()
        .when(active, |d| d.bg(FILL_3))
        .when(!active, |d| d.hover(|s| s.bg(FILL_2)))
}

pub(crate) fn rail_button(id: impl Into<ElementId>, name: &str, active: bool) -> Stateful<Div> {
    button(id, name, active, 32.)
}

fn button(id: impl Into<ElementId>, name: &str, active: bool, side: f32) -> Stateful<Div> {
    slot(id, active, side).child(icon(name, if side > 32. { 18. } else { 17. }, if active { TEXT } else { TEXT_2 }))
}

fn nav_button(id: impl Into<ElementId>, name: &str, active: bool) -> Stateful<Div> {
    button(id, name, active, NAV_SLOT)
}

pub(crate) fn tipped(button: Stateful<Div>, tip: impl Into<SharedString>) -> Stateful<Div> {
    let tip = tip.into();
    button.tooltip(move |window, cx| Tooltip::new(tip.clone()).build(window, cx))
}

fn search_button(id: &'static str, open: bool, keys: &str) -> Stateful<Div> {
    tipped(nav_button(id, "search", open), format!("Search all machines{keys}"))
}

pub(crate) fn inbox_button(
    id: &'static str,
    side: f32,
    unseen: usize,
    open: bool,
    press: impl Fn(&MouseDownEvent, &mut Window, &mut App) + 'static,
) -> Stateful<Div> {
    let button = tipped(button(id, "inbox", open, side), "Inbox").when(unseen > 0, |d| d.child(ui::count_badge(unseen).top(px(-3.)).right(px(-3.))));
    ui::popover_trigger(button, open, press)
}

pub(crate) enum RailEvent {
    ToggleSidebar,
    Palette,
    Inbox,
    Page(Screen),
    AddHost,
    Settings,
}

impl EventEmitter<RailEvent> for Rail {}

#[derive(PartialEq)]
pub(crate) struct RailFrame {
    pub(crate) aside: bool,
    /// The space's theme washes the window; the rail sits straight on it.
    pub(crate) washed: bool,
    pub(crate) unwashing: Option<u64>,
    /// The sidebar toggle, search and the inbox, here on Settings, which has no sidebar to hold them.
    pub(crate) tools: bool,
    /// Floating in the drawer, whose top strip holds only the traffic lights, unruled.
    pub(crate) drawer: bool,
    pub(crate) spaces: Entity<Switcher>,
    pub(crate) palette: bool,
    pub(crate) search_keys: String,
    pub(crate) unseen: usize,
    pub(crate) inbox: Option<Entity<Inbox>>,
    pub(crate) screen: Screen,
    pub(crate) pages: Vec<(&'static str, &'static str, Screen)>,
}

/// The global rail at the window's left in every layout but Focus: the sidebar toggle, what spans all machines, the
/// machines themselves, and Settings. It starts under the title bar, which runs across the window above it.
#[derive(Default)]
pub(crate) struct Rail {
    frame: Option<RailFrame>,
}

impl Rail {
    pub(crate) fn set(&mut self, frame: RailFrame, cx: &mut Context<Self>) {
        if self.frame.as_ref() != Some(&frame) {
            self.frame = Some(frame);
            crate::region::notify_after_draw(cx);
        }
    }
}

impl Render for Rail {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let root = div().size_full().flex().flex_col();
        let Some(f) = self.frame.as_ref() else { return root };
        let (glyph, tip) = if f.aside { ("sidebar-collapse", "Hide sidebar") } else { ("sidebar-expand", "Show sidebar") };
        let toggle = f
            .tools
            .then(|| tipped(nav_button("nav-sidebar", glyph, false), tip).on_click(cx.listener(|_, _: &ClickEvent, _, cx| cx.emit(RailEvent::ToggleSidebar))));
        let tools = f.tools.then(|| {
            let search = search_button("nav-search", f.palette, &f.search_keys).on_click(cx.listener(|_, _: &ClickEvent, _, cx| cx.emit(RailEvent::Palette)));
            let bell = inbox_button("nav-inbox", NAV_SLOT, f.unseen, f.inbox.is_some(), cx.listener(|_, _: &MouseDownEvent, _, cx| cx.emit(RailEvent::Inbox)));
            [search.into_any_element(), div().relative().child(bell).children(f.inbox.clone().map(|inbox| hung(-8., 42., inbox))).into_any_element()]
        });
        let pages: Vec<_> = f
            .pages
            .iter()
            .map(|&(name, icon, screen)| {
                tipped(nav_button(SharedString::from(format!("nav-{}", name.to_lowercase())), icon, f.screen == screen), name)
                    .on_click(cx.listener(move |_, _: &ClickEvent, _, cx| cx.emit(RailEvent::Page(screen))))
            })
            .collect();
        let add = tipped(nav_button("nav-add-host", "plus", false), "Add a host").on_click(cx.listener(|_, _: &ClickEvent, _, cx| cx.emit(RailEvent::AddHost)));
        // Only the machines scroll, so search, the pages and Settings stay in reach however many there are.
        let machines =
            div().id("nav-spaces").flex_shrink_1().min_h_0().w_full().pt(px(2.)).overflow_y_scroll().flex().flex_col().items_center().child(f.spaces.clone());
        let settings = tipped(nav_button("nav-settings", "settings", f.screen == Screen::Settings), "Settings")
            .on_click(cx.listener(|_, _: &ClickEvent, _, cx| cx.emit(RailEvent::Settings)));
        let separator = div().flex_none().w(px(20.)).h(px(0.5)).my(px(4.)).bg(SEPARATOR);
        let fill = (!f.washed).then(|| {
            let fill = div().absolute().inset_0().bg(nav_fill());
            match f.unwashing {
                Some(n) => fill.with_animation(("rail-unwash", n as usize), crate::spaces::wash::wash_fade(), |d, t| d.opacity(t)).into_any_element(),
                None => fill.into_any_element(),
            }
        });
        let title_line = (!f.drawer).then(|| div().absolute().top(px(HEADER)).left_0().right_0().h(px(0.5)).bg(SEPARATOR));
        let divider = div().absolute().top(px(HEADER)).bottom_0().right_0().w(px(0.5)).bg(SEPARATOR);
        root.child(
            div().relative().w(px(RAIL)).flex_none().h_full().children(fill).children(title_line).child(divider).child(
                drag_area(div())
                    .relative()
                    .size_full()
                    .pt(px(HEADER + 8.))
                    .pb(px(12.))
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap(px(6.))
                    .children(toggle)
                    .children(tools.into_iter().flatten())
                    .children(pages)
                    .child(separator)
                    .child(machines)
                    .child(add)
                    .child(div().flex_none().mt_auto().pt(px(6.)).child(settings)),
            ),
        )
    }
}

impl Desktop {
    pub(crate) fn sync_rail(&self, cx: &mut Context<Self>) {
        let (order, current) = (self.space_order(), self.space());
        let frame = RailFrame {
            aside: self.layout == Layout::Sidebars,
            washed: self.wash().is_some(),
            unwashing: self.unwashing(cx),
            tools: self.screen == Screen::Settings,
            drawer: self.sidebar.read(cx).drawer.open,
            spaces: self.rail_spaces(&order, &current, cx),
            palette: self.overlay == Some(Overlay::Palette),
            search_keys: crate::settings::hint(&crate::actions::OpenPalette, cx).map(|k| format!(" \u{b7} {k}")).unwrap_or_default(),
            unseen: crate::inbox::count(&self.agents),
            inbox: Inbox::hung_from(&self.sidebar.read(cx).inbox, self.layout != Layout::Focus && !self.tools_in_aside(cx), cx),
            screen: self.screen,
            pages: pages::offered(&self.agents).map(|p| (p.name, p.icon, p.screen)).collect(),
        };
        self.sidebar.read(cx).rail.clone().update(cx, |r, cx| r.set(frame, cx));
    }

    /// Whether search and the inbox sit in the sidebar, on every screen but Settings: in Sidebars, while the page still
    /// slides over it on the way to Focus, and in the drawer.
    pub(crate) fn tools_in_aside(&self, cx: &App) -> bool {
        let s = self.sidebar.read(cx);
        (self.layout == Layout::Sidebars || s.lead.at() > 0. || s.drawer.open) && self.screen != Screen::Settings
    }

    pub(crate) fn on_rail_event(&mut self, _: &Entity<Rail>, ev: &RailEvent, window: &mut Window, cx: &mut Context<Self>) {
        match ev {
            RailEvent::ToggleSidebar => self.toggle_sidebar(&crate::actions::ToggleSidebar, window, cx),
            RailEvent::Palette => self.open(Overlay::Palette, window, cx),
            RailEvent::Inbox => self.toggle_inbox(cx),
            RailEvent::Page(screen) => self.toggle_screen(*screen, window, cx),
            RailEvent::AddHost => self.add_host_from_sidebar(window, cx),
            RailEvent::Settings => self.open_settings(&crate::actions::OpenSettings, window, cx),
        }
    }
}
