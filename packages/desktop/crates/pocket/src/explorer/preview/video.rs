use std::collections::HashMap;
use std::rc::Rc;
use std::sync::Arc;
use workspace::tree::PaneId;

/// The web pages panes play videos and draw HTML in, since GPUI draws neither. `P` is the page and `I` its picture, so the
/// rules test without a window.
pub struct Videos<P = Rc<crate::browser::Surface>, I = Arc<gpui_kit::RenderImage>> {
    players: HashMap<PaneId, (String, Option<Result<P, String>>)>,
    /// A page draws over GPUI, so it parks under any menu or sheet.
    pub(crate) parked: bool,
    /// What each parked page showed as it parked, drawn in its place.
    shots: HashMap<PaneId, I>,
}

impl<P, I> Default for Videos<P, I> {
    fn default() -> Self {
        Self { players: HashMap::new(), parked: false, shots: HashMap::new() }
    }
}

impl<P, I> Videos<P, I> {
    /// Keeps pages for on-screen videos; dropping a page stops playback. Returns the pictures no longer drawn, for the
    /// window to free.
    pub fn show(&mut self, shown: &[(PaneId, String)], covered: bool) -> Vec<I> {
        self.players.retain(|pane, (path, _)| shown.iter().any(|(p, f)| p == pane && f == path));
        self.parked = covered;
        let players = &self.players;
        let (kept, freed): (HashMap<_, _>, HashMap<_, _>) =
            std::mem::take(&mut self.shots).into_iter().partition(|(pane, _)| covered && players.contains_key(pane));
        self.shots = kept;
        freed.into_values().collect()
    }

    /// Keeps the picture of `pane`'s page while it is parked. Returns the picture it replaces, or this one when the
    /// cover lifted before it came, for the window to free.
    pub fn pictured(&mut self, pane: PaneId, shot: I) -> Option<I> {
        if !self.parked || !self.players.contains_key(&pane) {
            return Some(shot);
        }
        self.shots.insert(pane, shot)
    }

    pub fn shot(&self, pane: PaneId) -> Option<&I> {
        self.shots.get(&pane).filter(|_| self.parked)
    }

    /// Whether `pane` needs a new page for `path`; it waits for [`Self::opened`].
    pub fn wants(&mut self, pane: PaneId, path: &str) -> bool {
        if self.players.get(&pane).is_some_and(|(playing, _)| playing == path) {
            return false;
        }
        self.players.insert(pane, (path.to_string(), None));
        true
    }

    /// Takes the page opened for `path`, unless its pane has moved on since.
    pub fn opened(&mut self, pane: PaneId, path: &str, page: Result<P, String>) {
        if let Some((playing, slot @ None)) = self.players.get_mut(&pane)
            && playing == path
        {
            *slot = Some(page);
        }
    }

    /// Whether `pane` still waits on a page for `path`, so one opened for a video paged past isn't built for nothing.
    pub fn opening(&self, pane: PaneId, path: &str) -> bool {
        matches!(self.players.get(&pane), Some((playing, None)) if playing == path)
    }

    pub fn page(&self, pane: PaneId, path: &str) -> Option<&Result<P, String>> {
        self.players.get(&pane).filter(|(playing, _)| playing == path).and_then(|(_, page)| page.as_ref())
    }

    pub fn is_empty(&self) -> bool {
        self.players.is_empty()
    }

    pub fn paned(&self) -> impl Iterator<Item = (PaneId, &P)> {
        self.players.iter().filter_map(|(pane, (_, page))| Some((*pane, page.as_ref()?.as_ref().ok()?)))
    }
}

#[cfg(test)]
mod tests {
    use super::Videos;

    fn shown(panes: &[(u64, &str)]) -> Vec<(u64, String)> {
        panes.iter().map(|(p, f)| (*p, f.to_string())).collect()
    }

    fn playing(panes: &[(u64, &str, u32)]) -> Videos<u32, u32> {
        let mut videos = Videos::default();
        for (pane, path, page) in panes {
            videos.wants(*pane, path);
            videos.opened(*pane, path, Ok(*page));
        }
        videos
    }

