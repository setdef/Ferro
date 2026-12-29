// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The parent window a tagged Array from Ruby describes, as
//! `ferro_rfd_core`'s `handles.rs` takes it, which says what each kind crosses
//! as and why.

use std::ffi::{c_int, c_ulong};
use std::num::{NonZeroIsize, NonZeroU32, NonZeroUsize};

use ferro_rfd_core::handles::{
    display_struct_debug, window_struct_debug, DisplaySpec, ParentSpec, WindowSpec,
};
use ferro_rfd_core::{capture, platform};
use magnus::{prelude::*, Error, RArray, RString, Ruby, Symbol, Value};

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
        "UiKit" => Ok(WindowSpec::UiKit {
            ui_view: non_zero_usize(ruby, tuple.entry(1)?)?,
            ui_view_controller: address(ruby, tuple.entry(2)?)?,
        }),
        "Orbital" => Ok(WindowSpec::Orbital {
            window: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "OhosNdk" => Ok(WindowSpec::OhosNdk {
            native_window: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "Drm" => Ok(WindowSpec::Drm {
            plane: u32::try_convert(tuple.entry(1)?)?,
        }),
        "Gbm" => Ok(WindowSpec::Gbm {
            gbm_surface: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "WinRt" => Ok(WindowSpec::WinRt {
            core_window: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "Web" => Ok(WindowSpec::Web {
            id: u32::try_convert(tuple.entry(1)?)?,
        }),
        "WebCanvas" => Ok(WindowSpec::WebCanvas {
            obj: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "WebOffscreenCanvas" => Ok(WindowSpec::WebOffscreenCanvas {
            obj: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "AndroidNdk" => Ok(WindowSpec::AndroidNdk {
            a_native_window: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "Haiku" => Ok(WindowSpec::Haiku {
            b_window: non_zero_usize(ruby, tuple.entry(1)?)?,
            b_direct_window: address(ruby, tuple.entry(2)?)?,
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
        "UiKit" => Ok(DisplaySpec::UiKit),
        "Orbital" => Ok(DisplaySpec::Orbital),
        "Ohos" => Ok(DisplaySpec::Ohos),
        "Drm" => Ok(DisplaySpec::Drm {
            fd: i32::try_convert(tuple.entry(1)?)?,
        }),
        "Gbm" => Ok(DisplaySpec::Gbm {
            gbm_device: non_zero_usize(ruby, tuple.entry(1)?)?,
        }),
        "Web" => Ok(DisplaySpec::Web),
        "Android" => Ok(DisplaySpec::Android),
        "Haiku" => Ok(DisplaySpec::Haiku),
        other => Err(unknown(ruby, "display", other)),
    }
}

/// The parent a `[window, display]` pair describes, as Rust's types hold
/// it: a value no raw-window-handle struct can hold, such as a zero
/// `hwnd`, raises here, as Rust's types refuse it before any call.
pub fn parent(ruby: &Ruby, pair: (Option<RArray>, Option<RArray>)) -> Result<ParentSpec, Error> {
    let window = pair.0.map(|tuple| window(ruby, tuple)).transpose()?;
    let display = pair.1.map(|tuple| display(ruby, tuple)).transpose()?;
    Ok(ParentSpec { window, display })
}

/// Refuses a parent rfd would panic on, or read through, in the dialog
/// it is about to run, with `ArgumentError`: a window kind rfd's backend
/// here cannot use, with rfd's own message, and, for a file dialog
/// (`file`), the Wayland pair the portal would read. rfd's portal message
/// dialogs run `zenity` and never read the parent
/// (`src/backend/xdg_desktop_portal.rs:292-320`), so a message dialog takes
/// the pair (`gems/rfd/docs/contributors/design.md`, "Inputs rfd is known
/// to panic on" and "Wayland"). rfd panics only in the terminal call, so
/// the refusal waits for it, and `debug` shows the parent as rfd holds it.
pub fn refuse_parent(ruby: &Ruby, spec: &ParentSpec, file: bool) -> Result<(), Error> {
    let refusal = spec
        .window
        .as_ref()
        .and_then(platform::refused_handle)
        .or_else(|| platform::refused_pair(spec).filter(|_| file));
    refusal.map_or(Ok(()), |message| {
        Err(Error::new(ruby.exception_arg_error(), message))
    })
}

/// `Native.check_parent`: converts a parent's handles as `set_parent`
/// receives them, so a value Rust's types cannot hold raises there.
pub fn check_parent(ruby: &Ruby, pair: (Option<RArray>, Option<RArray>)) -> Result<(), Error> {
    parent(ruby, pair).map(|_| ())
}

/// `Native.window_handle_debug`: raw-window-handle's `Debug` of the window
/// handle a tagged Array describes. An `AppKit` window is looked up, as a
/// dialog's would be, for the content view its `ns_view` holds
/// (`gems/rfd/docs/contributors/design.md`, "`AppKit` windows by number"); Ruby
/// asks for that only on macOS, and elsewhere there is no view to show.
pub fn window_debug(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let spec = ParentSpec::of_window(window(ruby, tuple)?);
    let text = crate::dialogs::describe(ruby, Some(spec), |parent| {
        parent
            .and_then(|parent| parent.window)
            .map(window_struct_debug)
    })?
    .ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            "an AppKitWindowHandle names a view only on macOS",
        )
    })?;
    crate::memory::utf8_str(ruby, &text)
}

/// `Native.display_handle_debug`: raw-window-handle's `Debug` of the
/// display handle a tagged Array describes.
pub fn display_debug(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let spec = display(ruby, tuple)?;
    let text = crate::settle(ruby, capture(|| display_struct_debug(spec.raw())))?;
    crate::memory::utf8_str(ruby, &text)
}
