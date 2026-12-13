// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The native half of ferro-rfd: Ruby bindings for rfd 0.18.0.
//!
//! Ruby owns the public API (`lib/ferro/rfd`). The Ruby builders keep the
//! arguments their setters received, and each terminal method hands them
//! to a function here, which builds rfd's builder with rfd's own setters
//! and runs the terminal call (`gems/rfd/docs/contributors/design.md`,
//! "Replay"). The functions live
//! on `Ferro::Rfd::Native`, a private module, and `Native::Future` wraps
//! rfd's futures for the Ruby `Ferro::Rfd::Future`.
//!
//! Three rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call
//!   into rfd runs under `catch_unwind` and raises `Ferro::Rfd::Error`
//!   instead (`gems/rfd/docs/contributors/design.md`, "Panics and errors").
//! - A call that shows a dialog runs with the GVL released (`gvl.rs`).
//! - Running out of memory raises `NoMemoryError`, as Ruby's own copies do:
//!   every copy between a Ruby String or Array and Rust goes through
//!   `memory.rs` (`gems/rfd/docs/contributors/design.md`, "Running out of
//!   memory").

mod dialogs;
mod file_handle;
mod future;
mod gvl;
mod handles;
mod memory;
mod platform;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};
use std::path::PathBuf;

use magnus::{function, prelude::*, Error, ExceptionClass, RArray, RModule, RString, Ruby, Value};

/// A panic inside rfd, with its message.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// A frozen `FileDialog`, `AsyncFileDialog`, or `FileHandle` is shared
/// between Ractors, so each has to be `Sync` as well as `Send`
/// (`docs/contributors/design/translation.md`, "Sending to another Ractor").
/// rfd implements both for `FileDialog` by hand (`src/file_dialog.rs:34-35`),
/// `AsyncFileDialog` holds one, and `FileHandle` holds a `PathBuf`
/// (`src/file_handle/native.rs:9-10`). Compiling fails if a release of rfd
/// takes either away from one of them.
const _: () = {
    const fn shared<T: Send + Sync>() {}
    shared::<rfd::FileDialog>();
    shared::<rfd::AsyncFileDialog>();
    shared::<rfd::FileHandle>();
};

/// The panic a caught payload carries.
pub(crate) fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
    Panic(panic_message(payload.as_ref()))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// The Ruby `Ferro::Rfd::Native::NoClone`, which a Ruby `MessageDialog`
/// holds, and so an `AsyncMessageDialog` through the one it holds, because
/// rfd's `MessageDialog` is `Send` and not `Sync`
/// (`src/message_dialog.rs:24-26`). It holds nothing and has no Marshal
/// hook, so Ruby refuses to copy the dialog for another Ractor or to make
/// it shareable, as the translation table's Ractor row for a type that is
/// `Send` and not `Sync` has it (`gems/rfd/docs/contributors/design.md`,
/// "Ractors").
#[magnus::wrap(class = "Ferro::Rfd::Native::NoClone", free_immediately, size)]
struct NoClone;

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

/// The message `Ferro::Rfd::Error` carries for a panic.
pub(crate) fn panic_text(panic: &Panic) -> String {
    format!("rfd panicked: {}", panic.0)
}

/// `Ferro::Rfd::Error`, the class for rfd's panics.
pub(crate) fn error_class(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get::<_, RModule>("Rfd")?
        .const_get("Error")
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
pub(crate) fn settle<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic_error(ruby, &panic))
}

/// A new String of `value`'s `Debug` text, which rfd's `Debug` writes under
/// `catch_unwind`, as every call into rfd runs, and Ruby grows
/// (`memory::debug_str`).
pub(crate) fn debug_text(ruby: &Ruby, value: &impl std::fmt::Debug) -> Result<RString, Error> {
    settle(ruby, capture(|| memory::debug_str(ruby, value)))?
}

