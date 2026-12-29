// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The parent window rfd's `set_parent` reads
//! (`gems/rfd/docs/contributors/design.md`, "Parent windows").
//!
//! Ruby's handles are ferro-raw_window_handle's, which its library reads into
//! `WindowNumbers` and `DisplayNumbers`: numbers only, so they can cross to
//! the thread that calls rfd, where `with_parent` builds the raw handles rfd
//! takes from them.
//!
//! Every kind crosses as numbers only where rfd never dereferences it, so
//! a handle made from a wrong Integer cannot corrupt memory: an `HWND` is a
//! handle Windows validates, the portal backend formats an X11 window ID as
//! text without reading the display (rfd
//! `src/backend/xdg_desktop_portal/window_identifier/mod.rs:33-43`), and
//! every backend rfd builds for Linux ignores the kinds of other systems
//! (`mod.rs:39-41`, `src/backend/gtk3/utils.rs:179`,
//! `src/backend/gtk4.rs:251`), which its Windows and macOS backends panic
//! on before reading them, so the gem refuses them there first
//! (`platform::refused_handle`). The gem resolves the rest itself: an
//! `AppKit` window number is looked up by ferro-raw_window_handle's library,
//! on the main thread, which answers nothing for a number that names no
//! window, and a Wayland surface and display are addresses rfd reads through
//! only as a pair, in the portal built with `wayland`, where the gem refuses
//! the pair (`platform::refused_pair`); elsewhere rfd compares or ignores
//! them ("Wayland"). That is why the gem takes each handle's raw form rather
//! than the library's `with_held`, which refuses every pointer.

#[cfg(target_os = "macos")]
use ferro_raw_window_handle_core::HeldWindow;
use ferro_raw_window_handle_core::{
    needs_main_thread, where_looked_up, DisplayNumbers, Refusal, WindowNumbers,
};
use raw_window_handle::{
    DisplayHandle, HandleError, HasDisplayHandle, HasWindowHandle, RawDisplayHandle,
    RawWindowHandle, WindowHandle,
};

use crate::{capture, Panic};

/// A parent as Ruby described it: the window and display, each absent
/// where the Ruby parent answered `nil` (rfd keeps a handle only if
/// reading it succeeds, `src/file_dialog.rs:105-106`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ParentSpec {
    /// The window, if the parent answered one.
    pub window: Option<WindowNumbers>,
    /// The display, if the parent answered one.
    pub display: Option<DisplayNumbers>,
}

impl ParentSpec {
    /// Whether building the parent looks a window up, which happens on the
    /// main thread (`gems/rfd/docs/contributors/design.md`, "`AppKit` windows by
    /// number"). Only macOS looks one up; the portal ignores an `AppKit`
    /// window.
    #[must_use]
    pub const fn needs_main_thread(&self) -> bool {
        needs_main_thread(self.window)
    }

    /// Whether the parent answered a window. rfd keeps only the window
    /// handle as its `parent` (`src/message_dialog.rs:72-79`), so a parent
    /// that answered a display alone is, to rfd, no parent.
    #[must_use]
    pub const fn has_window(&self) -> bool {
        self.window.is_some()
    }

    /// Whether the parent answered a Wayland window and a Wayland display,
    /// the one pair rfd's portal reads through with `wayland` built
    /// (`platform::refused_pair`).
    #[must_use]
    pub const fn is_wayland_pair(&self) -> bool {
        matches!(
            (self.window, self.display),
            (
                Some(WindowNumbers::Wayland { .. }),
                Some(DisplayNumbers::Wayland { .. })
            )
        )
    }

    /// A parent that answers this window and no display.
    #[must_use]
    pub const fn of_window(window: WindowNumbers) -> Self {
        Self {
            window: Some(window),
            display: None,
        }
    }
}

/// A parent window for rfd: the two raw handles `set_parent` reads, and
/// on macOS the window and content view an `AppKit` handle names, held
/// retained while the parent lives so the view rfd retains is alive.
pub struct Parent {
    /// The window rfd gets.
    pub window: Option<RawWindowHandle>,
    display: Option<RawDisplayHandle>,
    #[cfg(target_os = "macos")]
    _looked_up: Option<HeldWindow>,
}

impl std::fmt::Debug for Parent {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter
            .debug_struct("Parent")
            .field("window", &self.window)
            .field("display", &self.display)
            .finish_non_exhaustive()
    }
}

