// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! The parent window rfd's `set_parent` reads
//! (`doc/contributors/design/gems/rfd.md`, "Parent windows").
//!
//! Ruby passes each handle as a tagged Array built from a handle value:
//! `[:Win32, hwnd, hinstance]`, `[:Xlib, window, visual_id]`,
//! `[:Xcb, window, visual_id]`, `[:Wayland, surface]`, or
//! `[:AppKit, window_number]` for the window, and `[:Windows]`,
//! `[:Xlib, display, screen]`, `[:Xcb, connection, screen]`,
//! `[:Wayland, display]`, or `[:AppKit]` for the display. They
//! become a `ParentSpec`, numbers only, under the GVL; the raw handles rfd
//! takes are built from it in `with_parent`, on the thread that calls rfd.
//!
//! Only kinds rfd never dereferences, or that the gem resolves itself,
//! are accepted, so a handle made from a wrong Integer cannot corrupt
//! memory: an `HWND` is a handle Windows validates, the portal backend
//! formats an X11 window ID as text without reading the display (rfd
//! `src/backend/xdg_desktop_portal/window_identifier/mod.rs:33-43`), and
//! an `AppKit` window number is looked up by `AppKit`, on the main thread,
//! which answers nothing for a number that names no window
//! ("`AppKit` windows by number"). A Wayland surface and display are addresses rfd reads
//! through only as a pair, in the portal built with `wayland`, where the
//! gem refuses the pair (`platform::refused_pair`); elsewhere rfd compares
//! or ignores them ("Wayland").

use std::ffi::{c_int, c_ulong, c_void};
use std::num::{NonZeroIsize, NonZeroU32, NonZeroUsize};
use std::ptr::NonNull;

use magnus::{prelude::*, Error, RArray, Ruby, Symbol, Value};
use raw_window_handle::{
    AppKitDisplayHandle, DisplayHandle, HandleError, HasDisplayHandle, HasWindowHandle,
    RawDisplayHandle, RawWindowHandle, WaylandDisplayHandle, WaylandWindowHandle,
    Win32WindowHandle, WindowHandle, WindowsDisplayHandle, XcbDisplayHandle, XcbWindowHandle,
    XlibDisplayHandle, XlibWindowHandle,
};

use crate::{capture, platform, Panic};

/// A window as Ruby named it, holding numbers only, so it can cross to
/// the main thread.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WindowSpec {
    /// raw-window-handle's `Win32WindowHandle` (`src/windows.rs:52-57`).
    Win32 {
        hwnd: NonZeroIsize,
        hinstance: Option<NonZeroIsize>,
    },
    /// raw-window-handle's `XlibWindowHandle` (`src/unix.rs:48-53`).
    Xlib { window: c_ulong, visual_id: c_ulong },
    /// raw-window-handle's `XcbWindowHandle` (`src/unix.rs:122-127`).
    Xcb {
        window: NonZeroU32,
        visual_id: Option<NonZeroU32>,
    },
    /// raw-window-handle's `WaylandWindowHandle` (`src/unix.rs:181-187`).
    Wayland { surface: NonZeroUsize },
    /// An `AppKit` window by its `windowNumber`, which stands in for
    /// raw-window-handle's `AppKitWindowHandle`
    /// (`doc/contributors/design/gems/rfd.md`, "`AppKit` windows by number").
    AppKit { window_number: isize },
}

/// A display as Ruby named it; addresses are kept as numbers, never
/// followed (module docs).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DisplaySpec {
    Windows,
    Xlib {
        display: Option<NonZeroUsize>,
        screen: c_int,
    },
    Xcb {
        connection: Option<NonZeroUsize>,
        screen: c_int,
    },
    Wayland {
        display: NonZeroUsize,
    },
    AppKit,
}

/// A parent as Ruby described it: the window and display, each absent
/// where the Ruby parent answered `nil` (rfd keeps a handle only if
/// reading it succeeds, `src/file_dialog.rs:105-106`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ParentSpec {
    window: Option<WindowSpec>,
    display: Option<DisplaySpec>,
}