/// A new String of `value`'s `Display` text, as `debug_text` makes one.
pub(crate) fn display_text(ruby: &Ruby, value: &impl std::fmt::Display) -> Result<RString, Error> {
    settle(ruby, capture(|| memory::display_str(ruby, value)))?
}

/// `Native.binary_copy`: a new binary String with the bytes of `bytes`,
/// for Ruby to freeze. Ruby's own copies of a whole String (`String.new`
/// with an encoding on Ruby's master since 14285dee21, `String#b`,
/// `String#byteslice`, `String#replace`, and `dup` of a String subclass)
/// reach `str_replace_shared_without_enc`, which adds `len + termlen` in
/// `rb_len_t` to compare it with the embedded capacity (`string.c:1537-1548`
/// at fa7fcd4952, `:1470-1481` at v4.0.10). Where `rb_len_t` is a 32-bit
/// `long`, as on Windows built with MinGW, the sum overflows for a String of
/// `2**31 - 1` bytes, and Ruby copies it into an embedded slot and crashes.
/// `rb_str_new` sizes its buffer with `rb_xmalloc_mul_add_mul` in `size_t`
/// (`str_enc_new`, `string.c:1099-1143` at fa7fcd4952, `:1071-1115` at
/// v4.0.10), so it copies any length.
fn binary_copy(ruby: &Ruby, bytes: RString) -> Result<RString, Error> {
    memory::binary_copy(ruby, bytes)
}

/// A path from Ruby, byte for byte, as Unix allows. Ruby passes it through
/// `File.path`, which has refused a NUL byte already.
#[cfg(unix)]
pub(crate) fn path_from_ruby(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    use std::os::unix::ffi::OsStringExt;
    let bytes = memory::owned_bytes(ruby, RString::try_convert(path)?)?;
    Ok(PathBuf::from(std::ffi::OsString::from_vec(bytes)))
}

/// A path from Ruby, which Windows takes as UTF-8.
#[cfg(not(unix))]
pub(crate) fn path_from_ruby(ruby: &Ruby, path: Value) -> Result<PathBuf, Error> {
    memory::owned_text(ruby, RString::try_convert(path)?).map(PathBuf::from)
}

/// `Native.check_path`: refuses a path `path_from_ruby` cannot convert,
/// with the error the dialog would raise when it replays the path, and
/// copies nothing: on Windows, magnus's `EncodingError` for text that is
/// not UTF-8; on Unix, never.
fn check_path(ruby: &Ruby, path: Value) -> Result<(), Error> {
    let path = RString::try_convert(path)?;
    if cfg!(unix) {
        Ok(())
    } else {
        memory::check_text(ruby, path)
    }
}

