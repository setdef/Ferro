// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-percent_encoding: Ruby bindings for
//! percent-encoding 2.3.2.
//!
//! rustc links this extension with percent-encoding's shared library,
//! `ferro_percent_encoding_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader
//! loads percent-encoding's library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same
//! way then finds the library already loaded, by its name, and uses this
//! copy (`gems/percent_encoding/docs/contributors/design.md`).
//!
//! Ruby owns the public API (`lib/ferro/percent_encoding`). The functions
//! here live on `Ferro::PercentEncoding::Native`, a private module, and
//! `Ferro::PercentEncoding::AsciiSet` wraps the crate's `AsciiSet`, as
//! percent-encoding's shared library defines it (`ascii_set.rs`), and
//! `Native::PercentEncode` and
//! `Native::PercentDecode` its iterators (`encode.rs`, `decode.rs`). A panic never reaches magnus, which would turn it
//! into Ruby's uncatchable `fatal` (magnus 0.10.0 `src/error.rs:259-276`):
//! every call into the crate runs under `catch_unwind`.

mod ascii_set;
mod decode;
mod encode;
mod owned;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

use ferro_magnus_dylib::magnus::{self, function, prelude::*, Error, Ruby};
use ferro_percent_encoding_dylib::percent_encoding;
use ferro_rb_sys_dylib::rb_sys;

/// A panic inside percent-encoding, with its message.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

impl Panic {
    /// The exception a panic the gem doesn't refuse first raises. The crate
    /// has no error type, so it is `RuntimeError`, as "percent-encoding
    /// panicked: <message>" (`docs/contributors/design/translation.md`, the
    /// error rule).
    pub(crate) fn into_error(self, ruby: &Ruby) -> Error {
        Error::new(
            ruby.exception_runtime_error(),
            format!("percent-encoding panicked: {}", self.0),
        )
    }
}

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation))
        .map_err(|payload| Panic(panic_message(&*payload)))
}

/// Runs `operation` under `catch_unwind`, raising `RuntimeError` for a
/// panic.
pub(crate) fn guarded<T>(ruby: &Ruby, operation: impl FnOnce() -> T) -> Result<T, Error> {
    capture(operation).map_err(|panic| panic.into_error(ruby))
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

/// `Native.percent_encode_byte`: `percent_encode_byte(byte)`
/// (`src/lib.rs:72-97`), the three characters that stand for `byte`.
fn percent_encode_byte(ruby: &Ruby, byte: u8) -> Result<&'static str, Error> {
    guarded(ruby, || percent_encoding::percent_encode_byte(byte))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the
    // libraries it calls (doc/extension.rdoc, "Appendix F. Ractor support",
    // at Ruby v4.0.1). This crate keeps no Ruby value in a static but
    // magnus's class lookups, which Init_ resolves below, and classes are
    // shareable. The iterators over nothing that the allocators copy are
    // set once, as Init_ begins, and nothing changes them after. percent-encoding has no state of its own beyond constant
    // tables (src/lib.rs:74-91, src/ascii_set.rs:107-170). An AsciiSet is a
    // set no method changes, frozen as it is made, so sharing it is sound.
    // A PercentEncode or PercentDecode sits behind a Mutex and is never
    // shared, since Ruby shares no typed object without the
    // frozen_shareable flag. The snapshot that carries one to another
    // Ractor is shared, and sound to share: it holds a clone of Send and
    // Sync data that nothing changes, frozen. Every other value a function touches is an
    // argument, which Ruby guarantees is the calling Ractor's own or
    // shareable. `rb_ext_ractor_safe` takes a plain flag, called from
    // Init_ as the same appendix asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    // Ruby 4.1's allocators clone these, since an allocator has no way to
    // raise (gems/percent_encoding/docs/contributors/design.md, "Ractors").
    encode::prepare()
        .and_then(|()| decode::prepare())
        .map_err(|panic| panic.into_error(ruby))?;

    let gem = ruby
        .define_module("Ferro")?
        .define_module("PercentEncoding")?;
    let native = gem.define_module("Native")?;
    native.define_singleton_method("percent_encode_byte", function!(percent_encode_byte, 1))?;
    ascii_set::define(ruby, gem, native)?;
    encode::define(ruby, native)?;
    decode::define(ruby, native)?;

    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;

    // Resolve magnus's lazy class lookup for each wrapped type now, on the
    // main Ractor, so that two Ractors never race to fill it
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <ascii_set::NativeAsciiSet as magnus::TypedData>::class(ruby);
    let _ = <encode::NativePercentEncode as magnus::TypedData>::class(ruby);
    let _ = <decode::NativePercentDecode as magnus::TypedData>::class(ruby);
    Ok(())
}

/// The test hooks, private singleton methods of `Native` that only a
/// build with the `test-hooks` feature has (`Cargo.toml`), so a gem built
/// without the option has none, and `rbs:parity`, which checks public
/// methods, needs no signature for them. `Native::TEST_HOOKS` marks such a
/// build, so the packaging check refuses any package that has it.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(native: magnus::RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    let hooks = native.singleton_class()?;
    hooks.define_private_method("ascii_set_panic", function!(ascii_set::hooks::panic, 2))?;
    hooks.define_private_method(
        "ascii_set_add_unrefused",
        function!(ascii_set::hooks::add_unrefused, 1),
    )?;
    Ok(())
}
