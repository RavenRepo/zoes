use crate::git_ui::diff::{NUM, ROW, SIGN, code_text, highlights, syntax};
use crate::syntax::Spans;
use chat::{Diff, LineKind};
use git::{Kind, Line};
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;
use theme::*;

/// An edit's lines as git's diff lines, each hunk under its header. The agent numbers a deletion by its old line and the
/// rest by their new one; a jump in numbering starts a new hunk.
pub(crate) fn lines(diff: &Diff) -> Vec<Line> {
    let mut out = Vec::with_capacity(diff.lines.len());
    // New minus old line number; the preview starts before the first change, so at zero.
    let mut shift: isize = 0;
    let mut next: Option<(usize, usize)> = None;
    let mut heads = Vec::new();
    for l in &diff.lines {
        let n = l.number.unwrap_or(0) as usize;
        let (old, new) = match l.kind {
            LineKind::Del => (n, (n as isize + shift) as usize),
            LineKind::Add | LineKind::Context => ((n as isize - shift).max(0) as usize, n),
        };
        let continues = match (l.kind, next) {
            (_, None) => false,
            (LineKind::Del, Some((o, _))) => old == o,
            (_, Some((_, w))) => new == w,
        };
        if !continues {
            heads.push((out.len(), old, new));
            out.push(Line { kind: Kind::Hunk, old: None, new: None, text: String::new() });
        }
        let (kind, sides) = match l.kind {
            LineKind::Del => (Kind::Del, (Some(old), None)),
            LineKind::Add => (Kind::Add, (None, Some(new))),
            LineKind::Context => (Kind::Context, (Some(old), Some(new))),
        };
        out.push(Line { kind, old: sides.0, new: sides.1, text: l.text.clone() });
        match l.kind {
            LineKind::Del => shift -= 1,
            LineKind::Add => shift += 1,
            LineKind::Context => {}
        }
        next = Some(match l.kind {
            LineKind::Del => (old + 1, new),
            LineKind::Add => (old, new + 1),
            LineKind::Context => (old + 1, new + 1),
        });
    }
    for (k, &(at, old, new)) in heads.iter().enumerate() {
        let end = heads.get(k + 1).map_or(out.len(), |h| h.0);
        let side = |has: fn(&Line) -> bool| out[at + 1..end].iter().filter(|l| has(l)).count();
        let (olds, news) = (side(|l| l.old.is_some()), side(|l| l.new.is_some()));
        // As git's: a side with no lines names the line before the change.
        let start = |n: usize, count: usize| if count == 0 { n.saturating_sub(1) } else { n };
        out[at].text = format!("@@ -{},{olds} +{},{news} @@", start(old, olds), start(new, news));
    }
    out
}

/// Syntax and word colours for `lines` of `path`. Parses, so run it off the UI thread.
pub(crate) fn highlight(path: &str, lines: &[Line]) -> Vec<Spans> {
    // Only these lines are known, so each side's text is its lines in order, renumbered to match.
    let (mut old, mut new) = (String::new(), String::new());
    let (mut o, mut n) = (0, 0);
    let numbered: Vec<Line> = lines
        .iter()
        .map(|l| {
            let side = |text: &mut String, at: &mut usize, has: bool| {
                has.then(|| {
                    text.push_str(&l.text);
                    text.push('\n');
                    *at += 1;
                    *at
                })
            };
            let old = side(&mut old, &mut o, l.old.is_some() && l.kind != Kind::Hunk);
            let new = side(&mut new, &mut n, l.new.is_some() && l.kind != Kind::Hunk);
            Line { old, new, ..l.clone() }
        })
        .collect();
    let (old, new) = syntax(path, &old, &new);
    highlights(&numbered, &old, &new)
}

/// Diff colours by tool id, filled in the background once a chip opens.
#[derive(Default)]
pub(crate) struct Highlights {
    done: HashMap<String, Rc<Vec<Spans>>>,
    loading: HashSet<String>,
}

impl Highlights {
    pub(crate) fn get(&self, id: &str) -> Option<Rc<Vec<Spans>>> {
        self.done.get(id).cloned()
    }

    /// Whether `id` still needs colouring; it's then marked as on its way.
    pub(crate) fn start(&mut self, id: &str) -> bool {
        !self.done.contains_key(id) && self.loading.insert(id.to_string())
    }

    pub(crate) fn finish(&mut self, id: String, spans: Vec<Spans>) {
        self.loading.remove(&id);
        self.done.insert(id, Rc::new(spans));
    }
}

/// The diff as a card: both sides' line numbers, the sign, then the code, a changed line marked by a bar on its left.
pub(crate) fn body(lines: &[Line], hl: Option<&[Spans]>) -> Div {
    let card = div().w_full().min_w_0().flex().flex_col().overflow_hidden().rounded(px(8.)).border_1().border_color(SEPARATOR).my(px(4.));
    code_text(card, 12).children(lines.iter().enumerate().map(|(i, l)| match l.kind {
        Kind::Hunk => hunk(&l.text),
        _ => row(l, hl.and_then(|h| h.get(i))),
    }))
}

