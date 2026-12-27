// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-url: Ruby bindings for url 2.5.9 and the
//! `form_urlencoded` 1.2.3 it re-exports.
//!
//! Ruby owns the public API (`lib/ferro/url`). The functions here live on
//! `Ferro::Url::Native`, a private module, beside `Native::Url`, which owns
//! a `url::Url`, `Native::OpaqueOrigin`, and `form_urlencoded`'s iterators
//! `Native::Parse` and `Native::ByteSerialize` (`iter.rs`). A host crosses
//! as `[variant, value]` and an origin as `[variant, ...]` (`values.rs`).
//!
//! Three rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call
//!   into url runs under `catch_unwind` and raises `Ferro::Url::Error`
//!   instead (`gems/url/docs/contributors/design.md`, "Inputs url panics on").
//! - Nothing of Ruby's is touched while a `Url`'s lock is held: no method
//!   call, no allocation, no class lookup. Work under the lock returns Rust
//!   values and a Rust `Failure`, and Ruby values and exceptions are built
//!   only once the lock is released (`gems/url/docs/contributors/design.md`,
//!   "Nothing of Ruby's under a Url's lock"). A Ruby call can switch threads
//!   or start a garbage collection, and another thread or Ractor waiting for
//!   the same lock would then hold up the whole VM.
//! - Only `socket_addrs` releases the GVL (`gvl.rs`).

mod copy;
mod form;
mod gvl;
mod iter;
#[cfg(feature = "test-hooks")]
mod lengths;
mod native_url;
mod values;

use ferro_magnus_dylib::magnus;
use ferro_rb_sys_dylib::rb_sys;
use ferro_url_core::{capture, panicked, unit_error, Failure, Panic};
use ferro_url_dylib::{NativeOpaqueOrigin, NativeUrl};
use magnus::{function, prelude::*, Error, ExceptionClass, RModule, RString, Ruby, Value};

use crate::iter::NativeParse;

/// What a panic or a `Failure`, which hold Rust values alone, raises in
/// Ruby.
pub(crate) trait Raise {
    /// The Ruby exception, which may look up classes and allocate.
    fn into_error(self, ruby: &Ruby) -> Error;
}

/// url's `ParseError` where `Panic::parse_error` names one, else `Error`, as
/// "url panicked: <message>".
impl Raise for Panic {
    fn into_error(self, ruby: &Ruby) -> Error {
        self.parse_error().map_or_else(
            || error(ruby, panicked(&self)),
            |parse| values::parse_error(ruby, parse),
        )
    }
}

impl Raise for Failure {
    fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Parse(failure) => values::parse_error(ruby, failure),
            Self::Unit(function) => error(ruby, unit_error(function)),
            Self::Message(message) => error(ruby, message),
            Self::Panic(panic) => panic.into_error(ruby),
        }
    }
}

/// The class at `path` under `Ferro::Url`, such as `Error` or
/// `ParseError::EmptyHost`. Each step calls Ruby's `const_get` on a plain
/// `Value`, since magnus converts a constant to an `RModule` only when it
/// is a module, and `ParseError` is a class (magnus 0.9.4
/// `src/module.rs:90-95`, `:208-219`).
pub(crate) fn class(ruby: &Ruby, path: &str) -> Result<ExceptionClass, Error> {
    let root: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Url")?;
    let found = path.split("::").try_fold(root, |namespace, name| {
        namespace.funcall::<_, _, Value>("const_get", (name, false))
    })?;
    ExceptionClass::try_convert(found)
}

/// A Ruby exception of the class at `path` with `message`.
pub(crate) fn raise(ruby: &Ruby, path: &str, message: impl Into<String>) -> Error {
    match class(ruby, path) {
        Ok(class) => Error::new(class, message.into()),
        Err(error) => error,
    }
}

/// `Ferro::Url::Error` with `message`.
pub(crate) fn error(ruby: &Ruby, message: impl Into<String>) -> Error {
    raise(ruby, "Error", message)
}

/// Runs `operation` under `catch_unwind`, raising `Error` for a panic.
pub(crate) fn guarded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(panic.into_error(ruby)))
}

/// The Ruby `Ferro::Url::Native::NoClone`, which a Ruby `PathSegmentsMut`
/// and `Serializer` hold because url's and `form_urlencoded`'s types have
/// no `Clone`. It holds nothing and has no Marshal hook, so Ruby 4.1, which
/// copies a plain object for another Ractor field by field, refuses the
/// object that holds it, as the translation table's Ractor row has it, and
/// Marshal refuses it too (`gems/url/docs/contributors/design.md`,
/// "Ractors").
#[magnus::wrap(class = "Ferro::Url::Native::NoClone", free_immediately, size)]
struct NoClone;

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
fn binary_copy(ruby: &Ruby, bytes: RString) -> RString {
    ruby.str_from_slice(&bytes.to_bytes())
}