impl ParentSpec {
    /// Whether building the parent looks a window up, which happens on the
    /// main thread (`doc/contributors/design/gems/rfd.md`, "`AppKit` windows by
    /// number"). Only macOS looks one up; the portal ignores an `AppKit`
    /// window.
    pub const fn needs_main_thread(&self) -> bool {
        cfg!(target_os = "macos") && matches!(self.window, Some(WindowSpec::AppKit { .. }))
    }

    /// Whether the parent answered a window. rfd keeps only the window
    /// handle as its `parent` (`src/message_dialog.rs:72-79`), so a parent
    /// that answered a display alone is, to rfd, no parent.
    pub const fn has_window(&self) -> bool {
        self.window.is_some()
    }

    /// Whether the parent answered a Wayland window and a Wayland display,
    /// the one pair rfd's portal reads through with `wayland` built
    /// (`platform::refused_pair`).
    pub const fn is_wayland_pair(&self) -> bool {
        matches!(
            (self.window, self.display),
            (
                Some(WindowSpec::Wayland { .. }),
                Some(DisplaySpec::Wayland { .. })
            )
        )
    }

    /// A parent that answers this window and no display.
    pub const fn of_window(window: WindowSpec) -> Self {
        Self {
            window: Some(window),
            display: None,
        }
    }
}

#[cfg(test)]
impl ParentSpec {
    /// A parent that answers an `AppKit` display and no window.
    pub const fn display_only() -> Self {
        Self {
            window: None,
            display: Some(DisplaySpec::AppKit),
        }
    }
}

/// A parent window for rfd: the two raw handles `set_parent` reads, and
/// on macOS the window and content view an `AppKit` handle names, held
/// retained while the parent lives so the view rfd retains is alive.
pub struct Parent {
    window: Option<RawWindowHandle>,
    display: Option<RawDisplayHandle>,
    #[cfg(target_os = "macos")]
    _looked_up: Option<platform::LookedUp>,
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
        // `HWND` it is given, an X11 ID becomes text, and a Wayland
        // surface is compared or ignored, since `parent` refuses it with a
        // Wayland display in the one build that reads them) or, for
        // `AppKit`, the content view of a window `AppKit` looked up, which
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

/// A pointer from an address rfd never follows (module docs).
fn pointer(address: NonZeroUsize) -> NonNull<c_void> {
    NonNull::with_exposed_provenance(address)
}

impl WindowSpec {
    /// The raw handle for every kind but `AppKit`, which `Parent::build`
    /// looks up.
    fn raw(self) -> Option<RawWindowHandle> {
        match self {
            Self::Win32 { hwnd, hinstance } => {
                let mut handle = Win32WindowHandle::new(hwnd);
                handle.hinstance = hinstance;
                Some(RawWindowHandle::Win32(handle))
            }
            Self::Xlib { window, visual_id } => {
                let mut handle = XlibWindowHandle::new(window);
                handle.visual_id = visual_id;
                Some(RawWindowHandle::Xlib(handle))
            }
            Self::Xcb { window, visual_id } => {
                let mut handle = XcbWindowHandle::new(window);
                handle.visual_id = visual_id;
                Some(RawWindowHandle::Xcb(handle))
            }
            Self::Wayland { surface } => Some(RawWindowHandle::Wayland(WaylandWindowHandle::new(
                pointer(surface),
            ))),
            Self::AppKit { .. } => None,
        }
    }
}

impl DisplaySpec {
    fn raw(self) -> RawDisplayHandle {
        match self {
            Self::Windows => RawDisplayHandle::Windows(WindowsDisplayHandle::new()),
            Self::Xlib { display, screen } => {
                RawDisplayHandle::Xlib(XlibDisplayHandle::new(display.map(pointer), screen))
            }
            Self::Xcb { connection, screen } => {
                RawDisplayHandle::Xcb(XcbDisplayHandle::new(connection.map(pointer), screen))
            }
            Self::Wayland { display } => {
                RawDisplayHandle::Wayland(WaylandDisplayHandle::new(pointer(display)))
            }
            Self::AppKit => RawDisplayHandle::AppKit(AppKitDisplayHandle::new()),
        }
    }
}

impl Parent {
    /// The parent `spec` describes with no lookup: every kind but an
    /// `AppKit` window, which the portal ignores off macOS
    /// (`doc/contributors/design/gems/rfd.md`, "`AppKit` windows by number").
    fn without_lookup(spec: ParentSpec) -> Self {
        Self {
            window: spec.window.and_then(WindowSpec::raw),
            display: spec.display.map(DisplaySpec::raw),
            #[cfg(target_os = "macos")]
            _looked_up: None,
        }
    }