/// A path for Ruby: its bytes in the filesystem encoding on Unix, and
/// UTF-8 on Windows, which stores paths as UTF-16. An unpaired surrogate
/// would become U+FFFD, but no path reaches here with one: rfd's Windows
/// dialogs convert each path they return with
/// `String::from_utf16(...).unwrap()` and panic on one instead (rfd
/// `src/backend/win_cid/file_dialog/com.rs:25-34`, `:103`), and a
/// `FileHandle`'s path comes from Ruby as UTF-8 (`path_from_ruby`).
pub(crate) fn path_to_ruby(ruby: &Ruby, path: &std::path::Path) -> Result<RString, Error> {
    memory::path_str(ruby, path)
}

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order, which Ruby freezes as
/// `Ferro::Rfd::FEATURES`.
fn features(ruby: &Ruby) -> Result<RArray, Error> {
    let built: Vec<&str> = platform::FEATURES
        .iter()
        .filter(|(_, built)| *built)
        .map(|(name, _)| *name)
        .collect();
    memory::utf8_array(ruby, &built)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). Its one wrapped
    // type, `Future`, holds a `Send` future and its waiters' wakers, each
    // behind a `Mutex`, and a frozen one, which Ractors share, changes only
    // under those locks (`future.rs`). `NoClone` holds nothing. rfd's
    // builders are `Send` (rfd src/file_dialog.rs:32-35,
    // src/message_dialog.rs:24-26) and each call builds its own, so a call
    // from any thread touches only its own values; the macOS thread rules
    // are checked in `platform`. Every other value a function touches is
    // an argument, which Ruby guarantees is the calling Ractor's own or
    // shareable (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a
    // plain flag, called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let rfd = ruby.define_module("Ferro")?.define_module("Rfd")?;
    rfd.const_set("PLATFORM", ruby.to_symbol(platform::NAME))?;

    let native = rfd.define_module("Native")?;
    future::define(ruby, native)?;
    native.define_singleton_method(
        "file_dialog_debug",
        function!(dialogs::file_dialog_debug, 1),
    )?;
    native.define_singleton_method(
        "async_file_dialog_debug",
        function!(dialogs::async_file_dialog_debug, 1),
    )?;
    native.define_singleton_method("file_dialog", function!(dialogs::file_dialog, 2))?;
    native.define_singleton_method(
        "async_file_dialog",
        function!(dialogs::async_file_dialog, 2),
    )?;
    native.define_singleton_method(
        "message_dialog_debug",
        function!(dialogs::message_dialog_debug, 1),
    )?;
    native.define_singleton_method(
        "async_message_dialog_debug",
        function!(dialogs::async_message_dialog_debug, 1),
    )?;
    native.define_singleton_method("message_dialog", function!(dialogs::message_dialog, 1))?;
    native.define_singleton_method(
        "async_message_dialog",
        function!(dialogs::async_message_dialog, 1),
    )?;
    native.define_singleton_method(
        "message_level_debug",
        function!(dialogs::message_level_debug, 1),
    )?;
    native.define_singleton_method(
        "message_level_to_i",
        function!(dialogs::message_level_to_i, 1),
    )?;
    native.define_singleton_method(
        "message_buttons_debug",
        function!(dialogs::message_buttons_debug, 1),
    )?;
    native.define_singleton_method(
        "message_dialog_result_debug",
        function!(dialogs::message_dialog_result_debug, 1),
    )?;
    native.define_singleton_method(
        "message_dialog_result_display",
        function!(dialogs::message_dialog_result_display, 1),
    )?;
    // Ruby allocates none of these: `no_clone` makes the one object.
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, as
    // `Future` does: two Ractors making their first message builder at
    // once would otherwise race to fill it.
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    native.define_singleton_method("no_clone", function!(no_clone, 0))?;
    native.define_singleton_method("check_string", function!(dialogs::check_string, 1))?;
    native.define_singleton_method("check_path", function!(check_path, 1))?;
    native.define_singleton_method("binary_copy", function!(binary_copy, 1))?;
    native.define_singleton_method("features", function!(features, 0))?;
    native.define_singleton_method("check_parent", function!(handles::check_parent, 1))?;
    native.define_singleton_method("window_handle_debug", function!(handles::window_debug, 1))?;
    native.define_singleton_method("display_handle_debug", function!(handles::display_debug, 1))?;
    native.define_singleton_method("file_name", function!(file_handle::file_name, 1))?;
    native.define_singleton_method("file_handle_debug", function!(file_handle::debug, 1))?;
    native.define_singleton_method("read", function!(file_handle::read, 1))?;
    native.define_singleton_method("write", function!(file_handle::write, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{capture, panic_text, Panic};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_turns_panics_into_their_messages() {
        assert_eq!(
            capture::<()>(|| panic!("boom")),
            Err(Panic("boom".to_owned()))
        );

        // A message built at run time is a String payload; literal
        // arguments would be folded into a &'static str.
        let built = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        });
        assert_eq!(built, Err(Panic("bad 7".to_owned())));

        let other = capture::<()>(|| std::panic::panic_any(7_u8));
        assert_eq!(other, Err(Panic("Box<dyn Any>".to_owned())));
    }

    #[test]
    fn a_panic_reads_as_rfds() {
        assert_eq!(panic_text(&Panic("boom".to_owned())), "rfd panicked: boom");
    }
}
