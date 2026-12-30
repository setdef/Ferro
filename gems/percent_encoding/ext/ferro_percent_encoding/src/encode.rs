// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding's `percent_encode`, `utf8_percent_encode`, and the
//! `PercentEncode` iterator they return (`src/lib.rs:99-209`), which the
//! Ruby `Ferro::PercentEncoding::PercentEncode` Enumerator holds.
//!
//! Both functions take the set as `&'static AsciiSet`, and the iterator
//! keeps it and a borrow of the input, so the native iterator owns a copy
//! of both (`owned.rs`).

use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use ferro_magnus_dylib::magnus::{
    self, function, method, prelude::*, typed_data::Obj, Error, RModule, RString, Ruby, Value,
};
use ferro_percent_encoding_dylib::percent_encoding::{self, AsciiSet, PercentEncode};

use crate::ascii_set::{copy, NativeAsciiSet};
use crate::owned::Owned;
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
type Encoding = Owned<PercentEncode<'static>, Source>;

/// The Ruby `Ferro::PercentEncoding::Native::PercentEncode`, which
/// `Ferro::PercentEncoding::PercentEncode` holds. The lock is held only
/// around the crate's work, which never calls into Ruby.
#[magnus::wrap(
    class = "Ferro::PercentEncoding::Native::PercentEncode",
    free_immediately,
    size
)]
pub struct NativePercentEncode(Mutex<Encoding>);

/// The iterator over nothing that `NativePercentEncode::default` copies,
/// made once by `prepare`.
static NOTHING: OnceLock<Encoding> = OnceLock::new();

/// Makes the iterator over nothing, once. `Init_` calls it, so that the
/// crate's function runs under `catch_unwind` where a panic can be raised,
/// which an allocator can't do.
pub fn prepare() -> Result<(), Panic> {
    let nothing = capture(|| {
        Owned::borrowing_nothing(percent_encoding::percent_encode(&[], &AsciiSet::EMPTY))
    })?;
    // A value already there is equal to this one.
    let _ = NOTHING.set(nothing);
    Ok(())
}

/// An iterator over nothing, which Ruby 4.1 allocates before it loads a
/// copy into it: a copy of the one `prepare` made.
impl Default for NativePercentEncode {
    fn default() -> Self {
        let nothing = NOTHING
            .get()
            .expect("`prepare` ran as the extension was initialized");
        Self(Mutex::new(nothing.clone()))
    }
}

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

/// The Ruby `Ferro::PercentEncoding::Native::PercentEncodeSnapshot`: a copy
/// of one iterator that nothing changes once made, so frozen, shareable
/// between Ractors, and the way a `PercentEncode` reaches another
/// (`gems/percent_encoding/docs/contributors/design.md`, "Ractors").
#[magnus::wrap(
    class = "Ferro::PercentEncoding::Native::PercentEncodeSnapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct PercentEncodeSnapshot(Encoding);

/// The `PercentEncode` that `percent_encode` or `utf8_percent_encode`
/// returns for `source`, wrapped.
fn wrap(ruby: &Ruby, source: Source) -> Result<NativePercentEncode, Error> {
    Encoding::new(source, |source| match &source.input {
        Input::Bytes(bytes) => percent_encoding::percent_encode(bytes, &source.set),
        Input::Text(text) => percent_encoding::utf8_percent_encode(text, &source.set),
    })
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

/// `_dump_data`, which Ruby 4.1 calls to copy a native `PercentEncode` for
/// another Ractor: a frozen, shareable snapshot of the iterator where it
/// stands, as its derived `Clone` copies it (`src/lib.rs:141`).
fn dump_data(
    ruby: &Ruby,
    encode: &NativePercentEncode,
) -> Result<Obj<PercentEncodeSnapshot>, Error> {
    let snapshot = ruby.obj_wrap(PercentEncodeSnapshot(encode.snapshot(ruby)?));
    snapshot.freeze();
    Ok(snapshot)
}

/// `_load_data`, which Ruby 4.1 calls on the object it allocated for the
/// copy: the iterator `snapshot` holds.
fn load_data(
    ruby: &Ruby,
    copy: Obj<NativePercentEncode>,
    snapshot: &PercentEncodeSnapshot,
) -> Result<(), Error> {
    let encoding = guarded(ruby, || snapshot.0.clone())?;
    copy.check_frozen()?;
    *copy.lock() = encoding;
    Ok(())
}

/// `initialize_copy`, which Ruby's `clone` runs, on Ruby 4.0 for another
/// Ractor's copy too: `TypeError`, since Ruby 4.0 copies no Enumerator,
/// and without this method the clone of a class with an allocator would be
/// an iterator over nothing.
fn initialize_copy(
    ruby: &Ruby,
    _copy: &NativePercentEncode,
    _original: Value,
) -> Result<(), Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        "can't copy Ferro::PercentEncoding::PercentEncode to another Ractor: Ruby copies no Enumerator",
    ))
}

/// `PercentEncodeSnapshot#_dump_data`, which Marshal calls and Ractor does
/// not, since the snapshot is shareable: `TypeError`, in Ruby's words for
/// the class Marshal was asked for, since percent-encoding has no format
/// for its iterator.
fn refuse_marshal(ruby: &Ruby, _snapshot: &PercentEncodeSnapshot) -> Result<Value, Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        "no _dump_data is defined for class Ferro::PercentEncoding::PercentEncode",
    ))
}

/// Defines the functions on `native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates one only for a copy it loads into another Ractor's.
    let class = native.define_class("PercentEncode", ruby.class_object())?;
    class.define_alloc_func::<NativePercentEncode>();
    class.define_private_method("initialize_copy", method!(initialize_copy, 1))?;
    class.define_private_method("_dump_data", method!(dump_data, 0))?;
    class.define_private_method("_load_data", method!(load_data, 1))?;
    let snapshot = native.define_class("PercentEncodeSnapshot", ruby.class_object())?;
    snapshot.undef_default_alloc_func();
    snapshot.define_private_method("_dump_data", method!(refuse_marshal, 0))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <PercentEncodeSnapshot as magnus::TypedData>::class(ruby);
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
