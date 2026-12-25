// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding's `percent_encode`, `utf8_percent_encode`, and the
//! `PercentEncode` iterator they return (`src/lib.rs:99-209`), which the
//! Ruby `Ferro::PercentEncoding::PercentEncode` Enumerator holds.
//!
//! Both functions take the set as `&'static AsciiSet`, and `PercentEncode`
//! keeps that reference and a borrow of the input (`src/lib.rs:117`,
//! `:136`, `:142-145`). A Ruby set and a Ruby String live only as long as
//! Ruby's garbage collector keeps them, so neither is `'static`, and the
//! gems' clippy.toml refuses `Box::leak`, the way to make one so. So the
//! iterator travels with a copy of the input and of the set that it alone
//! owns, in `Encoding`, and borrows them for as long as it lives
//! (`gems/percent_encoding/docs/contributors/design.md`, "Sets a caller
//! builds").

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use ferro_magnus_dylib::magnus::{self, function, prelude::*, Error, RModule, RString, Ruby};
use ferro_percent_encoding_dylib::percent_encoding::{self, AsciiSet, PercentEncode};

use crate::ascii_set::{copy, NativeAsciiSet};
use crate::{capture, guarded, Panic};

/// The input of an encoding: bytes for `percent_encode`, text for
/// `utf8_percent_encode`.
enum Input {
    Bytes(Box<[u8]>),
    Text(Box<str>),
}

/// What a `PercentEncode` borrows: the input and the set, owned.
struct Source {
    input: Input,
    set: AsciiSet,
}

/// A `PercentEncode` together with the `Source` it borrows from.
///
/// `iter` is declared first, so it is dropped before `source`.
pub struct Encoding {
    iter: PercentEncode<'static>,
    source: Arc<Source>,
}

impl Encoding {
    /// The `PercentEncode` that `percent_encode` or `utf8_percent_encode`
    /// returns for `source`, kept with `source`, or the panic it raised.
    fn new(source: Source) -> Result<Self, Panic> {
        let source = Arc::new(source);
        // SAFETY: `Arc::as_ptr` points at the value inside the `Arc`'s
        // allocation, which neither moves nor is freed while a strong count
        // remains (std's `Arc::as_ptr` docs: "The pointer is valid as long
        // as there are strong counts"). `Encoding` keeps a strong count in
        // `source` for as long as `iter` exists, and drops `iter` first,
        // since fields drop in declaration order; a clone of `Encoding`
        // clones the `Arc` with the iterator. Nothing changes the `Source`:
        // an `Arc` gives only shared access, and neither the input nor the
        // `AsciiSet` has interior mutability. The `'static` borrows never
        // leave `Encoding`: `percent_encode` and `utf8_percent_encode` keep
        // them in the `PercentEncode` alone (percent-encoding 2.3.2
        // src/lib.rs:117-145), whose `next` hands out `&str` slices of the
        // input, and every function here copies a slice into a `String`
        // before it returns.
        #[allow(unsafe_code)]
        let borrowed: &'static Source = unsafe { &*Arc::as_ptr(&source) };
        let iter = capture(|| match &borrowed.input {
            Input::Bytes(bytes) => percent_encoding::percent_encode(bytes, &borrowed.set),
            Input::Text(text) => percent_encoding::utf8_percent_encode(text, &borrowed.set),
        })?;
        Ok(Self { iter, source })
    }
}

impl Clone for Encoding {
    /// A copy that shares the source and starts where this one is, as the
    /// crate's derived `Clone` copies a `PercentEncode`.
    fn clone(&self) -> Self {
        Self {
            iter: self.iter.clone(),
            source: Arc::clone(&self.source),
        }
    }
}

/// The Ruby `Ferro::PercentEncoding::Native::PercentEncode`, which
/// `Ferro::PercentEncoding::PercentEncode` holds. The lock is held only
/// around the crate's work, which never calls into Ruby.
#[magnus::wrap(
    class = "Ferro::PercentEncoding::Native::PercentEncode",
    free_immediately,
    size
)]
pub struct NativePercentEncode(Mutex<Encoding>);

impl NativePercentEncode {
    fn lock(&self) -> MutexGuard<'_, Encoding> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// A copy of the `Encoding` as it stands, taken under the lock.
    fn snapshot(&self, ruby: &Ruby) -> Result<Encoding, Error> {
        let encoding = self.lock();
        guarded(ruby, || encoding.clone())
    }
}

fn wrap(ruby: &Ruby, source: Source) -> Result<NativePercentEncode, Error> {
    Encoding::new(source)
        .map(|encoding| NativePercentEncode(Mutex::new(encoding)))
        .map_err(|panic| panic.into_error(ruby))
}

