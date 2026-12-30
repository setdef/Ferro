// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded`'s iterators, `Parse` and `ByteSerialize`
//! (`src/lib.rs:31-172`), held by Ruby Enumerators whose walks call `next`
//! one item at a time (`docs/contributors/design/translation.md`: an iterator
//! type with an inherent method or a `Debug` of its own is a subclass of
//! `Enumerator`).
//!
//! Each iterator borrows the bytes it reads, and a Ruby object outlives the
//! call that made it, so the bytes travel with the iterator in `Owned`.
//! Each item is copied into an owned `String` before it leaves, so nothing
//! borrowed escapes.

use ferro_form_urlencoded_core::capture;
use ferro_form_urlencoded_core::iter::Owned;
use ferro_form_urlencoded_dylib::{NativeByteSerialize, NativeParse};
use ferro_magnus_dylib::magnus;
use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

use crate::error_of;

/// `form_urlencoded::parse(input)` (`src/lib.rs:31-41`) over a copy of
/// `input`'s bytes.
fn form_parse(ruby: &Ruby, input: RString) -> Result<NativeParse, Error> {
    let pairs = Owned::parse(input.to_bytes().to_vec()).map_err(|panic| error_of(ruby, &panic))?;
    Ok(NativeParse::new(pairs))
}

/// An item after the position the iterator stood at before it, both read
/// under one lock and with the GVL held, so that no other thread moves the
/// iterator between the two.
type At<T> = Option<(usize, T)>;

/// `Parse::next` (`src/lib.rs:48-71`): the next pair, or `nil`.
fn parse_next(ruby: &Ruby, parse: &NativeParse) -> Result<At<(String, String)>, Error> {
    let mut parse = parse.lock();
    let next = capture(|| {
        let position = parse.position();
        parse.next_pair().map(|pair| (position, pair))
    });
    drop(parse);
    next.map_err(|panic| error_of(ruby, &panic))
}

/// The pair `parse_next` would answer, without moving `parse`.
fn parse_peek(ruby: &Ruby, parse: &NativeParse) -> Result<At<(String, String)>, Error> {
    let parse = parse.lock();
    let peeked = capture(|| parse.peek_pair().map(|pair| (parse.position(), pair)));
    drop(parse);
    peeked.map_err(|panic| error_of(ruby, &panic))
}

/// The position `parse` is at, which decodes no pair.
fn parse_position(parse: &NativeParse) -> usize {
    parse.lock().position()
}

/// `Parse`'s `Copy` (`src/lib.rs:43`): a copy where `parse` is.
fn parse_copy(ruby: &Ruby, parse: &NativeParse) -> Result<NativeParse, Error> {
    capture(|| NativeParse::new(parse.lock().clone())).map_err(|panic| error_of(ruby, &panic))
}

/// `form_urlencoded::byte_serialize(input)` (`src/lib.rs:117-124`) over a
/// copy of `input`'s bytes.
fn form_byte_serialize(ruby: &Ruby, input: RString) -> Result<NativeByteSerialize, Error> {
    let chunks =
        Owned::byte_serialize(input.to_bytes().to_vec()).map_err(|panic| error_of(ruby, &panic))?;
    Ok(NativeByteSerialize::new(chunks))
}

/// A copy of `input`'s bytes, as a binary String: what a `&[u8]` argument
/// takes. The Ruby `ByteSerialize` keeps it, so that each walk of the
/// Enumerator starts a new `form_urlencoded::byte_serialize` over the same
/// bytes.
fn bytes(ruby: &Ruby, input: RString) -> RString {
    ruby.str_from_slice(&input.to_bytes())
}

/// `ByteSerialize::next` (`src/lib.rs:138-163`): the next slice, or `nil`.
fn byte_serialize_next(ruby: &Ruby, bytes: &NativeByteSerialize) -> Result<At<String>, Error> {
    let mut bytes = bytes.lock();
    let next = capture(|| {
        let position = bytes.position();
        bytes.next_str().map(|slice| (position, slice))
    });
    drop(bytes);
    next.map_err(|panic| error_of(ruby, &panic))
}

/// The slice `byte_serialize_next` would answer, without moving `bytes`.
fn byte_serialize_peek(ruby: &Ruby, bytes: &NativeByteSerialize) -> Result<At<String>, Error> {
    let bytes = bytes.lock();
    let peeked = capture(|| bytes.peek_str().map(|slice| (bytes.position(), slice)));
    drop(bytes);
    peeked.map_err(|panic| error_of(ruby, &panic))
}

/// `ByteSerialize::size_hint` (`src/lib.rs:165-171`).
fn byte_serialize_size_hint(
    ruby: &Ruby,
    bytes: &NativeByteSerialize,
) -> Result<(usize, Option<usize>), Error> {
    bytes
        .lock()
        .size_hint()
        .map_err(|panic| error_of(ruby, &panic))
}

/// `ByteSerialize`'s `Debug` (`src/lib.rs:126`), formatted by Rust.
fn byte_serialize_debug(ruby: &Ruby, bytes: &NativeByteSerialize) -> Result<String, Error> {
    bytes.lock().debug().map_err(|panic| error_of(ruby, &panic))
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("form_parse", function!(form_parse, 1))?;
    native.define_singleton_method("parse_next", function!(parse_next, 1))?;
    native.define_singleton_method("parse_peek", function!(parse_peek, 1))?;
    native.define_singleton_method("parse_copy", function!(parse_copy, 1))?;
    native.define_singleton_method("parse_position", function!(parse_position, 1))?;
    native.define_singleton_method("bytes", function!(bytes, 1))?;
    native.define_singleton_method("form_byte_serialize", function!(form_byte_serialize, 1))?;
    native.define_singleton_method("byte_serialize_next", function!(byte_serialize_next, 1))?;
    native.define_singleton_method("byte_serialize_peek", function!(byte_serialize_peek, 1))?;
    native.define_singleton_method(
        "byte_serialize_size_hint",
        function!(byte_serialize_size_hint, 1),
    )?;
    native.define_singleton_method("byte_serialize_debug", function!(byte_serialize_debug, 1))?;
    Ok(())
}