/// `Native.slice_bytes`: a new binary String with the `length` bytes of
/// `bytes` from `start`, which `String#byteslice` cannot make of a String of
/// `2**31 - 1` bytes where Ruby's lengths are 32 bits, for the reason
/// `binary_copy` gives: it shares the whole String (`string.c:3295-3330` at
/// fa7fcd4952). A range past the end of `bytes` is a `RangeError`, not a
/// panic.
fn slice_bytes(ruby: &Ruby, bytes: RString, start: usize, length: usize) -> Result<RString, Error> {
    let bytes = bytes.to_bytes();
    start
        .checked_add(length)
        .and_then(|end| bytes.get(start..end))
        .map(|slice| ruby.str_from_slice(slice))
        .ok_or_else(|| {
            Error::new(
                ruby.exception_range_error(),
                "slice is past the end of the String",
            )
        })
}

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). url's one static is
    // the atomic counter behind `Origin::new_opaque` (url 2.5.9
    // src/origin.rs:67-71). The wrapped types are a `Mutex` over a `Url`,
    // which is `Send` and `Sync`, and an `OpaqueOrigin`, a number no method
    // changes, so sharing either frozen is sound. The iterators sit behind a
    // `Mutex` too and are never frozen, so Ruby never shares them. The
    // `Snapshot` that carries a `Url` or `Parse` to another Ractor on Ruby
    // 4.1 is shared, and sound to share: it holds a clone of `Send` and
    // `Sync` Rust data that nothing changes after it is made, frozen
    // (`copy.rs`). The
    // crate's own statics, `gvl.rs`'s counter and switch and the tests' hold
    // on lookups in `native_url.rs`, are atomics and a `Mutex` with a
    // `Condvar` over a `bool`, and hold no Ruby value; so do the `OnceLock`s
    // of the placeholder `Url` and `Parse`, set once as `init` begins. `NoClone` holds
    // nothing. The unblocking
    // function `gvl.rs` gives Ruby may run on another Ractor's thread, and
    // only sends a message on a channel of Rust values; the lookup thread
    // touches nothing of Ruby's. Every other value a function touches is an
    // argument, which Ruby guarantees is the calling Ractor's own or
    // shareable (extension.rdoc:2260-2261).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    // Ruby 4.1's allocators clone these, since an allocator has no way to
    // raise (gems/url/docs/contributors/design.md, "Ractors").
    ferro_url_core::native_url::prepare().map_err(|panic| panic.into_error(ruby))?;
    ferro_url_core::iter::prepare().map_err(|panic| panic.into_error(ruby))?;

    let url = ruby.define_module("Ferro")?.define_module("Url")?;
    let native = url.define_module("Native")?;
    // Ruby allocates neither of these itself: the functions below make them,
    // so a panic while building one is caught.
    native
        .define_class("OpaqueOrigin", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("ByteSerialize", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("no_clone", function!(no_clone, 0))?;
    native.define_singleton_method("binary_copy", function!(binary_copy, 1))?;
    native.define_singleton_method("slice_bytes", function!(slice_bytes, 3))?;
    // Ruby 4.1 does, for the copy of a `Url` or `Parse` it sends to another
    // Ractor: it allocates one and loads the copy into it (`copy.rs`).
    copy::define(ruby, native)?;
    copy::define_hooks!(native.define_class("Url", ruby.class_object())?, NativeUrl);
    copy::define_hooks!(
        native.define_class("Parse", ruby.class_object())?,
        NativeParse
    );

    native_url::define(native)?;
    values::define(native)?;
    form::define(native)?;
    iter::define(native)?;

    // Resolve magnus's lazy class lookup for each wrapped type now, on the
    // main Ractor. It is a OnceLock: two Ractors wrapping their first object
    // at once would race to fill it, and the loser would block in the lock,
    // holding its Ractor's GVL, while the winner looks the class up, which
    // allocates and may wait at a GC barrier for that same Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <NativeUrl as magnus::TypedData>::class(ruby);
    let _ = <NativeParse as magnus::TypedData>::class(ruby);
    let _ = <iter::NativeByteSerialize as magnus::TypedData>::class(ruby);
    let _ = <NativeOpaqueOrigin as magnus::TypedData>::class(ruby);
    let _ = <copy::Snapshot as magnus::TypedData>::class(ruby);
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    Ok(())
}