/// Long lines clip, as the rows keep one height.
fn row(l: &Line, hl: Option<&Spans>) -> Div {
    let (bg, bar, sign) = match l.kind {
        Kind::Add => (Some(DIFF_ADD_BG), Some(DIFF_ADD_TEXT), "+"),
        Kind::Del => (Some(DIFF_DEL_BG), Some(DIFF_DEL_TEXT), "-"),
        Kind::Context | Kind::Hunk => (None, None, ""),
    };
    div()
        .relative()
        .min_h(px(ROW))
        .flex()
        .whitespace_nowrap()
        .overflow_hidden()
        .when_some(bg, |d, bg| d.bg(bg))
        .when_some(bar, |d, bar| d.child(div().absolute().left_0().top_0().bottom_0().w(px(3.)).bg(bar)))
        .child(gutter(NUM).child(l.old.map(|n| n.to_string()).unwrap_or_default()))
        .child(gutter(NUM).child(l.new.map(|n| n.to_string()).unwrap_or_default()))
        .child(div().w(px(SIGN)).flex_none().flex().justify_center().text_color(bar.unwrap_or(TEXT_4)).child(sign))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .pr(px(12.))
                .text_color(TEXT_BODY)
                .child(StyledText::new(SharedString::from(l.text.clone())).with_highlights(hl.cloned().unwrap_or_default())),
        )
}

fn gutter(width: f32) -> Div {
    div().w(px(width)).flex_none().pr(px(8.)).flex().justify_end().border_r_1().border_color(SEPARATOR).text_color(TEXT_4)
}

/// `@@` across the gutters and the ranges beside the code; unlike the changes view's header, it unfolds nothing.
fn hunk(text: &str) -> Div {
    let ranges = text.trim_matches('@').trim().to_string();
    div()
        .min_h(px(ROW))
        .flex()
        .bg(FILL_1)
        .text_color(TEXT_3)
        .whitespace_nowrap()
        .overflow_hidden()
        .child(gutter(NUM * 2. + SIGN).text_color(TEXT_3).child("@@"))
        .child(div().pl(px(10.)).truncate().child(ranges))
}

#[cfg(test)]
mod tests {
    use super::{Highlights, lines};
    use chat::{Diff, DiffLine, LineKind};
    use git::{Kind, Line};

    fn d(number: u32, kind: LineKind, text: &str) -> DiffLine {
        DiffLine { number: Some(number), kind, text: text.into() }
    }

    fn g(kind: Kind, old: Option<usize>, new: Option<usize>, text: &str) -> Line {
        Line { kind, old, new, text: text.into() }
    }

    #[test]
    fn diff_lines_map_onto_git_lines() {
        let diff = Diff {
            lines: vec![
                d(4, LineKind::Context, "fn a() {"),
                d(5, LineKind::Del, "    old();"),
                d(6, LineKind::Del, "    gone();"),
                d(5, LineKind::Add, "    new();"),
                d(6, LineKind::Context, "}"),
                d(20, LineKind::Context, "fn b() {"),
                d(21, LineKind::Add, "    more();"),
            ],
            additions: 2,
            deletions: 2,
        };
        assert_eq!(
            lines(&diff),
            vec![
                g(Kind::Hunk, None, None, "@@ -4,4 +4,3 @@"),
                g(Kind::Context, Some(4), Some(4), "fn a() {"),
                g(Kind::Del, Some(5), None, "    old();"),
                g(Kind::Del, Some(6), None, "    gone();"),
                g(Kind::Add, None, Some(5), "    new();"),
                g(Kind::Context, Some(7), Some(6), "}"),
                g(Kind::Hunk, None, None, "@@ -21,1 +20,2 @@"),
                g(Kind::Context, Some(21), Some(20), "fn b() {"),
                g(Kind::Add, None, Some(21), "    more();"),
            ]
        );
    }

    #[test]
    fn a_side_with_no_lines_names_the_line_before_as_git_does() {
        let new_file = Diff { lines: vec![d(1, LineKind::Add, "a"), d(2, LineKind::Add, "b")], additions: 2, deletions: 0 };
        assert_eq!(lines(&new_file)[0].text, "@@ -0,0 +1,2 @@");
        let gone = Diff { lines: vec![d(3, LineKind::Del, "c")], additions: 0, deletions: 1 };
        assert_eq!(lines(&gone)[0].text, "@@ -3,1 +2,0 @@");
    }

    #[test]
    fn a_diff_is_coloured_once() {
        let mut h = Highlights::default();
        assert!(h.start("t") && !h.start("t"));
        h.finish("t".into(), vec![]);
        assert!(!h.start("t") && h.get("t").is_some());
    }
}
