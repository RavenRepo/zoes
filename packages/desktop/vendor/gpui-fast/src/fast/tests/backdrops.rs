//! Tests of backdrops through scene compilation and scroll layers.

use crate::fast::layers::{background::bake, tiles::tile_hashes};
use crate::fast::rounded_clip::{ClipOperation, Shape, record};
use crate::{
    AtlasTextureId, AtlasTextureKind, AtlasTile, Backdrop, Bounds, ContentMask, Corners, Hsla,
    PolychromeSprite, Quad, ScaledPixels, Scene, TileId, point, size,
};

fn sp(x: f32, y: f32, w: f32, h: f32) -> Bounds<ScaledPixels> {
    Bounds {
        origin: point(ScaledPixels(x), ScaledPixels(y)),
        size: size(ScaledPixels(w), ScaledPixels(h)),
    }
}

fn wide_mask() -> ContentMask<ScaledPixels> {
    ContentMask {
        bounds: sp(-10_000., -10_000., 20_000., 20_000.),
    }
}

fn backdrop(bounds: Bounds<ScaledPixels>) -> Backdrop {
    Backdrop {
        order: 0,
        bounds,
        content_mask: wide_mask(),
        corner_radii: Corners::default(),
        blur_radius: ScaledPixels(20.),
        opacity: 1.,
    }
}

fn quad(bounds: Bounds<ScaledPixels>) -> Quad {
    Quad {
        bounds,
        content_mask: wide_mask(),
        background: Hsla::blue().into(),
        ..Default::default()
    }
}

fn rounded(bounds: Bounds<ScaledPixels>) -> Shape {
    let radius = size(ScaledPixels(8.), ScaledPixels(8.));
    Shape {
        bounds,
        radii: Corners {
            top_left: radius,
            top_right: radius,
            bottom_right: radius,
            bottom_left: radius,
        },
    }
}

/// The clip groups `compile` made of `scene`'s rounded clips.
fn groups(scene: &Scene) -> Vec<&Scene> {
    scene
        .layers
        .frames
        .iter()
        .filter(|frame| frame.tile_size == 0)
        .filter_map(|frame| frame.content.scene())
        .collect()
}

#[test]
fn a_backdrop_outlives_compiling_a_scene_with_a_rounded_clip_on_screen() {
    let mut scene = Scene::default();
    scene.insert_backdrop(backdrop(sp(0., 0., 100., 100.)));
    record(&mut scene, ClipOperation::Begin(rounded(sp(200., 0., 50., 50.))));
    scene.insert_primitive(quad(sp(200., 0., 50., 50.)));
    record(&mut scene, ClipOperation::End);
    scene.finish();
    assert_eq!(groups(&scene).len(), 1, "the clip was compiled");
    assert_eq!(scene.backdrops.len(), 1);
}

#[test]
fn a_rounded_clip_holding_only_a_backdrop_keeps_its_group() {
    let mut scene = Scene::default();
    record(&mut scene, ClipOperation::Begin(rounded(sp(0., 0., 100., 100.))));
    scene.insert_backdrop(backdrop(sp(0., 0., 100., 100.)));
    record(&mut scene, ClipOperation::End);
    scene.finish();
    let groups = groups(&scene);
    assert_eq!(groups.len(), 1);
    assert_eq!(groups[0].backdrops.len(), 1);
}

#[test]
fn dithering_a_sprite_dirties_its_tile() {
    let sprite = |pad| PolychromeSprite {
        order: 0,
        pad,
        grayscale: false.into(),
        opacity: 1.,
        bounds: sp(10., 10., 40., 40.),
        content_mask: wide_mask(),
        corner_radii: Corners::default(),
        tile: AtlasTile {
            texture_id: AtlasTextureId {
                index: 0,
                kind: AtlasTextureKind::Polychrome,
            },
            tile_id: TileId(1),
            padding: 0,
            bounds: Default::default(),
        },
    };
    let hashes = |pad| {
        let mut scene = Scene::default();
        scene.insert_primitive(sprite(pad));
        scene.finish();
        tile_hashes(&scene, 512, sp(0., 0., 512., 512.))
    };
    assert_ne!(hashes(0), hashes(1));
}

#[test]
fn a_panel_under_a_backdrop_over_the_viewport_is_not_baked() {
    let viewport = sp(100., 100., 200., 300.);
    let baked = |operations: &dyn Fn(&mut Scene)| {
        let mut scene = Scene::default();
        scene.insert_primitive(quad(sp(0., 0., 1000., 1000.)));
        operations(&mut scene);
        scene.finish();
        bake(&scene, viewport, true)
    };
    assert_eq!(baked(&|_| {}), Some(Hsla::blue().into()));
    assert_eq!(
        baked(&|scene| scene.insert_backdrop(backdrop(sp(500., 500., 50., 50.)))),
        Some(Hsla::blue().into()),
        "a backdrop away from the viewport changes nothing"
    );
    assert_eq!(
        baked(&|scene| scene.insert_backdrop(backdrop(sp(150., 150., 50., 50.)))),
        None
    );
}
