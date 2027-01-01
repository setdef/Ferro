// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-form_urlencoded: Ruby bindings for
//! `form_urlencoded` 1.2.3.
//!
//! Ruby owns the public API (`lib/ferro/form_urlencoded`). The functions here
//! live on `Ferro::FormUrlencoded::Native`, a private module, beside the
//! wrapped iterators `Native::Parse` and `Native::ByteSerialize`, which the
//! shared library `ferro_form_urlencoded_dylib` defines
//! (`gems/form_urlencoded/docs/contributors/design.md`).
//!
//! A panic never reaches magnus, which would turn it into Ruby's uncatchable
//! `fatal` (magnus 0.10.0 `src/error.rs:259-263`). Every call into
//! `form_urlencoded` runs under `catch_unwind` and raises `RuntimeError`
//! instead, since the crate has no error type.

mod copy;
mod form;
mod iter;

use ferro_form_urlencoded_core::{capture, panicked, Panic};
use ferro_form_urlencoded_dylib::{NativeByteSerialize, NativeParse};
use ferro_magnus_dylib::magnus;
use ferro_rb_sys_dylib::rb_sys;
use magnus::{function, prelude::*, Error, RString, Ruby, Symbol, Value};

/// The `RuntimeError` a panic raises.
pub(crate) fn error_of(ruby: &Ruby, panic: &Panic) -> Error {
    Error::new(ruby.exception_runtime_error(), panicked(panic))
}

/// Runs `operation` under `catch_unwind`, raising for a panic.
pub(crate) fn guarded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(error_of(ruby, &panic)))
}

/// The Ruby `Ferro::FormUrlencoded::Native::NoClone`, which a Ruby
/// `Serializer` holds because `form_urlencoded`'s type has no `Clone`. It
/// holds nothing and has no Marshal hook, so Ruby 4.1, which copies a plain
/// object for another Ractor field by field, refuses the object that holds
/// it, as the translation table's Ractor row has it, and Marshal refuses it
/// too (`gems/form_urlencoded/docs/contributors/design.md`, "Ractors").
#[magnus::wrap(
    class = "Ferro::FormUrlencoded::Native::NoClone",
    free_immediately,
    size
)]
struct NoClone;

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

/// A name or value from Ruby, read as a `&str` argument is: through `to_str`,
/// converted to UTF-8, `TypeError` or `EncodingError` otherwise.
const fn text(text: String) -> String {
    text
}

/// `Native.responds`: whether `object` says it responds to `name`, as Ruby
/// asks it (`rb_obj_respond_to`, `vm_method.c` at v4.0.1): by its own
/// `respond_to?`, given `include_private` only where it is true, or, for an
/// object with none, such as a `BasicObject`, by its methods and its
/// `respond_to_missing?`. No Ruby method asks that of every object.
fn responds(object: Value, name: Symbol, include_private: bool) -> Result<bool, Error> {
    object.respond_to(name, include_private)
}

/// `Native.slice_bytes`: a new binary String with the `length` bytes of
/// `bytes` from `start`, which `String#byteslice` cannot make of a String of
/// `2**31 - 1` bytes where Ruby's lengths are 32 bits, since every copy Ruby
/// makes of part of it shares the whole String (`string.c:3295-3330` at
/// fa7fcd4952) and `str_replace_shared_without_enc` then overflows
/// (`string.c:1537-1548`). A range past the end of `bytes` is a
/// `RangeError`, not a panic.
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

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). The iterators sit
    // behind a `Mutex` and are never frozen, so Ruby never shares them. The
    // `Snapshot` that carries a `Parse` to another Ractor on Ruby 4.1 is
    // shared, and sound to share: it holds a clone of `Send` and `Sync` Rust
    // data that nothing changes after it is made, frozen (`copy.rs`). The one
    // static of `ferro_form_urlencoded_core` is the `OnceLock` of the
    // placeholder `Parse`, set once as `init` begins. `NoClone` holds
    // nothing. Every value a function touches is an argument, which Ruby
    // guarantees is the calling Ractor's own or shareable
    // (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a plain flag,
    // called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    // Ruby 4.1's allocator clones this, since an allocator has no way to
    // raise (gems/form_urlencoded/docs/contributors/design.md, "Ractors").
    ferro_form_urlencoded_core::iter::prepare().map_err(|panic| error_of(ruby, &panic))?;

    let native = ruby
        .define_module("Ferro")?
        .define_module("FormUrlencoded")?
        .define_module("Native")?;
    // Ruby allocates neither of these itself: the functions below make them,
    // so a panic while building one is caught.
    native
        .define_class("ByteSerialize", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("no_clone", function!(no_clone, 0))?;
    native.define_singleton_method("text", function!(text, 1))?;
    native.define_singleton_method("responds", function!(responds, 3))?;
    native.define_singleton_method("slice_bytes", function!(slice_bytes, 3))?;
    // Ruby 4.1 does allocate a `Parse`, for the copy it sends to another
    // Ractor, and loads the copy into it (`copy.rs`).
    copy::define(ruby, native)?;
    form::define(native)?;
    iter::define(native)?;

    // Resolve magnus's lazy class lookup for each wrapped type now, on the
    // main Ractor. It is a OnceLock: two Ractors wrapping their first object
    // at once would race to fill it, and the loser would block in the lock,
    // holding its Ractor's GVL, while the winner looks the class up, which
    // allocates and may wait at a GC barrier for that same Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <NativeParse as magnus::TypedData>::class(ruby);
    let _ = <NativeByteSerialize as magnus::TypedData>::class(ruby);
    let _ = <copy::Snapshot as magnus::TypedData>::class(ruby);
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    Ok(())
}
