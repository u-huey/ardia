use std::collections::BTreeMap;
use std::sync::Arc;

use ardia_state::WindowId;
use ardia_state::commands::Command;
use ardia_state::windows::{Popover, WindowKind};
use gpui::{AnyWindowHandle, TestAppContext};

use super::a11y_scenes::tree;
use super::support::{Browser, SteppedClock, handle_of};
use crate::host::UiHost as _;
use crate::host_data::ExtensionPopupView;
use crate::keybindings::RunCommand;
use crate::mock::MockUiHost;
use crate::{OpenWindowTarget, UiHost, open_little_ardia_window};

const SHARDS: usize = 8;

fn popup() -> ExtensionPopupView {
    ExtensionPopupView {
        extension_id: "a".into(),
        anchor: None,
        name: "Alpha".into(),
        view: Some(handle_of(0x5000)),
        size: (300.0, 200.0),
        content_scale: None,
        sized: true,
    }
}

fn labels(cx: &mut TestAppContext, window: AnyWindowHandle) -> BTreeMap<String, usize> {
    let mut all = BTreeMap::new();
    for node in tree(cx, window) {
        *all.entry(format!("{:?}:{}", node.role, node.label.chars().take(28).collect::<String>())).or_default() += 1;
    }
    all
}

fn probe(cx: &mut TestAppContext, little: bool, shard: usize) {
    for (_, command) in Command::ALL.iter().copied().enumerate().filter(|(n, _)| n % SHARDS == shard) {
        if matches!(command, Command::CloseWindow | Command::Hide | Command::HideOthers | Command::ShowAll | Command::Minimize | Command::Zoom | Command::ToggleFullScreen)
            || command.refusal().is_some()
        {
            continue;
        }
        let _clock = SteppedClock::start();
        let id = command.id();
        let (host, window, handle, browser): (Arc<MockUiHost>, WindowId, AnyWindowHandle, Option<Browser>) = if little {
            cx.update(crate::bind_global_keybindings);
            let host = MockUiHost::fresh();
            let window = host.open_window(WindowKind::LittleArdia, Some("https://probe.example/page")).expect("a window");
            let shared: Arc<dyn UiHost> = host.clone();
            let target = OpenWindowTarget { window_id: window.clone(), ..OpenWindowTarget::default() };
            let handle = cx.update(|cx| open_little_ardia_window(shared, target, cx)).expect("little ardia opens");
            (host, window, handle, None)
        } else {
            let browser = Browser::open(cx);
            browser.new_tab(cx, "https://probe.example/page");
            (browser.host.clone(), browser.window.clone(), browser.handle.into(), Some(browser))
        };
        let _ = handle.update(cx, |_, window, _| window.activate_window());
        cx.run_until_parked();
        host.set_extension_popup(window.clone(), Some(popup()));
        cx.run_until_parked();
        let before = labels(cx, handle);
        let tab = host.store().snapshot().active_tab(window.as_str()).map(|tab| tab.id.clone());
        let ran = handle.update(cx, |_, window, cx| window.dispatch_action(Box::new(RunCommand::new(id)), cx));
        cx.run_until_parked();
        let state = host.store().snapshot();
        let kept = host.extension_popup(&window).is_some();
        let Some(shown) = state.window(window.as_str()) else {
            println!("PROBE little={little} {id}: window gone");
            continue;
        };
        if ran.is_err() || handle.update(cx, |_, _, _| ()).is_err() {
            println!("PROBE little={little} {id}: handle gone");
            continue;
        }
        let mut open = Vec::new();
        if shown.chrome.command_bar.open {
            open.push("store:command_bar".to_owned());
        }
        if let Some(popover) = &shown.chrome.popover && !matches!(popover, Popover::Custom(name) if name.starts_with("command:")) {
            open.push(format!("store:{popover:?}"));
        }
        if state.active_tab(window.as_str()).is_some_and(|tab| tab.live.find.open) {
            open.push("store:find".to_owned());
        }
        if state.active_tab(window.as_str()).map(|tab| tab.id.clone()) != tab {
            open.push("tab changed".to_owned());
        }
        if let Some(browser) = &browser {
            let key = window.as_str();
            for (name, is) in [
                ("panel", browser.view(cx, |view| view.panel.is_open() && !view.panel.is_hero())),
                ("menu", browser.view(cx, |view| view.ui.menu.is_some())),
                ("rename", browser.view(cx, |view| view.ui.rename.is_some())),
                ("confirm_close", browser.view(cx, |view| view.confirm_close.is_some())),
                ("search_tabs", crate::sidebar::search_tabs::is_open(key)),
                ("icon_picker", crate::sidebar::icon_picker::is_open(key)),
                ("tab_switcher", crate::sidebar::tab_switcher::is_open(key)),
                ("bookmark_dialog", cx.read(|cx| crate::bookmarks_bar::holds_keyboard(&window, cx))),
            ] {
                if is {
                    open.push(format!("view:{name}"));
                }
            }
        }
        if cx.has_pending_prompt() {
            open.push("system prompt".to_owned());
        }
        let after = labels(cx, handle);
        let new: Vec<_> = after.iter().filter(|(label, count)| before.get(*label).copied().unwrap_or(0) < **count).map(|(label, _)| label.clone()).take(9).collect();
        println!("PROBE little={little} {id}: popup {} | {} | new {}", if kept { "KEPT" } else { "closed" }, open.join(", "), new.join(" ; "));
    }
}

macro_rules! shards {
    ($($main:ident, $small:ident => $shard:literal;)+) => {$(
        #[gpui::test]
        fn $main(cx: &mut TestAppContext) { probe(cx, false, $shard); }
        #[gpui::test]
        fn $small(cx: &mut TestAppContext) { probe(cx, true, $shard); }
    )+};
}

shards! {
    main_0, small_0 => 0; main_1, small_1 => 1; main_2, small_2 => 2; main_3, small_3 => 3;
    main_4, small_4 => 4; main_5, small_5 => 5; main_6, small_6 => 6; main_7, small_7 => 7;
}
