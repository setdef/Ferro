// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding's `percent_decode`, `percent_decode_str`, and the
//! `PercentDecode` iterator they return (`src/lib.rs:211-365`), which the
//! Ruby `Ferro::PercentEncoding::PercentDecode` Enumerator holds. The
//! iterator borrows its input, so the native iterator owns a copy of it
//! (`owned.rs`).

use std::borrow::Cow;
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use ferro_magnus_dylib::magnus::{
    self, function, method, prelude::*, typed_data::Obj, Error, ExceptionClass, RClass, RModule,
    RString, Ruby, Value,
};
use ferro_percent_encoding_dylib::percent_encoding::{self, PercentDecode};

use crate::owned::Owned;
use crate::{capture, guarded, Panic};

/// The input of a decoding: bytes for `percent_decode`, text for
/// `percent_decode_str`.
enum Input {
    Bytes(Box<[u8]>),
    Text(Box<str>),
}

/// A `PercentDecode` together with the input it borrows from.
type Decoding = Owned<PercentDecode<'static>, Input>;

/// The Ruby `Ferro::PercentEncoding::Native::PercentDecode`, which
/// `Ferro::PercentEncoding::PercentDecode` holds. The lock is held only
/// around the crate's work, which never calls into Ruby.
#[magnus::wrap(
    class = "Ferro::PercentEncoding::Native::PercentDecode",
    free_immediately,
    size
)]
pub struct NativePercentDecode(Mutex<Decoding>);

/// The iterator over nothing that `NativePercentDecode::default` copies,
/// made once by `prepare`.
static NOTHING: OnceLock<Decoding> = OnceLock::new();

/// Makes the iterator over nothing, once. `Init_` calls it, so that the
/// crate's function runs under `catch_unwind` where a panic can be raised,
/// which an allocator can't do.
pub fn prepare() -> Result<(), Panic> {
    let nothing = capture(|| Owned::borrowing_nothing(percent_encoding::percent_decode(&[])))?;
    // A value already there is equal to this one.
    let _ = NOTHING.set(nothing);
    Ok(())
}

/// An iterator over nothing, which Ruby 4.1 allocates before it loads a
/// copy into it: a copy of the one `prepare` made.
impl Default for NativePercentDecode {
    fn default() -> Self {
        let nothing = NOTHING
            .get()
            .expect("`prepare` ran as the extension was initialized");
        Self(Mutex::new(nothing.clone()))
    }
}

impl NativePercentDecode {
    fn lock(&self) -> MutexGuard<'_, Decoding> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// A copy of the `Decoding` as it stands, taken under the lock.
    fn snapshot(&self, ruby: &Ruby) -> Result<Decoding, Error> {
        let decoding = self.lock();
        guarded(ruby, || decoding.clone())
    }
}

/// The Ruby `Ferro::PercentEncoding::Native::PercentDecodeSnapshot`: a copy
/// of one iterator that nothing changes once made, so frozen, shareable
/// between Ractors, and the way a `PercentDecode` reaches another
/// (`gems/percent_encoding/docs/contributors/design.md`, "Ractors").
#[magnus::wrap(
    class = "Ferro::PercentEncoding::Native::PercentDecodeSnapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct PercentDecodeSnapshot(Decoding);

/// The `PercentDecode` that `percent_decode` or `percent_decode_str`
/// returns for `input`, wrapped.
fn wrap(ruby: &Ruby, input: Input) -> Result<NativePercentDecode, Error> {
    Decoding::new(input, |input| match input {
        Input::Bytes(bytes) => percent_encoding::percent_decode(bytes),
        Input::Text(text) => percent_encoding::percent_decode_str(text),
    })
    .map(|decoding| NativePercentDecode(Mutex::new(decoding)))
    .map_err(|panic| panic.into_error(ruby))
}

/// `Native.percent_decode`: `percent_decode(input)`
/// (`src/lib.rs:221-244`), over a copy of the String's bytes.
fn percent_decode(ruby: &Ruby, input: RString) -> Result<NativePercentDecode, Error> {
    wrap(
        ruby,
        Input::Bytes(input.to_bytes().to_vec().into_boxed_slice()),
    )
}

