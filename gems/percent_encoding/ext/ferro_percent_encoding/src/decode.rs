// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding's `percent_decode`, `percent_decode_str`, and the
//! `PercentDecode` iterator they return (`src/lib.rs:211-365`), which the
//! Ruby `Ferro::PercentEncoding::PercentDecode` Enumerator holds. The
//! iterator borrows its input, so the native iterator owns a copy of it
//! (`owned.rs`).

use std::borrow::Cow;
use std::sync::{Mutex, MutexGuard, PoisonError};

use ferro_magnus_dylib::magnus::{
    self, function, prelude::*, Error, ExceptionClass, RClass, RModule, RString, Ruby,
};
use ferro_percent_encoding_dylib::percent_encoding::{self, PercentDecode};

use crate::guarded;
use crate::owned::Owned;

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

/// Defines the functions on `native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates none itself: the functions here make them.
    native
        .define_class("PercentDecode", ruby.class_object())?
        .undef_default_alloc_func();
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