impl HasWindowHandle for Parent {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        let raw = self.window.ok_or(HandleError::Unavailable)?;
        // SAFETY: `borrow_raw` asks that the handle stay valid while the
        // borrow lives. rfd only copies the raw handle out
        // (`src/file_dialog.rs:105`), and every kind `window` holds is
        // either never dereferenced (module docs: Windows checks an
        // `HWND` it is given, an X11 ID becomes text, a Wayland surface is
        // compared or ignored, since `parent` refuses it with a Wayland
        // display in the one build that reads them, and every other kind
        // is ignored on Linux and refused by `parent` on Windows and macOS,
        // where rfd would panic on it before reading it) or, for `AppKit`,
        // the content view of a window `AppKit` looked up, which
        // `_looked_up` keeps retained for as long as this parent lives,
        // and the parent outlives rfd's call (`with_parent`).
        #[allow(unsafe_code)]
        let handle = unsafe { WindowHandle::borrow_raw(raw) };
        Ok(handle)
    }
}

impl HasDisplayHandle for Parent {
    fn display_handle(&self) -> Result<DisplayHandle<'_>, HandleError> {
        let raw = self.display.ok_or(HandleError::Unavailable)?;
        // SAFETY: as for the window above; rfd reads a display handle
        // only as a Wayland display beside a Wayland window, in the portal
        // built with `wayland` (rfd `window_identifier/mod.rs:33-38`), a
        // pair `parent` refuses in that build, and the macOS backend reads
        // none.
        #[allow(unsafe_code)]
        let handle = unsafe { DisplayHandle::borrow_raw(raw) };
        Ok(handle)
    }
}

impl Parent {
    /// The parent `spec` describes with no lookup: every kind but an
    /// `AppKit` window, which has no raw handle, and which the portal ignores
    /// off macOS (`gems/rfd/docs/contributors/design.md`, "`AppKit` windows by
    /// number").
    fn without_lookup(spec: ParentSpec) -> Self {
        Self {
            window: spec.window.and_then(WindowNumbers::raw),
            display: spec.display.and_then(DisplayNumbers::raw),
            #[cfg(target_os = "macos")]
            _looked_up: None,
        }
    }

    /// The parent `spec` describes, looking an `AppKit` window up, which
    /// only the main thread may do.
    #[cfg(target_os = "macos")]
    fn build(spec: ParentSpec) -> Result<Self, Refusal> {
        let Some(window @ WindowNumbers::AppKit { .. }) = spec.window else {
            return Ok(Self::without_lookup(spec));
        };
        let looked_up = window.look_up()?;
        Ok(Self {
            window: looked_up.window_handle().ok().map(|handle| handle.as_raw()),
            display: spec.display.and_then(DisplayNumbers::raw),
            _looked_up: Some(looked_up),
        })
    }
}

/// Runs `job` with the parent `spec` describes, and returns its value, or why
/// the parent was refused, or the panic it caught.
///
/// A parent that looks a window up runs, with `job`, on the main thread: here
/// when this is it, else through the running app's main thread, as rfd hops
/// there for a sync dialog (rfd `src/backend/macos/utils.rs:20-27`); with no
/// running app it is refused (`gems/rfd/docs/contributors/design.md`,
/// "`AppKit` windows by number"). The parent lives until `job` returns, and
/// both run before any Ruby value is made. Run it with the GVL released where
/// it may wait for the main thread.
///
/// # Errors
///
/// The panic it caught, or, inside the `Ok`, why the parent was refused.
pub fn with_parent<T: Send>(
    spec: Option<ParentSpec>,
    job: impl FnOnce(Option<&Parent>) -> T + Send,
) -> Result<Result<T, Refusal>, Panic> {
    let work = move || {
        capture(move || {
            #[cfg(target_os = "macos")]
            let parent = spec.map(Parent::build).transpose()?;
            // Off macOS nothing is looked up, so building cannot fail.
            #[cfg(not(target_os = "macos"))]
            let parent = spec.map(Parent::without_lookup);
            Ok(job(parent.as_ref()))
        })
    };
    where_looked_up(spec.and_then(|spec| spec.window), work)
        .unwrap_or_else(|refusal| Ok(Err(refusal)))
}

#[cfg(test)]
mod tests {
    use super::{with_parent, Parent, ParentSpec};
    use ferro_raw_window_handle_core::{DisplayNumbers, WindowNumbers};
    use raw_window_handle::{
        HandleError, HasDisplayHandle, HasWindowHandle, RawDisplayHandle, RawWindowHandle,
        WindowsDisplayHandle, XlibWindowHandle,
    };
    #[cfg(any(target_os = "macos", windows))]
    use std::num::NonZeroU32;

