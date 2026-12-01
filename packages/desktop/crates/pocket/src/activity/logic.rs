use crate::status::Status;
use crate::util::first_line;
use agents::{Recap, Summary};
use std::cmp::Reverse;
use std::collections::{BTreeSet, HashMap, HashSet};

/// A status group, in the order the page stacks them: what wants you first.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub(crate) enum Col {
    NeedsYou,
    Done,
    Working,
    InReview,
    Idle,
}

pub(crate) const COLS: [Col; 5] = [Col::NeedsYou, Col::Done, Col::Working, Col::InReview, Col::Idle];

impl Col {
    pub(crate) fn name(self) -> &'static str {
        match self {
            Col::Idle => "Idle",
            Col::Working => "Working",
            Col::NeedsYou => "Needs you",
            Col::Done => "Done",
            Col::InReview => "In review",
        }
    }

    /// What puts a session in the group, beside its head.
    pub(crate) fn hint(self) -> &'static str {
        match self {
            Col::NeedsYou => "Permission asks and failed turns",
            Col::Done => "Ended turns you haven’t seen yet",
            Col::Working => "In the middle of a turn",
            Col::InReview => "Idle with an open or draft PR",
            Col::Idle => "At the prompt, nothing unseen",
        }
    }
}

/// One session as the page shows it, gathered from the agent list, its terminal and its worktree.
#[derive(Clone, PartialEq, Debug, Default)]
pub(crate) struct Item {
    pub id: String,
    /// `None` while the agent isn't attached: it reports only terminal activity.
    pub status: Option<Status>,
    /// Its worktree's branch has an open or draft PR.
    pub pr_open: bool,
    pub at: i64,
    pub title: String,
    /// The project's path, and the name the sidebar shows for it.
    pub project: String,
    pub project_name: String,
    pub branch: String,
    /// The host it runs on, or `THIS_MAC`.
    pub host: String,
    /// Its worktree's path, which PRs and diffs are kept under; empty outside a worktree.
    pub tree: String,
    pub provider: String,
    /// The pending ask, the error, what it's doing or what it last said, by status.
    pub note: String,
}

impl Item {
    pub(crate) fn col(&self) -> Col {
        column(self.status, self.pr_open)
    }

    /// Its turn failed: it sits in Needs you but reads, and is marked, as failed.
    pub(crate) fn failed(&self) -> bool {
        self.status == Some(Status::Failed)
    }

    /// What its status reads as: its column, but a failed turn says so, and an agent that reports none says it isn't attached.
    pub(crate) fn label(&self) -> &'static str {
        match self.status {
            None => "Not attached",
            Some(_) if self.failed() => "Failed",
            Some(_) => self.col().name(),
        }
    }
}

/// The button a card offers beside its pills.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Quick {
    Seen,
    CreatePr,
}

/// Seen on a turn that ended unseen; Create PR on an idle session whose branch holds changes and no PR.
pub(crate) fn quick(col: Col, branch: &str, changed: bool, has_pr: bool) -> Option<Quick> {
    match col {
        Col::Done => Some(Quick::Seen),
        Col::Idle if changed && !has_pr && !branch.is_empty() && branch != "main" => Some(Quick::CreatePr),
        _ => None,
    }
}

/// Status decides; an open PR files a session with nothing for you under In review, where it waits on other people.
pub(crate) fn column(status: Option<Status>, pr_open: bool) -> Col {
    match status {
        Some(Status::NeedsYou | Status::Failed) => Col::NeedsYou,
        Some(Status::Working) => Col::Working,
        Some(Status::Done) => Col::Done,
        Some(Status::Idle) | None if pr_open => Col::InReview,
        Some(Status::Idle) | None => Col::Idle,
    }
}

pub(crate) type Columns = [Vec<usize>; COLS.len()];

/// A line of the page's list: a group's head, or a session under it by its index into `Grouped::items`.
#[derive(Clone, Copy, PartialEq, Debug)]
pub(crate) enum Entry {
    Head(Col),
    Row(usize),
}

/// The list's lines: each group's head, then its sessions unless it is empty or folded.
pub(crate) fn entries(columns: &Columns, folded: &HashSet<Col>) -> Vec<Entry> {
    COLS.iter()
        .zip(columns)
        .flat_map(|(&col, line)| {
            let rows = if folded.contains(&col) { &[][..] } else { &line[..] };
            std::iter::once(Entry::Head(col)).chain(rows.iter().map(|&i| Entry::Row(i)))
        })
        .collect()
}

