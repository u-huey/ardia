use std::collections::HashMap;
use std::sync::Arc;

use ardia_engine::{PageHole, Rect};
use ardia_state::{TabId, WindowId};
use gpui::Window;

use crate::UiHost;

type CutPages = (Vec<(TabId, Rect)>, Vec<(TabId, PageHole)>);

#[derive(Default)]
struct Cuts {
    open: CutPages,
    waiting: Option<CutPages>,
}

crate::window::forget::window_state! {
    static CUTS: HashMap<WindowId, Cuts>;
}

pub(super) fn send(
    host: &Arc<dyn UiHost>,
    id: WindowId,
    frames: Vec<(TabId, Rect)>,
    holes: Vec<(TabId, PageHole)>,
    window: &Window,
) {
    if !host.cuts_pages_under_overlays() {
        host.page_slots(id, frames, holes);
        return;
    }
    let (now, was_waiting, waits) = CUTS.with_borrow_mut(|cuts| {
        let cuts = cuts.entry(id.clone()).or_default();
        let ready: Vec<_> = holes
            .iter()
            .filter(|(tab, hole)| !appears(&cuts.open, tab, hole))
            .cloned()
            .collect();
        let waits = ready.len() < holes.len();
        let was_waiting = cuts.waiting.is_some();
        cuts.waiting = waits.then(|| (frames.clone(), holes));
        cuts.open = (frames, ready);
        (cuts.open.clone(), was_waiting, waits)
    });
    host.page_slots(id.clone(), now.0, now.1);
    if !waits || was_waiting {
        return;
    }
    let host = Arc::clone(host);
    window.on_next_frame(move |_, _| {
        let shown = CUTS.with_borrow_mut(|cuts| {
            let cuts = cuts.get_mut(&id)?;
            cuts.open = cuts.waiting.take()?;
            Some(cuts.open.clone())
        });
        if let Some((frames, holes)) = shown {
            host.page_slots(id, frames, holes);
        }
    });
}

fn appears((frames, open): &CutPages, tab: &TabId, hole: &PageHole) -> bool {
    let meets = |a: &Rect, b: &Rect| {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    };
    frames.iter().any(|(shown, _)| shown == tab)
        && !open
            .iter()
            .any(|(cut, known)| cut == tab && meets(&known.frame, &hole.frame))
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::AppContext as _;

    use crate::msg::{MenuTarget, Msg};
    use crate::tests::support::Browser;

    #[gpui::test]
    fn a_page_is_cut_only_once_the_overlay_that_fills_the_hole_was_drawn(
        cx: &mut gpui::TestAppContext,
    ) {
        let browser = Browser::open_with(cx, |host| {
            host.enable_page_slots();
            host.cut_pages_under_overlays();
        });
        browser
            .visual(cx)
            .simulate_resize(gpui::size(gpui::px(1150.0), gpui::px(820.0)));
        browser.redraw(cx);
        let next_frame = |cx: &mut gpui::TestAppContext| {
            cx.update_window(browser.handle.into(), |_, window, cx| {
                window.simulate_next_frame(cx);
            })
            .expect("the window is open");
            cx.run_until_parked();
        };
        let menu = |cx: &mut gpui::TestAppContext, at: Option<(f32, f32)>| {
            let menu = at.map(|(x, y)| {
                (
                    MenuTarget::SidebarOverflow,
                    gpui::point(gpui::px(x), gpui::px(y)),
                )
            });
            browser
                .handle
                .update(cx, |view, window, cx| {
                    view.handle(Msg::Menu(menu), window, cx)
                })
                .expect("the window is open");
            browser.redraw(cx);
            browser.host.measured_page_holes()
        };
        next_frame(cx);

        let first = menu(cx, Some((400.0, 200.0)));
        assert!(first.is_empty(), "the menu isn't on screen yet: {first:?}");
        browser.redraw(cx);
        assert!(browser.host.measured_page_holes().is_empty());
        next_frame(cx);
        let opened = browser.host.measured_page_holes();
        assert!(!opened.is_empty(), "the next frame cuts the page");

        let moved = menu(cx, Some((410.0, 206.0)));
        assert!(!moved.is_empty(), "a menu that moves keeps its hole");
        assert_ne!(moved, opened, "and the hole follows it at once");
        assert!(
            menu(cx, None).is_empty(),
            "a closed menu gives the page back"
        );

        assert!(menu(cx, Some((400.0, 200.0))).is_empty());
        assert!(menu(cx, None).is_empty());
        next_frame(cx);
        assert!(
            browser.host.measured_page_holes().is_empty(),
            "a menu closed before its hole opened never cuts the page"
        );
    }

    #[test]
    fn only_an_overlay_new_to_a_shown_page_waits_for_its_hole() {
        let tab = |id: &str| TabId::new(id);
        let rect = |x: f64| Rect::new(x, 10.0, 100.0, 50.0);
        let hole = |x: f64| PageHole::new(rect(x), 4.0);
        let shown = |holes: &[f64]| -> CutPages {
            let frame = Rect::new(0.0, 0.0, 800.0, 600.0);
            let holes = holes.iter().map(|x| (tab("a"), hole(*x))).collect();
            (vec![(tab("a"), frame)], holes)
        };
        assert!(appears(&shown(&[]), &tab("a"), &hole(0.0)));
        assert!(appears(&shown(&[300.0]), &tab("a"), &hole(0.0)));
        assert!(!appears(&shown(&[60.0]), &tab("a"), &hole(0.0)), "it moved");
        assert!(
            !appears(&shown(&[]), &tab("b"), &hole(0.0)),
            "a page shown under an open menu is cut from the start"
        );
    }
}
