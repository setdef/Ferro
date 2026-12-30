// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! The extension `test/test_sharing.rb` builds, which stands for another Ferro
//! gem's. Its functions take and give raw-window-handle's own types by the
//! conversions of ferro-raw_window_handle's library.

use std::ffi::c_void;
use std::num::NonZeroIsize;
use std::ptr::NonNull;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take their crates from the shared libraries.
#[cfg(target_os = "macos")]
use {
    ferro_bitflags_dylib as _, ferro_block2_dylib as _, ferro_dispatch2_dylib as _,
    ferro_libc_dylib as _, ferro_objc2_dylib as _,
};
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_raw_window_handle_dylib::ferro_raw_window_handle_core::{DisplayNumbers, WindowNumbers};
use ferro_raw_window_handle_dylib::{display_into_ruby, window_into_ruby, with_held, RubyValue};
use magnus::{function, prelude::*, Error, Ruby, Value};
use raw_window_handle::{
    AppKitWindowHandle, DisplayHandle, HandleError, HasDisplayHandle, HasWindowHandle,
    RawWindowHandle, Win32WindowHandle, WindowHandle,
};

/// Whether `release` was called since the last wait ended.
static RELEASED: AtomicBool = AtomicBool::new(false);

/// raw-window-handle's text for the raw handle a Ruby window handle stands
/// for, or `nil` for an `AppKit` one, and the Ruby handle this extension makes
/// of it.
fn cross_window(ruby: &Ruby, handle: Value) -> Result<(Option<String>, Value), Error> {
    let numbers = WindowNumbers::from_ruby(handle)?;
    Ok((numbers.raw().map(|raw| format!("{raw:?}")), numbers.into_ruby(ruby)?))
}

/// The same for a display.
fn cross_display(ruby: &Ruby, handle: Value) -> Result<(Option<String>, Value), Error> {
    let numbers = DisplayNumbers::from_ruby(handle)?;
    Ok((numbers.raw().map(|raw| format!("{raw:?}")), numbers.into_ruby(ruby)?))
}

fn cross_error(ruby: &Ruby, error: Value) -> Result<(String, Value), Error> {
    let error = HandleError::from_ruby(error)?;
    Ok((format!("{error:?}"), error.into_ruby(ruby)?))
}

/// What a crate that takes borrowed handles, and may follow them, gets.
fn held(ruby: &Ruby, window: Value, display: Value) -> Result<(String, String), Error> {
    with_held(ruby, window, display, |window, display| {
        (
            format!("{:?}", window.map(HasWindowHandle::window_handle)),
            format!("{:?}", display.map(HasDisplayHandle::display_handle)),
        )
    })
}

fn panics(ruby: &Ruby, window: Value) -> Result<(), Error> {
    with_held(ruby, window, ruby.qnil().as_value(), |_, _| panic!("boom"))
}

/// Works with `window` until another thread calls `release`, or answers
/// `false` after ten seconds.
fn wait_for_release(ruby: &Ruby, window: Value) -> Result<bool, Error> {
    with_held(ruby, window, ruby.qnil().as_value(), |_, _| {
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            // Each release ends one wait.
            if RELEASED.swap(false, Ordering::SeqCst) {
                return true;
            }
            if Instant::now() > deadline {
                return false;
            }
            std::thread::sleep(Duration::from_millis(5));
        }
    })
}

fn release() {
    RELEASED.store(true, Ordering::SeqCst);
}

/// A window of this extension's: a Win32 one, by its `HWND`, or one whose
/// handle is unavailable, for 0.
struct Window(isize);

impl HasWindowHandle for Window {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        let hwnd = NonZeroIsize::new(self.0).ok_or(HandleError::Unavailable)?;
        // SAFETY: a Win32 handle holds no pointer.
        Ok(unsafe { WindowHandle::borrow_raw(RawWindowHandle::Win32(Win32WindowHandle::new(hwnd))) })
    }
}

/// A window and a display whose handle methods panic.
struct Panicking;

impl HasWindowHandle for Panicking {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        panic!("boom")
    }
}

impl HasDisplayHandle for Panicking {
    fn display_handle(&self) -> Result<DisplayHandle<'_>, HandleError> {
        panic!("boom")
    }
}

fn panicking_window(ruby: &Ruby) -> Result<Value, Error> {
    window_into_ruby(ruby, &Panicking)
}

fn panicking_display(ruby: &Ruby) -> Result<Value, Error> {
    display_into_ruby(ruby, &Panicking)
}

/// The Ruby handle of this extension's window.
fn window(ruby: &Ruby, hwnd: isize) -> Result<Value, Error> {
    window_into_ruby(ruby, &Window(hwnd))
}

/// The Ruby handle of the Windows display.
fn display(ruby: &Ruby) -> Result<Value, Error> {
    display_into_ruby(ruby, &DisplayHandle::windows())
}

/// The Ruby handle of the `NSView` at `address`, which the test vouches for.
fn view(ruby: &Ruby, address: usize) -> Result<Value, Error> {
    let view: NonNull<c_void> = NonNull::new(std::ptr::with_exposed_provenance_mut(address))
        .ok_or_else(|| Error::new(ruby.exception_arg_error(), "a null view"))?;
    // SAFETY: the test passes the address of a live view.
    let handle =
        unsafe { WindowHandle::borrow_raw(RawWindowHandle::AppKit(AppKitWindowHandle::new(view))) };
    window_into_ruby(ruby, &handle)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroRawWindowHandleDependent")?;
    module.define_singleton_method("cross_window", function!(cross_window, 1))?;
    module.define_singleton_method("cross_display", function!(cross_display, 1))?;
    module.define_singleton_method("cross_error", function!(cross_error, 1))?;
    module.define_singleton_method("held", function!(held, 2))?;
    module.define_singleton_method("panics", function!(panics, 1))?;
    module.define_singleton_method("panicking_window", function!(panicking_window, 0))?;
    module.define_singleton_method("panicking_display", function!(panicking_display, 0))?;
    module.define_singleton_method("wait_for_release", function!(wait_for_release, 1))?;
    module.define_singleton_method("release", function!(release, 0))?;
    module.define_singleton_method("window", function!(window, 1))?;
    module.define_singleton_method("display", function!(display, 0))?;
    module.define_singleton_method("view", function!(view, 1))?;
    Ok(())
}