/// A line of the list by what it shows: unlike `Entry`'s index, it still names the line once the sessions change.
#[derive(Clone, PartialEq, Debug)]
pub(crate) enum Anchor {
    Head(Col),
    Row(String),
}

pub(crate) fn anchor(entries: &[Entry], items: &[Item], ix: usize) -> Option<Anchor> {
    Some(match *entries.get(ix)? {
        Entry::Head(col) => Anchor::Head(col),
        Entry::Row(i) => Anchor::Row(items.get(i)?.id.clone()),
    })
}

pub(crate) fn find(entries: &[Entry], items: &[Item], anchor: &Anchor) -> Option<usize> {
    entries.iter().position(|e| match (e, anchor) {
        (Entry::Head(col), Anchor::Head(at)) => col == at,
        (Entry::Row(i), Anchor::Row(id)) => items.get(*i).is_some_and(|item| &item.id == id),
        _ => false,
    })
}

/// Which of a row's optional columns fit the list's width; before it is measured, all of them.
#[derive(Clone, Copy, PartialEq, Debug)]
pub(crate) struct RowFit {
    /// Project, agent and branch.
    pub wide: bool,
    /// The PR or diff pill.
    pub pill: bool,
}

pub(crate) const PREVIEW_WIDTH: f32 = 380.;
/// The narrowest list the preview docks beside; on a narrower page it lies over the list.
const LIST_MIN: f32 = 460.;

/// Whether the preview docks beside a list `list` wide, `docked` beside it last frame; before the list is measured, it does.
pub(crate) fn docks(list: f32, docked: bool) -> bool {
    let page = list + if docked { PREVIEW_WIDTH } else { 0. };
    list <= 0. || page >= PREVIEW_WIDTH + LIST_MIN
}

/// The widths below which a row's title would have under 200pt beside the columns it keeps.
const WIDE_MIN: f32 = 960.;
const PILL_MIN: f32 = 580.;

pub(crate) fn row_fit(width: f32) -> RowFit {
    let fits = |min| width <= 0. || width >= min;
    RowFit { wide: fits(WIDE_MIN), pill: fits(PILL_MIN) }
}

/// Folds a group, or unfolds it when folded; an empty group has nothing to fold.
pub(crate) fn fold(folded: &mut HashSet<Col>, col: Col, count: usize) {
    if !folded.remove(&col) && count > 0 {
        folded.insert(col);
    }
}

/// The page's summary: how many sessions, and how many of them need you.
pub(crate) fn summary(items: &[Item]) -> String {
    let need = items.iter().filter(|i| i.col() == Col::NeedsYou).count();
    let n = items.len();
    format!("{n} session{} · {need} need{} you", if n == 1 { "" } else { "s" }, if need == 1 { "s" } else { "" })
}

/// Where each shown session sits: its column and its place in it.
pub(crate) type Places = HashMap<String, (usize, usize)>;

/// The sessions as last gathered, and the columns their kept ones fill.
pub(crate) struct Grouped {
    pub items: Vec<Item>,
    pub columns: Columns,
    /// The page's summary of `items`, kept so a redraw doesn't count them again.
    pub summary: String,
}

impl Default for Grouped {
    fn default() -> Self {
        Self { items: Vec::new(), columns: Columns::default(), summary: summary(&[]) }
    }
}

impl Grouped {
    /// Takes the sessions as they are now; false when nothing shown changed.
    pub(crate) fn take(&mut self, items: Vec<Item>, filters: &Filters) -> bool {
        let columns = arrange(&items, filters);
        if items == self.items && columns == self.columns {
            return false;
        }
        self.summary = summary(&items);
        (self.items, self.columns) = (items, columns);
        true
    }

    /// The preview, while its session is still here.
    pub(crate) fn keep(&self, previewed: Option<String>) -> Option<String> {
        previewed.filter(|id| self.items.iter().any(|i| &i.id == id))
    }

    /// The previewed session, when its turn ended while you were looking: seen, as opening it would make it.
    pub(crate) fn ended_in_view(&self, previewed: Option<&str>) -> Option<String> {
        previewed.and_then(|id| self.item(id)).filter(|i| marks_seen(i.status)).map(|i| i.id.clone())
    }