/// `Native.percent_decode_str`: `percent_decode_str(input)`
/// (`src/lib.rs:211-219`), over the String as UTF-8, which magnus converts
/// it to.
fn percent_decode_str(ruby: &Ruby, input: String) -> Result<NativePercentDecode, Error> {
    wrap(ruby, Input::Text(input.into_boxed_str()))
}

/// `Native.percent_decode_next`: `PercentDecode`'s `Iterator::next`
/// (`src/lib.rs:263-271`): the next byte, or `nil` at the end.
fn next(ruby: &Ruby, decode: &NativePercentDecode) -> Result<Option<u8>, Error> {
    let mut decoding = decode.lock();
    guarded(ruby, || decoding.iter.next())
}

/// `Native.percent_decode_peek`: the byte `next` would return, from a copy,
/// so the iterator stays where it is.
fn peek(ruby: &Ruby, decode: &NativePercentDecode) -> Result<Option<u8>, Error> {
    let mut copy = decode.snapshot(ruby)?;
    guarded(ruby, || copy.iter.next())
}

/// `Native.percent_decode_size_hint`: `PercentDecode`'s
/// `Iterator::size_hint` (`src/lib.rs:273-276`).
fn size_hint(ruby: &Ruby, decode: &NativePercentDecode) -> Result<(usize, Option<usize>), Error> {
    let decoding = decode.lock();
    guarded(ruby, || decoding.iter.size_hint())
}

/// `Native.percent_decode_debug`: `PercentDecode`'s derived `Debug`
/// (`src/lib.rs:247`), formatted by Rust.
fn debug(ruby: &Ruby, decode: &NativePercentDecode) -> Result<String, Error> {
    let decoding = decode.lock();
    guarded(ruby, || format!("{:?}", decoding.iter))
}

/// `Native.percent_decode_clone`: `PercentDecode`'s derived `Clone`
/// (`src/lib.rs:247`), which starts where the original stands.
fn clone(ruby: &Ruby, decode: &NativePercentDecode) -> Result<NativePercentDecode, Error> {
    Ok(NativePercentDecode(Mutex::new(decode.snapshot(ruby)?)))
}

/// `Native.percent_decode_bytes`: `From<PercentDecode> for Cow<[u8]>`
/// (`src/lib.rs:279-287`), the bytes that remain, decoded, as a binary
/// String, on a copy, since the crate takes the iterator by value.
fn bytes(ruby: &Ruby, decode: &NativePercentDecode) -> Result<RString, Error> {
    let copy = decode.snapshot(ruby)?;
    let decoded = guarded(ruby, || Cow::<[u8]>::from(copy.iter).into_owned())?;
    Ok(ruby.str_from_slice(&decoded))
}

/// `Native.percent_decode_utf8`: `PercentDecode::decode_utf8`
/// (`src/lib.rs:308-323`), on a copy, since the crate takes the iterator by
/// value. Its `Utf8Error`, an error of Rust's standard library, raises
/// `Encoding::InvalidByteSequenceError`, the class Ruby raises for bytes
/// that are not valid in their encoding, with Rust's `Display` text
/// (`docs/contributors/design/translation.md`, the standard-library error
/// row).
fn decode_utf8(ruby: &Ruby, decode: &NativePercentDecode) -> Result<String, Error> {
    let copy = decode.snapshot(ruby)?;
    match guarded(ruby, || {
        copy.iter
            .decode_utf8()
            .map(Cow::into_owned)
            .map_err(|error| error.to_string())
    })? {
        Ok(text) => Ok(text),
        Err(message) => Err(Error::new(invalid_byte_sequence(ruby)?, message)),
    }
}

/// `Encoding::InvalidByteSequenceError`.
fn invalid_byte_sequence(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    let encoding: RClass = ruby.class_object().const_get("Encoding")?;
    encoding.const_get("InvalidByteSequenceError")
}

