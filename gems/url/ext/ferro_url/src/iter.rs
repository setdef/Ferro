// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded`'s iterators, `Parse` and `ByteSerialize`
//! (`form_urlencoded` 1.2.3 `src/lib.rs:31-172`), held by Ruby Enumerators
//! whose walks call `next` one item at a time
//! (`docs/contributors/design/translation.md`: an iterator type with an
//! inherent method or a `Debug` of its own is a subclass of `Enumerator`).
//!
//! Each iterator borrows the bytes it reads, and a Ruby object outlives the
//! call that made it, so the bytes travel with the iterator in `Owned`.
//! Each item is copied into an owned `String` before it leaves, so nothing
//! borrowed escapes.

use std::sync::{Mutex, MutexGuard, PoisonError};

use ferro_form_urlencoded_dylib::form_urlencoded::{ByteSerialize, Parse};
use ferro_magnus_dylib::magnus;
use ferro_url_core::iter::{empty_parse, Owned};
use ferro_url_core::{capture, Failure, Panic};
use ferro_url_dylib::url::Url;
use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

use crate::copy::Copied;
use crate::Raise;

/// The Ruby `Ferro::Url::Native::Parse`, which
/// `Ferro::Url::FormUrlencoded::Parse` holds.
#[magnus::wrap(class = "Ferro::Url::Native::Parse", free_immediately, size)]
pub struct NativeParse(Mutex<Owned<Parse<'static>>>);

impl NativeParse {
    fn lock(&self) -> MutexGuard<'_, Owned<Parse<'static>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// A `Parse` over nothing, which Ruby 4.1 allocates before it loads the
/// copy it makes of another Ractor's `Parse` into it (`copy.rs`): a copy of
/// the one `ferro_url_core::iter::prepare` made as the extension was
/// initialized, with no call into url.
impl Default for NativeParse {
    fn default() -> Self {
        Self(Mutex::new(empty_parse()))
    }
}

impl Copied for NativeParse {
    type Value = Owned<Parse<'static>>;

    fn dump(&self) -> Result<Self::Value, Failure> {
        capture(|| self.lock().clone()).map_err(Failure::Panic)
    }

    fn load(&self, value: Self::Value) {
        *self.lock() = value;
    }
}

/// The Ruby `Ferro::Url::Native::ByteSerialize`, which
/// `Ferro::Url::FormUrlencoded::ByteSerialize` holds.
#[magnus::wrap(class = "Ferro::Url::Native::ByteSerialize", free_immediately, size)]
pub struct NativeByteSerialize(Mutex<Owned<ByteSerialize<'static>>>);

impl NativeByteSerialize {
    fn lock(&self) -> MutexGuard<'_, Owned<ByteSerialize<'static>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// `form_urlencoded::parse(input)` (`src/lib.rs:31-41`) over a copy of
/// `input`'s bytes.
fn form_parse(ruby: &Ruby, input: RString) -> Result<NativeParse, Error> {
    let pairs = Owned::parse(input.to_bytes().to_vec()).map_err(|panic| panic.into_error(ruby))?;
    Ok(NativeParse(Mutex::new(pairs)))
}

/// `Url::query_pairs` of `url`, a copy taken under its lock.
pub fn query_pairs(url: Url) -> Result<NativeParse, Panic> {
    Ok(NativeParse(Mutex::new(Owned::query_pairs(url)?)))
}

/// `Parse::next` (`src/lib.rs:48-71`): the next pair, or `nil`.
fn parse_next(ruby: &Ruby, parse: &NativeParse) -> Result<Option<(String, String)>, Error> {
    let mut parse = parse.lock();
    capture(|| parse.next_pair()).map_err(|panic| panic.into_error(ruby))
}

/// `Parse`'s `Copy` (`src/lib.rs:43`): a copy where `parse` is.
fn parse_copy(ruby: &Ruby, parse: &NativeParse) -> Result<NativeParse, Error> {
    capture(|| NativeParse(Mutex::new(parse.lock().clone())))
        .map_err(|panic| panic.into_error(ruby))
}

/// `form_urlencoded::byte_serialize(input)` (`src/lib.rs:117-124`) over a
/// copy of `input`'s bytes.
fn form_byte_serialize(ruby: &Ruby, input: RString) -> Result<NativeByteSerialize, Error> {
    let chunks =
        Owned::byte_serialize(input.to_bytes().to_vec()).map_err(|panic| panic.into_error(ruby))?;
    Ok(NativeByteSerialize(Mutex::new(chunks)))
}

/// A copy of `input`'s bytes, as a binary String: what a `&[u8]` argument
/// takes. The Ruby `ByteSerialize` keeps it, so that each walk of the
/// Enumerator starts a new `form_urlencoded::byte_serialize` over the same
/// bytes.
fn bytes(ruby: &Ruby, input: RString) -> RString {
    ruby.str_from_slice(&input.to_bytes())
}

/// `ByteSerialize::next` (`src/lib.rs:138-163`): the next slice, or `nil`.
fn byte_serialize_next(ruby: &Ruby, bytes: &NativeByteSerialize) -> Result<Option<String>, Error> {
    let mut bytes = bytes.lock();
    capture(|| bytes.next_str()).map_err(|panic| panic.into_error(ruby))
}

/// `ByteSerialize::size_hint` (`src/lib.rs:165-171`).
fn byte_serialize_size_hint(
    ruby: &Ruby,
    bytes: &NativeByteSerialize,
) -> Result<(usize, Option<usize>), Error> {
    bytes
        .lock()
        .size_hint()
        .map_err(|panic| panic.into_error(ruby))
}

/// `ByteSerialize`'s `Debug` (`src/lib.rs:126`), formatted by Rust.
fn byte_serialize_debug(ruby: &Ruby, bytes: &NativeByteSerialize) -> Result<String, Error> {
    bytes.lock().debug().map_err(|panic| panic.into_error(ruby))
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("form_parse", function!(form_parse, 1))?;
    native.define_singleton_method("parse_next", function!(parse_next, 1))?;
    native.define_singleton_method("parse_copy", function!(parse_copy, 1))?;
    native.define_singleton_method("bytes", function!(bytes, 1))?;
    native.define_singleton_method("form_byte_serialize", function!(form_byte_serialize, 1))?;
    native.define_singleton_method("byte_serialize_next", function!(byte_serialize_next, 1))?;
    native.define_singleton_method(
        "byte_serialize_size_hint",
        function!(byte_serialize_size_hint, 1),
    )?;
    native.define_singleton_method("byte_serialize_debug", function!(byte_serialize_debug, 1))?;
    Ok(())
}