    /// The parent `spec` describes, looking an `AppKit` window up, which
    /// only the main thread may do.
    #[cfg(target_os = "macos")]
    fn build(spec: ParentSpec) -> Result<Self, platform::Refusal> {
        let Some(WindowSpec::AppKit { window_number }) = spec.window else {
            return Ok(Self::without_lookup(spec));
        };
        let looked_up = platform::look_up(window_number)?;
        Ok(Self {
            window: Some(looked_up.raw()),
            display: spec.display.map(DisplaySpec::raw),
            _looked_up: Some(looked_up),
        })
    }
}

/// Runs `job` with the parent `spec` describes, and returns its value,
/// or why the parent was refused, or the panic it caught. A parent that
/// looks a window up runs, with `job`, on the main thread: here when this
/// is it, else through the running app's main thread, as rfd hops there
/// for a sync dialog (rfd
/// `src/backend/macos/utils.rs:20-27`); with no running app it is
/// refused (`doc/contributors/design/gems/rfd.md`, "`AppKit` windows by
/// number"). The parent lives until `job` returns,
/// and both run before any Ruby value is made. Run it with the GVL
/// released where it may wait for the main thread.
pub fn with_parent<T: Send>(
    spec: Option<ParentSpec>,
    job: impl FnOnce(Option<&Parent>) -> T + Send,
) -> Result<Result<T, platform::Refusal>, Panic> {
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
    #[cfg(target_os = "macos")]
    if spec.is_some_and(|spec| spec.needs_main_thread()) {
        return platform::on_main(work).unwrap_or_else(|refusal| Ok(Err(refusal)));
    }
    work()
}

/// The `RangeError` for a zero where raw-window-handle holds a `NonZero`
/// integer, with the text Rust gives when it converts one
/// (`TryFromIntError`).
fn out_of_range(ruby: &Ruby) -> Error {
    let message = NonZeroU32::try_from(0_u32)
        .err()
        .map_or_else(String::new, |error| error.to_string());
    Error::new(ruby.exception_range_error(), message)
}

fn non_zero_isize(ruby: &Ruby, value: Value) -> Result<NonZeroIsize, Error> {
    NonZeroIsize::new(isize::try_convert(value)?).ok_or_else(|| out_of_range(ruby))
}

fn non_zero_u32(ruby: &Ruby, value: Value) -> Result<NonZeroU32, Error> {
    NonZeroU32::new(u32::try_convert(value)?).ok_or_else(|| out_of_range(ruby))
}

fn optional<T>(
    value: Value,
    convert: impl FnOnce(Value) -> Result<T, Error>,
) -> Result<Option<T>, Error> {
    if value.is_nil() {
        Ok(None)
    } else {
        convert(value).map(Some)
    }
}

/// A pointer-sized address from Ruby, or `None` for `nil`. rfd never
/// dereferences the display pointers this carries (module docs).
fn address(ruby: &Ruby, value: Value) -> Result<Option<NonZeroUsize>, Error> {
    optional(value, |value| non_zero_usize(ruby, value))
}

fn non_zero_usize(ruby: &Ruby, value: Value) -> Result<NonZeroUsize, Error> {
    NonZeroUsize::new(usize::try_convert(value)?).ok_or_else(|| out_of_range(ruby))
}

fn tag(tuple: RArray) -> Result<String, Error> {
    let tag: Symbol = tuple.entry(0)?;
    Ok(tag.name()?.into_owned())
}

fn unknown(ruby: &Ruby, what: &str, name: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("unknown {what} handle {name}"),
    )
}