/// `Native.percent_encode`: `percent_encode(input, ascii_set)`
/// (`src/lib.rs:116-122`), over a copy of the String's bytes and of the
/// set.
fn percent_encode(
    ruby: &Ruby,
    input: RString,
    set: &NativeAsciiSet,
) -> Result<NativePercentEncode, Error> {
    let bytes = input.to_bytes().to_vec().into_boxed_slice();
    wrap(
        ruby,
        Source {
            input: Input::Bytes(bytes),
            set: copy(set.set()),
        },
    )
}

/// `Native.utf8_percent_encode`: `utf8_percent_encode(input, ascii_set)`
/// (`src/lib.rs:135-138`), over the String as UTF-8, which magnus converts
/// it to, and a copy of the set.
fn utf8_percent_encode(
    ruby: &Ruby,
    input: String,
    set: &NativeAsciiSet,
) -> Result<NativePercentEncode, Error> {
    wrap(
        ruby,
        Source {
            input: Input::Text(input.into_boxed_str()),
            set: copy(set.set()),
        },
    )
}

/// `Native.percent_encode_next`: `PercentEncode`'s `Iterator::next`
/// (`src/lib.rs:150-173`): the next slice, owned, or `nil` at the end.
fn next(ruby: &Ruby, encode: &NativePercentEncode) -> Result<Option<String>, Error> {
    let mut encoding = encode.lock();
    guarded(ruby, || encoding.iter.next().map(str::to_owned))
}

/// `Native.percent_encode_peek`: the slice `next` would return, from a copy,
/// so the iterator stays where it is.
fn peek(ruby: &Ruby, encode: &NativePercentEncode) -> Result<Option<String>, Error> {
    let mut copy = encode.snapshot(ruby)?;
    guarded(ruby, || copy.iter.next().map(str::to_owned))
}

/// `Native.percent_encode_size_hint`: `PercentEncode`'s
/// `Iterator::size_hint` (`src/lib.rs:175-181`).
fn size_hint(ruby: &Ruby, encode: &NativePercentEncode) -> Result<(usize, Option<usize>), Error> {
    let encoding = encode.lock();
    guarded(ruby, || encoding.iter.size_hint())
}

/// `Native.percent_encode_to_s`: `PercentEncode`'s `Display`
/// (`src/lib.rs:184-191`), the slices that remain, joined.
fn to_s(ruby: &Ruby, encode: &NativePercentEncode) -> Result<String, Error> {
    let encoding = encode.lock();
    guarded(ruby, || encoding.iter.to_string())
}

/// `Native.percent_encode_debug`: `PercentEncode`'s derived `Debug`
/// (`src/lib.rs:141`), formatted by Rust.
fn debug(ruby: &Ruby, encode: &NativePercentEncode) -> Result<String, Error> {
    let encoding = encode.lock();
    guarded(ruby, || format!("{:?}", encoding.iter))
}

/// `Native.percent_encode_equal`: `PercentEncode`'s derived `PartialEq`
/// (`src/lib.rs:141`), on a copy of each, so no two locks are held at once.
fn equal(
    ruby: &Ruby,
    left: &NativePercentEncode,
    right: &NativePercentEncode,
) -> Result<bool, Error> {
    let left = left.snapshot(ruby)?;
    let right = right.snapshot(ruby)?;
    guarded(ruby, || left.iter == right.iter)
}

/// `Native.percent_encode_clone`: `PercentEncode`'s derived `Clone`
/// (`src/lib.rs:141`), which starts where the original stands.
fn clone(ruby: &Ruby, encode: &NativePercentEncode) -> Result<NativePercentEncode, Error> {
    Ok(NativePercentEncode(Mutex::new(encode.snapshot(ruby)?)))
}

/// Defines the functions on `native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates none itself: the functions here make them.
    native
        .define_class("PercentEncode", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("percent_encode", function!(percent_encode, 2))?;
    native.define_singleton_method("utf8_percent_encode", function!(utf8_percent_encode, 2))?;
    native.define_singleton_method("percent_encode_next", function!(next, 1))?;
    native.define_singleton_method("percent_encode_peek", function!(peek, 1))?;
    native.define_singleton_method("percent_encode_size_hint", function!(size_hint, 1))?;
    native.define_singleton_method("percent_encode_to_s", function!(to_s, 1))?;
    native.define_singleton_method("percent_encode_debug", function!(debug, 1))?;
    native.define_singleton_method("percent_encode_equal", function!(equal, 2))?;
    native.define_singleton_method("percent_encode_clone", function!(clone, 1))?;
    Ok(())
}
