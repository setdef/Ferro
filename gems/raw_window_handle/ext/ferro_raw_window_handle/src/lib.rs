// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! The native half of ferro-raw_window_handle: Ruby bindings for
//! raw-window-handle 0.6.2.
//!
//! Ruby owns the public API (`lib/ferro/raw_window_handle`), whose handles
//! are plain values. The functions here live on
//! `Ferro::RawWindowHandle::Native`, a private module. They check the fields
//! of a new handle and answer the texts raw-window-handle writes. Each takes a handle by the conversions in
//! `ferro_raw_window_handle_dylib`, which other gems' extensions use too.

use std::fmt::Debug;

use ferro_raw_window_handle_core::{
    self as core, handle_error_description, DisplayNumbers, HeldWindow, WindowNumbers,
};
use ferro_raw_window_handle_dylib::{caught, raised, with_held, RubyValue};
// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, Error, Ruby, Value};
use raw_window_handle::{HandleError, HasWindowHandle, RawDisplayHandle, RawWindowHandle};

/// The platform the extension was built for, which has `AppKit`'s windows
/// only where it is `macos`.
const PLATFORM: &str = if cfg!(target_os = "macos") {
    "macos"
} else if cfg!(windows) {
    "windows"
} else {
    "linux"
};

/// `text` of the raw handle that `handle`, a window's, stands for. An
/// `AppKit` window is looked up for it, since its raw handle is a pointer to
/// the window's view, which `text` prints and doesn't follow.
fn window_text(
    ruby: &Ruby,
    handle: Value,
    text: fn(RawWindowHandle) -> String,
) -> Result<String, Error> {
    let numbers = WindowNumbers::from_ruby(handle)?;
    if let Some(found) = caught(ruby, || numbers.raw().map(text))? {
        return Ok(found);
    }
    with_held(ruby, handle, ruby.qnil().as_value(), move |window, _| {
        window
            .map(HeldWindow::window_handle)
            .transpose()
            .map(|lent| lent.map_or_else(String::new, |lent| text(lent.as_raw())))
    })?
    .map_err(|error| raised(ruby, error))
}

/// raw-window-handle's derived `Debug` of a `RawWindowHandle` or a
/// `RawDisplayHandle` (0.6.2 `src/lib.rs:112`, `:265`).
fn raw_text(raw: impl Debug) -> String {
    format!("{raw:?}")
}

/// `Native.window_struct_debug`: the text of the struct a window's handle
/// holds.
fn window_struct_debug(ruby: &Ruby, handle: Value) -> Result<String, Error> {
    window_text(ruby, handle, WindowNumbers::struct_debug)
}

/// `Native.check_window_struct`: raises unless the fields of the struct a
/// window's handle holds are what the crate's fields can hold.
fn check_window_struct(handle: Value) -> Result<(), Error> {
    WindowNumbers::from_ruby(handle).map(drop)
}

/// `Native.check_display_struct`: the same for a display's handle.
fn check_display_struct(handle: Value) -> Result<(), Error> {
    DisplayNumbers::from_ruby(handle).map(drop)
}

/// `Native.raw_window_handle_debug`: the text of the struct in its variant.
fn raw_window_handle_debug(ruby: &Ruby, handle: Value) -> Result<String, Error> {
    window_text(ruby, handle, raw_text)
}

/// `Native.window_handle_debug`: the text of the variant in a `WindowHandle`.
fn window_handle_debug(ruby: &Ruby, handle: Value) -> Result<String, Error> {
    window_text(ruby, handle, core::window_handle_debug)
}

/// `text` of the raw handle that `handle`, a display's, stands for.
fn display_text(
    ruby: &Ruby,
    handle: Value,
    text: fn(RawDisplayHandle) -> String,
) -> Result<String, Error> {
    let numbers = DisplayNumbers::from_ruby(handle)?;
    // Every display's numbers stand for a raw handle.
    caught(ruby, || numbers.raw().map_or_else(String::new, text))
}

/// `Native.display_struct_debug`: the text of the struct a display's handle
/// holds.
fn display_struct_debug(ruby: &Ruby, handle: Value) -> Result<String, Error> {
    display_text(ruby, handle, DisplayNumbers::struct_debug)
}

/// `Native.raw_display_handle_debug`: the text of the struct in its variant.
fn raw_display_handle_debug(ruby: &Ruby, handle: Value) -> Result<String, Error> {
    display_text(ruby, handle, raw_text)
}

/// `Native.display_handle_debug`: the text of the variant in a
/// `DisplayHandle`.
fn display_handle_debug(ruby: &Ruby, handle: Value) -> Result<String, Error> {
    display_text(ruby, handle, core::display_handle_debug)
}

/// `Native.handle_error_debug`: raw-window-handle's derived `Debug` of a
/// `HandleError` (0.6.2 `src/lib.rs:347`).
fn handle_error_debug(ruby: &Ruby, error: Value) -> Result<String, Error> {
    let error = HandleError::from_ruby(error)?;
    caught(ruby, || raw_text(error))
}

/// `Native.handle_error_description`: what std's deprecated
/// `Error::description` answers for a `HandleError`.
fn handle_error_description_text(ruby: &Ruby, error: Value) -> Result<String, Error> {
    let error = HandleError::from_ruby(error)?;
    caught(ruby, || handle_error_description(&error))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). Neither this
    // crate nor the library keeps anything in a static, and neither wraps a
    // type. raw-window-handle's code is constructors and derived traits, and
    // a call of `AppKit`'s runs on the main thread alone
    // (`ferro_raw_window_handle_core`, `where_looked_up`). Every value a
    // function touches is an argument, which Ruby guarantees is the calling
    // Ractor's own or shareable (extension.rdoc:2260-2261).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let gem = ruby
        .define_module("Ferro")?
        .define_module("RawWindowHandle")?;
    gem.const_set("PLATFORM", ruby.to_symbol(PLATFORM))?;
    let native = gem.define_module("Native")?;
    native.define_singleton_method("check_window_struct", function!(check_window_struct, 1))?;
    native.define_singleton_method("check_display_struct", function!(check_display_struct, 1))?;
    native.define_singleton_method("window_struct_debug", function!(window_struct_debug, 1))?;
    native.define_singleton_method(
        "raw_window_handle_debug",
        function!(raw_window_handle_debug, 1),
    )?;
    native.define_singleton_method("window_handle_debug", function!(window_handle_debug, 1))?;
    native.define_singleton_method("display_struct_debug", function!(display_struct_debug, 1))?;
    native.define_singleton_method(
        "raw_display_handle_debug",
        function!(raw_display_handle_debug, 1),
    )?;
    native.define_singleton_method("display_handle_debug", function!(display_handle_debug, 1))?;
    native.define_singleton_method("handle_error_debug", function!(handle_error_debug, 1))?;
    native.define_singleton_method(
        "handle_error_description",
        function!(handle_error_description_text, 1),
    )?;
    Ok(())
}
