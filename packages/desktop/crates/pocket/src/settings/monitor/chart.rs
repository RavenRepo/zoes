//! The minute charts: one painted canvas each, newest reading at the right edge.

use gpui_kit::*;
use hosts::stats::WINDOW;
use theme::*;

pub(super) struct Trace {
    pub values: Vec<f32>,
    pub color: Hsla,
    pub fill: bool,
}

/// Where each value lands in a `w`×`h` box scaled to `max`: `ages` says how many seconds before the newest reading
/// each was taken, so a slow host's sparse readings keep their place in the minute.
fn points(values: &[f32], ages: &[f32], max: f32, w: f32, h: f32) -> Vec<(f32, f32)> {
    let step = w / (WINDOW - 1) as f32;
    let max = if max > 0. { max } else { 1. };
    values.iter().zip(ages).map(|(v, age)| (w - age * step, h - (v / max).clamp(0., 1.) * h)).filter(|p| p.0 >= 0.).collect()
}

/// The largest value, so a rate chart fills its height; never below `floor`, so near-silence stays flat.
pub(super) fn top(traces: &[&[f32]], floor: f32) -> f32 {
    traces.iter().flat_map(|t| t.iter().copied()).fold(floor, f32::max)
}

/// A chart filling its box: the traces, and with `bands`, the 80–95% and 95–100% zones faintly tinted.
pub(super) fn chart(traces: Vec<Trace>, ages: Vec<f32>, max: f32, bands: bool) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |b, _, window, _| {
            let (w, h) = (f32::from(b.size.width), f32::from(b.size.height));
            let at = |(x, y): (f32, f32)| point(b.origin.x + px(x), b.origin.y + px(y));
            if bands {
                let zone = |from: f32, to: f32| Bounds::new(at((0., h * (1. - to))), size(px(w), px(h * (to - from))));
                window.paint_quad(fill(zone(0.8, 0.95), Hsla::from(WAITING_DOT).opacity(0.05)));
                window.paint_quad(fill(zone(0.95, 1.), Hsla::from(FAILED).opacity(0.07)));
            }
            for y in [0., h / 2.] {
                window.paint_quad(fill(Bounds::new(at((0., y)), size(px(w), px(0.5))), Hsla::from(HAIRLINE)));
            }
            window.paint_quad(fill(Bounds::new(at((0., h - 0.5)), size(px(w), px(0.5))), Hsla::from(SEPARATOR)));
            for t in &traces {
                let pts = points(&t.values, &ages, max, w, h);
                if pts.len() < 2 {
                    continue;
                }
                if t.fill {
                    let mut area = PathBuilder::fill();
                    area.move_to(at((pts[0].0, h)));
                    pts.iter().for_each(|&p| area.line_to(at(p)));
                    area.line_to(at((pts[pts.len() - 1].0, h)));
                    area.close();
                    if let Ok(path) = area.build() {
                        window
                            .paint_path(path, linear_gradient(180., linear_color_stop(t.color.opacity(0.22), 0.), linear_color_stop(t.color.opacity(0.), 1.)));
                    }
                }
                let mut line = PathBuilder::stroke(px(1.5));
                line.move_to(at(pts[0]));
                pts[1..].iter().for_each(|&p| line.line_to(at(p)));
                if let Ok(path) = line.build() {
                    window.paint_path(path, t.color);
                }
            }
        },
    )
    .size_full()
}

#[cfg(test)]
mod tests {
    use super::{points, top};

    #[test]
    fn a_short_series_sits_at_the_right_edge_with_the_newest_value_last() {
        let pts = points(&[0., 50., 100.], &[2., 1., 0.], 100., 59., 10.);
        assert_eq!(pts, vec![(57., 10.), (58., 5.), (59., 0.)]);
    }

    #[test]
    fn sparse_readings_sit_where_their_time_falls_and_older_than_the_minute_drop_out() {
        let pts = points(&[1., 2., 3.], &[70., 30., 0.], 100., 59., 10.);
        assert_eq!(pts.iter().map(|p| p.0).collect::<Vec<_>>(), vec![29., 59.]);
    }

    #[test]
    fn values_past_the_scale_stay_inside_the_box_and_a_zero_scale_doesnt_divide_by_zero() {
        assert_eq!(points(&[200., -5.], &[1., 0.], 100., 59., 10.).iter().map(|p| p.1).collect::<Vec<_>>(), vec![0., 10.]);
        assert_eq!(points(&[3.], &[0.], 0., 59., 10.)[0].1, 0.);
    }

    #[test]
    fn a_rate_chart_scales_to_its_peak_but_never_below_its_floor() {
        assert_eq!(top(&[&[1., 9.], &[4.]], 2.), 9.);
        assert_eq!(top(&[&[0.5]], 2.), 2.);
    }
}