/// `Native.percent_decode_utf8_lossy`: `PercentDecode::decode_utf8_lossy`
/// (`src/lib.rs:325-332`), on a copy, since the crate takes the iterator by
/// value.
fn decode_utf8_lossy(ruby: &Ruby, decode: &NativePercentDecode) -> Result<String, Error> {
    let copy = decode.snapshot(ruby)?;
    guarded(ruby, || copy.iter.decode_utf8_lossy().into_owned())
}

/// `_dump_data`, which Ruby 4.1 calls to copy a native `PercentDecode` for
/// another Ractor: a frozen, shareable snapshot of the iterator where it
/// stands, as its derived `Clone` copies it (`src/lib.rs:247`).
fn dump_data(
    ruby: &Ruby,
    decode: &NativePercentDecode,
) -> Result<Obj<PercentDecodeSnapshot>, Error> {
    let snapshot = ruby.obj_wrap(PercentDecodeSnapshot(decode.snapshot(ruby)?));
    snapshot.freeze();
    Ok(snapshot)
}

/// `_load_data`, which Ruby 4.1 calls on the object it allocated for the
/// copy: the iterator `snapshot` holds.
fn load_data(
    ruby: &Ruby,
    copy: Obj<NativePercentDecode>,
    snapshot: &PercentDecodeSnapshot,
) -> Result<(), Error> {
    let decoding = guarded(ruby, || snapshot.0.clone())?;
    copy.check_frozen()?;
    *copy.lock() = decoding;
    Ok(())
}

/// `initialize_copy`, which Ruby's `clone` runs, on Ruby 4.0 for another
/// Ractor's copy too: `TypeError`, since Ruby 4.0 copies no Enumerator,
/// and without this method the clone of a class with an allocator would be
/// an iterator over nothing.
fn initialize_copy(
    ruby: &Ruby,
    _copy: &NativePercentDecode,
    _original: Value,
) -> Result<(), Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        "can't copy Ferro::PercentEncoding::PercentDecode to another Ractor: Ruby copies no Enumerator",
    ))
}

/// `PercentDecodeSnapshot#_dump_data`, which Marshal calls and Ractor does
/// not, since the snapshot is shareable: `TypeError`, in Ruby's words for
/// the class Marshal was asked for, since percent-encoding has no format
/// for its iterator.
fn refuse_marshal(ruby: &Ruby, _snapshot: &PercentDecodeSnapshot) -> Result<Value, Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        "no _dump_data is defined for class Ferro::PercentEncoding::PercentDecode",
    ))
}

/// Defines the functions on `native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates one only for a copy it loads into another Ractor's.
    let class = native.define_class("PercentDecode", ruby.class_object())?;
    class.define_alloc_func::<NativePercentDecode>();
    class.define_private_method("initialize_copy", method!(initialize_copy, 1))?;
    class.define_private_method("_dump_data", method!(dump_data, 0))?;
    class.define_private_method("_load_data", method!(load_data, 1))?;
    let snapshot = native.define_class("PercentDecodeSnapshot", ruby.class_object())?;
    snapshot.undef_default_alloc_func();
    snapshot.define_private_method("_dump_data", method!(refuse_marshal, 0))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <PercentDecodeSnapshot as magnus::TypedData>::class(ruby);
    native.define_singleton_method("percent_decode", function!(percent_decode, 1))?;
    native.define_singleton_method("percent_decode_str", function!(percent_decode_str, 1))?;
    native.define_singleton_method("percent_decode_next", function!(next, 1))?;
    native.define_singleton_method("percent_decode_peek", function!(peek, 1))?;
    native.define_singleton_method("percent_decode_size_hint", function!(size_hint, 1))?;
    native.define_singleton_method("percent_decode_debug", function!(debug, 1))?;
    native.define_singleton_method("percent_decode_clone", function!(clone, 1))?;
    native.define_singleton_method("percent_decode_bytes", function!(bytes, 1))?;
    native.define_singleton_method("percent_decode_utf8", function!(decode_utf8, 1))?;
    native.define_singleton_method("percent_decode_utf8_lossy", function!(decode_utf8_lossy, 1))?;
    Ok(())
}
