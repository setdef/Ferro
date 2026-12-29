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
//! rfd is in `ferro_rfd_dylib`, the shared library this extension links, with
//! the calls that show its dialogs and the future they answer, so another
//! gem's extension has them too. `ferro_rfd_core` holds what calls nothing in
//! Ruby. The library's rules for panics, the GVL, and memory hold here
//! (`gems/rfd/docs/contributors/design.md`, "The crates").

mod dialogs;
mod file_handle;
mod future;

use ferro_rfd_core::platform;
use ferro_rfd_dylib::{handles, memory};
// rustc links a crate only where the code names it, so naming the library
// crates is what makes rustc take magnus and rb-sys from those shared
// libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, Error, RArray, RString, Ruby, Value};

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
    // and the library keep no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). The library's one wrapped
    // type, `Future`, holds a `Send` future and its waiters' wakers, each
    // behind a `Mutex`, and a frozen one, which Ractors share, changes only
    // under those locks (the library's `future.rs`). `NoClone` holds nothing. rfd's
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
    native.define_singleton_method("parent", function!(handles::keep_parent, 2))?;
    native.define_singleton_method("file_name", function!(file_handle::file_name, 1))?;
    native.define_singleton_method("file_handle_debug", function!(file_handle::debug, 1))?;
    native.define_singleton_method("read", function!(file_handle::read, 1))?;
    native.define_singleton_method("write", function!(file_handle::write, 2))?;
    Ok(())
}