/// The window a tagged Array describes.
fn window(ruby: &Ruby, tuple: RArray) -> Result<WindowSpec, Error> {
    let name = tag(tuple)?;
    match name.as_str() {
        "Win32" => Ok(WindowSpec::Win32 {
            hwnd: non_zero_isize(ruby, tuple.entry(1)?)?,
            hinstance: optional(tuple.entry(2)?, |value| non_zero_isize(ruby, value))?,
        }),
        "Xlib" => Ok(WindowSpec::Xlib {
            window: c_ulong::try_convert(tuple.entry(1)?)?,
            visual_id: c_ulong::try_convert(tuple.entry(2)?)?,
        }),
        "Xcb" => Ok(WindowSpec::Xcb {
            window: non_zero_u32(ruby, tuple.entry(1)?)?,
            visual_id: optional(tuple.entry(2)?, |value| non_zero_u32(ruby, value))?,
        }),
        "Wayland" => Ok(WindowSpec::Wayland {
            surface: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "AppKit" => Ok(WindowSpec::AppKit {
            window_number: isize::try_convert(tuple.entry(1)?)?,
        }),
        other => Err(unknown(ruby, "window", other)),
    }
}

/// The display a tagged Array describes.
fn display(ruby: &Ruby, tuple: RArray) -> Result<DisplaySpec, Error> {
    let name = tag(tuple)?;
    match name.as_str() {
        "Windows" => Ok(DisplaySpec::Windows),
        "Xlib" => Ok(DisplaySpec::Xlib {
            display: address(ruby, tuple.entry(1)?)?,
            screen: c_int::try_convert(tuple.entry(2)?)?,
        }),
        "Xcb" => Ok(DisplaySpec::Xcb {
            connection: address(ruby, tuple.entry(1)?)?,
            screen: c_int::try_convert(tuple.entry(2)?)?,
        }),
        "Wayland" => Ok(DisplaySpec::Wayland {
            display: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "AppKit" => Ok(DisplaySpec::AppKit),
        other => Err(unknown(ruby, "display", other)),
    }
}

/// The parent a `[window, display]` pair describes, refusing a window
/// kind rfd would panic on here with rfd's own message
/// (`doc/contributors/design/gems/rfd.md`, "Inputs rfd is known to panic on").
pub fn parent(ruby: &Ruby, pair: (Option<RArray>, Option<RArray>)) -> Result<ParentSpec, Error> {
    let window = pair.0.map(|tuple| window(ruby, tuple)).transpose()?;
    if let Some(message) = window.as_ref().and_then(platform::refused_handle) {
        return Err(Error::new(ruby.exception_arg_error(), message));
    }
    let display = pair.1.map(|tuple| display(ruby, tuple)).transpose()?;
    let spec = ParentSpec { window, display };
    if let Some(message) = platform::refused_pair(&spec) {
        return Err(Error::new(ruby.exception_arg_error(), message));
    }
    Ok(spec)
}

/// `Native.check_parent`: refuses a parent `set_parent` cannot take, when
/// it is set rather than when the dialog runs.
pub fn check_parent(ruby: &Ruby, pair: (Option<RArray>, Option<RArray>)) -> Result<(), Error> {
    parent(ruby, pair).map(|_| ())
}

/// raw-window-handle's derived `Debug` of the struct inside `raw`
/// (`src/windows.rs:51`, `src/unix.rs:47`, `:121`, `src/appkit.rs:87`):
/// the struct's own text, without the enum variant around it.
fn window_struct_debug(raw: RawWindowHandle) -> String {
    match raw {
        RawWindowHandle::Win32(handle) => format!("{handle:?}"),
        RawWindowHandle::Xlib(handle) => format!("{handle:?}"),
        RawWindowHandle::Xcb(handle) => format!("{handle:?}"),
        RawWindowHandle::Wayland(handle) => format!("{handle:?}"),
        RawWindowHandle::AppKit(handle) => format!("{handle:?}"),
        other => format!("{other:?}"),
    }
}

/// raw-window-handle's derived `Debug` of the struct inside `raw`
/// (`src/windows.rs:11`, `src/unix.rs:7`, `:81`, `src/appkit.rs:8`).
fn display_struct_debug(raw: RawDisplayHandle) -> String {
    match raw {
        RawDisplayHandle::Windows(handle) => format!("{handle:?}"),
        RawDisplayHandle::Xlib(handle) => format!("{handle:?}"),
        RawDisplayHandle::Xcb(handle) => format!("{handle:?}"),
        RawDisplayHandle::Wayland(handle) => format!("{handle:?}"),
        RawDisplayHandle::AppKit(handle) => format!("{handle:?}"),
        other => format!("{other:?}"),
    }
}

/// `Native.window_handle_debug`: raw-window-handle's `Debug` of the window
/// handle a tagged Array describes. An `AppKit` window is looked up, as a
/// dialog's would be, for the content view its `ns_view` holds
/// (`doc/contributors/design/gems/rfd.md`, "`AppKit` windows by number"); Ruby
/// asks for that only on macOS, and elsewhere there is no view to show.
pub fn window_debug(ruby: &Ruby, tuple: RArray) -> Result<String, Error> {
    let spec = ParentSpec::of_window(window(ruby, tuple)?);
    crate::dialogs::describe(ruby, Some(spec), |parent| {
        parent
            .and_then(|parent| parent.window)
            .map(window_struct_debug)
    })?
    .ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            "an AppKitWindowHandle names a view only on macOS",
        )
    })
}

/// `Native.display_handle_debug`: raw-window-handle's `Debug` of the
/// display handle a tagged Array describes.
pub fn display_debug(ruby: &Ruby, tuple: RArray) -> Result<String, Error> {
    display(ruby, tuple).map(|spec| display_struct_debug(spec.raw()))
}

#[cfg(test)]
mod tests {
    use super::{
        display_struct_debug, window_struct_debug, with_parent, DisplaySpec, Parent, ParentSpec,
        WindowSpec,
    };
    use raw_window_handle::{
        HandleError, HasDisplayHandle, HasWindowHandle, RawDisplayHandle, RawWindowHandle,
        WindowsDisplayHandle, XlibWindowHandle,
    };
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

    /// The Ruby side refuses a zero with this text (`out_of_range`).
    #[test]
    fn a_zero_reads_as_rusts_out_of_range_error() {
        assert_eq!(
            NonZeroU32::try_from(0_u32).map_err(|error| error.to_string()),
            Err("number would be zero for non-zero type".to_owned())
        );
    }

    fn appkit(window_number: isize) -> ParentSpec {
        ParentSpec {
            window: Some(WindowSpec::AppKit { window_number }),
            display: None,
        }
    }

    /// A parent that needs no lookup is built where the job runs.
    #[test]
    fn a_parent_without_a_lookup_runs_its_job_here() {
        let spec = ParentSpec {
            window: Some(WindowSpec::Xlib {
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
    /// portal ignores an `AppKit` window (`doc/contributors/design/gems/rfd.md`,
    /// "`AppKit` windows by number").
    #[test]
    fn an_appkit_window_is_looked_up_only_on_macos() {
        let outcome = with_parent(Some(appkit(7)), |parent| {
            parent.map(|parent| parent.window_handle().is_ok())
        });
        #[cfg(not(target_os = "macos"))]
        let expected = Ok(Ok(Some(false)));
        #[cfg(target_os = "macos")]
        let expected = if crate::platform::is_main_thread() {
            // One test thread runs tests on the main thread, where the
            // lookup runs, and with no app finds no window.
            Ok(Err(crate::platform::Refusal::Unknown(
                "no window of this app has window number 7".to_owned(),
            )))
        } else {
            Ok(Err(crate::platform::Refusal::OffMain))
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
        let display_only = ParentSpec::display_only();
        assert!(!display_only.has_window());
        assert!(appkit(7).has_window());
        let dialog = rfd::MessageDialog::new().set_parent(&Parent::without_lookup(display_only));
        assert!(format!("{dialog:?}").contains("parent: None, parent_display: Some(AppKit("));
    }

    /// The texts `debug` answers are raw-window-handle's derived `Debug` of
    /// the struct, without the enum variant around it.
    #[test]
    fn handles_debug_as_raw_window_handle_derives() {
        use raw_window_handle::{
            AppKitDisplayHandle, Win32WindowHandle, XcbDisplayHandle, XcbWindowHandle,
            XlibDisplayHandle,
        };
        use std::num::NonZeroIsize;
        let hwnd = NonZeroIsize::new(7).expect("non-zero");
        assert_eq!(
            window_struct_debug(RawWindowHandle::Win32(Win32WindowHandle::new(hwnd))),
            "Win32WindowHandle { hwnd: 7, hinstance: None }"
        );
        assert_eq!(
            window_struct_debug(RawWindowHandle::Xlib(XlibWindowHandle::new(5))),
            "XlibWindowHandle { window: 5, visual_id: 0 }"
        );
        let window = NonZeroU32::new(5).expect("non-zero");
        assert_eq!(
            window_struct_debug(RawWindowHandle::Xcb(XcbWindowHandle::new(window))),
            "XcbWindowHandle { window: 5, visual_id: None }"
        );
        assert_eq!(
            display_struct_debug(RawDisplayHandle::Windows(WindowsDisplayHandle::new())),
            "WindowsDisplayHandle"
        );
        assert_eq!(
            display_struct_debug(RawDisplayHandle::AppKit(AppKitDisplayHandle::new())),
            "AppKitDisplayHandle"
        );
        assert_eq!(
            display_struct_debug(RawDisplayHandle::Xlib(XlibDisplayHandle::new(None, 1))),
            "XlibDisplayHandle { display: None, screen: 1 }"
        );
        let connection = super::pointer(std::num::NonZeroUsize::new(0x10).expect("non-zero"));
        assert_eq!(
            display_struct_debug(RawDisplayHandle::Xcb(XcbDisplayHandle::new(
                Some(connection),
                2
            ))),
            "XcbDisplayHandle { connection: Some(0x10), screen: 2 }"
        );
    }

    /// raw-window-handle prints a Wayland handle's `NonNull` as an address
    /// (`src/unix.rs:155`, `:183`).
    #[test]
    fn wayland_handles_debug_as_raw_window_handle_derives() {
        let address = std::num::NonZeroUsize::new(0x10).expect("non-zero");
        assert_eq!(
            window_struct_debug(WindowSpec::Wayland { surface: address }.raw().expect("raw")),
            "WaylandWindowHandle { surface: 0x10 }"
        );
        assert_eq!(
            display_struct_debug(DisplaySpec::Wayland { display: address }.raw()),
            "WaylandDisplayHandle { display: 0x10 }"
        );
    }

    /// Only a Wayland window with a Wayland display is refused, and only
    /// where rfd reads them (`platform::READS_WAYLAND`): rfd's portal
    /// matches no other pair with a Wayland window
    /// (`window_identifier/mod.rs:33-41`).
    #[test]
    fn only_the_wayland_pair_is_refused_and_only_where_rfd_reads_it() {
        let address = std::num::NonZeroUsize::new(0x10).expect("non-zero");
        let window = Some(WindowSpec::Wayland { surface: address });
        let pair = ParentSpec {
            window,
            display: Some(DisplaySpec::Wayland { display: address }),
        };
        let others = [
            ParentSpec {
                window,
                display: None,
            },
            ParentSpec {
                window,
                display: Some(DisplaySpec::Xlib {
                    display: None,
                    screen: 0,
                }),
            },
            ParentSpec {
                window: None,
                display: Some(DisplaySpec::Wayland { display: address }),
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

    /// rfd's own panic for a window handle it cannot use is the text the
    /// gem refuses with (`platform::refused_handle`). On macOS rfd's async
    /// dialog converts its parent on the calling thread before it builds
    /// anything (`src/backend/macos/file_dialog.rs:50-51`); on Windows the
    /// sync dialog converts it after creating the COM dialog object and
    /// before showing it (`win_cid/file_dialog/dialog_ffi.rs:165-175`). So
    /// neither opens a dialog. The portal backend panics on none.
    #[cfg(any(target_os = "macos", windows))]
    #[test]
    fn rfd_panics_on_a_refused_handle_with_the_refusals_text() {
        let spec = WindowSpec::Xlib {
            window: 42,
            visual_id: 0,
        };
        let parent = Parent::without_lookup(ParentSpec::of_window(spec));
        #[cfg(target_os = "macos")]
        let panicked = crate::capture(|| {
            drop(rfd::AsyncFileDialog::new().set_parent(&parent).pick_file());
        });
        #[cfg(windows)]
        let panicked = crate::capture(|| rfd::FileDialog::new().set_parent(&parent).pick_file());
        assert_eq!(
            panicked.err().map(|panic| panic.0),
            crate::platform::refused_handle(&spec).map(str::to_owned)
        );
    }
}