    /// The ids of the sessions a group shows.
    pub(crate) fn ids(&self, col: Col) -> Vec<String> {
        self.columns[col as usize].iter().map(|&i| self.items[i].id.clone()).collect()
    }

    pub(crate) fn item(&self, id: &str) -> Option<&Item> {
        self.items.iter().find(|i| i.id == id)
    }

    pub(crate) fn places(&self) -> Places {
        self.columns.iter().enumerate().flat_map(|(col, line)| line.iter().enumerate().map(move |(ix, &i)| (self.items[i].id.clone(), (col, ix)))).collect()
    }
}

#[derive(Clone, Default, PartialEq, Debug)]
pub(crate) struct Filters {
    pub query: String,
    /// What each menu has picked, by `Menu`; an empty set keeps everything.
    picked: [BTreeSet<String>; Menu::ALL.len()],
}

impl Filters {
    pub(crate) fn keeps(&self, item: &Item) -> bool {
        let text = format!("{} {} {}", item.title, item.project_name, item.branch).to_lowercase();
        Menu::ALL.iter().all(|&m| self.picks(m).is_empty() || self.picks(m).contains(m.value(item)))
            && self.query.split_whitespace().all(|w| text.contains(&w.to_lowercase()))
    }

    pub(crate) fn picks(&self, menu: Menu) -> &BTreeSet<String> {
        &self.picked[menu as usize]
    }

    /// Picks `value` in `menu`, or lets go of it when it was picked.
    pub(crate) fn toggle(&mut self, menu: Menu, value: &str) {
        let set = &mut self.picked[menu as usize];
        if !set.remove(value) {
            set.insert(value.to_string());
        }
    }
}

/// The filter menus in the page's bar.
#[derive(Clone, Copy, PartialEq, Debug)]
pub(crate) enum Menu {
    Project,
    Agent,
    Host,
}

impl Menu {
    pub(crate) const ALL: [Menu; 3] = [Menu::Project, Menu::Agent, Menu::Host];

    pub(crate) fn label(self) -> &'static str {
        match self {
            Menu::Project => "Project",
            Menu::Agent => "Agent",
            Menu::Host => "Host",
        }
    }

    /// What the menu filters an item by: its project's path, its agent's provider or its host.
    pub(crate) fn value(self, item: &Item) -> &String {
        match self {
            Menu::Project => &item.project,
            Menu::Agent => &item.provider,
            Menu::Host => &item.host,
        }
    }
}

/// The values a filter menu offers, each with how many sessions have it, in the order they first appear.
pub(crate) fn values(items: &[Item], menu: Menu) -> Vec<(String, usize)> {
    let mut out: Vec<(String, usize)> = Vec::new();
    for item in items {
        match out.iter_mut().find(|(v, _)| v == menu.value(item)) {
            Some((_, n)) => *n += 1,
            None => out.push((menu.value(item).clone(), 1)),
        }
    }
    out
}

/// What Esc does on Activity, nearest thing first.
#[derive(Clone, Copy, PartialEq, Debug)]
pub(crate) enum Escape {
    LeaveSearch,
    ClosePreview,
    LeavePage,
}

pub(crate) fn escape(searching: bool, previewing: bool) -> Escape {
    match (searching, previewing) {
        (true, _) => Escape::LeaveSearch,
        (false, true) => Escape::ClosePreview,
        (false, false) => Escape::LeavePage,
    }
}

/// ↵ or ⌘↵ opens the previewed session; other modifiers leave the key alone.
pub(crate) fn opens_preview(key: &str, plain: bool, command: bool) -> bool {
    key == "enter" && (plain || command)
}

/// Each column's kept items as indexes into `items`: what wants you oldest first, as Up next orders it; the rest newest first.
pub(crate) fn arrange(items: &[Item], filters: &Filters) -> Columns {
    let mut out: Columns = Default::default();
    for (i, item) in items.iter().enumerate().filter(|(_, item)| filters.keeps(item)) {
        out[column(item.status, item.pr_open) as usize].push(i);
    }
    for (col, line) in COLS.iter().zip(out.iter_mut()) {
        match col {
            Col::NeedsYou => line.sort_by_key(|&i| (items[i].status, items[i].at)),
            Col::Working | Col::Done => line.sort_by_key(|&i| items[i].at),
            Col::Idle | Col::InReview => line.sort_by_key(|&i| Reverse(items[i].at)),
        }
    }
    out
}

