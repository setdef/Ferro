// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The raw handles of tao's `Window`, as the values Ruby passes between
//! gems (`docs/contributors/design/repository.md`, "Window handles
//! between gems"): `HasWindowHandle::window_handle` and
//! `HasDisplayHandle::display_handle` (tao 0.38.0 `src/window.rs:1431-1447`,
//! raw-window-handle 0.6.2).
//!
//! Each answer is a tagged Array, `[:Ok, :Kind, fields...]` or
//! `[:Err, "Variant", text]` for a `HandleError`, which the gem's Ruby
//! turns into a handle value or an exception. Only the kinds tao answers on
//! the system the extension is built for are bound, and only where their
//! fields are values the system checks: a Win32 `HWND`, and on macOS the
//! window's number in place of the pointer to its view, which Ruby cannot
//! keep valid.

use magnus::{prelude::*, Error, RArray, RModule, Ruby};

#[cfg(any(windows, target_os = "macos"))]
use tao::rwh_06::{
    HandleError, HasDisplayHandle, HasWindowHandle, RawDisplayHandle, RawWindowHandle,
};

#[cfg(any(windows, target_os = "macos"))]
use crate::window::NativeWindow;

/// `[:Err, "Variant", text]`: the `HandleError`'s `Debug` text, which for
/// each of its unit variants is the variant's name, and its `Display` text
/// (raw-window-handle 0.6.2 `src/lib.rs:346-389`).
#[cfg(any(windows, target_os = "macos"))]
fn refused(ruby: &Ruby, error: &HandleError) -> Result<RArray, Error> {
    let answer = ruby.ary_new_capa(3);
    answer.push(ruby.to_symbol("Err"))?;
    answer.push(format!("{error:?}"))?;
    answer.push(error.to_string())?;
    Ok(answer)
}

/// `[:Ok, kind, fields...]`.
#[cfg(any(windows, target_os = "macos"))]
fn answered(ruby: &Ruby, kind: &str) -> Result<RArray, Error> {
    let answer = ruby.ary_new_capa(4);
    answer.push(ruby.to_symbol("Ok"))?;
    answer.push(ruby.to_symbol(kind))?;
    Ok(answer)
}

#[cfg(windows)]
fn window_answer(ruby: &Ruby, raw: &RawWindowHandle) -> Result<RArray, Error> {
    match raw {
        RawWindowHandle::Win32(handle) => {
            let answer = answered(ruby, "Win32")?;
            answer.push(handle.hwnd.get())?;
            answer.push(handle.hinstance.map(std::num::NonZeroIsize::get))?;
            Ok(answer)
        }
        // raw-window-handle's kinds are `#[non_exhaustive]`; tao answers no
        // other on this system, and the gem has no value for one.
        _ => refused(ruby, &HandleError::NotSupported),
    }
}

#[cfg(windows)]
fn display_answer(ruby: &Ruby, raw: &RawDisplayHandle) -> Result<RArray, Error> {
    match raw {
        RawDisplayHandle::Windows(_) => answered(ruby, "Windows"),
        _ => refused(ruby, &HandleError::NotSupported),
    }
}

#[cfg(target_os = "macos")]
mod appkit {
    use std::ffi::c_void;
    use std::ptr::NonNull;

    use objc2::msg_send;
    use objc2::rc::{autoreleasepool, Retained};
    use objc2::runtime::AnyObject;

    /// The number of the window that holds `view`, which is what
    /// `-[NSWindow windowNumber]` answers and `-[NSApplication
    /// windowWithWindowNumber:]` looks up, or `None` for a view in no
    /// window.
    pub fn window_number(view: NonNull<c_void>) -> Option<isize> {
        autoreleasepool(|_| {
            // SAFETY: `view` is the `NSView` that tao's window handle holds,
            // which tao keeps alive for as long as its window lives and
            // which the caller holds a borrow of (tao 0.38.0
            // `src/window.rs:1434-1436`, `src/platform_impl/macos/
            // window_delegate.rs:1375-1383`), and tao hands the handle out on the
            // main thread only (`src/platform_impl/macos/window.rs:485-491`).
            // `-[NSView window]` takes no arguments and returns an `NSWindow` or
            // `nil`, which `msg_send!` retains.
            #[allow(unsafe_code)]
            let window: Option<Retained<AnyObject>> =
                unsafe { msg_send![view.cast::<AnyObject>().as_ref(), window] };
            let window = window?;
            // SAFETY: `window` is a live `NSWindow`, retained here, and
            // `windowNumber` takes no arguments and returns an `NSInteger`,
            // which is `isize`.
            #[allow(unsafe_code)]
            let number: isize = unsafe { msg_send![&*window, windowNumber] };
            Some(number)
        })
    }
}

