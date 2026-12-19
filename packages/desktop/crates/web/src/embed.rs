//! A page drawn inside a scrolling GPUI view, as a chat draws an HTML card. It takes no input: the pointer, the wheel
//! and the keys stay with the view under it, and the part outside the view's visible area is cut off.

use crate::Rect;

/// Whether pages embed here; elsewhere the view draws a card that opens the page.
pub const EMBEDS: bool = cfg!(target_os = "macos");

/// Reports the body's height, margins included, each time it changes. Not `scrollHeight`, which never drops below the
/// viewport's height. A body that grew just as much as the viewport did is sized by it (`100vh`), and reporting that
/// would grow its card, the viewport and the body again without end. Through the title: wry drops IPC from `file:` pages, whose URL `http::Uri` can't parse.
#[cfg_attr(not(target_os = "macos"), expect(dead_code, reason = "only macOS embeds pages"))]
const HEIGHT: &str = "(() => {
    let last = -1, viewport = innerHeight;
    const post = () => {
        const body = document.body;
        if (!body) return;
        const style = getComputedStyle(body);
        const height = Math.ceil(body.getBoundingClientRect().height + parseFloat(style.marginTop) + parseFloat(style.marginBottom));
        const tracks = last >= 0 && height - last === innerHeight - viewport && height >= innerHeight;
        if (height !== last && !tracks) {
            last = height;
            viewport = innerHeight;
            document.title = 'pocket-height:' + height;
        }
    };
    addEventListener('DOMContentLoaded', () => {
        post();
        new ResizeObserver(post).observe(document.body);
    });
    addEventListener('load', post);
})();";

/// Rounds the page's corners, as the card it sits in is rounded; in CSS pixels, which the page's zoom scales as the
/// window's zoom scales the card. Hides the scrollbar of a page taller than its card: the page takes no input, so it
/// couldn't be scrolled, and a click opens it whole.
#[cfg_attr(not(target_os = "macos"), expect(dead_code, reason = "only macOS embeds pages"))]
const CORNERS: &str = "document.documentElement.style.clipPath = 'inset(0 round 10px)'; document.documentElement.style.overflow = 'hidden';";

/// The height a page's title reports, if it is one.
#[cfg_attr(all(not(target_os = "macos"), not(test)), expect(dead_code, reason = "only macOS embeds pages"))]
fn height(message: &str) -> Option<f32> {
    message.strip_prefix("pocket-height:")?.parse::<f32>().ok().filter(|h| h.is_finite() && *h >= 0.)
}

/// Where `rect` shows inside `clip`, if any of it does.
#[cfg_attr(all(not(target_os = "macos"), not(test)), expect(dead_code, reason = "only macOS embeds pages"))]
fn visible(rect: Rect, clip: Rect) -> Option<Rect> {
    let (x, y) = (rect.x.max(clip.x), rect.y.max(clip.y));
    let (right, bottom) = ((rect.x + rect.width).min(clip.x + clip.width), (rect.y + rect.height).min(clip.y + clip.height));
    (right > x && bottom > y).then_some(Rect { x, y, width: right - x, height: bottom - y })
}

#[cfg(target_os = "macos")]
pub use macos::Embed;

#[cfg(not(target_os = "macos"))]
pub use other::Embed;

#[cfg(target_os = "macos")]
mod macos {
    use super::{CORNERS, HEIGHT, height, visible};
    use crate::Rect;
    use objc2::rc::Retained;
    use objc2::runtime::NSObjectProtocol;
    use objc2::{MainThreadMarker, MainThreadOnly, define_class, msg_send, sel};
    use objc2_app_kit::{NSAutoresizingMaskOptions, NSView};
    use objc2_foundation::{NSNumber, NSPoint, NSRect, NSSize, NSString};
    use std::cell::Cell;
    use std::ptr::NonNull;
    use wry::raw_window_handle::{AppKitWindowHandle, HandleError, HasWindowHandle, RawWindowHandle, WindowHandle};
    use wry::{WebView, WebViewBuilder, WebViewExtMacOS};

    define_class!(
        /// Flipped, so the page inside is placed from the top, and never hit, so every event goes to the view below.
        #[unsafe(super(NSView))]
        #[thread_kind = MainThreadOnly]
        #[name = "PocketWebEmbedFrame"]
        struct Frame;

        unsafe impl NSObjectProtocol for Frame {}

        impl Frame {
            #[unsafe(method(isFlipped))]
            fn is_flipped(&self) -> bool {
                true
            }

            #[unsafe(method(hitTest:))]
            fn hit_test(&self, _point: NSPoint) -> *mut NSView {
                std::ptr::null_mut()
            }
        }
    );

    struct Host(Retained<Frame>);

