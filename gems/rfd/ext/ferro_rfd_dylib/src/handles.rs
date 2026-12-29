// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The parent window a pair of ferro-raw_window_handle's handles describes,
//! as `ferro_rfd_core`'s `handles.rs` takes it, which says what each kind
//! crosses as and why.
//!
//! The library's conversions read a handle of the gem's, or of a class named
//! for one of raw-window-handle's structs.

use ferro_raw_window_handle_dylib::ferro_raw_window_handle_core::{DisplayNumbers, WindowNumbers};
use ferro_raw_window_handle_dylib::RubyValue;
use ferro_rfd_core::handles::ParentSpec;
use ferro_rfd_core::platform;
use magnus::{prelude::*, Error, Ruby, Value};

use crate::gem;

/// What `value` stands for, or `None` for `nil`.
fn read<T: RubyValue>(value: Option<Value>) -> Result<Option<T>, Error> {
    value.map(T::from_ruby).transpose()
}

/// The parent a `[window, display]` pair describes: a value no
/// raw-window-handle struct can hold, such as a zero `hwnd`, raises here, as
/// Rust's types refuse it before any call.
///
/// # Errors
///
/// `TypeError` for a value that is no handle, and what Ruby's conversions
/// raise for a number its Rust type can't hold.
pub fn parent(pair: (Option<Value>, Option<Value>)) -> Result<ParentSpec, Error> {
    Ok(ParentSpec {
        window: read::<WindowNumbers>(pair.0)?,
        display: read::<DisplayNumbers>(pair.1)?,
    })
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
///
/// # Errors
///
/// The refusal.
pub(crate) fn refuse_parent(ruby: &Ruby, spec: &ParentSpec, file: bool) -> Result<(), Error> {
    let refusal = spec
        .window
        .as_ref()
        .and_then(platform::refused_handle)
        .or_else(|| platform::refused_pair(spec).filter(|_| file));
    refusal.map_or(Ok(()), |message| {
        Err(Error::new(ruby.exception_arg_error(), message))
    })
}

/// `Native.parent`: the handles `set_parent` keeps, as rfd's copies the
/// parent's raw handles then.
///
/// Each is a new handle of ferro-raw_window_handle's, so a later change to an
/// object of a project's own class doesn't reach the dialog.
///
/// # Errors
///
/// As [`parent`].
pub fn keep_parent(
    ruby: &Ruby,
    window: Option<Value>,
    display: Option<Value>,
) -> Result<Value, Error> {
    pair(ruby, parent((window, display))?)
}

/// The frozen `[window, display]` pair that [`parent`] reads `spec` from.
///
/// # Errors
///
/// An exception raised as Ruby makes the handles.
pub fn pair(ruby: &Ruby, spec: ParentSpec) -> Result<Value, Error> {
    let window = spec
        .window
        .map(|numbers| numbers.into_ruby(ruby))
        .transpose()?;
    let display = spec
        .display
        .map(|numbers| numbers.into_ruby(ruby))
        .transpose()?;
    let or_nil = |handle: Option<Value>| handle.unwrap_or_else(|| ruby.qnil().as_value());
    let pair = crate::memory::array(ruby, &[or_nil(window), or_nil(display)])?;
    pair.freeze();
    Ok(pair.as_value())
}

/// The parent that `given`, any object `set_parent` takes, describes, for a
/// dialog's settings.
///
/// It answers `window_handle` and `display_handle`, and one that raises
/// ferro-raw_window_handle's `HandleError` is no handle.
///
/// # Errors
///
/// What `set_parent` raises.
pub fn parent_of(ruby: &Ruby, given: Value) -> Result<ParentSpec, Error> {
    parent(gem(ruby)?.funcall("parent_pair", (given,))?)
}