    #[test]
    fn a_page_opens_once_per_video_and_again_for_another() {
        let mut videos = Videos::<u32, u32>::default();
        assert!(videos.wants(0, "/r/a.mp4"));
        assert_eq!(videos.page(0, "/r/a.mp4"), None);
        assert!(!videos.wants(0, "/r/a.mp4"));
        videos.opened(0, "/r/a.mp4", Ok(1));
        assert_eq!(videos.page(0, "/r/a.mp4"), Some(&Ok(1)));
        assert!(!videos.wants(0, "/r/a.mp4"));
        assert!(videos.wants(0, "/r/b.mp4"));
        assert_eq!(videos.page(0, "/r/a.mp4"), None);
    }

    #[test]
    fn a_page_that_opens_after_its_pane_moved_on_is_dropped() {
        let mut videos = Videos::<u32, u32>::default();
        videos.wants(0, "/r/a.mp4");
        assert!(videos.opening(0, "/r/a.mp4"));
        videos.wants(0, "/r/b.mp4");
        assert!(!videos.opening(0, "/r/a.mp4"));
        videos.opened(0, "/r/a.mp4", Ok(1));
        assert_eq!(videos.page(0, "/r/b.mp4"), None);
        videos.opened(0, "/r/b.mp4", Ok(2));
        videos.opened(0, "/r/b.mp4", Ok(3));
        assert_eq!(videos.paned().collect::<Vec<_>>(), [(0, &2)]);
    }

    #[test]
    fn a_video_no_longer_on_screen_drops_its_page() {
        let mut videos = playing(&[(0, "/r/a.mp4", 1), (1, "/r/b.mp4", 2)]);
        videos.show(&shown(&[(0, "/r/a.mp4"), (1, "/r/c.rs")]), false);
        assert_eq!(videos.paned().collect::<Vec<_>>(), [(0, &1)]);
        videos.show(&shown(&[(1, "/r/a.mp4")]), false);
        assert_eq!(videos.paned().count(), 0);
    }

    #[test]
    fn a_menu_over_the_panes_parks_the_pages_but_keeps_them() {
        let mut videos = playing(&[(0, "/r/a.mp4", 1)]);
        videos.show(&shown(&[(0, "/r/a.mp4")]), true);
        assert!(videos.parked);
        assert_eq!(videos.paned().count(), 1);
        videos.show(&shown(&[(0, "/r/a.mp4")]), false);
        assert!(!videos.parked);
    }

    #[test]
    fn a_page_that_failed_to_open_is_not_retried_for_the_same_video() {
        let mut videos = Videos::<u32, u32>::default();
        videos.wants(0, "/r/a.mp4");
        videos.opened(0, "/r/a.mp4", Err("no webview".into()));
        assert!(!videos.wants(0, "/r/a.mp4"));
        assert_eq!(videos.page(0, "/r/a.mp4"), Some(&Err("no webview".to_string())));
        assert_eq!(videos.paned().count(), 0);
    }

    #[test]
    fn a_parked_page_shows_its_picture_until_the_cover_lifts() {
        let mut videos = playing(&[(0, "/r/a.html", 1)]);
        videos.show(&shown(&[(0, "/r/a.html")]), true);
        assert_eq!(videos.pictured(0, 10), None);
        assert_eq!(videos.shot(0), Some(&10));
        assert_eq!(videos.pictured(0, 11), Some(10));
        assert_eq!(videos.show(&shown(&[(0, "/r/a.html")]), true), Vec::<u32>::new());
        assert_eq!(videos.show(&shown(&[(0, "/r/a.html")]), false), [11]);
        assert_eq!(videos.shot(0), None);
    }

    #[test]
    fn a_picture_that_lands_after_the_cover_lifted_is_freed() {
        let mut videos = playing(&[(0, "/r/a.html", 1)]);
        videos.show(&shown(&[(0, "/r/a.html")]), false);
        assert_eq!(videos.pictured(0, 10), Some(10));
        assert_eq!(videos.shot(0), None);
    }

    #[test]
    fn a_page_closed_while_covered_frees_its_picture() {
        let mut videos = playing(&[(0, "/r/a.html", 1)]);
        videos.show(&shown(&[(0, "/r/a.html")]), true);
        videos.pictured(0, 10);
        assert_eq!(videos.show(&[], true), [10]);
        assert_eq!(videos.pictured(0, 11), Some(11));
    }
}