#[cfg(target_os = "macos")]
fn window_answer(ruby: &Ruby, raw: &RawWindowHandle) -> Result<RArray, Error> {
    match raw {
        RawWindowHandle::AppKit(handle) => match appkit::window_number(handle.ns_view) {
            Some(number) => {
                let answer = answered(ruby, "AppKit")?;
                answer.push(number)?;
                Ok(answer)
            }
            None => refused(ruby, &HandleError::Unavailable),
        },
        _ => refused(ruby, &HandleError::NotSupported),
    }
}

#[cfg(target_os = "macos")]
fn display_answer(ruby: &Ruby, raw: &RawDisplayHandle) -> Result<RArray, Error> {
    match raw {
        RawDisplayHandle::AppKit(_) => answered(ruby, "AppKit"),
        _ => refused(ruby, &HandleError::NotSupported),
    }
}

#[cfg(any(windows, target_os = "macos"))]
impl NativeWindow {
    /// `Native::Window#window_handle`: `HasWindowHandle::window_handle`
    /// (tao 0.38.0 `src/window.rs:1431-1438`).
    fn window_handle(ruby: &Ruby, rb_self: &Self) -> Result<RArray, Error> {
        let raw = rb_self.with(ruby, |window| {
            window.window_handle().map(|handle| handle.as_raw())
        })?;
        match raw {
            Ok(raw) => window_answer(ruby, &raw),
            Err(error) => refused(ruby, &error),
        }
    }

    /// `Native::Window#display_handle`: `HasDisplayHandle::display_handle`
    /// (tao 0.38.0 `src/window.rs:1440-1447`).
    fn display_handle(ruby: &Ruby, rb_self: &Self) -> Result<RArray, Error> {
        let raw = rb_self.with(ruby, |window| {
            window.display_handle().map(|handle| handle.as_raw())
        })?;
        match raw {
            Ok(raw) => display_answer(ruby, &raw),
            Err(error) => refused(ruby, &error),
        }
    }
}

/// Defines the handle methods of `Native::Window`, on the systems where tao
/// answers a kind the gem binds.
#[cfg(any(windows, target_os = "macos"))]
pub fn define(native: RModule) -> Result<(), Error> {
    let window: magnus::RClass = native.const_get("Window")?;
    window.define_method(
        "window_handle",
        magnus::method!(NativeWindow::window_handle, 0),
    )?;
    window.define_method(
        "display_handle",
        magnus::method!(NativeWindow::display_handle, 0),
    )?;
    Ok(())
}

/// Linux: tao answers X11 and Wayland handles, which the gem does not bind
/// yet, so the methods raise `NotImplementedError`, as the gem does for the
/// events it has no class for (`gems/tao/docs/contributors/design.md`, "A
/// window's raw handles").
#[cfg(not(any(windows, target_os = "macos")))]
pub fn define(native: RModule) -> Result<(), Error> {
    fn unbound(ruby: &Ruby, _rb_self: &crate::window::NativeWindow) -> Result<RArray, Error> {
        Err(Error::new(
            ruby.exception_not_imp_error(),
            "ferro-tao does not bind the raw handles of a Linux window yet",
        ))
    }
    let window: magnus::RClass = native.const_get("Window")?;
    window.define_method("window_handle", magnus::method!(unbound, 0))?;
    window.define_method("display_handle", magnus::method!(unbound, 0))?;
    Ok(())
}

#[cfg(all(test, any(windows, target_os = "macos")))]
mod tests {
    use tao::rwh_06::HandleError;

    /// Pins the `Display` text that `lib/ferro/tao/handle_error.rb` copies,
    /// so a crate upgrade that rewords one fails here.
    #[test]
    fn handle_error_texts_are_the_ones_ruby_copies() {
        assert_eq!(
            HandleError::NotSupported.to_string(),
            "the underlying handle cannot be represented using the types in this crate"
        );
        assert_eq!(
            HandleError::Unavailable.to_string(),
            "the underlying handle is not available"
        );
        assert_eq!(format!("{:?}", HandleError::NotSupported), "NotSupported");
        assert_eq!(format!("{:?}", HandleError::Unavailable), "Unavailable");
    }
}
