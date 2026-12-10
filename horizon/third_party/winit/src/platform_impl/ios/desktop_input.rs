//! iMC-only UIKit/GameController adapter. See platform/ios/App/DesktopInputBridge.h.
//! The shell calls back synchronously on the main thread; strings live for the call.
use std::ffi::{c_char, c_void, CStr};

use super::desktop_keymap::hid_key;
use super::{
    app_state::{self, EventWrapper},
    view::WinitView,
    KeyEventExtra, DEVICE_ID,
};
use crate::dpi::PhysicalPosition;
use crate::event::{
    DeviceEvent, ElementState, Event, KeyEvent, Modifiers, MouseButton, MouseScrollDelta,
    TouchPhase, WindowEvent,
};
use crate::keyboard::{Key, ModifiersState};
use crate::window::WindowId as RootWindowId;
use objc2_foundation::MainThreadMarker;

type Callback =
    unsafe extern "C" fn(*const c_void, i32, u32, f64, f64, *const c_char, u32, bool, bool);
extern "C" {
    pub(super) fn HZDesktopAttach(view: *const c_void, callback: Callback);
    pub(super) fn HZDesktopPresses(view: *const c_void, presses: *const c_void, down: bool)
        -> bool;
    pub(super) fn HZDesktopSetIME(view: *const c_void, allowed: bool);
    pub(super) fn HZDesktopInputView(view: *const c_void) -> *mut objc2_ui_kit::UIView;
    pub(super) fn HZDesktopSetCaptured(view: *const c_void, captured: bool);
    pub(super) fn HZDesktopCaptured(view: *const c_void) -> bool;
}

pub(super) fn attach(view: &WinitView) {
    unsafe { HZDesktopAttach(view as *const _ as _, event) };
}

unsafe extern "C" fn event(
    view: *const c_void,
    kind: i32,
    code: u32,
    x: f64,
    y: f64,
    text: *const c_char,
    flags: u32,
    down: bool,
    repeat: bool,
) {
    // Only DesktopInputBridge owns this callback, and its weak UIView is retained
    // for the duration of each call. No callback crosses threads or survives it.
    let Some(mtm) = MainThreadMarker::new() else {
        return;
    };
    let view = unsafe { &*(view as *const WinitView) };
    let Some(window) = view.window() else { return };
    let id = RootWindowId(window.id());
    let state = if down {
        ElementState::Pressed
    } else {
        ElementState::Released
    };
    let mut events = Vec::with_capacity(2);
    let mut window_event = |event| {
        events.push(EventWrapper::StaticEvent(Event::WindowEvent {
            window_id: id,
            event,
        }))
    };
    match kind {
        0 => {
            let mut modifiers = ModifiersState::empty();
            for (bit, flag) in [
                (17, ModifiersState::SHIFT),
                (18, ModifiersState::CONTROL),
                (19, ModifiersState::ALT),
                (20, ModifiersState::SUPER),
            ] {
                if flags & (1 << bit) != 0 {
                    modifiers.insert(flag);
                }
            }
            window_event(WindowEvent::ModifiersChanged(Modifiers::from(modifiers)));
            let (physical_key, named, location) = hid_key(code);
            let chars = if text.is_null() {
                String::new()
            } else {
                unsafe { CStr::from_ptr(text) }
                    .to_string_lossy()
                    .into_owned()
            };
            let logical_key = named.map(Key::Named).unwrap_or_else(|| {
                if chars.is_empty() {
                    Key::Unidentified(crate::keyboard::NativeKey::Unidentified)
                } else {
                    Key::Character(chars.as_str().into())
                }
            });
            // Apple uses private-use characters for function/arrow keys. Those,
            // and edit shortcuts, must never become text in a chat or a sign.
            let text = (down
                && !modifiers.control_key()
                && !modifiers.super_key()
                && !chars.is_empty()
                && !chars
                    .chars()
                    .any(|c| c.is_control() || ('\u{f700}'..='\u{f8ff}').contains(&c)))
            .then(|| chars.as_str().into());
            window_event(WindowEvent::KeyboardInput {
                device_id: DEVICE_ID,
                is_synthetic: false,
                event: KeyEvent {
                    physical_key,
                    logical_key,
                    text,
                    location,
                    state,
                    repeat,
                    platform_specific: KeyEventExtra {},
                },
            });
        }
        1 => window_event(WindowEvent::CursorMoved {
            device_id: DEVICE_ID,
            position: PhysicalPosition::new(x, y),
        }),
        2 => events.push(EventWrapper::StaticEvent(Event::DeviceEvent {
            device_id: DEVICE_ID,
            event: DeviceEvent::MouseMotion { delta: (x, y) },
        })),
        3 => window_event(WindowEvent::MouseInput {
            device_id: DEVICE_ID,
            state,
            button: match code {
                0 => MouseButton::Left,
                1 => MouseButton::Right,
                2 => MouseButton::Middle,
                3 => MouseButton::Back,
                4 => MouseButton::Forward,
                n => MouseButton::Other(n.min(u16::MAX as u32) as u16),
            },
        }),
        4 => window_event(WindowEvent::MouseWheel {
            device_id: DEVICE_ID,
            delta: MouseScrollDelta::LineDelta(x as f32, y as f32),
            phase: TouchPhase::Moved,
        }),
        5 => window_event(WindowEvent::ModifiersChanged(Modifiers::from(
            ModifiersState::empty(),
        ))),
        _ => return,
    }
    app_state::handle_nonuser_events(mtm, events);
}
