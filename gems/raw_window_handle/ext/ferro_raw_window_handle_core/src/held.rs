// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! The handles a lookup gives, which a crate may follow.
//!
//! The pointers of raw-window-handle's `WindowHandle` are good for as long as
//! it is borrowed (0.6.2 `src/borrowed.rs:202-247`), where nothing guarantees
//! those of a `RawWindowHandle`. Numbers from Ruby are raw, and only a
//! lookup here makes them into something a `WindowHandle` is borrowed from:
//! an `AppKit` window that `AppKit` found, held for as long as this value
//! lives, or a handle with no pointer in it. Any other pointer is refused,
//! since nothing can say whether a number is its address.

use raw_window_handle::{
    DisplayHandle, HandleError, HasDisplayHandle, HasWindowHandle, RawDisplayHandle,
    RawWindowHandle, WindowHandle,
};

use crate::numbers::{DisplayNumbers, WindowNumbers};
use crate::Refusal;

/// A window a lookup found, whose handle a crate may follow.
#[derive(Debug)]
pub struct HeldWindow {
    raw: RawWindowHandle,
    #[cfg(target_os = "macos")]
    _found: Option<crate::appkit::Found>,
}

/// A display whose handle a crate may follow.
#[derive(Debug)]
pub struct HeldDisplay {
    raw: RawDisplayHandle,
}

/// The refusal of a pointer that nothing can look up.
fn unchecked(raw: Option<impl std::fmt::Debug>) -> Refusal {
    let handle = raw.map_or_else(String::new, |raw| format!("{raw:?}"));
    Refusal::Argument(format!(
        "{handle} holds an address, and nothing can check that an Integer is one"
    ))
}

impl WindowNumbers {
    /// Looks the window up. An `AppKit` window is looked up by its number, on
    /// the main thread ([`crate::where_looked_up`]), and stays until the
    /// answer is dropped.
    ///
    /// # Errors
    ///
    /// [`Refusal::Argument`] for a number no window of this app has, and for
    /// a handle with a pointer in it; [`Refusal::OffMain`] for an `AppKit`
    /// window off the main thread.
    pub fn look_up(self) -> Result<HeldWindow, Refusal> {
        if let Self::AppKit { window_number } = self {
            #[cfg(target_os = "macos")]
            return crate::appkit::look_up(window_number).map(|found| HeldWindow {
                raw: found.raw(),
                _found: Some(found),
            });
            #[cfg(not(target_os = "macos"))]
            {
                let _ = window_number;
                return Err(Refusal::Argument(crate::NO_APPKIT.to_owned()));
            }
        }
        self.raw()
            .filter(|_| !self.has_pointer())
            .map(|raw| HeldWindow {
                raw,
                #[cfg(target_os = "macos")]
                _found: None,
            })
            .ok_or_else(|| unchecked(self.raw()))
    }
}

impl DisplayNumbers {
    /// The display's handle, for a crate that may follow it.
    ///
    /// # Errors
    ///
    /// [`Refusal::Argument`] for a handle with a pointer in it.
    pub fn look_up(self) -> Result<HeldDisplay, Refusal> {
        self.raw()
            .filter(|_| !self.has_pointer())
            .map(|raw| HeldDisplay { raw })
            .ok_or_else(|| unchecked(self.raw()))
    }
}

/// raw-window-handle's `Debug` of a `WindowHandle` that holds `raw`.
///
/// It is a tuple of its name and the raw handle (0.6.2
/// `src/borrowed.rs:216-220`), written here because a `WindowHandle` can't be borrowed from a handle
/// nobody looked up.
#[must_use]
pub fn window_handle_debug(raw: RawWindowHandle) -> String {
    format!("WindowHandle({raw:?})")
}

/// The same of a `DisplayHandle` (0.6.2 `src/borrowed.rs:85-89`).
#[must_use]
pub fn display_handle_debug(raw: RawDisplayHandle) -> String {
    format!("DisplayHandle({raw:?})")
}

impl HasWindowHandle for HeldWindow {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        // SAFETY: `borrow_raw` asks that the handle's pointers be good for as
        // long as it is borrowed, and says that this is asked of pointers
        // alone (raw-window-handle 0.6.2 `src/borrowed.rs:223-246`). `look_up`
        // makes a `HeldWindow` only of a handle with no pointer
        // (`has_pointer`), or of the content view of an `AppKit` window, which
        // `_found` retains for as long as this value, which the borrow is of.
        #[allow(unsafe_code)]
        let handle = unsafe { WindowHandle::borrow_raw(self.raw) };
        Ok(handle)
    }
}

impl HasDisplayHandle for HeldDisplay {
    fn display_handle(&self) -> Result<DisplayHandle<'_>, HandleError> {
        // SAFETY: as for a window (raw-window-handle 0.6.2
        // `src/borrowed.rs:92-104`): `look_up` makes a `HeldDisplay` only of
        // a handle with no pointer.
        #[allow(unsafe_code)]
        let handle = unsafe { DisplayHandle::borrow_raw(self.raw) };
        Ok(handle)
    }
}

#[cfg(test)]
mod tests {
    use super::{DisplayNumbers, HasDisplayHandle, HasWindowHandle, Refusal, WindowNumbers};
    use std::num::NonZeroUsize;

    #[test]
    fn a_held_handle_lends_the_handle_its_numbers_stand_for() {
        let window = WindowNumbers::Xlib {
            window: 42,
            visual_id: 0,
        };
        let held = window.look_up().expect("an X11 window holds no pointer");
        let lent = held.window_handle().expect("lent");
        assert_eq!(Some(lent.as_raw()), window.raw());
        assert_eq!(WindowNumbers::of(lent), Ok(window));
        assert_eq!(
            super::window_handle_debug(lent.as_raw()),
            format!("{lent:?}")
        );

        let display = DisplayNumbers::Drm { fd: 3 };
        let held = display.look_up().expect("a DRM display holds no pointer");
        let lent = held.display_handle().expect("lent");
        assert_eq!(Some(lent.as_raw()), display.raw());
        assert_eq!(DisplayNumbers::of(lent), Ok(display));
        assert_eq!(
            super::display_handle_debug(lent.as_raw()),
            format!("{lent:?}")
        );
    }

    #[test]
    fn a_pointer_from_ruby_is_never_lent() {
        let surface = NonZeroUsize::new(0x10).expect("not zero");
        let refusal = WindowNumbers::Wayland { surface }.look_up().err();
        assert_eq!(
            refusal,
            Some(Refusal::Argument(
                "Wayland(WaylandWindowHandle { surface: 0x10 }) holds an address, \
                 and nothing can check that an Integer is one"
                    .to_owned()
            ))
        );
        assert!(DisplayNumbers::Wayland { display: surface }
            .look_up()
            .is_err());
    }
}