    #[test]
    fn a_parent_lends_rfd_the_handles_it_holds() {
        let window = RawWindowHandle::Xlib(XlibWindowHandle::new(42));
        let display = RawDisplayHandle::Windows(WindowsDisplayHandle::new());
        let parent = Parent {
            window: Some(window),
            display: Some(display),
            #[cfg(target_os = "macos")]
            _looked_up: None,
        };
        assert_eq!(
            parent.window_handle().map(|h| h.as_raw()).ok(),
            Some(window)
        );
        assert_eq!(
            parent.display_handle().map(|h| h.as_raw()).ok(),
            Some(display)
        );
    }

    #[test]
    fn a_missing_handle_is_unavailable_which_rfd_keeps_as_none() {
        let parent = Parent {
            window: None,
            display: None,
            #[cfg(target_os = "macos")]
            _looked_up: None,
        };
        assert!(matches!(
            parent.window_handle(),
            Err(HandleError::Unavailable)
        ));
        assert!(matches!(
            parent.display_handle(),
            Err(HandleError::Unavailable)
        ));
        let dialog = rfd::FileDialog::new().set_parent(&parent);
        assert!(format!("{dialog:?}").contains("parent: None, parent_display: None"));
    }

    /// A parent that answers an `AppKit` display and no window.
    const fn display_only() -> ParentSpec {
        ParentSpec {
            window: None,
            display: Some(DisplayNumbers::AppKit {}),
        }
    }

    fn appkit(window_number: isize) -> ParentSpec {
        ParentSpec::of_window(WindowNumbers::AppKit { window_number })
    }

    /// A parent that needs no lookup is built where the job runs.
    #[test]
    fn a_parent_without_a_lookup_runs_its_job_here() {
        let spec = ParentSpec {
            window: Some(WindowNumbers::Xlib {
                window: 42,
                visual_id: 0,
            }),
            display: None,
        };
        let here = std::thread::current().id();
        let outcome = with_parent(Some(spec), |parent| {
            (
                std::thread::current().id(),
                parent.and_then(|parent| parent.window_handle().ok().map(|h| h.as_raw()))
                    == Some(RawWindowHandle::Xlib(XlibWindowHandle::new(42))),
            )
        });
        assert_eq!(outcome, Ok(Ok((here, true))));
    }

    /// The test harness runs tests off the main thread, with no app, so
    /// macOS cannot reach the main thread to look the window up; the
    /// portal ignores an `AppKit` window (`gems/rfd/docs/contributors/design.md`,
    /// "`AppKit` windows by number").
    #[test]
    fn an_appkit_window_is_looked_up_only_on_macos() {
        let outcome = with_parent(Some(appkit(7)), |parent| {
            parent.map(|parent| parent.window_handle().is_ok())
        });
        #[cfg(not(target_os = "macos"))]
        let expected = Ok(Ok(Some(false)));
        #[cfg(target_os = "macos")]
        let expected = if ferro_raw_window_handle_core::is_main_thread() {
            // One test thread runs tests on the main thread, where the
            // lookup runs, and with no app finds no window.
            Ok(Err(crate::handles::Refusal::Argument(
                "no window of this app has window number 7".to_owned(),
            )))
        } else {
            Ok(Err(crate::handles::Refusal::OffMain))
        };
        assert_eq!(outcome, expected);
        assert_eq!(appkit(7).needs_main_thread(), cfg!(target_os = "macos"));
    }

    /// rfd's macOS backend tells a sheet from a free alert by the window
    /// handle alone (`src/backend/macos/message_dialog.rs:172-183`), and a
    /// parent that answers no window leaves rfd's `parent` `None`
    /// (`src/message_dialog.rs:72-79`), whatever display it answers.
    #[test]
    fn only_a_parent_with_a_window_has_one_for_rfd() {
        let display_only = display_only();
        assert!(!display_only.has_window());
        assert!(appkit(7).has_window());
        let dialog = rfd::MessageDialog::new().set_parent(&Parent::without_lookup(display_only));
        assert!(format!("{dialog:?}").contains("parent: None, parent_display: Some(AppKit("));
    }