/// Opening a session's preview marks it seen when an unseen turn is all it was waiting on.
pub(crate) fn marks_seen(status: Option<Status>) -> bool {
    matches!(status, Some(Status::Done | Status::Failed))
}

/// pocketd cuts `Recap::asked` at 2000 runes (recap.go); a prompt that long reached us short.
const ASKED_CUT: usize = 2000;

pub(crate) fn retry_prompt(recap: &Recap) -> Option<&str> {
    let asked = recap.asked.as_str();
    (!asked.is_empty() && asked.chars().count() < ASKED_CUT).then_some(asked)
}

pub(crate) fn note(a: &Summary, status: Option<Status>, ask: Option<String>) -> String {
    match status {
        Some(Status::NeedsYou) => ask.unwrap_or_else(|| first_line(&a.recap.said)),
        Some(Status::Failed) => first_line(&a.error),
        Some(Status::Working) => a.activity.clone(),
        Some(Status::Done) => first_line(&a.recap.said),
        Some(Status::Idle) | None => String::new(),
    }
}

/// What a session at rest says beside its title: that it isn't attached, its PR, or changes waiting for one.
/// `draft_pr` is whether its open PR is a draft, `None` without one.
pub(crate) fn rest_note(status: Option<Status>, draft_pr: Option<bool>, changed: bool) -> &'static str {
    match (status, draft_pr) {
        (None, _) => "Not attached",
        (_, Some(true)) => "Draft PR open",
        (_, Some(false)) => "PR open",
        (_, None) if changed => "Turn ended · no PR yet",
        _ => "",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(id: &str, status: Option<Status>, pr_open: bool, at: i64) -> Item {
        Item { id: id.into(), status, pr_open, at, ..Item::default() }
    }

    fn ids(items: &[Item], columns: &Columns, col: Col) -> Vec<String> {
        columns[col as usize].iter().map(|&i| items[i].id.clone()).collect()
    }

    #[test]
    fn a_card_offers_seen_once_its_turn_ends_and_create_pr_for_changes_on_a_branch() {
        assert_eq!(quick(Col::Done, "main", false, false), Some(Quick::Seen));
        assert_eq!(quick(Col::Idle, "fix/x", true, false), Some(Quick::CreatePr));
        assert_eq!(quick(Col::Idle, "fix/x", true, true), None, "it has a PR already");
        assert_eq!(quick(Col::Idle, "main", true, false), None, "changes on main go nowhere");
        assert_eq!(quick(Col::Idle, "fix/x", false, false), None, "nothing to send");
        assert_eq!(quick(Col::Working, "fix/x", true, false), None);
    }

    #[test]
    fn a_session_sits_in_the_column_its_status_says() {
        assert_eq!(column(Some(Status::NeedsYou), false), Col::NeedsYou);
        assert_eq!(column(Some(Status::Working), false), Col::Working);
        assert_eq!(column(Some(Status::Done), false), Col::Done);
        assert_eq!(column(Some(Status::Idle), false), Col::Idle);
    }

    // Failed asks for a look like Needs you does.
    #[test]
    fn a_failed_turn_needs_you() {
        assert_eq!(column(Some(Status::Failed), false), Col::NeedsYou);
    }

    // An open PR only matters once the agent has nothing for you.
    #[test]
    fn an_idle_session_with_an_open_pr_is_in_review() {
        assert_eq!(column(Some(Status::Idle), true), Col::InReview);
        assert_eq!(column(None, true), Col::InReview);
        assert_eq!(column(None, false), Col::Idle);
    }

    #[test]
    fn a_pr_never_hides_work_or_a_question() {
        assert_eq!(column(Some(Status::Working), true), Col::Working);
        assert_eq!(column(Some(Status::NeedsYou), true), Col::NeedsYou);
        assert_eq!(column(Some(Status::Done), true), Col::Done);
    }

    #[test]
    fn what_wants_you_comes_oldest_first_and_the_rest_newest_first() {
        let items = vec![
            item("done-new", Some(Status::Done), false, 30),
            item("done-old", Some(Status::Done), false, 10),
            item("idle-old", Some(Status::Idle), false, 10),
            item("idle-new", Some(Status::Idle), false, 30),
            item("work-new", Some(Status::Working), false, 30),
            item("work-old", Some(Status::Working), false, 10),
        ];
        let columns = arrange(&items, &Filters::default());
        assert_eq!(ids(&items, &columns, Col::Done), ["done-old", "done-new"]);
        assert_eq!(ids(&items, &columns, Col::Working), ["work-old", "work-new"]);
        assert_eq!(ids(&items, &columns, Col::Idle), ["idle-new", "idle-old"]);
    }

    #[test]
    fn needs_you_lists_questions_before_failed_turns() {
        let items = vec![item("failed", Some(Status::Failed), false, 1), item("asks", Some(Status::NeedsYou), false, 9)];
        assert_eq!(ids(&items, &arrange(&items, &Filters::default()), Col::NeedsYou), ["asks", "failed"]);
    }

    // Previewing clears what was waiting to be seen, never a question.
    #[test]
    fn opening_marks_only_a_done_or_failed_turn_seen() {
        assert!(marks_seen(Some(Status::Done)));
        assert!(marks_seen(Some(Status::Failed)));
        assert!(!marks_seen(Some(Status::NeedsYou)));
        assert!(!marks_seen(Some(Status::Working)));
        assert!(!marks_seen(Some(Status::Idle)));
        assert!(!marks_seen(None));
    }

    fn picked(menu: Menu, value: &str) -> Filters {
        let mut f = Filters::default();
        f.toggle(menu, value);
        f
    }

    fn named(id: &str, project: &str, provider: &str, branch: &str) -> Item {
        Item {
            id: id.into(),
            title: format!("Fix {id}"),
            project: format!("/repos/{project}"),
            project_name: project.into(),
            provider: provider.into(),
            branch: branch.into(),
            ..Item::default()
        }
    }

    #[test]
    fn no_filter_keeps_every_session() {
        assert!(Filters::default().keeps(&named("a", "app", "claude", "main")));
    }

    #[test]
    fn a_project_filter_keeps_only_its_projects() {
        let f = picked(Menu::Project, "/repos/app");
        assert!(f.keeps(&named("a", "app", "claude", "")));
        assert!(!f.keeps(&named("b", "web", "claude", "")));
    }

    #[test]
    fn an_agent_filter_keeps_only_its_agents() {
        let f = picked(Menu::Agent, "codex");
        assert!(f.keeps(&named("a", "app", "codex", "")));
        assert!(!f.keeps(&named("b", "app", "claude", "")));
    }

    #[test]
    fn search_matches_every_word_in_title_project_or_branch() {
        let item = named("parser", "app", "claude", "fix/lexer");
        let q = |s: &str| Filters { query: s.into(), ..Filters::default() };
        assert!(q("PARSER app").keeps(&item));
        assert!(q("lexer").keeps(&item));
        assert!(!q("parser web").keeps(&item));
    }

    #[test]
    fn filtered_out_sessions_leave_their_column() {
        let items = vec![named("a", "app", "claude", ""), named("b", "web", "claude", "")];
        let f = picked(Menu::Project, "/repos/web");
        assert_eq!(ids(&items, &arrange(&items, &f), Col::Idle), ["b"]);
    }

    #[test]
    fn a_menu_counts_each_value_once_in_first_seen_order() {
        let items = vec![named("a", "web", "claude", ""), named("b", "app", "codex", ""), named("c", "web", "codex", "")];
        assert_eq!(values(&items, Menu::Agent), [("claude".to_string(), 1), ("codex".to_string(), 2)]);
        assert_eq!(values(&items, Menu::Project), [("/repos/web".to_string(), 2), ("/repos/app".to_string(), 1)]);
    }

    #[test]
    fn picking_a_value_again_lets_go_of_it() {
        let mut f = Filters::default();
        f.toggle(Menu::Agent, "codex");
        assert!(f.picks(Menu::Agent).contains("codex") && f.picks(Menu::Project).is_empty());
        f.toggle(Menu::Agent, "codex");
        assert_eq!(f, Filters::default());
    }

    #[test]
    fn esc_lets_go_of_search_then_closes_the_preview_then_leaves() {
        assert_eq!(escape(true, true), Escape::LeaveSearch);
        assert_eq!(escape(false, true), Escape::ClosePreview);
        assert_eq!(escape(false, false), Escape::LeavePage);
    }

    #[test]
    fn enter_opens_the_preview_bare_or_with_command_only() {
        assert!(opens_preview("enter", true, false));
        assert!(opens_preview("enter", false, true));
        assert!(!opens_preview("enter", false, false));
        assert!(!opens_preview("space", true, false));
    }

    #[test]
    fn the_same_sessions_again_change_nothing() {
        let mut g = Grouped::default();
        let items = vec![named("a", "app", "claude", "")];
        assert!(g.take(items.clone(), &Filters::default()));
        assert!(!g.take(items, &Filters::default()));
    }

    #[test]
    fn a_new_filter_regroups_the_same_sessions() {
        let mut g = Grouped::default();
        let items = vec![named("a", "app", "claude", ""), named("b", "web", "claude", "")];
        g.take(items.clone(), &Filters::default());
        let f = picked(Menu::Project, "/repos/web");
        assert!(g.take(items, &f));
        assert_eq!(g.ids(Col::Idle), ["b"]);
    }

    #[test]
    fn a_preview_closes_once_its_session_is_gone() {
        let mut g = Grouped::default();
        g.take(vec![named("a", "app", "claude", "")], &Filters::default());
        assert_eq!(g.keep(Some("a".into())), Some("a".into()));
        g.take(Vec::new(), &Filters::default());
        assert_eq!(g.keep(Some("a".into())), None);
    }

    #[test]
    fn a_turn_that_ends_under_the_preview_is_seen() {
        let mut g = Grouped::default();
        g.take(vec![item("a", Some(Status::Done), false, 0), item("b", Some(Status::NeedsYou), false, 0)], &Filters::default());
        assert_eq!(g.ended_in_view(Some("a")), Some("a".into()));
        assert_eq!(g.ended_in_view(Some("b")), None);
        assert_eq!(g.ended_in_view(None), None);
    }

    #[test]
    fn the_status_chip_says_failed_or_not_attached_where_its_column_would_mislead() {
        assert_eq!(item("a", Some(Status::Failed), false, 0).label(), "Failed");
        assert_eq!(item("a", None, true, 0).label(), "Not attached");
        assert_eq!(item("a", Some(Status::Idle), true, 0).label(), "In review");
    }

    #[test]
    fn a_cards_line_comes_from_the_summary() {
        let a = Summary {
            error: "\nexit 1\nmore".into(),
            activity: "Running tests".into(),
            recap: Recap { said: "\nTagged v2\nmore".into(), ..Recap::default() },
            ..Summary::default()
        };
        let line = |status, ask: Option<&str>| note(&a, status, ask.map(String::from));
        assert_eq!(line(Some(Status::Failed), None), "exit 1");
        assert_eq!(line(Some(Status::Done), None), "Tagged v2");
        assert_eq!(line(Some(Status::NeedsYou), None), "Tagged v2");
        assert_eq!(line(Some(Status::NeedsYou), Some("Wants to use Bash")), "Wants to use Bash");
        assert_eq!(line(Some(Status::Working), None), "Running tests");
        assert_eq!(line(Some(Status::Idle), None), "");
    }

    #[test]
    fn groups_stack_with_what_wants_you_first() {
        assert_eq!(COLS, [Col::NeedsYou, Col::Done, Col::Working, Col::InReview, Col::Idle]);
    }

    #[test]
    fn each_group_lists_its_head_then_its_sessions() {
        let items = vec![item("w", Some(Status::Working), false, 0), item("n", Some(Status::NeedsYou), false, 0)];
        let columns = arrange(&items, &Filters::default());
        let e = entries(&columns, &HashSet::new());
        assert_eq!(
            e,
            [
                Entry::Head(Col::NeedsYou),
                Entry::Row(1),
                Entry::Head(Col::Done),
                Entry::Head(Col::Working),
                Entry::Row(0),
                Entry::Head(Col::InReview),
                Entry::Head(Col::Idle)
            ]
        );
    }

    #[test]
    fn a_folded_group_keeps_only_its_head() {
        let items = vec![item("w", Some(Status::Working), false, 0)];
        let columns = arrange(&items, &Filters::default());
        let e = entries(&columns, &HashSet::from([Col::Working]));
        assert!(e.contains(&Entry::Head(Col::Working)) && !e.contains(&Entry::Row(0)));
    }

    #[test]
    fn a_click_on_an_empty_group_leaves_it_to_open_once_it_fills() {
        let mut folded = HashSet::new();
        fold(&mut folded, Col::Done, 0);
        assert!(folded.is_empty());
        fold(&mut folded, Col::Done, 2);
        assert!(folded.contains(&Col::Done));
        fold(&mut folded, Col::Done, 2);
        assert!(folded.is_empty());
    }

    #[test]
    fn the_list_keeps_its_top_line_when_sessions_above_it_move() {
        let before = vec![item("a", Some(Status::Working), false, 0), item("b", Some(Status::Working), false, 1)];
        let old = entries(&arrange(&before, &Filters::default()), &HashSet::new());
        let top = old.iter().position(|e| *e == Entry::Head(Col::InReview)).unwrap();
        let at = anchor(&old, &before, top).unwrap();
        let after = vec![item("a", Some(Status::Done), false, 0), item("b", Some(Status::Done), false, 1)];
        let new = entries(&arrange(&after, &Filters::default()), &HashSet::new());
        assert_eq!(new[find(&new, &after, &at).unwrap()], Entry::Head(Col::InReview));
        let row = anchor(&old, &before, 3).unwrap();
        assert_eq!(row, Anchor::Row("a".into()));
        assert_eq!(new[find(&new, &after, &row).unwrap()], Entry::Row(0));
    }

    #[test]
    fn a_narrow_list_drops_the_rows_wide_columns_then_their_pill() {
        assert_eq!(row_fit(1150.), RowFit { wide: true, pill: true });
        assert_eq!(row_fit(770.), RowFit { wide: false, pill: true });
        assert_eq!(row_fit(500.), RowFit { wide: false, pill: false });
        assert_eq!(row_fit(0.), RowFit { wide: true, pill: true }, "not measured yet");
    }

    #[test]
    fn an_empty_page_still_lists_every_groups_head() {
        assert_eq!(entries(&Columns::default(), &HashSet::new()), COLS.map(Entry::Head));
        assert_eq!(Grouped::default().summary, "0 sessions · 0 need you");
    }

    #[test]
    fn the_preview_lies_over_a_list_too_narrow_to_share_its_page() {
        assert!(docks(770., true), "1440pt window: 770 beside 380");
        assert!(docks(1150., false));
        assert!(!docks(230., true), "900pt window with the sidebar open");
        assert!(!docks(610., false));
        assert!(docks(0., false), "not measured yet");
    }

    #[test]
    fn the_summary_counts_sessions_and_those_that_need_you() {
        let items = vec![item("a", Some(Status::NeedsYou), false, 0), item("b", Some(Status::Failed), false, 0), item("c", Some(Status::Idle), false, 0)];
        assert_eq!(summary(&items), "3 sessions · 2 need you");
        assert_eq!(summary(&items[..1]), "1 session · 1 needs you");
        assert_eq!(summary(&[]), "0 sessions · 0 need you");
    }

    #[test]
    fn a_host_filter_keeps_only_its_hosts() {
        let f = picked(Menu::Host, "devbox");
        assert!(f.keeps(&Item { host: "devbox".into(), ..Item::default() }));
        assert!(!f.keeps(&Item { host: "@this-mac".into(), ..Item::default() }));
    }

    #[test]
    fn a_session_at_rest_says_why_it_waits() {
        assert_eq!(rest_note(None, Some(true), true), "Not attached");
        assert_eq!(rest_note(Some(Status::Idle), Some(true), true), "Draft PR open");
        assert_eq!(rest_note(Some(Status::Idle), Some(false), false), "PR open");
        assert_eq!(rest_note(Some(Status::Idle), None, true), "Turn ended · no PR yet");
        assert_eq!(rest_note(Some(Status::Idle), None, false), "");
    }

    #[test]
    fn a_retry_sends_the_prompt_the_recap_holds_unless_pocketd_cut_it() {
        let asked = |text: &str| Recap { asked: text.into(), ..Recap::default() };
        assert_eq!(retry_prompt(&asked("fix it")), Some("fix it"));
        assert_eq!(retry_prompt(&asked("")), None);
        assert_eq!(retry_prompt(&asked(&"é".repeat(1999))), Some("é".repeat(1999).as_str()));
        assert_eq!(retry_prompt(&asked(&"é".repeat(2000))), None, "a prompt cut at the limit would be sent short");
    }
}
