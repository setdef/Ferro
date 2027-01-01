// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! rfd as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby object that holds one of its
//! futures, the conversions of its values to and from Ruby's, and its dialogs'
//! calls (`gems/rfd/docs/contributors/design.md`, "The crates").
//!
//! rustc links rfd, and the crates that only rfd uses, into this library, and
//! exports their public symbols. A crate that depends on this one, and on rfd,
//! finds rfd already in a shared library, so rustc links its code against this
//! library rather than copying rfd into the crate.
//!
//! Three rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.10.0 `src/error.rs:259-263`). Every call
//!   into rfd runs under `catch_unwind` and raises `Ferro::Rfd::Error`
//!   instead (`gems/rfd/docs/contributors/design.md`, "Panics and errors").
//! - A call that shows a dialog runs with the GVL released (`gvl.rs`).
//! - Running out of memory raises `NoMemoryError`, as Ruby's own copies do:
//!   every copy between a Ruby String or Array and Rust goes through
//!   `memory.rs` (`gems/rfd/docs/contributors/design.md`, "Running out of
//!   memory").

pub use ferro_rfd_core;
pub use rfd;

pub mod dialogs;
pub mod file_handle;
pub mod future;
mod gvl;
pub mod handles;
pub mod memory;
pub mod parts;
pub mod values;

pub use future::{Answer, Future};
pub use values::{AsyncFileSettings, AsyncMessageSettings, Dialog, RubyValue};

use std::path::PathBuf;

use ferro_rfd_core::{capture, panic_text, platform, Panic};
// The crates below rfd that other gems hold as shared libraries. rustc takes a
// crate from its shared library only where the code refers to the library's
// crate, and would otherwise build it into this one.
use ferro_log_dylib as _;
use ferro_magnus_dylib as _;
use magnus::{prelude::*, Error, ExceptionClass, RModule, RString, Ruby, Value};
#[cfg(target_os = "macos")]
use {
    ferro_bitflags_dylib as _, ferro_block2_dylib as _, ferro_dispatch2_dylib as _,
    ferro_libc_dylib as _, ferro_objc2_app_kit_dylib as _, ferro_objc2_core_foundation_dylib as _,
    ferro_objc2_core_graphics_dylib as _, ferro_objc2_dylib as _,
    ferro_objc2_foundation_dylib as _, ferro_objc2_uniform_type_identifiers_dylib as _,
};
#[cfg(target_os = "linux")]
use {
    ferro_bitflags_dylib as _, ferro_cfg_if_dylib as _, ferro_futures_core_dylib as _,
    ferro_futures_io_dylib as _, ferro_libc_dylib as _, ferro_memchr_dylib as _,
    ferro_percent_encoding_dylib as _, ferro_pin_project_lite_dylib as _, ferro_rustix_dylib as _,
    ferro_smallvec_dylib as _,
};
#[cfg(windows)]
use {ferro_windows_link_dylib as _, ferro_windows_sys_dylib as _};

/// `Ferro::Rfd`, which `ferro/rfd` defines before any extension that uses this
/// library loads.
fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Rfd")
}

/// `Ferro::Rfd::Error`, the class for rfd's panics.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub(crate) fn error_class(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    gem(ruby)?.const_get("Error")
}

/// A `Ferro::Rfd::Error` with `message`, or the error looking up the
/// class raised.
pub(crate) fn rfd_error(ruby: &Ruby, message: impl Into<String>) -> Error {
    match error_class(ruby) {
        Ok(class) => Error::new(class, message.into()),
        Err(lookup) => lookup,
    }
}

/// The exception for a panic of rfd's: `ThreadError` with rfd's text for
/// one of rfd's panics for a dialog started on a thread macOS cannot show
/// it from (`platform::thread_panic`), as the error rule in
/// `docs/contributors/design/translation.md` has a caught panic known by
/// its whole message raise what its refusal raises, and
/// `Ferro::Rfd::Error`, "rfd panicked: ..." for any other.
pub(crate) fn panic_error(ruby: &Ruby, panic: &Panic) -> Error {
    if platform::thread_panic(&panic.0) {
        Error::new(ruby.exception_thread_error(), panic.0.clone())
    } else {
        rfd_error(ruby, panic_text(panic))
    }
}

/// The value of `outcome`, or the exception for the panic it caught
/// (`panic_error`).
///
/// # Errors
///
/// The exception.
pub fn settle<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic_error(ruby, &panic))
}

/// A new String of `value`'s `Debug` text, which rfd's `Debug` writes under
/// `catch_unwind`, as every call into rfd runs, and Ruby grows
/// (`memory::debug_str`).
///
/// # Errors
///
/// `Ferro::Rfd::Error` for a panic, and `NoMemoryError` where memory runs out.
pub fn debug_text(ruby: &Ruby, value: &impl std::fmt::Debug) -> Result<RString, Error> {
    settle(ruby, capture(|| memory::debug_str(ruby, value)))?
}

/// A new String of `value`'s `Display` text, as `debug_text` makes one.
///
/// # Errors
///
/// As [`debug_text`].
pub fn display_text(ruby: &Ruby, value: &impl std::fmt::Display) -> Result<RString, Error> {
    settle(ruby, capture(|| memory::display_str(ruby, value)))?
}

/// A path from Ruby, byte for byte, as Unix allows. Ruby passes it through
/// `File.path`, which has refused a NUL byte already.
///
/// # Errors
///
/// `TypeError` for a value that is no String, and `NoMemoryError` where memory
/// runs out.
#[cfg(unix)]
pub fn path_from_ruby(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    use std::os::unix::ffi::OsStringExt;
    let bytes = memory::owned_bytes(ruby, RString::try_convert(path)?)?;
    Ok(PathBuf::from(std::ffi::OsString::from_vec(bytes)))
}

/// A path from Ruby, which Windows takes as UTF-8.
///
/// # Errors
///
/// `TypeError` for a value that is no String, and `NoMemoryError` where memory
/// runs out.
#[cfg(not(unix))]
pub fn path_from_ruby(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    memory::owned_text(ruby, RString::try_convert(path)?).map(PathBuf::from)
}

/// A path for Ruby: its bytes in the filesystem encoding on Unix, and
/// UTF-8 on Windows.
///
/// Windows stores paths as UTF-16. An unpaired surrogate would become U+FFFD, but no path reaches here with one: rfd's Windows
/// dialogs convert each path they return with
/// `String::from_utf16(...).unwrap()` and panic on one instead (rfd
/// `src/backend/win_cid/file_dialog/com.rs:25-34`, `:103`), and a
/// `FileHandle`'s path comes from Ruby as UTF-8 (`path_from_ruby`).
///
/// # Errors
///
/// As [`memory::path_str`].
pub fn path_to_ruby(ruby: &Ruby, path: &std::path::Path) -> Result<RString, Error> {
    memory::path_str(ruby, path)
}