    /// Only a Wayland window with a Wayland display is refused, and only
    /// where rfd reads them (`platform::READS_WAYLAND`): rfd's portal
    /// matches no other pair with a Wayland window
    /// (`window_identifier/mod.rs:33-41`).
    #[test]
    fn only_the_wayland_pair_is_refused_and_only_where_rfd_reads_it() {
        let address = std::num::NonZeroUsize::new(0x10).expect("non-zero");
        let window = Some(WindowNumbers::Wayland { surface: address });
        let pair = ParentSpec {
            window,
            display: Some(DisplayNumbers::Wayland { display: address }),
        };
        let others = [
            ParentSpec {
                window,
                display: None,
            },
            ParentSpec {
                window,
                display: Some(DisplayNumbers::Xlib {
                    display: None,
                    screen: 0,
                }),
            },
            ParentSpec {
                window: None,
                display: Some(DisplayNumbers::Wayland { display: address }),
            },
        ];
        assert_eq!(
            crate::platform::refused_pair(&pair),
            crate::platform::READS_WAYLAND.then_some(crate::platform::WAYLAND_PAIR)
        );
        assert!(others
            .iter()
            .all(|spec| crate::platform::refused_pair(spec).is_none()));
        assert_eq!(
            crate::platform::READS_WAYLAND,
            cfg!(all(
                not(any(target_os = "macos", windows)),
                feature = "xdg-portal",
                feature = "wayland"
            ))
        );
    }

    /// A window of every kind raw-window-handle 0.6.2 has but Win32 and
    /// `AppKit`, whose pointers are `0x10`.
    #[cfg(any(target_os = "macos", windows))]
    fn other_systems_windows() -> Vec<WindowNumbers> {
        let address = std::num::NonZeroUsize::new(0x10).expect("non-zero");
        vec![
            WindowNumbers::Xlib {
                window: 42,
                visual_id: 0,
            },
            WindowNumbers::Xcb {
                window: NonZeroU32::new(42).expect("non-zero"),
                visual_id: None,
            },
            WindowNumbers::Wayland { surface: address },
            WindowNumbers::UiKit {
                ui_view: address,
                ui_view_controller: None,
            },
            WindowNumbers::Orbital { window: address },
            WindowNumbers::OhosNdk {
                native_window: address,
            },
            WindowNumbers::Drm { plane: 0 },
            WindowNumbers::Gbm {
                gbm_surface: address,
            },
            WindowNumbers::WinRt {
                core_window: address,
            },
            WindowNumbers::Web { id: 1 },
            WindowNumbers::WebCanvas { obj: address },
            WindowNumbers::WebOffscreenCanvas { obj: address },
            WindowNumbers::AndroidNdk {
                a_native_window: address,
            },
            WindowNumbers::Haiku {
                b_window: address,
                b_direct_window: None,
            },
        ]
    }

    /// rfd's own panics for a window handle it cannot use are the text the
    /// gem refuses with (`platform::refused_handle`), for every kind of
    /// another system, at each place rfd converts a parent. On macOS that
    /// is one function (`src/backend/macos/utils.rs:34-45`), which rfd's
    /// async file and message dialogs call on the calling thread before
    /// they build anything (`src/backend/macos/file_dialog.rs:50-51`,
    /// `message_dialog.rs:172-181`). On Windows it is three matches: the
    /// open and save dialogs convert the parent after creating the COM
    /// dialog object and before showing it
    /// (`win_cid/file_dialog/dialog_ffi.rs:165-187`), and the message
    /// dialog before it calls `MessageBoxW` or the task dialog
    /// (`win_cid/message_dialog.rs:53-57`). So none opens a dialog, and none
    /// reads the handle before it panics. The portal backend panics on
    /// none.
    #[cfg(any(target_os = "macos", windows))]
    #[test]
    fn rfd_panics_on_a_refused_handle_with_the_refusals_text() {
        for spec in other_systems_windows() {
            let parent = Parent::without_lookup(ParentSpec::of_window(spec));
            #[cfg(target_os = "macos")]
            let panics = [
                crate::capture(|| {
                    drop(rfd::AsyncFileDialog::new().set_parent(&parent).pick_file());
                }),
                crate::capture(|| {
                    drop(rfd::AsyncMessageDialog::new().set_parent(&parent).show());
                }),
            ];
            #[cfg(windows)]
            let panics = [
                crate::capture(|| drop(rfd::FileDialog::new().set_parent(&parent).pick_file())),
                crate::capture(|| drop(rfd::FileDialog::new().set_parent(&parent).save_file())),
                crate::capture(|| drop(rfd::MessageDialog::new().set_parent(&parent).show())),
            ];
            for panicked in panics {
                assert_eq!(
                    panicked.err().map(|panic| panic.0),
                    crate::platform::refused_handle(&spec).map(str::to_owned),
                    "{spec:?}"
                );
            }
        }
    }
}