    impl HasWindowHandle for Host {
        fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
            let handle = AppKitWindowHandle::new(NonNull::from(&**self.0).cast());
            // SAFETY: the handle points at a view this host retains.
            Ok(unsafe { WindowHandle::borrow_raw(handle.into()) })
        }
    }

    pub struct Embed {
        view: WebView,
        frame: Retained<Frame>,
        /// The page's rect and the part of it shown, as last placed.
        shown: Cell<Option<(Rect, Rect)>>,
        zoom: Cell<f32>,
    }

    impl Embed {
        /// Loads `url`, a page that only shows; `resized` runs on the main thread with each height its body reports.
        pub fn new(url: &str, parent: &impl HasWindowHandle, resized: impl Fn(f32) + 'static) -> Result<Self, String> {
            let RawWindowHandle::AppKit(handle) = parent.window_handle().map_err(|e| e.to_string())?.as_raw() else {
                return Err("the window isn't an AppKit window".into());
            };
            let mtm = MainThreadMarker::new().ok_or("pages are built on the main thread")?;
            // SAFETY: an AppKit handle points at a live NSView, used here on the main thread.
            let host = unsafe { handle.ns_view.cast::<NSView>().as_ref() };
            // SAFETY: `NSView`'s designated initializer on a freshly allocated instance.
            let frame: Retained<Frame> = unsafe { msg_send![Frame::alloc(mtm), initWithFrame: NSRect::ZERO] };
            frame.setHidden(true);
            // As wry pins a child page: GPUI's view isn't flipped, so without it the frame drifts as the window's height changes.
            frame.setAutoresizingMask(NSAutoresizingMaskOptions::ViewMinYMargin);
            // Views stopped clipping their subviews by default in macOS 14; before it they always clip.
            if frame.respondsToSelector(sel!(setClipsToBounds:)) {
                frame.setClipsToBounds(true);
            }
            host.addSubview(&frame);
            let start = url.to_string();
            let view = WebViewBuilder::new()
                .with_url(url)
                .with_initialization_script(HEIGHT)
                .with_initialization_script(CORNERS)
                .with_document_title_changed_handler(move |title| {
                    if let Some(h) = height(&title) {
                        resized(h);
                    }
                })
                // Only the page itself loads: it takes no clicks, and a script sending it elsewhere would show another page under its card.
                .with_navigation_handler(move |url| url == start)
                .with_new_window_req_handler(|_, _| wry::NewWindowResponse::Deny)
                .build_as_child(&Host(frame.clone()))
                .map_err(|e| e.to_string())?;
            view.webview().setAutoresizingMask(NSAutoresizingMaskOptions::ViewNotSizable);
            // A page that paints no background shows the view's under it; one that does is rounded by `CORNERS`.
            // SAFETY: WKWebView's documented-by-use key for a transparent page, as wry sets it, on the main thread.
            unsafe {
                let no = NSNumber::new_bool(false);
                let _: () = msg_send![&*view.webview(), setValue: &*no, forKey: &*NSString::from_str("drawsBackground")];
            }
            Ok(Self { view, frame, shown: Cell::new(None), zoom: Cell::new(1.) })
        }

        /// Draws the page over `rect`, in window coordinates, showing only what falls inside `clip`, its content scaled by
        /// `zoom` as the window's is, so the heights it reports stay in the window's own units.
        pub fn show(&self, rect: Rect, clip: Rect, zoom: f32) {
            if self.zoom.replace(zoom) != zoom {
                // SAFETY: called on the main thread.
                unsafe { self.view.webview().setPageZoom(zoom.into()) };
            }
            let Some(part) = visible(rect, clip) else { return self.hide() };
            if self.shown.replace(Some((rect, part))) == Some((rect, part)) {
                return;
            }
            // SAFETY: called on the main thread.
            let Some(host) = (unsafe { self.frame.superview() }) else { return };
            let (top, height) = (f64::from(part.y), f64::from(part.height));
            let y = if host.isFlipped() { top } else { host.frame().size.height - top - height };
            self.frame.setFrame(NSRect::new(NSPoint::new(part.x.into(), y), NSSize::new(part.width.into(), height)));
            let page = NSRect::new(NSPoint::new((rect.x - part.x).into(), (rect.y - part.y).into()), NSSize::new(rect.width.into(), rect.height.into()));
            self.view.webview().setFrame(page);
            self.frame.setHidden(false);
        }

        pub fn hide(&self) {
            if self.shown.take().is_some() {
                self.frame.setHidden(true);
            }
        }
    }

    impl Drop for Embed {
        fn drop(&mut self) {
            self.frame.removeFromSuperview();
        }
    }
}

#[cfg(not(target_os = "macos"))]
mod other {
    use crate::Rect;

    pub struct Embed(std::convert::Infallible);

    impl Embed {
        pub fn new<P: ?Sized>(_url: &str, _parent: &P, _resized: impl Fn(f32) + 'static) -> Result<Self, String> {
            Err("pages don't embed on this platform".into())
        }

        pub fn show(&self, _: Rect, _: Rect, _: f32) {
            match self.0 {}
        }

        pub fn hide(&self) {
            match self.0 {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{height, visible};
    use crate::Rect;

    fn rect(x: f32, y: f32, width: f32, height: f32) -> Rect {
        Rect { x, y, width, height }
    }

    #[test]
    fn a_page_shows_only_where_it_overlaps_the_view() {
        let clip = rect(0., 100., 800., 500.);
        assert_eq!(visible(rect(20., 200., 600., 300.), clip), Some(rect(20., 200., 600., 300.)));
        assert_eq!(visible(rect(20., 50., 600., 300.), clip), Some(rect(20., 100., 600., 250.)), "cut under the top");
        assert_eq!(visible(rect(20., 500., 600., 300.), clip), Some(rect(20., 500., 600., 100.)), "cut at the bottom");
        assert_eq!(visible(rect(20., 600., 600., 300.), clip), None, "scrolled out below");
        assert_eq!(visible(rect(20., -300., 600., 400.), clip), None, "scrolled out above");
    }

    #[test]
    fn a_page_reports_a_height_and_nothing_else_counts() {
        assert_eq!(height("pocket-height:420"), Some(420.));
        assert_eq!(height("pocket-height:-1"), None);
        assert_eq!(height("pocket-height:NaN"), None);
        assert_eq!(height("pocket-height:"), None);
        assert_eq!(height("Q3 sales"), None, "the page's own title");
    }
}
